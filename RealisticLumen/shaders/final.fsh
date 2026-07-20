#version 120
uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform int isEyeInWater;
varying vec2 texcoord;

// ============================================================
//  Realistic Lumen — final pass
//  Composites AO + bloom + god rays, applies realistic layered
//  atmospheric fog, rain/thunder effects, ACES tone map, color
//  grade, vignette and output dithering.
// ============================================================

#define FOG_DENSITY        0.0080
#define FOG_HEIGHT_FALLOFF 0.030
#define FOG_STRENGTH       0.92
#define FOG_MIE_STRENGTH   0.55

float hash21(vec2 p){ return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float luma(vec3 c){ return dot(c, vec3(0.2126,0.7152,0.0722)); }

vec3 aces(vec3 x){
    const float a=2.51, b=0.03, c=2.43, d=0.59, e=0.14;
    return clamp((x*(a*x+b))/(x*(c*x+d)+e), 0.0, 1.0);
}

float rainStreak(vec2 uv, float t){
    vec2 cell   = floor(uv * vec2(28.0, 14.0));
    vec2 cellUV = fract(uv * vec2(28.0, 14.0));
    float id    = hash21(cell);
    float id2   = hash21(cell + 13.7);
    float speed = 0.35 + id * 0.55;
    float phase = id2 * 6.2831853;
    float ypos  = fract(t * speed + phase);
    float xjit  = (id - 0.5) * 0.6;
    float dx    = cellUV.x - 0.5 - xjit * 0.15;
    float dy    = cellUV.y - ypos;
    float slant = dx * 0.35;
    float dist  = abs(dy - slant) * 14.0;
    float len   = smoothstep(0.25, 0.0, abs(dy - 0.5 + slant))
                * smoothstep(0.0, 0.5, ypos);
    float streak = exp(-dist * dist * 2.5) * len;
    streak *= step(0.52, id);
    return clamp(streak, 0.0, 1.0);
}

vec3 rainLensAberration(sampler2D tex, vec2 uv, float strength){
    vec2 dir = uv - 0.5;
    vec3 c;
    c.r = texture2D(tex, uv + dir * strength * 0.013).r;
    c.g = texture2D(tex, uv                         ).g;
    c.b = texture2D(tex, uv - dir * strength * 0.010).b;
    return c;
}

vec3 viewPosFromDepth(vec2 uv, float depth){
    vec4 clip = vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 v = gbufferProjectionInverse * clip;
    return v.xyz / v.w;
}

void main(){
    float rain    = clamp(rainStrength,    0.0, 1.0);
    float thunder = clamp(thunderStrength, 0.0, 1.0);
    vec2 uv = texcoord;

    // ---- Underwater refraction wobble: the whole view gently sways ----
    if(isEyeInWater == 1){
        float wt = frameTimeCounter;
        uv += vec2(sin(uv.y*38.0 + wt*2.1), cos(uv.x*32.0 + wt*1.7)) * 0.0022;
        uv = clamp(uv, vec2(0.001), vec2(0.999));
    }

    vec3 color = (rain > 0.05 && isEyeInWater == 0)
        ? rainLensAberration(colortex0, uv, rain)
        : texture2D(colortex0, uv).rgb;

    // ---- SSAO denoise: depth-agnostic 5-tap cross blur kills raw AO noise ----
    vec2 aoPx = vec2(1.0/viewWidth, 1.0/viewHeight) * 1.5;
    float ao = texture2D(colortex3, uv).r * 0.36
             + texture2D(colortex3, uv + vec2( aoPx.x, 0.0)).r * 0.16
             + texture2D(colortex3, uv + vec2(-aoPx.x, 0.0)).r * 0.16
             + texture2D(colortex3, uv + vec2(0.0,  aoPx.y)).r * 0.16
             + texture2D(colortex3, uv + vec2(0.0, -aoPx.y)).r * 0.16;
    vec3 bloom = texture2D(colortex1, uv).rgb;
    vec3 rays  = texture2D(colortex2, uv).rgb;

    color *= mix(1.0, clamp(ao + 0.10, 0.0, 1.0), 0.72);
    color += bloom * 0.28;

    vec3 finalSunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    float finalDay = smoothstep(-0.18, 0.33, finalSunDir.y);
    vec3 rayColor = mix(vec3(0.42,0.55,1.15), vec3(1.20,1.12,0.92), finalDay);
    color += rays * rayColor * mix(0.75, 0.45, finalDay) * (1.0 - rain * 0.82);

    float fdepth = texture2D(depthtex0, uv).r;
    if(fdepth < 1.0){
        vec3 fv = viewPosFromDepth(uv, fdepth);
        float viewDist = length(fv);
        vec3 wdir = normalize(mat3(gbufferModelViewInverse) * fv);
        vec3 sunDirW = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDirW = normalize(mat3(gbufferModelViewInverse) * moonPosition);
        float worldY = cameraPosition.y + wdir.y * viewDist;

        float fogDistance = max(viewDist - 5.5, 0.0);
        float distFog = 1.0 - exp(-fogDistance * FOG_DENSITY * mix(1.0, 7.2, rain));

        float lowMist = exp(-max(worldY - 62.0, 0.0) * FOG_HEIGHT_FALLOFF);
        float valley = exp(max(0.0, 62.0 - worldY) * 0.012);
        float horizonMist = pow(1.0 - abs(wdir.y), 1.65);

        float densityShape = (0.52 + 0.48 * lowMist) * (0.78 + 0.22 * valley);
        densityShape *= mix(0.84, 1.0, horizonMist);
        float fog = clamp(distFog * densityShape, 0.0, 1.0) * FOG_STRENGTH;

        float sunDot = clamp(dot(wdir, sunDirW), 0.0, 1.0);
        float moonDot = clamp(dot(wdir, moonDirW), 0.0, 1.0);
        float mieG = mix(0.76, 0.62, rain);
        float mieSun = (1.0 - mieG*mieG) / (12.56637 * pow(max(1.0 + mieG*mieG - 2.0*mieG*sunDot, 0.0001), 1.5));
        float mieMoon = (1.0 - mieG*mieG) / (12.56637 * pow(max(1.0 + mieG*mieG - 2.0*mieG*moonDot, 0.0001), 1.5));
        float sunHalo = pow(sunDot, mix(168.0, 82.0, rain));
        float moonHalo = pow(moonDot, 180.0);

        float dayFog = smoothstep(-0.18, 0.33, sunDirW.y);
        float sunset = pow(clamp(1.0 - abs(sunDirW.y) / 0.28, 0.0, 1.0), 1.7);

        vec3 fogDay = mix(vec3(0.50,0.60,0.74), vec3(0.76,0.78,0.80), pow(sunDot, 4.0));
        fogDay = mix(fogDay, vec3(0.42,0.50,0.58), rain);
        fogDay = mix(fogDay, vec3(1.08,0.78,0.48), clamp(sunHalo * 0.72 + sunset * 0.38, 0.0, 1.0));

        vec3 fogNight = mix(vec3(0.045,0.060,0.115), vec3(0.028,0.038,0.058), rain);
        fogNight += vec3(0.06,0.10,0.14) * moonHalo * (1.0 - rain * 0.66);

        vec3 fogCol = mix(fogNight, fogDay, dayFog);

        vec3 inScatterCol = mix(vec3(1.00,0.94,0.80), vec3(0.76,0.84,0.96), finalDay);
        inScatterCol = mix(inScatterCol, vec3(0.60,0.64,0.72), rain);
        fogCol += inScatterCol * max(sunHalo, moonHalo * 0.38) * FOG_MIE_STRENGTH * (0.58 + 0.42 * dayFog);

        float fogJitter = hash21(gl_FragCoord.xy + frameTimeCounter * 64.0) - 0.5;
        fog += fogJitter * 0.013 * fog;
        color = mix(color, fogCol, fog);
    }

    if(rain > 0.01 && isEyeInWater == 0){
        float streakA = rainStreak(uv, frameTimeCounter);
        float streakB = rainStreak(uv * 0.7 + 0.3, frameTimeCounter * 0.88 + 2.1);
        float streakC = rainStreak(uv * 1.4 - 0.1, frameTimeCounter * 1.15 + 4.7);
        float totalStreak = (streakA + streakB * 0.62 + streakC * 0.44) * rain;
        vec3 streakCol = vec3(0.72, 0.80, 0.92);
        color = mix(color, mix(color * 0.82 + streakCol * 0.64, streakCol, 0.34), clamp(totalStreak * 0.68, 0.0, 1.0));

        float mistLuma = luma(color);
        vec3 mistCol = mix(vec3(mistLuma), color, 0.68) * vec3(0.82, 0.86, 0.95);
        color = mix(color, mistCol, rain * 0.36);
    }

    // ---- Underwater / lava immersion grading ----
    if(isEyeInWater == 1){
        // Beer-Lambert style absorption toward deep teal + close fog.
        float uwDepth = texture2D(depthtex0, uv).r;
        vec3 uwView = viewPosFromDepth(uv, uwDepth);
        float uwDist = min(length(uwView), 48.0);
        vec3 uwAbsorb = exp(-vec3(0.16, 0.06, 0.04) * uwDist);
        vec3 uwScatter = vec3(0.020, 0.16, 0.22) * (1.0 - uwAbsorb.g);
        color = color * uwAbsorb + uwScatter;
        color *= vec3(0.72, 0.92, 1.05);
    } else if(isEyeInWater == 2){
        // Inside lava: near-total orange occlusion with heat pulsing.
        float lavaPulse = 0.85 + 0.15*sin(frameTimeCounter*7.0);
        color = mix(color, vec3(0.95, 0.32, 0.04) * lavaPulse, 0.86);
    }

    if(thunder > 0.005){
        float flicker = fract(sin(frameTimeCounter * 89.7) * 43758.5);
        float flash = thunder * flicker * 0.62;
        color += vec3(0.55, 0.65, 0.80) * flash;
        vec2 edgeUV = (uv - 0.5) * 2.0;
        float edgeDist = dot(edgeUV, edgeUV);
        color += vec3(0.35, 0.48, 0.72) * thunder * flicker * 0.28 * edgeDist;
    }

    // ---- Purkinje shift: human night vision loses color and turns blue ----
    // Applied pre-tonemap so it grades the HDR signal, scaled by how dark
    // the scene direction is (night factor from the sun elevation).
    float nightF = 1.0 - finalDay;
    if(nightF > 0.01){
        float sceneL = luma(color);
        float scotopic = nightF * clamp(1.0 - sceneL*2.4, 0.0, 1.0);
        vec3 nightTint = vec3(0.72, 0.86, 1.18) * sceneL;
        color = mix(color, mix(vec3(sceneL), nightTint, 0.75), scotopic * 0.45);
    }

    // Pull daytime exposure down hard so sunny scenes stop washing out;
    // keep night roughly as-is.
    color *= mix(1.05, 0.76, finalDay);
    color = aces(color);

    float lumaVal = luma(color);
    float satMult = mix(1.30, 0.90, rain * 0.52);
    color = mix(vec3(lumaVal), color, satMult);
    color = mix(color * vec3(0.94,0.98,1.06), color * vec3(1.06,1.00,0.92), smoothstep(0.24, 0.86, lumaVal));
    color = mix(color, color * vec3(0.82, 0.88, 0.98), rain * 0.40);

    color = clamp(color, 0.0, 1.0);

    vec2 vig = uv * (1.0 - uv.yx);
    float vigF = pow(vig.x * vig.y * 15.2, 0.30);
    color *= vigF;
    color = mix(color, color * vec3(0.92, 0.95, 1.03), (1.0 - vigF) * 0.54);

    float dither = hash21(gl_FragCoord.xy) - 0.5;
    color += dither / 255.0;

    gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
