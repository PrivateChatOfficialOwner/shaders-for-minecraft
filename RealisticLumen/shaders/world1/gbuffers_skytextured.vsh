#version 120
varying vec3 vdir;
void main(){
    gl_Position = ftransform();
    vdir = (gl_ModelViewMatrix * gl_Vertex).xyz;
}
