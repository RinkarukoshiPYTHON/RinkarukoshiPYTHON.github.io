// XSS Metal shaders — real game shaders (textured lit, unlit, skybox, compute).
// Compiled with: xcrun metal -c xss_shaders.metal -o xss_shaders.air
//                 xcrun metallib xss_shaders.air -o xss_shaders.metallib
// Target: iOS (iphoneos). Functions are visible by name in the .metallib.
#include <metal_stdlib>
using namespace metal;

// ---- shared vertex input / output ----
struct VertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
    float2 uv       [[attribute(2)]];
};

struct VertexOut {
    float4 position [[position]];
    float3 normal;
    float2 uv;
    float3 worldPos;
};

struct Uniforms {
    float4x4 modelViewProj;
    float4x4 model;
    float3   lightDir;
    float3   lightColor;
    float3   ambient;
};

// ---- 1. Textured + lit (standard game mesh shader) ----
vertex VertexOut vertex_lit(VertexIn in [[stage_in]],
                            constant Uniforms &u [[buffer(1)]]) {
    VertexOut out;
    out.position = u.modelViewProj * float4(in.position, 1.0);
    out.worldPos = (u.model * float4(in.position, 1.0)).xyz;
    out.normal   = normalize((u.model * float4(in.normal, 0.0)).xyz);
    out.uv       = in.uv;
    return out;
}

fragment float4 fragment_lit(VertexOut in [[stage_in]],
                             texture2d<float> diffuse [[texture(0)]],
                             sampler samp [[sampler(0)]],
                             constant Uniforms &u [[buffer(1)]]) {
    float3 albedo = diffuse.sample(samp, in.uv).rgb;
    float3 n = normalize(in.normal);
    float diff = max(dot(n, normalize(-u.lightDir)), 0.0);
    float3 color = albedo * (u.ambient + u.lightColor * diff);
    return float4(color, 1.0);
}

// ---- 2. Unlit textured (UI, sprites, skybox faces, scoreboard) ----
vertex VertexOut vertex_unlit(VertexIn in [[stage_in]],
                              constant Uniforms &u [[buffer(1)]]) {
    VertexOut out;
    out.position = u.modelViewProj * float4(in.position, 1.0);
    out.worldPos = in.position;
    out.normal   = in.normal;
    out.uv       = in.uv;
    return out;
}

fragment float4 fragment_unlit(VertexOut in [[stage_in]],
                               texture2d<float> diffuse [[texture(0)]],
                               sampler samp [[sampler(0)]]) {
    return diffuse.sample(samp, in.uv);
}

// ---- 3. Skybox (gradient sky, no texture needed) ----
struct SkyOut {
    float4 position [[position]];
    float3 dir;
};

vertex SkyOut vertex_sky(VertexIn in [[stage_in]],
                         constant Uniforms &u [[buffer(1)]]) {
    SkyOut out;
    out.position = u.modelViewProj * float4(in.position, 1.0);
    out.dir = in.position;
    return out;
}

fragment float4 fragment_sky(SkyOut in [[stage_in]],
                             constant float3 &topColor [[buffer(0)]],
                             constant float3 &bottomColor [[buffer(1)]]) {
    float t = clamp(normalize(in.dir).y * 0.5 + 0.5, 0.0, 1.0);
    float3 color = mix(bottomColor, topColor, pow(t, 0.8));
    return float4(color, 1.0);
}

// ---- 4. Compute: simple 3x3 box blur (post-process) ----
kernel void compute_blur(texture2d<float, access::read>  src [[texture(0)]],
                         texture2d<float, access::write> dst [[texture(1)]],
                         uint2 gid [[thread_position_in_grid]]) {
    float4 sum = float4(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            sum += src.read(gid + uint2(x, y));
        }
    }
    dst.write(sum / 9.0, gid);
}

// ---- 5. Compute: grayscale conversion ----
kernel void compute_grayscale(texture2d<float, access::read>  src [[texture(0)]],
                              texture2d<float, access::write> dst [[texture(1)]],
                              uint2 gid [[thread_position_in_grid]]) {
    float4 c = src.read(gid);
    float g = dot(c.rgb, float3(0.299, 0.587, 0.114));
    dst.write(float4(g, g, g, c.a), gid);
}
