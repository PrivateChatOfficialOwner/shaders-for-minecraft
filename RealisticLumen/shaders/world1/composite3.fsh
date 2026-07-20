#version 120
uniform sampler2D colortex1;
uniform float viewHeight;
varying vec2 texcoord;
/* DRAWBUFFERS:1 */
// Normalized dual-radius bloom blur: a tight core plus a soft halo.
void main(){
    vec2 px = vec2(0.0, 1.0/viewHeight);
    float w[5]; w[0]=0.227027; w[1]=0.1945945; w[2]=0.1216215; w[3]=0.054054; w[4]=0.0162165;
    vec3 s = texture2D(colortex1, texcoord).rgb * w[0];
    for(int i=1;i<5;i++){
        float fi = float(i);
        vec3 nearA = texture2D(colortex1, texcoord + px*fi*1.75).rgb;
        vec3 nearB = texture2D(colortex1, texcoord - px*fi*1.75).rgb;
        vec3 farA = texture2D(colortex1, texcoord + px*fi*4.25).rgb;
        vec3 farB = texture2D(colortex1, texcoord - px*fi*4.25).rgb;
        s += mix(nearA+nearB,farA+farB,0.32)*w[i];
    }
    gl_FragData[0]=vec4(s,1.0);
}
