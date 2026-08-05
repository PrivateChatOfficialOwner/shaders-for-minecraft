#version 120
uniform sampler2D tex;
uniform sampler2D colortex0;
uniform sampler2D depthtex1;
uniform sampler2D shadowtex0;
uniform mat4 gbufferProjection;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 viewPosV;
varying vec3 worldPosV;
varying vec3 shadowPos;
varying float isWater;
varying float isLava;
const int shadowMapResolution = 3072;
float ign(vec2 p){ return fract(52.9829189*fract(0.06711056*p.x+0.00583715*p.y)); }
float getShadow(vec3 sp){
    if(sp.x<0.0||sp.x>1.0||sp.y<0.0||sp.y>1.0) return 1.0;
    float bias = 0.00055;
    float rot = ign(gl_FragCoord.xy)*6.2831853;
    float sc = sin(rot), cc = cos(rot);
    mat2 rm = mat2(cc,-sc,sc,cc);
    float radius = 2.4/float(shadowMapResolution);
    float s = 0.0; const int N = 12;
    for(int i=0;i<N;i++){
        float r = sqrt((float(i)+0.5)/float(N));
        float th = float(i)*2.399963;
        vec2 disk = rm * (r*vec2(cos(th), sin(th)));
        float d = texture2D(shadowtex0, sp.xy + disk*radius).r;
        s += (sp.z-bias < d)?1.0:0.0;
    }
    return s/float(N);
}
vec3 skyReflect(vec3 wdir, float rain){
    float up = clamp(wdir.y*0.5+0.5,0.0,1.0);
    // Deep, saturated sky tone so grazing-angle water reads as blue water
    // rather than a washed-out bright sheet. Horizon (up~0) stays darker.
    // Storm: sky reflection becomes dark grey-blue overcast
    vec3 fairWeather = mix(vec3(0.11,0.20,0.33), vec3(0.045,0.11,0.28), up);
    vec3 stormSky    = mix(vec3(0.08,0.10,0.14), vec3(0.035,0.048,0.075), up);
    return mix(fairWeather, stormSky, rain);
}
// Rain ripple: high-frequency small surface perturbation
float rainRipple(vec2 p, float t){
    float r = 0.0;
    // Several concentric ring waves offset in time and position
    for(int i=0;i<6;i++){
        float fi = float(i);
        vec2 centre = vec2(fract(fi*0.37+0.11)*4.0, fract(fi*0.61+0.27)*4.0);
        vec2 dp = mod(p, 4.0) - centre;
        float dist = length(dp);
        float phase = t * (1.8 + fi*0.22) - dist * 4.5;
        float amp   = exp(-dist * 0.7) * 0.5;
        r += sin(phase) * amp;
    }
    return r * (1.0/6.0);
}
// linearize hardware depth (approx Minecraft near/far) for water absorption
float linearD(float d){ float n=0.05, f=1000.0; return (2.0*n*f)/(f+n-(2.0*d-1.0)*(f-n)); }
// cinematic ocean wave model: long swells + wind chop + fine ripples
float waveComp(vec2 p, vec2 d, float freq, float speed, float amp, float chop, float t){
    d = normalize(d);
    float x = dot(p,d)*freq + t*speed;
    // add second harmonic for sharper wind-shaped crests instead of perfect sine waves
    return amp*(sin(x) + chop*0.5*sin(x*2.0));
}
float waveH(vec2 p, float t, float rain, float thunder){
    // Storm multipliers — waves get dramatically larger and more chaotic
    float swellAmp  = mix(1.00, 3.80, rain);  // swell height
    float chopAmp   = mix(1.00, 2.60, rain);  // choppiness
    float rippleAmp = mix(1.00, 1.80, rain);  // fine ripple
    float speedMult = mix(1.00, 1.55, rain);  // faster waves
    // Additional swell from thunder (micro-shockwaves)
    swellAmp += thunder * 1.20;
    float h = 0.0;
    // large rolling swells
    h += waveComp(p, vec2( 1.00, 0.22), 0.34,  0.72*speedMult, 0.72*swellAmp,  0.26+rain*0.40, t);
    h += waveComp(p, vec2(-0.35, 1.00), 0.42, -0.58*speedMult, 0.54*swellAmp,  0.20+rain*0.35, t);
    // crossing medium waves for natural interference
    h += waveComp(p, vec2( 0.74, 0.67), 0.86,  1.35*speedMult, 0.25*chopAmp,   0.42+rain*0.30, t);
    h += waveComp(p, vec2(-0.82, 0.48), 1.25, -1.75*speedMult, 0.16*chopAmp,   0.55+rain*0.25, t);
    // tight surface ripples that catch specular highlights
    h += waveComp(p, vec2( 0.18, 0.98), 2.35,  2.60*speedMult, 0.055*rippleAmp,0.70+rain*0.20, t);
    h += waveComp(p, vec2( 0.96,-0.28), 3.80, -3.40*speedMult, 0.030*rippleAmp,0.85+rain*0.15, t);
    // Extra storm-specific short choppy waves
    if(rain > 0.05){
        h += waveComp(p, vec2( 0.55, 0.83), 5.20,  4.80*speedMult, 0.018*rain, 0.90, t);
        h += waveComp(p, vec2(-0.71, 0.70), 6.80, -5.40*speedMult, 0.012*rain, 0.92, t);
    }
    // Rain-drop ripples (high-freq surface dimples)
    if(rain > 0.01){
        h += rainRipple(p * 0.8, t) * rain * 0.04;
        h += rainRipple(p * 1.6 + 3.7, t * 1.2) * rain * 0.025;
    }
    return h;
}
vec3 waterNormal(vec2 p, float t, float rain, float thunder, float viewDistance){
    float detailFade = 1.0 - smoothstep(48.0, 180.0, viewDistance);
    float coarseStep = mix(0.18, 0.11, detailFade);
    float h0 = waveH(p, t, rain, thunder);
    float hx = waveH(p + vec2(coarseStep,0.0), t, rain, thunder);
    float hz = waveH(p + vec2(0.0,coarseStep), t, rain, thunder);
    vec2 slope = vec2(hx-h0, hz-h0) / coarseStep;

    vec2 detailP = p*2.73 + vec2(t*0.31, -t*0.24);
    float detailStep = 0.075;
    float d0 = waveH(detailP, t*1.37, rain, thunder);
    float dx = waveH(detailP + vec2(detailStep,0.0), t*1.37, rain, thunder);
    float dz = waveH(detailP + vec2(0.0,detailStep), t*1.37, rain, thunder);
    vec2 detailSlope = vec2(dx-d0, dz-d0) / detailStep;

    float normalStrength = mix(0.22, 0.58, rain);
    slope += detailSlope * detailFade * mix(0.055, 0.095, rain);
    return normalize(vec3(-slope.x*normalStrength, 1.0, -slope.y*normalStrength));
}
// ===== LAVA WAVE SIMULATION =====
// Violent, turbulent lava motion
float lavaWaveComp(vec2 p, vec2 d, float freq, float speed, float amp, float chop, float t){
    d = normalize(d);
    float x = dot(p,d)*freq + t*speed;
    return amp * (sin(x) + chop * 0.5 * sin(x*2.0 + 1.5));
}
float lavaWaveH(vec2 p, float t){
    float h = 0.0;
    // VIOLENT chaotic motion
    h += lavaWaveComp(p, vec2( 0.8,  0.6), 0.15,  0.55, 0.80, 0.55, t);
    h += lavaWaveComp(p, vec2(-0.6,  0.8), 0.18,  0.45, 0.75, 0.50, t);
    h += lavaWaveComp(p, vec2( 0.5,  0.5), 0.10, -0.35, 0.65, 0.48, t);
    h += lavaWaveComp(p, vec2( 0.3,  0.9), 0.45,  0.55, 0.35, 0.40, t);
    h += lavaWaveComp(p, vec2(-0.9,  0.3), 0.55, -0.60, 0.30, 0.38, t);
    h += lavaWaveComp(p, vec2( 0.7, -0.7), 0.32,  0.50, 0.28, 0.35, t);
    h += lavaWaveComp(p, vec2( 0.5, -0.9), 1.25,  0.85, 0.15, 0.45, t);
    h += lavaWaveComp(p, vec2( 0.7,  0.5), 1.65, -0.95, 0.12, 0.42, t);
    h += lavaWaveComp(p, vec2(-0.8, -0.6), 2.0,   1.20, 0.08, 0.40, t);
    h += lavaWaveComp(p, vec2( 0.4,  0.7), 2.85,  1.35, 0.06, 0.38, t);
    return h;
}
float lavaFlowNoise(vec2 p, float t){
    float n = sin(p.x*0.7 + t*0.9) * cos(p.y*0.8 + t*1.1);
    n += sin(p.x*1.9 + p.y*0.5 + t*1.3) * 0.45;
    n += cos(p.x*2.4 - p.y*0.9 + t*0.7) * 0.35;
    n *= 0.4;
    return clamp(n + 0.5, 0.0, 1.0);
}
bool projUV(vec3 vpos, out vec2 uv, out float rayD){
    vec4 clip = gbufferProjection * vec4(vpos, 1.0);
    if(clip.w <= 0.0){ uv = vec2(0.0); rayD = 0.0; return false; }
    clip.xyz /= clip.w;
    uv = clip.xy*0.5+0.5;
    rayD = clip.z*0.5+0.5;
    return (uv.x>=0.0 && uv.x<=1.0 && uv.y>=0.0 && uv.y<=1.0);
}
vec3 traceSSR(vec3 origin, vec3 dir, float jitter, out bool hit){
    hit = false;
    vec3 stepv = dir*0.32;
    vec3 prev = origin;
    vec3 pos = origin + stepv*(0.5 + jitter*0.5);
    for(int i=0;i<48;i++){
        vec2 uv; float rayD;
        if(!projUV(pos, uv, rayD)) break;
        float sceneD = texture2D(depthtex1, uv).r;
        if(rayD > sceneD && (rayD - sceneD) < 0.0022){
            vec3 a = prev; vec3 b = pos;
            for(int j=0;j<6;j++){
                vec3 mid = (a+b)*0.5;
                vec2 muv; float mrD;
                if(projUV(mid, muv, mrD)){
                    float msD = texture2D(depthtex1, muv).r;
                    if(mrD > msD) b = mid; else a = mid;
                } else { b = mid; }
            }
            vec2 fuv; float frD;
            projUV(b, fuv, frD);
            hit = true;
            return texture2D(colortex0, fuv).rgb;
        }
        prev = pos;
        pos += stepv;
        stepv *= 1.06;
    }
    return vec3(0.0);
}
void main(){
    // Non-water/lava translucents (nether portal, stained glass, ice, slime)
    if(isWater < 0.5){
        vec4 texel = texture2D(tex, texcoord) * color;
        if(texel.a < 0.05) discard;
        float sky = clamp(lmcoord.y, 0.0, 1.0);
        float blk = clamp(lmcoord.x, 0.0, 1.0);
        vec3 lit = texel.rgb * (0.35 + 0.65*sky) + texel.rgb * blk * 0.85;
        gl_FragData[0] = vec4(lit, texel.a);
        return;
    }

    vec3 wp = worldPosV;
    float t = frameTimeCounter;
    float rain    = clamp(rainStrength,    0.0, 1.0);
    float thunder = clamp(thunderStrength, 0.0, 1.0);

    // ===== LAVA RENDERING =====
    if(isLava > 0.5){
        // Violent turbulent wave simulation
        float e = 0.08;
        float h0 = lavaWaveH(wp.xz, t);
        float hx = lavaWaveH(wp.xz + vec2(e,0.0), t);
        float hz = lavaWaveH(wp.xz + vec2(0.0,e), t);
        float normAmp = 0.65; // EXTREME turbulence
        vec3 worldN = normalize(vec3(-(hx-h0)/e*normAmp, 1.0, -(hz-h0)/e*normAmp));
        vec3 N = normalize(mat3(gbufferModelView) * worldN);
        vec3 V = normalize(viewPosV);

        // ---- ULTRA-SATURATED Lava Color ----
        vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
        vec2 refr = worldN.xz * 0.15; // EXTREME refraction from intense heat
        float sceneD = texture2D(depthtex1, clamp(screenUV+refr, vec2(0.001), vec2(0.999))).r;
        float thickness = max(linearD(sceneD) - length(viewPosV), 0.0);
        
        // BRIGHT GLOWING molten lava
        float absorb = clamp(1.0 - exp(-thickness * 0.15), 0.0, 1.0);
        vec3 blazingYellow = vec3(1.0, 1.0, 0.0);
        vec3 brightOrange  = vec3(1.0, 0.75, 0.0);
        vec3 hotOrange     = vec3(1.0, 0.5, 0.0);
        vec3 deepRed       = vec3(0.8, 0.16, 0.0);
        vec3 darkRed       = vec3(0.35, 0.04, 0.00);
        vec3 crustColor    = vec3(0.06, 0.02, 0.01);
        
        float baseFlow = lavaFlowNoise(wp.xz * 0.7 + vec2(t * 0.28, -t * 0.24), t);
        float detailFlow = lavaFlowNoise(wp.xz * 2.5 + vec2(t * 0.9, -t * 0.7), t) * 0.4;
        float flow = clamp(baseFlow * 0.7 + detailFlow * 0.3, 0.0, 1.0);
        float vein = smoothstep(0.52, 0.72, flow);
        float crack = smoothstep(0.5, 0.62, abs(fract(flow * 6.5) - 0.5));
        float veinMask = clamp(vein + crack * 0.6, 0.0, 1.0);
        float glowMask = smoothstep(0.55, 0.9, flow);
        
        vec3 lavaCore = mix(darkRed, hotOrange, smoothstep(0.35, 0.65, flow));
        lavaCore = mix(lavaCore, blazingYellow, glowMask * 0.9);
        vec3 surfaceColor = mix(crustColor, lavaCore, veinMask);
        
        // ---- EXTREME Self-emissive glow ----
        float intenseGlow = mix(2.2, 5.8, glowMask);
        intenseGlow += (1.0 - absorb) * 1.8 * glowMask;
        intenseGlow += crack * 2.2;
        
        float pulse1 = sin(t * 2.9 + wp.x * 0.7 + wp.z * 0.5) * 0.5 + 0.5;
        float pulse2 = cos(t * 2.4 + wp.x * 0.4 + wp.z * 0.9) * 0.5 + 0.5;
        intenseGlow += pulse1 * pulse2 * veinMask * 1.8;
        
        vec3 L = normalize(shadowLightPosition);
        vec3 H = normalize(-V + L);
        float shadow = getShadow(shadowPos);
        float spec = pow(max(dot(N,H),0.0), 10.0) * shadow * 1.8 * veinMask;
        
        float heatDist = sin(t * 4.5 + wp.x * 0.6 + wp.z * 0.4) * 0.08;
        heatDist += cos(t * 3.5 + wp.x * 0.4 + wp.z * 0.7) * 0.06;
        heatDist += sin(t * 2.9 + wp.x * 0.35 + wp.z * 0.45) * 0.04;
        heatDist *= 1.0 + glowMask * 0.8;
        
        vec3 behind = texture2D(colortex0, clamp(screenUV + refr * 1.8 + heatDist, vec2(0.001), vec2(0.999))).rgb;
        
        vec3 finalColor = surfaceColor * intenseGlow;
        vec3 glowGlint = vec3(1.0, 0.88, 0.55) * spec * 3.2;
        finalColor += glowGlint;
        
        float surfaceBlend = 0.06 + absorb * 0.1 + glowMask * 0.05;
        finalColor = mix(finalColor, behind * surfaceColor * 0.7, surfaceBlend);
        
        vec3 lavaSunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        float wDay = smoothstep(-0.15, 0.35, lavaSunDir.y);
        finalColor *= mix(1.2, 0.9, wDay * 0.12);
        
        gl_FragData[0] = vec4(finalColor, 1.0);
        return;
    }

    // ===== WATER RENDERING =====
    // Broad swells and a separately animated detail octave form a stable,
    // distance-faded normal that keeps nearby water rich without far shimmer.
    float viewDistance = length(viewPosV);
    vec3 worldN = waterNormal(wp.xz, t, rain, thunder, viewDistance);
    vec3 N = normalize(mat3(gbufferModelView) * worldN);
    vec3 V = normalize(viewPosV);
    vec3 R = reflect(V, N);
    vec3 worldR = normalize(mat3(gbufferModelViewInverse) * R);

    // ---- refined SSR reflection ----
    float jit = ign(gl_FragCoord.xy + t);
    bool hit;
    vec3 ssr = traceSSR(viewPosV, R, jit, hit);
    vec3 sky = skyReflect(worldR, rain);
    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    vec2 edgeDistance = min(screenUV, 1.0-screenUV);
    float edgeFade = smoothstep(0.015, 0.12, min(edgeDistance.x, edgeDistance.y));
    float ssrConfidence = hit ? edgeFade : 0.0;
    vec3 reflColor = mix(sky, ssr, ssrConfidence);
    // Roll off HDR-bright reflections (the sun disk, sunlit cloud tops and
    // other >1.0 emitters the SSR can sample) so the surface catches those
    // highlights as a glint instead of turning into a blinding white sheet.
    // A gentle Reinhard on the reflection luminance keeps the hue and a soft
    // sparkle while removing the runaway energy that fed bloom + tonemap and
    // made the water read as "too bright".
    float reflLuma = dot(reflColor, vec3(0.2126,0.7152,0.0722));
    reflColor *= 1.0 / (1.0 + max(reflLuma - 0.28, 0.0) * 2.6);

    // ---- thickness-aware refraction and Beer-Lambert absorption ----
    vec2 baseRefr = worldN.xz * mix(0.010, 0.030, 1.0-smoothstep(0.0, 80.0, viewDistance));
    float centreSceneD = texture2D(depthtex1, screenUV).r;
    float centreThickness = max(linearD(centreSceneD) - viewDistance, 0.0);
    float refractionDepthFade = 1.0-exp(-centreThickness*0.18);
    vec2 refr = baseRefr * refractionDepthFade * edgeFade;
    vec2 refrUV = clamp(screenUV+refr, vec2(0.001), vec2(0.999));
    vec3 behind = texture2D(colortex0, refrUV).rgb;
    float skyLight = clamp(lmcoord.y,0.0,1.0);
    float sceneD = texture2D(depthtex1, refrUV).r;
    float thickness = clamp(max(linearD(sceneD) - viewDistance, 0.0), 0.0, 64.0);
    vec3 absorptionCoeff = mix(vec3(0.055,0.020,0.012), vec3(0.085,0.035,0.020), rain);
    vec3 transmittance = exp(-absorptionCoeff*thickness);
    vec3 scatterColor = mix(vec3(0.018,0.28,0.38), vec3(0.028,0.15,0.21), rain);
    vec3 waterScatter = scatterColor*(vec3(1.0)-transmittance)*(0.72+skyLight*0.28);
    vec3 baseWater = behind*transmittance + waterScatter;

    // ---- Fresnel (Schlick, water IOR ~1.33 -> F0 ~0.02) + sun glint ----
    float NdotV   = max(dot(-V, N), 0.0);
    float f0 = 0.02037;
    float fres = f0 + (1.0-f0)*pow(1.0-NdotV, 5.0);
    // Cap peak reflectance just below a perfect mirror: real water at the
    // horizon still shows a little of its own body colour and never becomes a
    // flat white plane, so this keeps distant water grounded and less glary.
    fres = clamp(mix(fres, min(1.0, fres*1.12), rain), 0.0, 0.60);
    float shadow = getShadow(shadowPos);
    vec3 L = normalize(shadowLightPosition);
    vec3 H = normalize(-V + L);
    float specExp  = mix(340.0, 100.0, rain);
    float specMult = mix(0.30,  0.85,  rain);
    float spec = pow(max(dot(N,H),0.0), specExp) * shadow * skyLight;
    vec3 waterSunDir = normalize(mat3(gbufferModelViewInverse)*sunPosition);
    vec3 glintCol = mix(vec3(0.88,0.94,1.0), vec3(0.70,0.78,0.90), rain);
    vec3 sunGlint  = glintCol * spec * specMult;

    // Thin water and energetic crests produce shoreline foam without an
    // additional texture. The two animated bands keep the edge irregular.
    // Foam only along genuine shorelines. It is faded out with distance so the
    // analytic sin*sin band never resolves into a visible checkerboard on far
    // water, where grazing-angle depth reads collapse toward zero and would
    // otherwise make everything register as "shallow".
    float foamDistFade = 1.0 - smoothstep(24.0, 60.0, viewDistance);
    float shallow = 1.0-smoothstep(0.18, 1.65, thickness);
    float crest = smoothstep(0.18, 0.62, 1.0-worldN.y);
    // Blend two differently-oriented bands so foam reads as irregular surf
    // rather than a regular grid.
    float foamNoiseA = sin(wp.x*2.7 + t*1.8) * sin(wp.z*2.3 - t*1.45);
    float foamNoiseB = sin((wp.x+wp.z)*1.7 - t*1.15) * sin((wp.x-wp.z)*2.1 + t*0.95);
    float foamNoise = (foamNoiseA*0.6 + foamNoiseB*0.4)*0.5+0.5;
    float foam = shallow*smoothstep(0.30, 0.78, foamNoise+crest*0.55);
    foam = clamp(foam + crest*rain*0.28, 0.0, 1.0) * foamDistFade;
    vec3 foamColor = mix(vec3(0.62,0.74,0.76), vec3(0.54,0.60,0.63), rain);

    vec3 finalColor = mix(baseWater, reflColor, fres) + sunGlint;
    finalColor = mix(finalColor, foamColor*(0.72+skyLight*0.28), foam*0.72);
    float wDay = smoothstep(-0.15, 0.35, waterSunDir.y);
    finalColor *= mix(0.20, 1.0, wDay);
    finalColor *= mix(1.0, 0.55, rain * 0.65);
    // Overall exposure trim so bright, near-horizontal water doesn't wash out.
    finalColor *= 0.70;
    // Keep the brightest water highlights inside a sane HDR range so bloom
    // stays a soft glow rather than blooming out into a solid white patch.
    finalColor = min(finalColor, vec3(1.2));
    gl_FragData[0] = vec4(finalColor, 1.0);
}
