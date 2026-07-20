#version 120
uniform sampler2D tex;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float rainStrength;
varying vec2 texcoord;
varying vec4 color;
varying vec3 viewPos;
/* DRAWBUFFERS:0 */
void main(){
    vec4 texel = texture2D(tex, texcoord) * color;
    float rain = clamp(rainStrength,0.0,1.0);
    vec3 vdir = normalize(viewPos);
    float toMoon = dot(vdir, normalize(moonPosition));
    float toSun  = dot(vdir, normalize(sunPosition));
    if(toMoon >= toSun){
        // ---------- REALISTIC MOON ----------
        float lum = max(max(texel.r,texel.g),texel.b);
        float mask = smoothstep(0.01, 0.12, lum) * texel.a;
        if(mask < 0.001) discard;
        // disc coordinates within the current 4x2 phase tile
        vec2 uv = fract(texcoord * vec2(4.0,2.0));
        vec2 p = uv*2.0 - 1.0;
        float r = length(p);
        if(r > 1.0) discard;
        // reconstruct sphere normal
        vec3 nrm = normalize(vec3(p, sqrt(max(1.0-r*r, 0.001))));
        // sun lights the moon from the opposite side of sky
        vec3 sunDir = normalize(sunPosition);
        vec3 moonDir = normalize(moonPosition);
        vec3 lightDir = normalize(sunDir - moonDir);
        // diffuse + ambient so the dark side isn't pure black
        float diff = max(dot(nrm, lightDir), 0.0);
        float shade = diff * 0.88 + 0.06;
        // use vanilla texture detail (craters, maria already baked in)
        vec3 moonTex = texel.rgb;
        // strong contrast boost so crater detail is clearly visible
        moonTex = pow(moonTex, vec3(0.80));
        moonTex = (moonTex - 0.5) * 1.55 + 0.5;
        moonTex = clamp(moonTex, 0.02, 0.98);
        // warm grey regolith color like a real moon photo
        vec3 body = moonTex * vec3(1.04, 1.00, 0.93);
        // apply spherical shading
        body *= shade;
        // limb darkening — sphere edge gets darker (real photos show this)
        body *= mix(1.0, 0.22, smoothstep(0.55, 0.98, r));
        // keep brightness moderate so crater detail is visible, not blown out
        vec3 moonCol = body * 1.35 * (1.0-rain*0.72);
        // soft warm glow halo just outside the disc edge
        float halo = smoothstep(1.0, 0.85, r) * smoothstep(0.97, 1.0, r) * 0.0; // disabled, inside disc
        // outer atmospheric glow (beyond disc, fades into sky)
        float glow = exp(-pow((r-1.0)/0.08, 2.0)) * mask * 0.5;
        glow = max(glow, smoothstep(0.92, 1.0, r) * mask * 0.3);
        moonCol += vec3(0.14, 0.15, 0.20) * glow;
        gl_FragData[0] = vec4(moonCol * mask, mask);
    } else {
        // Use the native sun texture unchanged to avoid quad/diamond artifacts.
        if(texel.a<0.001) discard;
        float sunElevation = normalize(sunPosition).y;
        float horizonWarmth = pow(clamp(1.0-abs(sunElevation)/0.30,0.0,1.0),1.5);
        vec3 sunTint = mix(vec3(1.0,0.48,0.18),vec3(1.0,0.94,0.78),smoothstep(-0.04,0.30,sunElevation));
        sunTint = mix(sunTint,vec3(0.72,0.76,0.82),rain*0.65);
        // Keep the disc energy near the bloom threshold so it glows softly
        // instead of blooming out into a huge blinding white blob.
        float sunEnergy = mix(0.30,0.48,smoothstep(-0.06,0.35,sunElevation));
        gl_FragData[0]=vec4(texel.rgb*sunTint*sunEnergy*(1.0-horizonWarmth*0.08),texel.a*(1.0-rain*0.78));
    }
}
