#version 120
#define SHADOW_DISTORTION 0.85
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 normal;
varying vec3 shadowPos;
varying vec3 lightDir;
uniform mat4 shadowProjection;
uniform mat4 shadowModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 shadowLightPosition;
vec3 distort(vec3 v){ float f = length(v.xy)+SHADOW_DISTORTION; return vec3(v.xy/f, v.z*0.5); }
void main(){
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0]*gl_MultiTexCoord0).st;
    lmcoord  = (gl_TextureMatrix[1]*gl_MultiTexCoord1).st;
    color    = gl_Color;
    normal   = normalize(gl_NormalMatrix * gl_Normal);
    lightDir = shadowLightPosition;
    vec4 viewPos  = gl_ModelViewMatrix * gl_Vertex;
    vec4 worldPos = gbufferModelViewInverse * viewPos;
    vec4 sc = shadowProjection * (shadowModelView * worldPos);
    sc.xyz = distort(sc.xyz);
    shadowPos = sc.xyz*0.5+0.5;
}
