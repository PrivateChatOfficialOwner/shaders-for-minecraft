#version 120
#define SHADOW_DISTORTION 0.85
varying vec2 texcoord;
varying vec4 vColor;
vec3 distort(vec3 v){ float f = length(v.xy)+SHADOW_DISTORTION; return vec3(v.xy/f, v.z*0.5); }
void main(){
    vec4 pos = ftransform();
    pos.xyz = distort(pos.xyz);
    gl_Position = pos;
    texcoord = gl_MultiTexCoord0.st;
    vColor = gl_Color;
}
