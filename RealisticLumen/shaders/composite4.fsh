#version 120
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjection;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float rainStrength;
uniform float frameTimeCounter;
varying vec2 texcoord;
/* DRAWBUFFERS:2 */
void main(){
    float rain = clamp(rainStrength, 0.0, 1.0);

    // Hide the source swap at dawn/dusk instead of visibly snapping across the sky.
    float rayDay = smoothstep(-0.08, 0.08, sunPosition.y);
    vec3 lightPos = (rayDay > 0.5) ? sunPosition : moonPosition;
    float transitionFade = smoothstep(0.0, 0.42, abs(rayDay - 0.5));

    // Storm clouds block god rays — suppress them entirely during heavy rain
    float rayVisibility = 1.0 - rain * 0.95;

    vec4 sclip = gbufferProjection * vec4(lightPos, 1.0);
    vec3 rays = vec3(0.0);
    if(sclip.w > 0.0){
        vec2 sunUV = (sclip.xy/sclip.w)*0.5+0.5;
        vec2 stepv = (sunUV - texcoord)/32.0*0.94;
        float jitter = fract(52.9829189*fract(0.06711056*gl_FragCoord.x+0.00583715*gl_FragCoord.y+frameTimeCounter*0.01));
        vec2 uv = texcoord + stepv*jitter;
        float illum = 1.0;
        for(int i=0;i<32;i++){
            uv += stepv;
            if(uv.x<0.0||uv.x>1.0||uv.y<0.0||uv.y>1.0) break;
            float sampleDepth = texture2D(depthtex0, uv).r;
            float sky = smoothstep(0.9975,1.0,sampleDepth);
            float radialFade = 1.0-clamp(length(uv-sunUV)*0.72,0.0,0.82);
            rays += texture2D(colortex0, uv).rgb*sky*illum*radialFade;
            illum *= 0.945;
        }
        rays /= 32.0;
        vec2 cl = clamp(sunUV, 0.0, 1.0);
        rays *= 1.0 - clamp(length(sunUV-cl)*3.0, 0.0, 1.0);
    }
    vec3 tint = mix(vec3(0.34,0.46,0.92), vec3(0.95,0.92,0.82), rayDay);
    // During rain the tint also shifts cooler/greyer
    tint = mix(tint, vec3(0.55,0.60,0.72), rain * 0.65);

    gl_FragData[0] = vec4(rays * tint * 0.90 * transitionFade * rayVisibility, 1.0);
}
