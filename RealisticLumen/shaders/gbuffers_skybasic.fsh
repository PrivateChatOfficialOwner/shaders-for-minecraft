#version 120
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float rainStrength;
uniform float thunderStrength;
varying vec4 color;
varying vec3 viewPos;
/* DRAWBUFFERS:0 */
void main(){
    // Remove Minecraft's sunset/sunrise fan completely. Light is added in composite.
    if(color.a<0.999) discard;
    float rain    = clamp(rainStrength,    0.0, 1.0);
    float thunder = clamp(thunderStrength, 0.0, 1.0);

    vec3 viewDir = normalize(mat3(gbufferModelViewInverse)*viewPos);
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse)*sunPosition);
    vec3 moonDir = normalize(mat3(gbufferModelViewInverse)*moonPosition);
    float day = smoothstep(-0.12,0.24,sunDir.y);
    float horizon = pow(1.0-clamp(abs(viewDir.y),0.0,1.0),3.0);
    float sunset = pow(clamp(1.0-abs(sunDir.y)/0.30,0.0,1.0),1.5);
    float rayleigh = 0.35+0.65*max(viewDir.y,0.0);
    vec3 dayZenith = vec3(0.12,0.32,0.72)*rayleigh;
    vec3 dayHorizon = mix(vec3(0.48,0.66,0.88),vec3(1.05,0.42,0.16),sunset);
    vec3 nightZenith = vec3(0.012,0.022,0.070);
    vec3 nightHorizon = vec3(0.045,0.060,0.115);
    vec3 atmosphere = mix(mix(nightZenith,nightHorizon,horizon),mix(dayZenith,dayHorizon,horizon),day);
    float sunMie = pow(max(dot(viewDir,sunDir),0.0),mix(18.0,42.0,day));
    float moonMie = pow(max(dot(viewDir,moonDir),0.0),48.0);
    atmosphere += mix(vec3(0.18,0.24,0.42)*moonMie,vec3(1.0,0.62,0.28)*sunMie,day)*(0.08+sunset*0.12);
    vec3 vanillaSky = pow(color.rgb, vec3(0.9));
    vec3 sky = mix(vanillaSky,atmosphere,0.58);

    // Storm: desaturate and darken the vanilla sky towards a heavy overcast grey
    float luma = dot(sky, vec3(0.2126, 0.7152, 0.0722));
    // Full storm sky: dark blue-grey
    vec3 stormSky = mix(vec3(luma), sky, 0.35) * vec3(0.58, 0.62, 0.72) * 0.55;
    sky = mix(sky, stormSky, rain);

    // Thunder: very brief electric blue-white flash tints the sky background
    vec3 lightFlash = vec3(0.62, 0.75, 1.0) * thunder * fract(sin(dot(viewPos.xy, vec2(127.1, 311.7))) * 43758.5) * 0.25;
    sky += lightFlash * rain;

    gl_FragData[0] = vec4(sky, 1.0);
}
