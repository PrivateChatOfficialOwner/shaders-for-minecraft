#version 120
uniform sampler2D tex;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform vec3 sunPosition;
uniform mat4 gbufferModelViewInverse;
uniform float rainStrength;
uniform float thunderStrength;
uniform float wetness;
uniform float frameTimeCounter;
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 normal;
varying vec3 shadowPos;
varying vec3 lightDir;
varying vec3 viewPosV;
const int shadowMapResolution = 3072;
float ign(vec2 p){ return fract(52.9829189*fract(0.06711056*p.x+0.00583715*p.y)); }
// Colored soft shadows (BSL/Complementary-style, works on Iris & Oculus):
// shadowtex0 = depth of all casters, shadowtex1 = depth of opaque casters
// only, shadowcolor0 = the translucent caster's colour. If a point is behind
// an opaque caster it's a hard shadow; if it's only behind a translucent one
// (stained glass, ice) the sunlight is tinted by that block's colour.
vec3 shadowTintTap(vec2 uv, float z, float bias){
    float d0 = texture2D(shadowtex0, uv).r;         // nearest caster (any)
    if(z-bias <= d0) return vec3(1.0);              // nothing in the way -> lit
    float d1 = texture2D(shadowtex1, uv).r;         // nearest opaque caster
    if(z-bias > d1) return vec3(0.0);               // behind opaque -> hard shadow
    vec3 sc = texture2D(shadowcolor0, uv).rgb;      // filtered through glass
    return clamp(sc*1.2, 0.0, 1.0);                 // coloured light
}
vec3 getShadow(vec3 sp){
    if(sp.x<0.0||sp.x>1.0||sp.y<0.0||sp.y>1.0||sp.z>1.0) return vec3(1.0);
    float bias = 0.00048;
    float rot = ign(gl_FragCoord.xy)*6.2831853;
    float sc = sin(rot), cc = cos(rot);
    mat2 rm = mat2(cc,-sc,sc,cc);
    float receiver = clamp(sp.z,0.0,1.0);
    float penumbra = mix(2.2,4.2,smoothstep(0.25,0.95,receiver));
    float radiusInner = 1.15/float(shadowMapResolution);
    float radiusOuter = penumbra/float(shadowMapResolution);
    vec3 s = vec3(0.0);
    float w = 0.0;
    const int N = 16;
    for(int i=0;i<N;i++){
        float r = sqrt((float(i)+0.5)/float(N));
        float th = float(i)*2.399963;
        vec2 dir = vec2(cos(th), sin(th));
        vec2 diskI = rm * (r*dir*radiusInner);
        s += shadowTintTap(sp.xy + diskI, sp.z, bias); w += 1.0;
        if(mod(float(i),2.0)<0.5){
            vec2 diskO = rm * (r*dir*radiusOuter);
            s += shadowTintTap(sp.xy + diskO, sp.z, bias); w += 1.0;
        }
    }
    return s/w;
}
vec3 shadeSurface(vec3 albedo){
    float blockLight = clamp(lmcoord.x,0.0,1.0);
    float skyLight   = clamp(lmcoord.y,0.0,1.0);
    vec3 N = normalize(normal);
    vec3 L = normalize(lightDir);
    vec3 V = normalize(-viewPosV);
    float NdotL = max(dot(N, L),0.0);
    vec3 shadow = getShadow(shadowPos);
    float shadowL = dot(shadow, vec3(0.2126,0.7152,0.0722));

    // ---- Rain wetness: exposed surfaces darken, saturate and turn glossy ----
    // wetness is OptiFine/Iris' smoothed rain value, so puddled ground dries
    // out gradually after a storm instead of snapping back.
    float upFacing = clamp(dot(normalize(mat3(gbufferModelViewInverse)*normal), vec3(0.0,1.0,0.0)), 0.0, 1.0);
    float wet = clamp(wetness, 0.0, 1.0) * smoothstep(0.55, 0.95, skyLight);
    wet *= mix(0.35, 1.0, upFacing);                 // walls stay drier than floors
    albedo *= mix(1.0, 0.72, wet);                   // wet materials darken
    albedo  = mix(albedo, albedo*albedo*1.35, wet*0.40); // and saturate
    vec3 sunVisible = NdotL*shadow;
    float sunVisibleL = NdotL*shadowL;
    float rain    = clamp(rainStrength,    0.0, 1.0);
    float thunder = clamp(thunderStrength, 0.0, 1.0);
    vec3 torchColor = vec3(1.00,0.62,0.30);
    vec3 sunDirW = normalize(mat3(gbufferModelViewInverse)*sunPosition);
    float elevation = sunDirW.y;
    float daylight = smoothstep(-0.12,0.22,elevation);
    float horizonWarmth = pow(clamp(1.0-abs(elevation)/0.32,0.0,1.0),1.5)*daylight;
    vec3 sunColor = mix(vec3(1.85,0.72,0.30),vec3(1.48,1.34,1.12),smoothstep(-0.04,0.38,elevation));
    sunColor = mix(sunColor,vec3(1.72,0.92,0.48),horizonWarmth*0.45);
    float sunEnergy = smoothstep(-0.08,0.18,elevation)*(0.72+0.28*clamp(elevation,0.0,1.0));
    vec3 skyColor = mix(vec3(0.34,0.42,0.62),vec3(0.48,0.64,0.94),smoothstep(-0.08,0.45,elevation));
    vec3 shadeColor = mix(vec3(0.055,0.075,0.14),vec3(0.15,0.21,0.34),daylight);
    float stormDim   = 1.0 - rain * 0.72;
    vec3 stormSkyColor = mix(skyColor,   vec3(0.28,0.32,0.40), rain);
    vec3 stormSunColor = mix(sunColor,   vec3(0.55,0.60,0.68), rain);
    float lightFlicker = fract(sin(frameTimeCounter * 89.7) * 43758.5);
    vec3 lightningFill = vec3(0.45,0.60,0.90) * thunder * lightFlicker * 0.40;
    vec3 ambientDay   = mix(shadeColor,stormSkyColor,skyLight)*(0.34+0.38*skyLight)*stormDim;
    vec3 ambientNight = vec3(0.055,0.075,0.14)*(0.42+0.58*skyLight)*(1.0-rain*0.35);
    vec3 ambient      = mix(ambientNight, ambientDay, daylight);
    vec3 moonLight    = vec3(0.20,0.28,0.48)*(1.0-rain*0.40);
    vec3 direct = mix(moonLight,stormSunColor*1.35*sunEnergy*stormDim,daylight)*sunVisible*skyLight;
    vec3 torch   = torchColor*pow(blockLight,2.0)*2.3;
    float albedoLuma = dot(albedo,vec3(0.2126,0.7152,0.0722));
    vec3 bounceTint = mix(vec3(albedoLuma),albedo,0.35);
    vec3 bounceGI = bounceTint*stormSunColor*0.13*skyLight*(1.0-sunVisibleL*0.45)*daylight*stormDim;
    vec3 skyGI = mix(vec3(0.025,0.035,0.07),stormSkyColor*0.15,daylight)*skyLight;
    vec3 result   = albedo*(ambient+direct+torch+bounceGI+skyGI+0.015);
    result += lightningFill * albedo; // thunder flash fills scene

    // ---- Specular: subtle sun sparkle, strong glossy sheen when wet ----
    vec3 H = normalize(L + V);
    float NdotH = max(dot(N, H), 0.0);
    float specExp  = mix(28.0, 90.0, wet);           // wet = tighter highlight
    float specMult = mix(0.045, 0.55, wet);          // wet = much brighter
    float spec = pow(NdotH, specExp) * shadowL * skyLight * daylight;
    result += sunColor * spec * specMult * stormDim;
    // Cool sky sheen on rain-soaked ground even without direct sun.
    result += stormSkyColor * pow(NdotH, 8.0) * wet * 0.10 * skyLight;
    return result;
}
/* DRAWBUFFERS:0 */
void main(){
    vec4 t = texture2D(tex, texcoord);
    if(t.a < 0.1) discard;
    gl_FragData[0] = vec4(shadeSurface(t.rgb*color.rgb), t.a);
}
