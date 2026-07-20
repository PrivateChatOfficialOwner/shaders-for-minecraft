#version 120
uniform mat4 gbufferModelViewInverse;
uniform float frameTimeCounter;
varying vec3 vdir;
/* DRAWBUFFERS:0 */

// ===== noise =====
float hash13(vec3 p3){ p3=fract(p3*0.1031); p3+=dot(p3,p3.yzx+33.33); return fract((p3.x+p3.y)*p3.z); }
float vnoise(vec3 x){
    vec3 i=floor(x), f=fract(x); f=f*f*(3.0-2.0*f);
    float n000=hash13(i), n100=hash13(i+vec3(1,0,0)), n010=hash13(i+vec3(0,1,0)), n110=hash13(i+vec3(1,1,0));
    float n001=hash13(i+vec3(0,0,1)), n101=hash13(i+vec3(1,0,1)), n011=hash13(i+vec3(0,1,1)), n111=hash13(i+vec3(1,1,1));
    return mix(mix(mix(n000,n100,f.x),mix(n010,n110,f.x),f.y), mix(mix(n001,n101,f.x),mix(n011,n111,f.x),f.y),f.z);
}
float fbm(vec3 p){ float a=0.5,s=0.0; for(int i=0;i<6;i++){ s+=a*vnoise(p); p*=2.03; a*=0.5;} return s; }

// ===== starfield =====
float starLayer(vec3 dir, float density, float thresh, float sz){
    vec3 p=dir*density; vec3 i=floor(p); vec3 f=fract(p)-0.5;
    float h=hash13(i);
    float bright=smoothstep(thresh,1.0,h);
    float d=length(f);
    float tw=0.6+0.4*sin(frameTimeCounter*1.5+h*50.0);
    return bright*smoothstep(sz,0.0,d)*tw;
}
vec3 starColor(float h){
    if(h<0.5) return mix(vec3(1.0,0.7,0.5),vec3(1.0,0.9,0.7),h*2.0);
    return mix(vec3(1.0,0.9,0.7),vec3(0.7,0.85,1.0),(h-0.5)*2.0);
}
vec3 renderStars(vec3 dir){
    float s1=starLayer(dir,200.0,0.89,0.40);
    float s2=starLayer(dir,110.0,0.94,0.48);
    float s3=starLayer(dir,65.0,0.975,0.58);
    vec3 p2=dir*110.0; float h2=hash13(floor(p2));
    vec3 sc=starColor(h2);
    float horizonFade=smoothstep(-0.18,0.12,dir.y);
    vec3 col=(vec3(1.0)*s1+sc*s2*1.6+sc*s3*2.2)*horizonFade;
    // galaxy band
    float gal=exp(-pow(dir.y-0.08,2.0)*7.0)*0.35;
    col+=vec3(0.55,0.45,0.38)*gal*fbm(dir*4.0+vec3(5.0));
    return col;
}

// ===== nebula =====
vec3 renderNebula(vec3 dir){
    float n1=fbm(dir*3.0+vec3(11.0));
    float n2=fbm(dir*5.0-vec3(7.0)+vec3(0.0,frameTimeCounter*0.015,0.0));
    float n3=fbm(dir*2.0+vec3(3.0));
    vec3 col=vec3(0.0);
    col+=vec3(0.09,0.03,0.14)*pow(n1,2.0);
    col+=vec3(0.03,0.10,0.07)*pow(n2,3.0);
    col+=vec3(0.12,0.05,0.02)*pow(n3,2.5);
    col+=vec3(0.018,0.018,0.045)*n1;
    float horizonFade=smoothstep(-0.22,0.08,dir.y);
    return col*0.75*horizonFade;
}

// ===== blackbody color (t: 0=deep red .. 1=blue-white) =====
vec3 blackbody(float t){
    if(t<0.3) return mix(vec3(0.75,0.12,0.01),vec3(1.0,0.45,0.08),t/0.3);
    if(t<0.6) return mix(vec3(1.0,0.45,0.08),vec3(1.0,0.88,0.52),(t-0.3)/0.3);
    if(t<0.85) return mix(vec3(1.0,0.88,0.52),vec3(1.0,0.97,0.88),(t-0.6)/0.25);
    return mix(vec3(1.0,0.97,0.88),vec3(0.7,0.85,1.0),(t-0.85)/0.15);
}

// ===== disk intersection: ray-plane hit with turbulent accretion physics =====
vec3 sampleDisk(vec3 ldir, vec3 bh, vec3 diskN, float diskDist, float rInner, float rOuter, float t, float ang, float passWeight){
    vec3 diskC = bh * diskDist;
    float dn = dot(ldir, diskN);
    if(abs(dn) < 1e-5) return vec3(0.0);
    float tt = dot(diskC, diskN) / dn;
    if(tt <= 0.0) return vec3(0.0);
    vec3 hit = ldir * tt;
    vec3 local = hit - diskC;
    float r = length(local);
    if(r < rInner || r > rOuter) return vec3(0.0);
    float ang2 = atan(local.z, local.x);
    vec3 radDir = normalize(local);
    vec3 orbital = cross(diskN, radDir);
    float doppler = dot(orbital, -ldir);
    float beam = 1.0 + max(doppler, 0.0) * 2.2;
    float dim = 1.0 - max(-doppler, 0.0) * 0.65;
    float temp = 1.0 - (r - rInner) / (rOuter - rInner);
    temp = pow(temp, 0.55);
    float turb = fbm(vec3(r*0.04, ang2*3.5, t*0.08));
    float spiral = fbm(vec3(r*0.025 + ang2*2.2, t*0.05, 0.0));
    float hotSpots = fbm(vec3(r*0.07 - ang2*2.5, t*0.15, 3.0));
    float fineDetail = fbm(vec3(r*0.12, ang2*5.0, t*0.20));
    float density = smoothstep(0.0, 0.30, turb) * smoothstep(1.0, 0.40, spiral);
    density *= smoothstep(rInner, rInner + 8.0, r) * smoothstep(rOuter, rOuter - 25.0, r);
    density *= 0.65 + 0.35 * hotSpots;
    density *= 0.85 + 0.15 * fineDetail;
    vec3 bb = blackbody(temp);
    bb = mix(bb, bb * vec3(0.70, 0.85, 1.40), max(doppler, 0.0) * 0.65);
    bb = mix(bb, bb * vec3(1.40, 0.60, 0.30), max(-doppler, 0.0) * 0.50);
    float redshift = smoothstep(0.18, 0.06, ang);
    bb = mix(bb, bb * vec3(1.30, 0.50, 0.20), redshift * 0.40);
    float intensity = density * beam * dim * (0.8 + temp * 2.2) * passWeight;
    return bb * intensity;
}

void main(){
    vec3 dir = normalize(mat3(gbufferModelViewInverse) * vdir);
    vec3 bh = normalize(vec3(0.0, 0.55, -1.0));
    float ang = acos(clamp(dot(dir, bh), -1.0, 1.0));
    float t = frameTimeCounter;
    vec3 diskN = normalize(vec3(0.0, 0.35, 1.0));
    float diskDist = 800.0;
    float rInner = 90.0, rOuter = 360.0;

    // --- lensed background ---
    float lensBg = clamp(0.008 / (ang*ang + 0.001), 0.0, 0.40);
    vec3 dirBg = normalize(dir - (dir - bh) * lensBg);
    vec3 space = renderNebula(dirBg) + renderStars(dirBg);

    // --- event horizon: pure black disc ---
    float horizon = 0.105;
    float shadow = smoothstep(horizon, horizon - 0.004, ang);
    space *= (1.0 - shadow);

    // --- accretion disk: 3 lensing passes for the full Interstellar arc ---
    float lens0 = clamp(0.012 / (ang*ang + 0.0008), 0.0, 0.50);
    vec3 dir0 = normalize(dir - (dir - bh) * lens0);
    vec3 disk0 = sampleDisk(dir0, bh, diskN, diskDist, rInner, rOuter, t, ang, 1.0);
    float lens1 = clamp(0.035 / (ang*ang + 0.0004), 0.0, 0.80);
    vec3 dir1 = normalize(dir - (dir - bh) * lens1);
    vec3 disk1 = sampleDisk(dir1, bh, diskN, diskDist, rInner, rOuter, t, ang, 0.80);
    float lens2 = clamp(0.065 / (ang*ang + 0.0002), 0.0, 0.95);
    vec3 dir2 = normalize(dir - (dir - bh) * lens2);
    vec3 disk2 = sampleDisk(dir2, bh, diskN, diskDist, rInner, rOuter, t, ang, 0.55);
    vec3 diskCol = disk0 + disk1 + disk2;

    // --- photon ring ---
    float photon = exp(-pow((ang - horizon) / 0.0035, 2.0));
    vec3 photonCol = vec3(1.0, 0.95, 0.82) * photon * 5.0;
    float photonGlow = exp(-pow((ang - horizon) / 0.012, 2.0)) * 0.35;
    photonCol += vec3(1.0, 0.75, 0.45) * photonGlow;

    // --- outer warm halo ---
    float halo = exp(-pow((ang - 0.14) / 0.30, 2.0)) * 0.15;
    vec3 haloCol = vec3(0.80, 0.35, 0.12) * halo;

    // --- gravitational lensing distortion of stars near the hole ---
    if(ang < 0.35 && ang > horizon + 0.01){
        float lensDistort = clamp(0.015 / (ang*ang + 0.0005), 0.0, 0.70);
        vec3 lensedDir = normalize(dir - (dir - bh) * lensDistort);
        space += renderStars(lensedDir) * 0.3 * smoothstep(0.35, horizon + 0.02, ang);
    }

    float horizonGlow=pow(1.0-clamp(abs(dir.y),0.0,1.0),4.0);
    vec3 cavernHaze=vec3(0.055,0.018,0.012)*horizonGlow;
    vec3 col = space + diskCol + photonCol + haloCol + cavernHaze;
    col *= 1.25;
    gl_FragData[0] = vec4(col, 1.0);
}
