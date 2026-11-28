#include <metal_stdlib>
using namespace metal;

// Near-side moon disc lit by the sun at the given phase.
// `map` stacks three equirectangular crops of longitude -90…90°, top to
// bottom: Clementine 750 nm albedo (sRGB-encoded), then LOLA east and north
// surface slopes (0.5 = flat, ±0.5 = slope ±0.5). With lunar north up,
// selenographic east (Mare Crisium) is on the right.

constant float wby_moon_relief = 1.5;
constant float wby_moon_earthshine = 0.06;
constant float wby_moon_gain = 1.0;

static float wby_moon_panel(texture2d<half> map, sampler s, float2 uv, int panel) {
    float halfTexel = 1.5 / float(map.get_height());
    float v = (float(panel) + clamp(uv.y, halfTexel, 1.0 - halfTexel)) / 3.0;
    return float(map.sample(s, float2(uv.x, v)).r);
}

static float4 wby_moon_shade(float2 p, float3 sunDir, float earth, texture2d<half> map, sampler s) {
    float r2 = dot(p, p);
    if (r2 >= 1.0) { return float4(0.0); }
    float3 n = float3(p.x, p.y, sqrt(1.0 - r2));

    float lat = asin(n.y);
    float lon = atan2(n.x, n.z);
    float2 uv = float2(lon / M_PI_F + 0.5, 0.5 - lat / M_PI_F);
    float albedo = pow(wby_moon_panel(map, s, uv, 0), 2.2);
    float slopeEast = wby_moon_panel(map, s, uv, 1) - 0.5;
    float slopeNorth = wby_moon_panel(map, s, uv, 2) - 0.5;

    float3 east = float3(cos(lon), 0.0, -sin(lon));
    float3 north = float3(-sin(lat) * sin(lon), cos(lat), -sin(lat) * cos(lon));
    float3 bumped = normalize(n - wby_moon_relief * (slopeEast * east + slopeNorth * north));

    float mu0 = max(dot(bumped, sunDir), 0.0);
    float mu = max(dot(bumped, float3(0.0, 0.0, 1.0)), 0.0);
    float visible = smoothstep(0.0, 0.08, dot(n, sunDir)) * smoothstep(0.0, 0.02, mu);
    float sunlight = visible * min(2.0 * mu0 / max(mu0 + mu, 1e-4), 1.15);

    float3 tint = float3(1.0, 0.98, 0.94);
    float3 earthLight = float3(0.55, 0.65, 0.85) * wby_moon_earthshine * earth * max(n.z, 0.0);
    float3 color = albedo * wby_moon_gain * (tint * sunlight + earthLight);
    return float4(color, 1.0);
}

// bounds: shape rect (x, y, width, height) in points
// phase: 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter
// sunAngle: direction of the sun from lunar north, radians counterclockwise
// rotation: lunar north from the top of the shape, radians counterclockwise
// scale: display scale, for edge antialiasing and supersampling
[[ stitchable ]] half4 wby_moon(float2 pos, float4 bounds, float phase, float sunAngle, float rotation, float scale, texture2d<half> map) {
    float radius = min(bounds.z, bounds.w) * 0.5;
    float2 center = bounds.xy + bounds.zw * 0.5;
    float2 q = (pos - center) / radius;
    q.y = -q.y;
    q = float2(q.x * cos(rotation) + q.y * sin(rotation), q.y * cos(rotation) - q.x * sin(rotation));
    float dist = length(q);
    float pixel = 1.0 / (radius * max(scale, 1.0));
    if (dist > 1.0 + pixel) { return half4(0.0); }

    float elongation = phase * 2.0 * M_PI_F;
    float sideways = abs(sin(elongation));
    float3 sunDir = float3(-sin(sunAngle) * sideways, cos(sunAngle) * sideways, -cos(elongation));
    float earth = 0.5 + 0.5 * cos(elongation);

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 offsets[4] = {
        float2(0.125, 0.375), float2(-0.375, 0.125),
        float2(-0.125, -0.375), float2(0.375, -0.125),
    };
    float3 sum = float3(0.0);
    for (int i = 0; i < 4; ++i) {
        float2 p = q + offsets[i] * pixel;
        sum += wby_moon_shade(p * min(1.0, (1.0 - 0.5 * pixel) / max(length(p), 1e-4)), sunDir, earth, map, s).rgb;
    }
    float3 linearColor = sum * 0.25;
    float3 color = pow(max(linearColor, 0.0), 1.0 / 2.2);

    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    float coverage = 1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, dist);
    float alpha = coverage * mix(0.35, 1.0, saturate(luma * 4.0));
    return half4(half3(min(color * coverage, float3(alpha))), half(alpha));
}
