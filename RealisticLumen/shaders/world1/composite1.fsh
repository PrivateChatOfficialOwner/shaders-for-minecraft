#version 120
// SSAO — rotated Poisson-like hemisphere kernel with smooth distance falloff.
uniform sampler2D depthtex0;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferProjection;
uniform float viewWidth;
uniform float viewHeight;
varying vec2 texcoord;
/* DRAWBUFFERS:3 */

vec3 viewPos(vec2 uv){
    float d = texture2D(depthtex0, uv).r;
    vec4 clip = vec4(uv*2.0-1.0, d*2.0-1.0, 1.0);
    vec4 v = gbufferProjectionInverse * clip;
    return v.xyz/v.w;
}

float ign(vec2 p){ return fract(52.9829189*fract(0.06711056*p.x+0.00583715*p.y)); }

vec2 poissonSample(int index, int count){
    float fi = float(index);
    float fn = float(count);
    float r  = sqrt((fi + 0.5) / fn);
    float th = fi * 2.399963;
    return vec2(cos(th), sin(th)) * r;
}

void main(){
    float d = texture2D(depthtex0, texcoord).r;
    if(d >= 1.0){ gl_FragData[0] = vec4(1.0); return; }

    vec3 origin = viewPos(texcoord);
    vec3 n = normalize(cross(dFdx(origin), dFdy(origin)));

    vec3 r1 = abs(n.y) < 0.999 ? vec3(0.0,1.0,0.0) : vec3(1.0,0.0,0.0);
    vec3 tangent   = normalize(cross(r1, n));
    vec3 bitangent = cross(n, tangent);
    mat3 tbn = mat3(tangent, bitangent, n);

    float ang = ign(gl_FragCoord.xy) * 6.2831853;
    float ca = cos(ang), sa = sin(ang);
    mat2 rot = mat2(ca, -sa, sa, ca);

    float radius = 0.85 * (float(viewHeight) * 1.155) / max(-origin.z, 1.0);

    float ao = 0.0;
    const int SAMPLES = 16;
    for(int i=0;i<SAMPLES;i++){
        vec2 disk = rot * poissonSample(i, SAMPLES);
        vec3 kernel = tbn * vec3(disk, 0.38);
        vec3 sampleVP = origin + kernel * radius;

        vec4 off = gbufferProjection * vec4(sampleVP, 1.0);
        off.xyz /= off.w;
        vec2 sampleUV = off.xy*0.5+0.5;
        vec3 samplePos = viewPos(sampleUV);

        vec3 v = samplePos - origin;
        float dist = length(v);

        float rangeCheck = 1.0 - smoothstep(0.0, 1.05, dist / radius);
        float bias = 0.025;
        float occ  = max(0.0, dot(normalize(v), n) + bias - 0.38);
        occ = smoothstep(0.0, 1.0, occ) * rangeCheck;
        ao += occ;
    }
    ao = clamp(ao / 16.0 * 1.6, 0.0, 1.0);
    gl_FragData[0] = vec4(vec3(1.0 - ao*0.85), 1.0);
}
