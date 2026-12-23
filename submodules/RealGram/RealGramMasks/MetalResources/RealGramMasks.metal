#include <metal_stdlib>
using namespace metal;

// The look of the masks is the same mathematics as realgram/masks/shader.glsl, where it is tried out.

struct MaskVertex {
    packed_short3 position;
    ushort param;
    packed_char3 normal;
    char jaw;
    packed_uchar3 color;
    uchar shade;
    packed_uchar3 material;
    uchar anim;
};

struct MaskUniforms {
    // The rotation's rows; the origin in the layer, -1 to 1 in w.
    float4 row0;
    float4 row1;
    float4 row2;
    // Units to the layer's -1 to 1, perspective, jaw.
    float4 size;
    // Voice level, left eye, right eye, time.
    float4 state;
    // The room's light, and how visible the mask is.
    float4 light;
    // Where the head that hides things stands: offset and size.
    float4 head;
};

struct MaskFragment {
    float4 position [[position]];
    float3 normal;
    float3 color;
    float3 material;
    float shade;
    float param;
    float3 place;
    float anim [[flat]];
};

vertex MaskFragment maskVertex(
    uint index [[vertex_id]],
    const device MaskVertex *vertices [[buffer(0)]],
    constant MaskUniforms &uniforms [[buffer(1)]]
) {
    MaskVertex v = vertices[index];
    float3 place = float3(short3(v.position)) / 8192.0;
    float3 p = place * uniforms.head.w + uniforms.head.xyz;
    float3 n = float3(char3(v.normal)) / 127.0;
    float jaw = max(float(v.jaw) / 127.0, 0.0) * uniforms.size.w;
    if (jaw > 0.0) {
        float3 hinge = float3(0.0, -0.55, -0.95);
        float c = cos(jaw), s = sin(jaw);
        float3 d = p - hinge;
        p = float3(d.x, c * d.y - s * d.z, s * d.y + c * d.z) + hinge;
        n = float3(n.x, c * n.y - s * n.z, s * n.y + c * n.z);
    }
    float3 r = float3(dot(uniforms.row0.xyz, p), dot(uniforms.row1.xyz, p), dot(uniforms.row2.xyz, p));
    float near = 1.0 / max(0.2, 1.0 - r.z * uniforms.size.z);

    MaskFragment result;
    result.position = float4(float2(uniforms.row0.w, uniforms.row1.w) + r.xy * uniforms.size.xy * near, 0.5 - r.z * 0.1, 1.0);
    result.normal = float3(dot(uniforms.row0.xyz, n), dot(uniforms.row1.xyz, n), dot(uniforms.row2.xyz, n));
    result.color = float3(uchar3(v.color)) / 255.0;
    result.material = float3(uchar3(v.material)) / 255.0;
    result.shade = float(v.shade) / 255.0;
    result.param = float(v.param) / 65535.0;
    result.place = place;
    result.anim = float(v.anim);
    return result;
}

static float3 hue(float h) {
    return saturate(abs(fract(h + float3(0.0, 0.6667, 0.3333)) * 6.0 - 3.0) - 1.0);
}

static float softbox(float3 d, float3 center, float3 right, float3 up, float2 size, float blur) {
    float f = dot(d, center);
    if (f <= 0.0) {
        return 0.0;
    }
    float2 p = float2(dot(d, right), dot(d, up)) / f;
    float2 q = 1.0 - smoothstep(size - blur, size + blur, abs(p));
    return q.x * q.y;
}

static float3 studio(float3 d, float rough) {
    float blur = 0.04 + rough * 0.9;
    float3 sky = mix(float3(0.16, 0.17, 0.20), float3(0.62, 0.68, 0.80), smoothstep(-0.6 - rough, 0.9 + rough, d.y));
    sky = mix(sky, float3(0.11, 0.105, 0.11), (1.0 - smoothstep(-0.35 - rough, 0.15 + rough, d.y)) * (1.0 - rough * 0.6));
    float fade = 1.0 / (1.0 + rough * rough * 7.0);
    float3 c = sky;
    c += float3(1.0, 0.96, 0.90) * 5.0 * fade * softbox(d, normalize(float3(-0.62, 0.62, 0.55)), normalize(float3(0.66, 0.0, 0.75)), normalize(float3(0.37, 0.78, -0.42)), float2(0.42, 0.30), blur);
    c += float3(0.72, 0.84, 1.0) * 3.2 * fade * softbox(d, normalize(float3(0.94, 0.12, 0.22)), normalize(float3(-0.22, 0.0, 0.94)), float3(0.0, 1.0, 0.0), float2(0.16, 0.75), blur);
    c += float3(0.9, 0.85, 1.0) * 1.6 * fade * softbox(d, normalize(float3(-0.96, 0.0, -0.1)), normalize(float3(-0.1, 0.0, 0.96)), float3(0.0, 1.0, 0.0), float2(0.12, 0.8), blur);
    return c;
}

static float3 highlight(float3 n, float3 v, float3 l, float3 f0, float rough, float3 color) {
    float a = max(rough * rough, 0.02);
    float3 h = normalize(v + l);
    float nl = max(dot(n, l), 0.0), nv = max(dot(n, v), 0.05), nh = max(dot(n, h), 0.0), vh = max(dot(v, h), 0.0);
    float t = nh * nh * (a * a - 1.0) + 1.0;
    float d = a * a / (M_PI_F * t * t);
    float k = a * 0.5 + 0.0001;
    float g = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
    return (f0 + (1.0 - f0) * pow(1.0 - vh, 5.0)) * min(d * g, 12.0) * nl * color;
}

static float3 tone(float3 c) {
    c = max(c, 0.0);
    c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14);
    return pow(saturate(c), 1.0 / 2.2);
}

struct MaskTargets {
    float4 color [[color(0)]];
    float4 glow [[color(1)]];
};

fragment MaskTargets maskFragment(
    MaskFragment in [[stage_in]],
    constant MaskUniforms &uniforms [[buffer(1)]]
) {
    float3 n = normalize(in.normal);
    float3 base = in.color;
    float rough = in.material.x, metal = in.material.y, glow = in.material.z;
    float level = uniforms.state.x, time = uniforms.state.w;
    if (in.anim > 3.5) {
        // Breathes.
        glow *= 0.72 + 0.28 * sin(time * 2.6);
    } else if (in.anim > 2.5) {
        // Neon: its colours run, and a voice makes it flare.
        base = mix(hue(in.param + time * 0.10), float3(1.0), 0.12);
        glow *= 0.80 + 0.20 * level;
    } else if (in.anim > 1.5) {
        // An equalizer.
        float at = in.place.x * 13.5 + 0.5;
        float column = floor(at);
        float gap = abs(fract(at) - 0.5);
        float w = 0.35 + 0.65 * fract(sin(column * 12.9898 + floor(time * 11.0) * 4.1) * 437.585);
        float h = max(0.10, level * w * (1.0 - 0.045 * column * column * 0.35));
        float on = step(in.param, h) * step(gap, 0.36);
        base = mix(float3(0.01, 0.02, 0.03), base, on);
        glow *= on;
    } else if (in.anim > 0.5) {
        // An eye, whose lids follow the wearer's.
        float open = in.place.x < 0.0 ? uniforms.state.y : uniforms.state.z;
        float lid = 0.06 + 0.94 * open;
        float on = 1.0 - smoothstep(lid - 0.02, lid + 0.10, abs(in.param * 2.0 - 1.0));
        base *= mix(0.10, 1.0, on);
        glow *= on;
    }

    float3 v = float3(0.0, 0.0, 1.0);
    base = pow(base, 2.2);
    float3 f0 = mix(float3(0.045), base, metal);
    float3 key = normalize(float3(-0.50, 0.72, 0.62)), fill = normalize(float3(0.85, 0.10, 0.45));
    float3 diffuse = base * (1.0 - metal);
    float kd = max((dot(n, key) + 0.18) / 1.18, 0.0), fd = max((dot(n, fill) + 0.3) / 1.3, 0.0);
    float shadow = mix(in.shade, 1.0, 0.35);
    float3 around = mix(float3(0.16, 0.15, 0.17), float3(0.40, 0.43, 0.50), n.y * 0.5 + 0.5) * in.shade;
    float3 lit = diffuse * (kd * float3(1.0, 0.95, 0.88) * 0.95 * shadow + fd * float3(0.55, 0.66, 0.85) * 0.36 * shadow + around);
    float nv = max(dot(n, v), 0.0);
    float3 fresnel = f0 + (max(float3(1.0 - rough), f0) - f0) * pow(1.0 - nv, 5.0);
    lit += studio(reflect(-v, n), rough) * fresnel * mix(in.shade, 1.0, 0.15) * mix(1.0, 0.62, rough);
    lit += highlight(n, v, key, f0, rough, float3(1.0, 0.95, 0.88) * 2.2) * shadow;
    lit *= uniforms.light.rgb;
    float3 emitted = base * glow;
    float alpha = uniforms.light.a;

    MaskTargets result;
    result.color = float4(tone(lit * (1.0 - glow * 0.92) + emitted * 1.9 + glow * glow * 0.10) * alpha, alpha);
    result.glow = float4(emitted * alpha, 1.0);
    return result;
}

struct WearUniforms {
    // The upright picture's size, and the layer's square in it: origin and side.
    float4 square;
    // kr, kb, the luma's offset and scale.
    float4 conversion;
    // The chroma's scale, quarter turns, the shadow's strength.
    float4 options;
    float4 upright;
};

static float2 uprightPlace(float2 at, uint turns) {
    switch (turns) {
    case 1:
        return float2(1.0 - at.y, at.x);
    case 2:
        return 1.0 - at;
    case 3:
        return float2(at.y, 1.0 - at.x);
    default:
        return at;
    }
}

static float3 colorDifference(float3 rgb, float4 conversion) {
    float y = conversion.x * rgb.r + (1.0 - conversion.x - conversion.y) * rgb.g + conversion.y * rgb.b;
    return float3(y, (rgb.b - y) / (2.0 * (1.0 - conversion.y)), (rgb.r - y) / (2.0 * (1.0 - conversion.x)));
}

// Puts the layer of masks onto a camera's frame, in the frame's own colours and orientation. A thread does a pixel of
// chroma and its four of luma.
kernel void wearMask(
    texture2d<float, access::sample> sourceY [[texture(0)]],
    texture2d<float, access::sample> sourceCbCr [[texture(1)]],
    texture2d<float, access::sample> layer [[texture(2)]],
    texture2d<float, access::sample> glow [[texture(3)]],
    texture2d<float, access::write> outputY [[texture(4)]],
    texture2d<float, access::write> outputCbCr [[texture(5)]],
    constant WearUniforms &uniforms [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    constexpr sampler reader(coord::normalized, address::clamp_to_zero, filter::linear, mip_filter::linear);
    float2 lumaSize = float2(outputY.get_width(), outputY.get_height());
    uint turns = uint(uniforms.options.y + 0.5);
    float4 conversion = uniforms.conversion;

    float2 center = (float2(gid) * 2.0 + 1.0) / lumaSize;
    float2 centerPlace = (uprightPlace(center, turns) * uniforms.upright.xy - uniforms.square.xy) / uniforms.square.z;

    // The light around what glows: what is left of it in smaller and smaller pictures, each read between its pixels.
    float3 bloom = float3(0.0);
    const float weights[4] = { 0.30, 0.34, 0.30, 0.22 };
    for (int i = 0; i < 4; i++) {
        float lod = float(i) + 2.5;
        float2 step = exp2(lod) / float2(glow.get_width(), glow.get_height()) * 0.5;
        float3 sum = glow.sample(reader, centerPlace + float2(-step.x, -step.y), level(lod)).rgb;
        sum += glow.sample(reader, centerPlace + float2(step.x, -step.y), level(lod)).rgb;
        sum += glow.sample(reader, centerPlace + float2(-step.x, step.y), level(lod)).rgb;
        sum += glow.sample(reader, centerPlace + float2(step.x, step.y), level(lod)).rgb;
        bloom += sum * 0.25 * weights[i];
    }
    bloom = pow(max(bloom, 0.0), 0.7) * 0.8;
    float shadow = layer.sample(reader, centerPlace - float2(0.0, 0.018), level(4.5)).a * uniforms.options.z;
    float3 bloomDifference = colorDifference(bloom, conversion);

    float2 chroma = float2(0.0);
    float cover = 0.0;
    for (uint y = 0; y < 2; y++) {
        for (uint x = 0; x < 2; x++) {
            uint2 at = gid * 2 + uint2(x, y);
            float2 place = (uprightPlace((float2(at) + 0.5) / lumaSize, turns) * uniforms.upright.xy - uniforms.square.xy) / uniforms.square.z;
            float4 mask = layer.sample(reader, place, level(0.0));
            float3 difference = colorDifference(mask.rgb, conversion);
            float luma = sourceY.read(min(at, uint2(sourceY.get_width() - 1, sourceY.get_height() - 1))).r;
            luma = conversion.z + (luma - conversion.z) * (1.0 - shadow * (1.0 - mask.a));
            luma = luma * (1.0 - mask.a) + conversion.z * mask.a + conversion.w * (difference.x + bloomDifference.x);
            if (at.x < outputY.get_width() && at.y < outputY.get_height()) {
                outputY.write(float4(clamp(luma, conversion.z, conversion.z + conversion.w)), at);
            }
            chroma += difference.yz * 0.25;
            cover += mask.a * 0.25;
        }
    }
    float2 source = sourceCbCr.read(gid).rg;
    float2 result = source * (1.0 - cover) + 0.5 * cover + uniforms.options.x * (chroma + bloomDifference.yz);
    outputCbCr.write(float4(clamp(result, 0.5 - uniforms.options.x * 0.5, 0.5 + uniforms.options.x * 0.5), 0.0, 1.0), gid);
}
