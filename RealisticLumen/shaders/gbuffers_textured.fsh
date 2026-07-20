#version 120
uniform sampler2D tex;
varying vec2 texcoord;
varying vec4 color;
/* DRAWBUFFERS:0 */
void main(){
    vec4 c = texture2D(tex, texcoord) * color;
    if(c.a < 0.05) discard;
    gl_FragData[0] = c;
}
