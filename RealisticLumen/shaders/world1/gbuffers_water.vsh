#version 120
#define SHADOW_DISTORTION 0.85
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 viewPosV;
varying vec3 worldPosV;
varying vec3 shadowPos;
varying float isWater;
varying float isLava;
attribute vec4 mc_Entity;
uniform mat4 shadowProjection;
uniform mat4 shadowModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
vec3 distort(vec3 v){ float f = length(v.xy)+SHADOW_DISTORTION; return vec3(v.xy/f, v.z*0.5); }
void main(){
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0]*gl_MultiTexCoord0).st;
    lmcoord  = (gl_TextureMatrix[1]*gl_MultiTexCoord1).st;
    color    = gl_Color;
    isWater  = (mc_Entity.x > 9.5 && mc_Entity.x < 11.5) ? 1.0 : 0.0;
    isLava   = (mc_Entity.x > 10.5 && mc_Entity.x < 11.5) ? 1.0 : 0.0;
    vec4 vp = gl_ModelViewMatrix * gl_Vertex;
    viewPosV = vp.xyz;
    vec4 wp = gbufferModelViewInverse * vp;
    worldPosV = wp.xyz + cameraPosition;
    vec4 sc = shadowProjection * (shadowModelView * wp);
    sc.xyz = distort(sc.xyz);
    shadowPos = sc.xyz*0.5+0.5;
}
