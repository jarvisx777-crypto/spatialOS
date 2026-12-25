#include <metal_stdlib>
using namespace metal;

// Layouts mirror the Swift structs in SceneMesh.swift and StereoRenderer.swift.
struct Vertex {
    float4 position; // w: material
    float4 normal;   // w: emissive amount
    float4 color;
};

struct EyeUniforms {
    float4x4 projection;
    float4x4 eyeFromWorld;
    float4x4 eyeFromHead;
    float4 params;   // x: recentre dwell progress
};

struct DistortUniforms {
    float4 lens;     // xy: lens centre px, z: px per tangent, w: eye index
    float4 frustum;  // left, top, width, height in tangents
    float4 coeffs;   // k1, k2
};

constant int kFloor = 1, kDwellRing = 2, kReticle = 3;
constant float3 kFog = float3(0.0035, 0.004, 0.009);

struct SceneOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float4 color;
    float emissive;
    float viewDistance;
    int material [[flat]];
};

vertex SceneOut sceneVertex(uint id [[vertex_id]],
                            const device Vertex *vertices [[buffer(0)]],
                            constant EyeUniforms &u [[buffer(1)]]) {
    Vertex v = vertices[id];
    SceneOut out;
    out.material = int(v.position.w + 0.5);
    float4 local = float4(v.position.xyz, 1);
    bool headLocked = out.material == kReticle;
    float4 eye = headLocked ? u.eyeFromHead * local : u.eyeFromWorld * local;
    out.position = u.projection * eye;
    if (headLocked) out.position.z = 0; // always in front
    out.world = v.position.xyz;
    out.normal = v.normal.xyz;
    out.emissive = v.normal.w;
    out.color = v.color;
    out.viewDistance = length(eye.xyz);
    return out;
}

fragment float4 sceneFragment(SceneOut in [[stage_in]], constant EyeUniforms &u [[buffer(1)]]) {
    if (in.material == kReticle) return float4(in.color.rgb, 1);

    float3 n = normalize(in.normal);
    float key = saturate(dot(n, normalize(float3(0.35, 0.8, 0.5))));
    float fill = 0.5 + 0.5 * n.y;
    float3 lit = in.color.rgb * (key * float3(0.85, 0.9, 1.0) + fill * float3(0.16, 0.14, 0.28) + 0.05);
    float3 c = mix(lit, in.color.rgb, in.emissive);

    if (in.material == kFloor) {
        float2 p = in.world.xz;
        float2 w = max(fwidth(p), 1e-4);
        float2 d = abs(fract(p - 0.5) - 0.5);
        float2 lines = 1 - smoothstep(float2(0.006), float2(0.006) + w * 1.5, d);
        // Fade lines out once they are thinner than a pixel, otherwise they shimmer.
        float line = max(lines.x, lines.y) * saturate(1 - max(w.x, w.y) * 4);
        c = in.color.rgb + line * float3(0.03, 0.09, 0.32);
    } else if (in.material == kDwellRing) {
        c = mix(in.color.rgb * 0.25, float3(0.35, 0.6, 1.0), u.params.x);
    }

    float fog = smoothstep(7.0, 19.0, in.viewDistance);
    return float4(mix(c, kFog, fog), 1);
}

// Mirrors `LabelVertex` in StereoRenderer.swift.
struct LabelVertex {
    float4 position;
    float4 uv;
    float4 color;
};

struct LabelOut {
    float4 position [[position]];
    float2 uv;
    float3 color;
};

vertex LabelOut labelVertex(uint id [[vertex_id]],
                            const device LabelVertex *vertices [[buffer(0)]],
                            constant EyeUniforms &u [[buffer(1)]]) {
    LabelVertex v = vertices[id];
    return { u.projection * u.eyeFromWorld * float4(v.position.xyz, 1), v.uv.xy, v.color.rgb };
}

fragment float4 labelFragment(LabelOut in [[stage_in]], texture2d<float> glyphs [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float coverage = glyphs.sample(linearSampler, in.uv).r;
    return float4(in.color * coverage, coverage); // premultiplied
}

struct FullscreenOut { float4 position [[position]]; };

vertex FullscreenOut distortVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return { float4(p * 2 - 1, 0, 1) };
}

fragment float4 distortFragment(FullscreenOut in [[stage_in]],
                                texture2d<float> eyes [[texture(0)]],
                                constant DistortUniforms &u [[buffer(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float2 r = (in.position.xy - u.lens.xy) / u.lens.z; // y down
    float r2 = dot(r, r);
    float2 t = r * (1 + u.coeffs.x * r2 + u.coeffs.y * r2 * r2);
    float2 uv = float2(t.x + u.frustum.x, t.y + u.frustum.y) / u.frustum.zw;

    float2 edge = min(uv, 1 - uv);
    float mask = smoothstep(0.0, 0.025, min(edge.x, edge.y)); // also stops eye-to-eye bleed
    float3 c = eyes.sample(linearSampler, float2((saturate(uv.x) + u.lens.w) * 0.5, uv.y)).rgb;

    // Hides banding in the near-black gradients.
    float noise = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
    return float4((c + (noise - 0.5) / 2048.0) * mask, 1);
}
