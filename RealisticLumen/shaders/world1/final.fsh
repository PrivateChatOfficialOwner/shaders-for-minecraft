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
varying vec2 texcoord;

// ============================================================
//  Realistic Lumen — final pass  (Nether / world1 variant)
//  Composites AO + bloom + god rays and applies a thick, smoky,
//  ember-lit atmospheric fog suited to the Nether.
// ============================================================

// ---- Nether fog controls (thick, warm, ember-lit haze) ----
#define FOG_DENSITY     0.014    // distance extinction (per block)
#define FOG_HEIGHT_FALLOFF 0.022
#define FOG_STRENGTH    0.78

vec3 aces(vec3 x){
    const float a=2.51, b=0.03, c=2.43, d=0.59, e=0.14;
    return clamp((x*(a*x+b))/(x*(c*x+d)+e),0.0,1.0);
}
float hash21(vec2 p){ return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }

vec3 viewPosFromDepth(vec2 uv, float depth){
    vec4 clip = vec4(uv*2.0-1.0, depth*2.0-1.0, 1.0);
    vec4 v = gbufferProjectionInverse * clip;
    return v.xyz / v.w;
}

void main(){
    vec2 uv = texcoord;

    vec3 color = texture2D(colortex0, uv).rgb;
    float ao   = texture2D(colortex3, uv).r;
    vec3 bloom = texture2D(colortex1, uv).rgb;
    vec3 rays  = texture2D(colortex2, uv).rgb;

    color *= mix(1.0, ao, 0.65);              // ambient occlusion
    color += bloom * 0.42;                     // bloom

    float finalDay = smoothstep(-0.06, 0.22, normalize(mat3(gbufferModelViewInverse)*sunPosition).y);
    color += rays * mix(vec3(0.42,0.55,1.15), vec3(1.40,1.18,0.72), finalDay) * mix(1.15,0.85,finalDay);

    // ============================================================
    //  NETHER ATMOSPHERIC FOG — smoky, warm, ember-tinted haze
    // ============================================================
    float fdepth = texture2D(depthtex0, uv).r;
    if(fdepth < 1.0){
        vec3 fv = viewPosFromDepth(uv, fdepth);
        float viewDist = length(fv.xyz);
        vec3 wdir    = normalize(mat3(gbufferModelViewInverse)*fv.xyz);
        float worldY = cameraPosition.y + wdir.y * viewDist;

        float fogDistance = max(viewDist - 4.0, 0.0);
        float distFog = 1.0 - exp(-fogDistance * FOG_DENSITY);

        // Mist clings to the cavern floor.
        float lowMist = exp(-max(worldY - 31.0, 0.0) * FOG_HEIGHT_FALLOFF);
        float valley  = exp( max(0.0, 31.0 - worldY) * 0.010 );
        float horizonMist = 1.0 - smoothstep(0.0, 0.6, abs(wdir.y));
        horizonMist *= horizonMist;

        float densityShape = (0.55 + 0.45*lowMist) * (0.85 + 0.15*valley)
                           * mix(0.80, 1.0, horizonMist);
        float fog = clamp(distFog * densityShape, 0.0, 1.0) * FOG_STRENGTH;

        // ---- Nether fog color: smoky red-orange haze that glows toward the
        //      brightest part of the sky, cooling slightly at altitude. ----
        vec3 ember  = vec3(0.42, 0.16, 0.08);   // warm ember base
        vec3 smoke  = vec3(0.10, 0.07, 0.06);   // dark sooty base
        vec3 fogCol = mix(smoke, ember, lowMist);
        // Slight cool ash tint higher up.
        fogCol = mix(fogCol, fogCol * vec3(0.85,0.88,1.0), smoothstep(0.0, 0.4, wdir.y));

        // Subtle dither to prevent banding on the haze.
        float fogJitter = hash21(gl_FragCoord.xy + frameTimeCounter*60.0) - 0.5;
        fog += fogJitter * 0.012 * fog;

        color = mix(color, fogCol, fog);
    }

    color *= 1.12;                              // exposure
    color = aces(color);                        // tone map
    color = (color-0.5)*1.14 + 0.5;             // contrast
    color = clamp(color, 0.0, 1.0);

    float luma = dot(color, vec3(0.2126,0.7152,0.0722));
    color = mix(vec3(luma), color, 1.30);       // saturation
    color = mix(color*vec3(0.94,0.98,1.06), color*vec3(1.06,1.0,0.92), smoothstep(0.25,0.85,luma));

    vec2 vig = uv*(1.0-uv.yx);
    float vigF = pow(vig.x*vig.y*15.0, 0.28);
    color *= vigF;
    color = mix(color, color * vec3(0.92,0.95,1.02), (1.0-vigF)*0.5);

    // ---- Output dithering ----
    float dither = hash21(gl_FragCoord.xy) - 0.5;
    color += dither / 255.0;

    gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
