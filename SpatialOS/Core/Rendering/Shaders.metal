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
    float4 params;   // x: recentre dwell progress, y: sky turn, z: has sky
    float4 camera;   // eye position in the world
};

struct DistortUniforms {
    float4 lens;     // xy: lens centre px, z: px per tangent, w: eye index
    float4 frustum;  // left, top, width, height in tangents
    float4 coeffs;   // k1, k2
};

constant int kFloor = 1, kDwellRing = 2, kReticle = 3, kCourt = 4, kWood = 5, kClay = 6,
             kBasketball = 7, kTennisBall = 8, kCricketBall = 9, kGlossy = 10, kMetal = 11,
             kScreen = 12, kSkySphere = 13, kWeb = 14;
constant float3 kFog = float3(0.0035, 0.004, 0.009);

constexpr sampler skySampler(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
constexpr sampler floorSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));

static float2 equirect(float3 d, float turn) {
    return float2(atan2(d.x, -d.z) * 0.15915494 + 0.5 + turn, acos(clamp(d.y, -1.0, 1.0)) * 0.31830989);
}

static float hash3(float3 p) {
    return fract(sin(dot(floor(p), float3(12.9898, 78.233, 37.719))) * 43758.5453);
}

// MARK: Sky

struct SkyUniforms {
    float4x4 worldFromHead;
    float4 frustum; // left, right, bottom, top
    float4 params;  // x: turn
};

struct SkyOut {
    float4 position [[position]];
    float3 direction;
};

vertex SkyOut skyVertex(uint id [[vertex_id]], constant SkyUniforms &u [[buffer(0)]]) {
    float2 p = float2((id << 1) & 2, id & 2) * 2 - 1;
    float x = mix(-u.frustum.x, u.frustum.y, p.x * 0.5 + 0.5);
    float y = mix(-u.frustum.z, u.frustum.w, p.y * 0.5 + 0.5);
    return { float4(p, 1, 1), (u.worldFromHead * float4(x, y, -1, 0)).xyz };
}

fragment float4 skyFragment(SkyOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]],
                            texture2d<float> sky [[texture(0)]]) {
    // A fixed level avoids a seam where the longitude wraps; the photo is never minified.
    return float4(sky.sample(skySampler, equirect(normalize(in.direction), u.params.x), level(0)).rgb, 1);
}

// MARK: Scene

struct SceneOut {
    float4 position [[position]];
    float2 uv;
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
    // Screen content carries its texture coordinate in the colour, and its tint in alpha.
    out.uv = (out.material == kScreen || out.material == kWeb) ? v.color.xy : float2(0);
    out.viewDistance = length(eye.xyz);
    return out;
}

fragment float4 sceneFragment(SceneOut in [[stage_in]], constant EyeUniforms &u [[buffer(1)]],
                              texture2d<float> court [[texture(0)]],
                              texture2d<float> wood [[texture(1)]],
                              texture2d<float> clay [[texture(2)]],
                              texture2d<float> sky [[texture(3)]],
                              texture2d<float> video [[texture(4)]],
                              texture2d<float> web [[texture(5)]]) {
    int m = in.material;
    if (m == kReticle) return float4(in.color.rgb, 1);
    if (m == kDwellRing) return float4(mix(in.color.rgb * 0.35, float3(0.55, 0.75, 1.0), u.params.x), 1);

    float3 view = normalize(u.camera.xyz - in.world);
    float3 n = normalize(in.normal);
    if (dot(n, view) < 0) n = -n; // surfaces are two sided

    float3 albedo = in.color.rgb;
    float gloss = 0.08, shine = 24, mirror = 0;
    if (m == kCourt) {
        float grain = court.sample(floorSampler, in.world.xz * 0.45).g;
        albedo *= mix(1.0, grain * 5.0, 0.3);
    } else if (m == kWood) {
        albedo *= wood.sample(floorSampler, in.world.xz * 0.4).rgb * 2.2;
        gloss = 0.25; shine = 60; mirror = 0.1;
    } else if (m == kClay) {
        albedo *= clay.sample(floorSampler, in.world.xz * 0.6).rgb * 1.8;
        gloss = 0.02;
    } else if (m == kBasketball || m == kTennisBall || m == kCricketBall) {
        float3 d = normalize(in.color.xyz);
        if (m == kBasketball) {
            float curve = abs(abs(d.z) - (0.36 + 0.46 * d.y * d.y));
            float seam = 1 - smoothstep(0.012, 0.026, min(min(abs(d.x), abs(d.y)), curve));
            albedo = float3(0.52, 0.15, 0.022) * (0.86 + 0.26 * hash3(d * 70));
            albedo = mix(albedo, float3(0.012), seam);
            gloss = 0.14; shine = 18;
        } else if (m == kTennisBall) {
            float seam = 1 - smoothstep(0.035, 0.065, abs(d.y - 0.55 * (d.x * d.x - d.z * d.z)));
            albedo = float3(0.5, 0.66, 0.02) * (0.82 + 0.34 * hash3(d * 45));
            albedo = mix(albedo, float3(0.75, 0.78, 0.7), seam);
            gloss = 0;
        } else {
            float seam = 1 - smoothstep(0.035, 0.05, abs(d.x));
            float stitch = step(0.5, fract(atan2(d.y, d.z) * 9));
            albedo = mix(float3(0.23, 0.006, 0.008), float3(0.6, 0.5, 0.32) * (0.6 + 0.4 * stitch), seam);
            gloss = 0.55; shine = 80; mirror = 0.12;
        }
    } else if (m == kGlossy) {
        gloss = 0.45; shine = 70; mirror = 0.12;
    } else if (m == kMetal) {
        gloss = 0.7; shine = 90; mirror = 0.45;
    }

    float3 sun = normalize(float3(0.35, 0.8, 0.5));
    float key = saturate(dot(n, sun));
    float3 ambient = mix(float3(0.16, 0.14, 0.2), float3(0.42, 0.45, 0.55), 0.5 + 0.5 * n.y);
    if (m == kScreen || m == kWeb || m == kSkySphere) {
        constexpr sampler videoSampler(filter::linear, address::repeat);
        // Video texture rows run downwards; world rows run upwards.
        float2 uv = (m == kScreen || m == kWeb) ? float2(in.uv, 0) : equirect(normalize(in.world), 0.0);
        if (m == kSkySphere) uv.y = 1.0 - uv.y;
        texture2d<float> source = m == kWeb ? web : video;
        return float4(source.sample(videoSampler, uv).rgb, 1);
    }
    float3 reflected = float3(0);
    if (u.params.z > 0.5) {
        // A very blurred copy of the photo lights each object like the place it is standing in.
        ambient = max(sky.sample(skySampler, equirect(n, u.params.y), level(8)).rgb, float3(0.2));
        reflected = sky.sample(skySampler, equirect(reflect(-view, n), u.params.y), level(3)).rgb;
    }
    float3 c = albedo * (ambient * 1.05 + key * 0.6);
    c += gloss * pow(saturate(dot(n, normalize(sun + view))), shine) * float3(1.0, 0.97, 0.92);
    float fresnel = mirror * (0.35 + 0.65 * pow(1 - saturate(dot(n, view)), 3.0));
    c = mix(c, reflected, fresnel);
    c = mix(c, in.color.rgb, in.emissive);

    if (m == kFloor) { // calibration grid
        float2 p = in.world.xz;
        float2 w = max(fwidth(p), 1e-4);
        float2 d = abs(fract(p - 0.5) - 0.5);
        float2 lines = 1 - smoothstep(float2(0.006), float2(0.006) + w * 1.5, d);
        // Fade lines out once they are thinner than a pixel, otherwise they shimmer.
        float line = max(lines.x, lines.y) * saturate(1 - max(w.x, w.y) * 4);
        c = in.color.rgb + line * float3(0.03, 0.09, 0.32);
    }
    if (u.params.z < 0.5) c = mix(c, kFog, smoothstep(7.0, 19.0, in.viewDistance));
    return float4(c, 1);
}

// MARK: Overlays (text, glass panels, contact shadows)

struct OverlayVertex {
    float4 position;
    float4 uv;    // xy: texture or local metres, z: kind
    float4 color;
    float4 shape; // half width, half height, corner radius, edge width
    float4 edge;
};

struct OverlayOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float4 shape;
    float4 edge;
    int kind [[flat]];
};

vertex OverlayOut overlayVertex(uint id [[vertex_id]],
                                const device OverlayVertex *vertices [[buffer(0)]],
                                constant EyeUniforms &u [[buffer(1)]]) {
    OverlayVertex v = vertices[id];
    OverlayOut out;
    out.position = u.projection * u.eyeFromWorld * float4(v.position.xyz, 1);
    out.uv = v.uv.xy;
    out.kind = int(v.uv.z + 0.5);
    out.color = v.color;
    out.shape = v.shape;
    out.edge = v.edge;
    return out;
}

fragment float4 overlayFragment(OverlayOut in [[stage_in]], texture2d<float> glyphs [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float4 c = in.color;
    if (in.kind == 0) { // text
        c.a *= glyphs.sample(linearSampler, in.uv).r;
    } else if (in.kind == 1) { // rounded panel
        float2 q = abs(in.uv) - in.shape.xy + in.shape.z;
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - in.shape.z;
        float blur = max(fwidth(d), 1e-5);
        c = mix(c, in.edge, smoothstep(-in.shape.w - blur, -in.shape.w, d) * step(0.001, in.edge.a));
        c.a *= 1 - smoothstep(-blur, blur, d);
    } else { // soft shadow
        c.a *= 1 - smoothstep(0.15, 1.0, length(in.uv));
    }
    return float4(c.rgb * c.a, c.a); // premultiplied
}

// MARK: Lens distortion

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

    // Hides banding in dark gradients.
    float noise = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
    return float4((c + (noise - 0.5) / 2048.0) * mask, 1);
}
