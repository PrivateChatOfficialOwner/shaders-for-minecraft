#version 120
uniform sampler2D tex;
uniform sampler2D shadowtex0;
uniform vec3 sunPosition;
uniform mat4 gbufferModelViewInverse;
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 normal;
varying vec3 shadowPos;
varying vec3 lightDir;
const int shadowMapResolution = 3072;
float ign(vec2 p){ return fract(52.9829189*fract(0.06711056*p.x+0.00583715*p.y)); }
float getShadow(vec3 sp){
    if(sp.x<0.0||sp.x>1.0||sp.y<0.0||sp.y>1.0||sp.z>1.0) return 1.0;
    float bias = 0.00048;
    float rot = ign(gl_FragCoord.xy)*6.2831853;
    float sc = sin(rot), cc = cos(rot);
    mat2 rm = mat2(cc,-sc,sc,cc);
    // Two rings: a tight inner ring for crisp contacts + a wider outer ring
    // for a softer penumbra at shadow edges.
    float radiusInner = 1.4/float(shadowMapResolution);
    float radiusOuter = 3.6/float(shadowMapResolution);
    float s = 0.0;
    const int N = 16;
    for(int i=0;i<N;i++){
        float r = sqrt((float(i)+0.5)/float(N));
        float th = float(i)*2.399963;
        vec2 dir = vec2(cos(th), sin(th));
        vec2 diskI = rm * (r*dir*radiusInner);
        float dI = texture2D(shadowtex0, sp.xy + diskI).r;
        s += smoothstep(sp.z-bias-0.00018,sp.z-bias+0.00018,dI);
        if(mod(float(i),2.0)<0.5){
            vec2 diskO = rm * (r*dir*radiusOuter);
            float dO = texture2D(shadowtex0, sp.xy + diskO).r;
            s += smoothstep(sp.z-bias-0.00024,sp.z-bias+0.00024,dO);
        }
    }
    return s/24.0;
}
vec3 shadeSurface(vec3 albedo){
    float blockLight = clamp(lmcoord.x,0.0,1.0);
    float skyLight   = clamp(lmcoord.y,0.0,1.0);
    float NdotL = max(dot(normalize(normal), normalize(lightDir)),0.0);
    float shadow = getShadow(shadowPos);
    float sunVisible = NdotL*shadow;
    vec3 sunDirW = normalize(mat3(gbufferModelViewInverse)*sunPosition);
    float sourceElevation = sunDirW.y;
    float sourceStrength = 0.72+0.28*abs(sourceElevation);
    vec3 cavernAmbient = mix(vec3(0.075,0.035,0.028),vec3(0.24,0.075,0.035),skyLight);
    vec3 upperAsh = vec3(0.12,0.10,0.13)*(0.25+0.75*skyLight);
    vec3 ambient = cavernAmbient*(0.48+0.42*skyLight)+upperAsh*0.18;
    vec3 directColor = mix(vec3(0.42,0.16,0.07),vec3(0.72,0.30,0.10),sourceStrength);
    vec3 direct = directColor*sunVisible*skyLight*0.42;
    vec3 torchColor = vec3(1.00,0.42,0.12);
    vec3 torch = torchColor*pow(blockLight,2.15)*2.65;
    float albedoLuma = dot(albedo,vec3(0.2126,0.7152,0.0722));
    vec3 bounceTint = mix(vec3(albedoLuma),albedo,0.30);
    vec3 bounceGI = bounceTint*vec3(0.34,0.10,0.045)*(0.35+0.65*blockLight)*(1.0-sunVisible*0.35);
    vec3 skyGI = vec3(0.08,0.045,0.055)*skyLight;
    return albedo*(ambient+direct+torch+bounceGI+skyGI+0.012);
}
/* DRAWBUFFERS:0 */
void main(){
    vec4 t = texture2D(tex, texcoord);
    if(t.a < 0.1) discard;
    gl_FragData[0] = vec4(shadeSurface(t.rgb*color.rgb), t.a);
}
