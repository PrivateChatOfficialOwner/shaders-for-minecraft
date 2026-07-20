#version 120
#define SHADOW_DISTORTION 0.85
attribute vec4 mc_Entity;
attribute vec4 mc_midTexCoord;
varying vec2 texcoord;
varying vec4 vColor;
uniform mat4 shadowModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
vec3 distort(vec3 v){ float f = length(v.xy)+SHADOW_DISTORTION; return vec3(v.xy/f, v.z*0.5); }

// Must exactly match the wind model in gbuffers_terrain.vsh so foliage
// shadows sway in lockstep with the geometry that casts them.
vec3 windSway(vec3 wp, float strength){
    float t = frameTimeCounter;
    float gust = sin(t*0.48 + wp.x*0.06 + wp.z*0.09)*0.5 + 0.5;
    gust = 0.55 + 0.45*gust*gust;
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
    vec4 viewPos  = gl_ModelViewMatrix * gl_Vertex;
    vec4 worldPos = shadowModelViewInverse * viewPos;

    float id = mc_Entity.x;
    float waveStr = 0.0;
    if(id > 11.5 && id < 12.5){
        waveStr = 0.8;
    } else if(id > 12.5 && id < 13.5){
        if(gl_MultiTexCoord0.t < mc_midTexCoord.t) waveStr = 1.0;
    }
    if(waveStr > 0.0){
        vec3 absWorld = worldPos.xyz + cameraPosition;
        worldPos.xyz += windSway(absWorld, waveStr);
        viewPos = gl_ModelViewMatrix * worldPos;
    }

    vec4 pos = gl_ProjectionMatrix * viewPos;
    pos.xyz = distort(pos.xyz);
    gl_Position = pos;
    texcoord = gl_MultiTexCoord0.st;
    vColor = gl_Color;
}
