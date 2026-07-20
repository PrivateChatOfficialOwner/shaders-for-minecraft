#version 120
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
varying vec2 texcoord;
/* DRAWBUFFERS:01 */
void main(){
    vec3 c = texture2D(colortex0, texcoord).rgb;
    gl_FragData[0] = vec4(c,1.0);
    // ---- Soft-knee bright-pass for bloom (per-channel, filmic) ----
    // Lava / glowstone / fire in the Nether is very bright in HDR, so the
    // knee lets them bloom strongly while darker netherrack stays clean.
    vec3 knee = max(c - 0.55, 0.0);
    vec3 bloom = knee*knee*0.25 + knee*0.85;
    bloom += max(c - 1.4, 0.0) * 1.4;
    gl_FragData[1] = vec4(bloom,1.0);
}
