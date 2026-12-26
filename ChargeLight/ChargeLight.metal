#include <metal_stdlib>
using namespace metal;

// Matches `LightUniforms` in LightScore.swift: 22 floats, same exact order.
struct U {
    float t;
    float plug;
    float plugA;
    float tail;
    float hit;
    float hitA;
    float unplug;
    float unplugA;
    float halo;
    float warm;
    float pillX;
    float pillY;
    float pillW;
    float pillH;
    float pillR;
    float W;
    float H;
    float scale;
    float ox;
    float oy;
    float side;
    float peak;
};

struct V {
    float4 p [[position]];
};

vertex V lightVertex(uint i [[vertex_id]]) {
    float2 q = float2((i << 1) & 2, i & 2);
    return { float4(q * 2.0 - 1.0, 0.0, 1.0) };
}

constant float3 mint = float3(0.36, 0.98, 0.68);
constant float3 pearl = float3(0.96, 0.99, 1.0);
constant float3 amber = float3(1.0, 0.60, 0.20);

static float hash(float n) {
    return fract(sin(n) * 43758.5453);
}

static float n1(float x) {
    float i = floor(x);
    float f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(hash(i), hash(i + 1.0), f);
}

static float box(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Distance from the screen edge (x) and along it (y): up the side, round the corner, along the top.
static float2 rail(float2 p, float H) {
    const float r = 26.0;
    float a = H - r;
    if (p.x < r && p.y < r) {
        float2 v = float2(r) - p;
        return float2(r - length(v), a + atan2(v.y, v.x) * r);
    }
    float d = min(p.x, p.y);
    float k = smoothstep(-1.0 - d, 1.0 + d, p.x - p.y);
    return float2(d, mix(H - p.y, a + 1.5708 * r + (p.x - r), k));
}

// Specks thrown off as the head passes, drifting in from the edge as they fade.
static float specks(float2 ds, float along, float life, float drift, float seed) {
    float sum = 0.0;
    for (int k = -1; k <= 1; k++) {
        float id = floor(ds.y / 19.0) + k;
        float h = hash(id * 1.7 + seed);
        float h2 = hash(id * 3.1 + seed + 4.0);
        float at = (id + h) * 19.0;
        float age = (along + (ds.y - at) * sign(drift)) / life;
        if (h2 < 0.42 || age < 0.0 || age > 1.0) continue;
        float2 q = float2(
            ds.x - (5.0 + h * 10.0 + age * (26.0 + 58.0 * h2)),
            ds.y - at + age * abs(drift) * (h - 0.3)
        );
        float r = 0.8 + 1.1 * h;
        sum += exp(-dot(q, q) / (r * r)) * (1.0 - age) * (1.0 - age) * (0.6 + 0.4 * sin(age * 30.0 + h * 40.0));
    }
    return sum;
}

// A bright head with three braided threads behind it. `along` > 0 is behind the head.
static float3 current(float2 ds, float along, float tail, float t, float peak, bool warm) {
    float b = max(along, 0.0);
    float k = b / tail;
    float body = exp(-k);
    float open = smoothstep(0.0, 90.0, b);
    float ahead = along < 0.0 ? exp(-along * along / 90.0) : 1.0;
    float bow = smoothstep(-14.0, 60.0, along - ds.x * 1.1);
    float threads = 0.0;
    for (int i = 0; i < 3; i++) {
        float f = float(i);
        float off = 2.5 + f * 5.0 * open + (2.0 + 3.2 * f) * open * sin(ds.y * (0.041 - 0.009 * f) - t * (15.0 + 5.0 * f) + f * 2.1);
        float w = 0.9 + 0.35 * f;
        float d = ds.x - off;
        threads += (exp(-d * d / (w * w)) + 0.22 * exp(-abs(d) / 5.0)) * (1.0 - 0.24 * f);
    }
    float flow = 0.55 + 0.9 * n1(ds.y * 0.021 + t * 6.0) * n1(ds.y * 0.057 - t * 4.0 + 9.0);
    float2 hd = float2(ds.x - 2.0, along * (along > 0.0 ? 0.16 : 0.6));
    float r2 = dot(hd, hd);
    float head = exp(-r2 / 26.0) * 1.5 + exp(-sqrt(r2) / 13.0) * 0.55;
    float3 near = warm ? float3(1.0, 0.72, 0.34) : mint;
    float3 mid = warm ? float3(1.0, 0.42, 0.14) : float3(0.08, 0.80, 0.86);
    float3 far = warm ? float3(0.80, 0.12, 0.16) : float3(0.36, 0.34, 1.0);
    float3 c = mix(near, mid, smoothstep(0.05, 0.7, k));
    c = mix(c, far, smoothstep(0.6, 2.0, k + ds.x * 0.008));
    float3 L = c * body * (ahead * threads * 0.95 + bow * flow * (0.62 * exp(-ds.x / 14.0) + 0.26 * exp(-ds.x / 42.0)));
    L += pearl * body * ahead * exp(-ds.x / 1.5) * 0.7 * exp(-k * 1.5);
    return L + mix(near, pearl, 0.8) * head * peak;
}

fragment float4 lightFragment(V in [[stage_in]], constant U& u [[buffer(0)]]) {
    float2 p = in.p.xy / u.scale + float2(u.ox, u.oy);
    float2 q = p - float2(u.pillX, u.pillY + u.pillH * 0.5);
    float3 L = float3(0.0);

    float2 e = p;
    if (u.side > 1.5) {
        e.x = min(p.x, u.W - p.x);
    } else if (u.side > 0.5) {
        e.x = u.W - p.x;
    }

    // Fade completely before the inner edge of the 112pt strips.
    float2 ds = rail(e, u.H);
    float edge = 1.0 - smoothstep(55.0, 108.0, ds.x);

    if (u.plugA > 0.0) {
        float b = u.plug - ds.y;
        L += (current(ds, b, u.tail, u.t, u.peak, false)
              + specks(ds, b + max(u.t - 0.5, 0.0) * 900.0, 620.0, 40.0, 1.0) * mix(mint, pearl, 0.5) * 1.3)
             * u.plugA * edge;
    }
    if (u.unplugA > 0.0) {
        float b = ds.y - u.unplug;
        L += current(ds, b, u.tail, u.t, 1.0, true) * u.unplugA * 0.9 * edge;
    }
    if (u.unplug > 0.0 && u.warm > 0.0) {
        float b = ds.y - u.unplug + max(u.t - 0.5, 0.0) * 2200.0;
        float s = specks(ds, b, 2300.0, -60.0, 7.0);
        L += s * 1.7 * mix(amber, float3(1.0, 0.25, 0.10), saturate(b / 1500.0)) * u.warm * edge;
    }

    if ((u.halo > 0.0 || u.hitA > 0.0) && p.y < 108.0) {
        float d = max(box(q, float2(u.pillW, u.pillH) * 0.5, u.pillR), 0.0);
        float low = 1.0 - smoothstep(55.0, 108.0, p.y);
        float an = atan2(q.x, q.y + u.pillH);
        float3 tone = mix(mix(mint, float3(0.20, 0.72, 1.0), saturate(d / 34.0)), amber, saturate(u.warm));
        L += (0.85 * exp(-d / 2.4) * mix(tone, pearl, 0.45)
              + (0.42 * exp(-d / 13.0) + 0.14 * exp(-d / 36.0)) * tone * (0.75 + 0.5 * n1(an * 4.0 + u.t * 3.0)))
             * u.halo * low;
        if (u.hitA > 0.0) {
            float R = 66.0 * u.hit;
            float k = u.hitA * low;
            float3 dd = abs(d - R + float3(-0.6, 0.0, 0.6));
            L += (exp(-dd / 1.8) * 0.85 + exp(-dd / 9.0) * 0.30 * tone + exp(-abs(d - R * 0.55) / 3.0) * 0.35 * tone) * k;
            float c = (an + 3.2) * 7.0;
            float id = floor(c);
            float h = hash(id * 5.1);
            float2 dr = float2((fract(c) - 0.5) * (d + 30.0) / 7.0, d - R * (0.7 + 0.75 * h));
            L += mix(tone, pearl, 0.6) * exp(-dot(dr, dr) / 3.0) * step(0.35, h) * 1.4 * k;
        }
    }

    L = min(max(L, 0.0), u.peak);
    // Subtle dither prevents banding in soft gradients.
    float n = (hash(dot(in.p.xy, float2(12.9898, 78.233))) - 0.5) / 255.0;
    float m = max(L.r, max(L.g, L.b));
    if (m > 0.004) L = max(L + n, 0.0);
    return float4(L, saturate(m * 0.8));
}
