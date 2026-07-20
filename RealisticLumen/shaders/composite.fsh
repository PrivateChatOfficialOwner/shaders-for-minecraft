#version 120
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
varying vec2 texcoord;
// HDR buffer formats (RGBA16F) and other const declarations now live in
// shaders.properties — see that file for colortex0Format..3Format.
const int shadowMapResolution = 3072;
const float sunPathRotation = -40.0;
/* DRAWBUFFERS:01 */

// ===== Volumetric cloud controls (base values — rain overrides these) =====
#define CLOUD_BOTTOM_BASE  120.0
#define CLOUD_TOP_BASE     285.0
#define CLOUD_STEPS        64
#define CLOUD_LIGHT_STEPS  8
#define CLOUD_COVERAGE_BASE 0.56
#define CLOUD_BRIGHTNESS_BASE 1.18

float hash13(vec3 p){
    p = fract(p*0.1031);
    p += dot(p, p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float vnoise3(vec3 x){
    vec3 i=floor(x), f=fract(x);
    f=f*f*(3.0-2.0*f);
    float n000=hash13(i+vec3(0.0,0.0,0.0));
    float n100=hash13(i+vec3(1.0,0.0,0.0));
    float n010=hash13(i+vec3(0.0,1.0,0.0));
    float n110=hash13(i+vec3(1.0,1.0,0.0));
    float n001=hash13(i+vec3(0.0,0.0,1.0));
    float n101=hash13(i+vec3(1.0,0.0,1.0));
    float n011=hash13(i+vec3(0.0,1.0,1.0));
    float n111=hash13(i+vec3(1.0,1.0,1.0));
    return mix(mix(mix(n000,n100,f.x),mix(n010,n110,f.x),f.y),
               mix(mix(n001,n101,f.x),mix(n011,n111,f.x),f.y), f.z);
}
// 6-octave fbm for storm cloud detail
float fbm3(vec3 p){
    float v=0.0, a=0.5;
    for(int i=0;i<6;i++){ v+=a*vnoise3(p); p*=2.03; a*=0.5; }
    return v;
}
// Eroded turbulence for cumulonimbus anvil tops during storms
float fbmTurbulent(vec3 p){
    float v=0.0, a=0.5;
    for(int i=0;i<5;i++){ v+=a*abs(vnoise3(p)-0.5)*2.0; p*=2.07; a*=0.5; }
    return v;
}

float cloudDensity(vec3 pos, float t, float rain, float thunder){
    float cloudBottom = mix(CLOUD_BOTTOM_BASE, 60.0, rain);
    float cloudTop    = mix(CLOUD_TOP_BASE, 520.0, rain);
    float h = clamp((pos.y - cloudBottom) / (cloudTop - cloudBottom), 0.0, 1.0);
    if(h <= 0.0 || h >= 1.0) return 0.0;

    float windSpeed = mix(3.5, 10.0, rain);
    vec3 wind = vec3(t * windSpeed, 0.0, t * windSpeed * 0.5);
    vec3 p = (pos + wind) * 0.0052;

    float base = fbm3(p);
    float detail = fbm3(p * 3.8 + 9.1) * 0.55;
    float turb = fbmTurbulent(p * 1.6 + 7.3);
    base = mix(base, base * (0.58 + turb * 0.82), rain);

    float coverage = mix(CLOUD_COVERAGE_BASE, 0.20, rain);
    float coverEdge = mix(0.24, 0.10, rain);
    float d = smoothstep(coverage, coverage + coverEdge, base + detail * 0.15);

    float erosion = mix(0.48, 0.12, rain);
    d -= (1.0 - d) * detail * erosion;
    d = clamp(d + d * 0.08, 0.0, 1.0);

    float shapeLow  = smoothstep(0.0, mix(0.16,0.06,rain), h);
    float shapeHigh = smoothstep(1.0, mix(0.66,0.40,rain), h);
    d *= shapeLow * shapeHigh;

    if(thunder > 0.01){
        float tCell = fbmTurbulent(p * 2.8 + t * 0.35);
        d += tCell * thunder * 0.28;
    }
    return clamp(d, 0.0, 1.0);
}
float hgPhase(float c, float g){
    float g2=g*g;
    return (1.0-g2)/(12.566370*pow(max(1.0+g2-2.0*g*c,0.0001),1.5));
}
float hash12(vec2 p){
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}

void main(){
    vec3 color=texture2D(colortex0, texcoord).rgb;
    float depth=texture2D(depthtex0, texcoord).r;

    float rain    = clamp(rainStrength, 0.0, 1.0);
    float thunder = clamp(thunderStrength, 0.0, 1.0);

    if(depth>=1.0){
        vec4 clip=vec4(texcoord*2.0-1.0,1.0,1.0);
        vec4 vp=gbufferProjectionInverse*clip; vp/=vp.w;
        vec3 rd=normalize(mat3(gbufferModelViewInverse)*normalize(vp.xyz));
        vec3 sunDir=normalize(mat3(gbufferModelViewInverse)*normalize(sunPosition));
        vec3 moonDir=normalize(mat3(gbufferModelViewInverse)*normalize(moonPosition));

        // Keep Minecraft's native sky untouched. Add only localized sunlight.
        // During rain, suppress the sun aureole
        float twilight=pow(clamp(1.0-abs(sunDir.y)/0.28,0.0,1.0),1.4)*(1.0-rain*0.92);
        float sunDot=clamp(dot(rd,sunDir),0.0,1.0);
        float aureole=pow(sunDot,32.0);
        float innerGlow=pow(sunDot,130.0);
        float core=pow(sunDot,900.0);
        vec3 lightColor=mix(vec3(1.0,0.48,0.20),vec3(1.0,0.90,0.72),smoothstep(-0.10,0.18,sunDir.y));
        color+=lightColor*twilight*(aureole*0.018+innerGlow*0.11+core*0.88);

        if(rd.y>0.0){
            vec3 ro=cameraPosition;
            // Storm: cloud base drops, anvil top rises
            float cloudBottom = mix(CLOUD_BOTTOM_BASE, 60.0, rain);
            float cloudTop    = mix(CLOUD_TOP_BASE, 480.0, rain);
            float tb=(cloudBottom-ro.y)/rd.y;
            float tt=(cloudTop-ro.y)/rd.y;
            float tnear=max(min(tb,tt),0.0);
            float tfar=max(tb,tt);
            tfar=min(tfar, tnear+7000.0);
            if(tfar>tnear){
                float jit=hash12(gl_FragCoord.xy+floor(frameTimeCounter*24.0));
                float stepLen=(tfar-tnear)/float(CLOUD_STEPS);
                stepLen *= mix(0.92,1.08,hash12(gl_FragCoord.yx));
                float t=tnear+stepLen*jit;
                float dayl=smoothstep(-0.15,0.35,sunDir.y);
                // During storm: dim the day factor
                dayl = mix(dayl, dayl*0.18, rain);
                vec3 lightDir=(dayl>0.1)?sunDir:moonDir;
                float phaseSun=max(hgPhase(dot(rd,sunDir),0.68),hgPhase(dot(rd,sunDir),-0.22)*0.55);
                float phaseMoon=max(hgPhase(dot(rd,moonDir),0.68),hgPhase(dot(rd,moonDir),-0.22)*0.55);
                float phase=mix(phaseMoon,phaseSun,dayl);
                float transmittance=1.0;
                vec3 scattered=vec3(0.0);

                // Storm cloud colour palette: dark grey/slate with lightning tints
                vec3 moonC    = vec3(0.34,0.43,0.78) * CLOUD_BRIGHTNESS_BASE;
                vec3 sunC     = vec3(1.0,0.95,0.86)  * CLOUD_BRIGHTNESS_BASE;
                // Storm: heavy grey anvil clouds, nearly no direct sunlight penetration
                vec3 stormC   = mix(vec3(0.22,0.24,0.28), vec3(0.35,0.36,0.40), thunderStrength*0.4);
                vec3 lightC   = mix(mix(moonC, sunC, dayl), stormC, rain);

                // Sky ambient: storm sky is dark, oppressive blue-grey
                vec3 skyDay   = mix(vec3(0.52,0.62,0.80), vec3(0.18,0.21,0.26), rain);
                vec3 skyNight = mix(vec3(0.10,0.12,0.21), vec3(0.08,0.09,0.13), rain);
                vec3 skyC     = mix(skyNight, skyDay, clamp(dayl + rain*0.02, 0.0, 1.0));
                skyC += vec3(0.07,0.035,0.12)*(1.0-dayl)*(1.0-rain);

                // Thunder: bright electrical blue-white flash tints clouds
                vec3 lightningTint = vec3(0.72, 0.85, 1.0) * thunder * 0.80;
                lightC += lightningTint;
                skyC   += lightningTint * 0.5;

                // Storm clouds are MUCH more opaque — raise extinction
                float extBase  = mix(0.09, 0.22, rain);
                float scatBase = mix(0.12, 0.28, rain);
                // Powder effect stronger in storm (more multiple scattering depth)
                float powderStr = mix(2.5, 4.5, rain);

                for(int i=0;i<CLOUD_STEPS;i++){
                    if(transmittance<0.01) break;
                    vec3 sp=ro+rd*t;
                    float dens=cloudDensity(sp, frameTimeCounter, rain, thunder);
                    if(dens>0.005){
                        float ldens=0.0;
                        float ls=mix(16.0, 22.0, rain);
                        for(int j=1;j<=CLOUD_LIGHT_STEPS;j++){
                            ldens+=cloudDensity(sp+lightDir*ls*float(j), frameTimeCounter, rain, thunder);
                        }
                        float lightE=exp(-ldens*ls*mix(0.055, 0.13, rain));
                        float multiScatter=0.22+0.78*exp(-ldens*ls*0.018);
                        // Powder effect (bright edges where light enters thin cloud).
                        float powder=1.0-exp(-dens*powderStr);
                        // ---- Ambient terms so cloud undersides aren't pure black ----
                        // Sky light ambient: soft fill from the hemisphere.
                        vec3 skyAmb = skyC * mix(0.55, 0.35, rain);
                        // Ground-bounce ambient: warm light reflected up off terrain
                        //   into the cloud base — this is what makes the underside
                        //   readable and gives clouds their "weight" near the ground.
                        vec3 groundBounce = mix(vec3(0.22,0.19,0.15), vec3(0.12,0.13,0.15), rain)
                                          * dayl * 0.18;
                        // Silver lining: thin edges facing the light glow brightly.
                        float silver = pow(lightE, 0.5) * (1.0 - dens) * phase;
                        vec3 S = (lightC*(lightE*phase*2.65 + silver*1.55 + multiScatter*0.16)
                               + skyAmb + groundBounce) * dens * powder;
                        scattered += transmittance * S * stepLen * scatBase;
                        transmittance *= exp(-dens*stepLen*extBase);
                    }
                    t+=stepLen;
                }
                // Horizon fade: storm clouds extend lower toward horizon
                float horizonFade=smoothstep(mix(0.0,0.0,rain), mix(0.45,0.18,rain), rd.y);
                horizonFade*=horizonFade;
                float T=mix(1.0, transmittance, horizonFade);
                color=color*T + scattered*horizonFade;

                // During full overcast: tint the remaining sky with storm grey
                if(rain > 0.01){
                    float overcast = (1.0 - T) * rain;
                    vec3 overcastCol = mix(vec3(0.28,0.30,0.34), vec3(0.18,0.19,0.22), thunder);
                    overcastCol += lightningTint * 0.3;
                    color = mix(color, overcastCol, clamp(overcast*0.55,0.0,0.85));
                }
            }
        }
    }

    gl_FragData[0]=vec4(color,1.0);
    // ---- Soft-knee bright-pass for bloom (per-channel, filmic) ----
    // A soft knee instead of a hard threshold keeps highlights smooth and
    // lets very bright (HDR) sources bloom more, while skin/mid tones bloom
    // far less. Responds per-channel so saturated lights glow naturally.
    float bloomLuma = dot(color,vec3(0.2126,0.7152,0.0722));
    float threshold = 0.78;
    float kneeWidth = 0.42;
    float soft = clamp((bloomLuma-threshold+kneeWidth)/(2.0*kneeWidth),0.0,1.0);
    soft = soft*soft*(3.0-2.0*soft);
    float contribution = max(bloomLuma-threshold,0.0)+soft*kneeWidth*0.55;
    vec3 bright = color*(contribution/max(bloomLuma,0.0001));
    bright += max(color-vec3(2.0),vec3(0.0))*0.35;
    gl_FragData[1]=vec4(bright,1.0);
}
