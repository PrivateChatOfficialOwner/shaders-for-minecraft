#version 120
#define SHADOW_DISTORTION 0.85
attribute vec4 mc_Entity;
attribute vec4 mc_midTexCoord;
varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 color;
varying vec3 normal;
varying vec3 shadowPos;
varying vec3 lightDir;
varying vec3 viewPosV;
uniform mat4 shadowProjection;
uniform mat4 shadowModelView;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 shadowLightPosition;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
vec3 distort(vec3 v){ float f = length(v.xy)+SHADOW_DISTORTION; return vec3(v.xy/f, v.z*0.5); }

// ---- Wind model: slow gusts modulating a fast multi-directional sway ----
// Works entirely in world space so motion is continuous across chunks.
vec3 windSway(vec3 wp, float strength){
    float t = frameTimeCounter;
    // Slow travelling gust front — makes the whole field breathe together.
    float gust = sin(t*0.48 + wp.x*0.06 + wp.z*0.09)*0.5 + 0.5;
    gust = 0.55 + 0.45*gust*gust;
    // Storm wind is much stronger and faster.
    float storm = mix(1.0, 2.8, clamp(rainStrength,0.0,1.0));
    float speed = mix(1.0, 1.6, clamp(rainStrength,0.0,1.0));
    float phase = dot(wp.xz, vec2(0.72, 0.41));
    vec3 sway;
    sway.x = sin(t*1.9*speed + phase + wp.y*0.35)
           + 0.5*sin(t*3.1*speed + phase*1.7);
    sway.z = cos(t*1.6*speed + phase*1.31)
           + 0.5*cos(t*2.7*speed + phase*0.63);
    sway.y = 0.28*sin(t*2.3*speed + phase*0.77);
    return sway * (0.030 * strength * gust * storm);
}

void main(){
    texcoord = (gl_TextureMatrix[0]*gl_MultiTexCoord0).st;
    lmcoord  = (gl_TextureMatrix[1]*gl_MultiTexCoord1).st;
    color    = gl_Color;
    normal   = normalize(gl_NormalMatrix * gl_Normal);
    lightDir = shadowLightPosition;

    vec4 viewPos  = gl_ModelViewMatrix * gl_Vertex;
    vec4 worldPos = gbufferModelViewInverse * viewPos;

    // ---- Waving foliage ----
    float id = mc_Entity.x;
    float waveStr = 0.0;
    if(id > 11.5 && id < 12.5){
        waveStr = 0.8;                              // leaves: whole canopy sways
    } else if(id > 12.5 && id < 13.5){
        // plants: only the top of the quad moves, the base stays anchored
        if(gl_MultiTexCoord0.t < mc_midTexCoord.t) waveStr = 1.0;
    }
    if(waveStr > 0.0){
        vec3 absWorld = worldPos.xyz + cameraPosition;
        worldPos.xyz += windSway(absWorld, waveStr);
        viewPos = gbufferModelView * worldPos;
    }

    viewPosV = viewPos.xyz;
    gl_Position = gl_ProjectionMatrix * viewPos;

    vec4 sc = shadowProjection * (shadowModelView * worldPos);
    sc.xyz = distort(sc.xyz);
    shadowPos = sc.xyz*0.5+0.5;
}
