// The look of the masks, the same mathematics as RealGramMasks.metal: a studio with two soft boxes around the wearer.
const float PI = 3.14159265;

vec3 hue(float h) {
    return clamp(abs(fract(h + vec3(0.0, 0.6667, 0.3333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

float softbox(vec3 d, vec3 center, vec3 right, vec3 up, vec2 size, float blur) {
    float f = dot(d, center);
    if (f <= 0.0) { return 0.0; }
    vec2 p = vec2(dot(d, right), dot(d, up)) / f;
    vec2 q = smoothstep(size + blur, size - blur, abs(p));
    return q.x * q.y;
}

vec3 studio(vec3 d, float rough) {
    float blur = 0.04 + rough * 0.9;
    vec3 sky = mix(vec3(0.16, 0.17, 0.20), vec3(0.62, 0.68, 0.80), smoothstep(-0.6 - rough, 0.9 + rough, d.y));
    sky = mix(sky, vec3(0.11, 0.105, 0.11), smoothstep(0.15 + rough, -0.35 - rough, d.y) * (1.0 - rough * 0.6));
    float fade = 1.0 / (1.0 + rough * rough * 7.0);
    vec3 c = sky;
    c += vec3(1.0, 0.96, 0.90) * 5.0 * fade * softbox(d, normalize(vec3(-0.62, 0.62, 0.55)), normalize(vec3(0.66, 0.0, 0.75)), normalize(vec3(0.37, 0.78, -0.42)), vec2(0.42, 0.30), blur);
    c += vec3(0.72, 0.84, 1.0) * 3.2 * fade * softbox(d, normalize(vec3(0.94, 0.12, 0.22)), normalize(vec3(-0.22, 0.0, 0.94)), vec3(0.0, 1.0, 0.0), vec2(0.16, 0.75), blur);
    c += vec3(0.9, 0.85, 1.0) * 1.6 * fade * softbox(d, normalize(vec3(-0.96, 0.0, -0.1)), normalize(vec3(-0.1, 0.0, 0.96)), vec3(0.0, 1.0, 0.0), vec2(0.12, 0.8), blur);
    return c;
}

vec3 highlight(vec3 n, vec3 v, vec3 l, vec3 f0, float rough, vec3 color) {
    float a = max(rough * rough, 0.02);
    vec3 h = normalize(v + l);
    float nl = max(dot(n, l), 0.0), nv = max(dot(n, v), 0.05), nh = max(dot(n, h), 0.0), vh = max(dot(v, h), 0.0);
    float d = a * a / (PI * pow(nh * nh * (a * a - 1.0) + 1.0, 2.0));
    float k = a * 0.5 + 0.0001;
    float g = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
    return (f0 + (1.0 - f0) * pow(1.0 - vh, 5.0)) * min(d * g, 12.0) * nl * color;
}

// `light` is the room's light on the face: its colour, about 1 in a well lit room.
void shade(vec3 n, vec3 v, vec3 base, float ao, float rough, float metal, float glow, vec3 light, out vec3 color, out vec3 emitted) {
    base = pow(base, vec3(2.2));
    vec3 f0 = mix(vec3(0.045), base, metal);
    vec3 key = normalize(vec3(-0.50, 0.72, 0.62)), fill = normalize(vec3(0.85, 0.10, 0.45));
    vec3 diffuse = base * (1.0 - metal);
    float wrap = 0.18;
    float kd = max((dot(n, key) + wrap) / (1.0 + wrap), 0.0), fd = max((dot(n, fill) + 0.3) / 1.3, 0.0);
    float shadow = mix(ao, 1.0, 0.35);
    vec3 around = mix(vec3(0.16, 0.15, 0.17), vec3(0.40, 0.43, 0.50), n.y * 0.5 + 0.5) * ao;
    vec3 lit = diffuse * (kd * vec3(1.0, 0.95, 0.88) * 0.95 * shadow + fd * vec3(0.55, 0.66, 0.85) * 0.36 * shadow + around);
    float nv = max(dot(n, v), 0.0);
    vec3 fresnel = f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(1.0 - nv, 5.0);
    lit += studio(reflect(-v, n), rough) * fresnel * mix(ao, 1.0, 0.15) * mix(1.0, 0.62, rough);
    lit += highlight(n, v, key, f0, rough, vec3(1.0, 0.95, 0.88) * 2.2) * shadow;
    lit *= light;
    emitted = base * glow;
    color = lit * (1.0 - glow * 0.92) + emitted * 1.9 + glow * glow * 0.10;
}

vec3 tone(vec3 c) {
    c = max(c, 0.0);
    c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14);
    return pow(clamp(c, 0.0, 1.0), vec3(1.0 / 2.2));
}
