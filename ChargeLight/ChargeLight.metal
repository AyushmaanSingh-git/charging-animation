#include <metal_stdlib>
using namespace metal;

// Matches `LightUniforms` in LightScore.swift: 25 floats, same exact order.
struct U {
    float t;
    float plug;
    float plugA;
    float tail;
    float hit;
    float hitA;
    float unplug;
    float unplugA;
    float wake;
    float wakeOn;
    float style;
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
constant float3 sky = float3(0.42, 0.70, 1.0);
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

static float3 film(float x) {
    return mix(pearl, 0.5 + 0.5 * cos(6.2832 * (x + float3(0.0, 0.33, 0.62))), 0.72);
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

// Wake: silk that hangs over the screen, then is drawn up through the notch.
static float4 silk(float2 q, constant U& u, float g) {
    float H = u.H;
    float live = smoothstep(0.0, 0.10, g);
    float a = mix(H * 2.4, H * 0.04, smoothstep(0.0, 0.8, g));
    float2 v = float2(q.x, q.y + a);
    float len = length(v) - a;
    float s = atan2(v.x, v.y) * (a + H * 0.5) / H;
    float reach = length(float2(max(u.pillX, u.W - u.pillX), H + a)) - a;
    float lag = (n1(s * 5.0 + 3.0) - 0.5) * 0.17 * sin(3.1416 * g);
    float phi = s * 30.0 + 4.0 * n1(s * 7.0 + u.t * 0.5) + u.t * 1.6 + len * 0.0022;
    float f1 = sin(phi);
    float f2 = sin(phi * 2.31 + 1.3 + u.t);
    float hem = (reach + 90.0) * (1.0 - saturate(g + lag)) + (f1 * 17.0 + f2 * 6.0) * (1.0 - g * 0.7) * live;
    float d = hem - len;
    float over = smoothstep(-1.2, 1.2, d);
    float lit = 0.5 + 0.5 * cos(phi - 0.9) + 0.18 * cos(phi * 2.31 + 0.4);
    float sat = pow(max(0.0, cos(phi * 0.5 + 0.35 + len * 0.0014)), 42.0);
    float up = exp(-max(d, 0.0) / (H * 0.30));
    float3 cloth = float3(0.010, 0.014, 0.030)
        + lit * lit * mix(float3(0.030, 0.042, 0.090), float3(0.16, 0.22, 0.42), up) * 0.85;
    cloth += sat * (0.10 + 0.55 * up) * film(s * 0.9 + len * 0.0011 + u.t * 0.25);
    float thin = (0.10 + 0.34 * up) * saturate(lit) * live;
    float gone = 1.0 - smoothstep(0.90, 1.0, g);
    float3 L = cloth * over * live;
    float3 hd = abs(d + float3(-1.6, 0.0, 1.6));
    L += (exp(-hd / 1.7) * 1.25 * u.peak + exp(-hd / 9.0) * 0.42 * film(s * 1.3 - u.t * 0.5) + exp(-hd / 42.0) * 0.20 * sky) * live;
    float under = max(-d, 0.0);
    float ray = pow(0.5 + 0.5 * sin(phi * 0.5 + 1.0), 3.0);
    L += (1.0 - over) * exp(-under / 120.0) * ray * 0.20 * mix(sky, pearl, 0.4) * live;
    float gi = floor(s * 70.0);
    float gx = (fract(s * 70.0) - 0.5) * (len + a) / 70.0 * H / (a + H * 0.5);
    float tw = pow(hash(gi * 2.3 + floor(u.t * 14.0)), 7.0);
    L += pearl * tw * (exp(-abs(d) / 1.5 - abs(gx) / 9.0) + exp(-abs(gx) / 1.0 - abs(d) / 16.0)) * 1.1 * u.peak * live;
    return float4(L * gone, over * (1.0 - thin) * gone);
}

// Wake: a drop lands on the notch and the ring clears the dark.
static float4 ripple(float2 q, constant U& u, float g) {
    float2 far = float2(max(u.pillX, u.W - u.pillX), u.H);
    float d = max(box(q, float2(u.pillW, u.pillH) * 0.5, u.pillR), 0.0);
    float an = atan2(q.x, q.y + 20.0);
    float live = smoothstep(0.0, 0.05, g);
    float R = -8.0 + (length(far) + 150.0) * g
        + ((n1(an * 2.6 + 5.0 + u.t) - 0.5) * 70.0 + (n1(an * 8.0 - u.t * 2.0 + 30.0) - 0.5) * 16.0) * smoothstep(0.0, 0.35, g);
    float x = d - R;
    float w = max(-x, 0.0);
    float o = max(x, 0.0);
    float over = smoothstep(-1.2, 1.2, x);
    float in1 = 1.0 - over;
    float fade = 1.0 - smoothstep(0.80, 1.0, g);
    float wave = cos(w / mix(9.0, 19.0, g));
    float env = exp(-w / mix(60.0, 150.0, g));
    float3 rim = film(w * 0.010 + an * 0.35 - u.t * 0.5);
    float3 xd = abs(x + float3(-2.2, 0.0, 2.2));
    float3 L = exp(-xd / 2.0) * 1.3 * u.peak;
    L += in1 * (exp(-w / 15.0) * 0.75 * rim + pow(max(wave, 0.0), 5.0) * env * 0.50 * rim);
    L += over * (exp(-o / 16.0) * 0.55 * rim + exp(-o / 95.0) * 0.24 * float3(0.22, 0.42, 1.0));
    float c = n1(an * 22.0 + u.t * 3.0) * n1(o * 0.03 - u.t * 5.0 + an * 4.0);
    L += over * c * c * exp(-o / 170.0) * 0.32 * sky;
    float shade = in1 * pow(max(-wave, 0.0), 2.0) * env * 0.42;
    return float4(L * live * fade, max(over, shade * fade));
}

// Wake: first light over a horizon, with the desktop as the world below.
static float4 sunrise(float2 p, constant U& u, float g) {
    float R = u.W * 1.35;
    float hw = max(u.pillX, u.W - u.pillX);
    float sag = R - sqrt(max(0.0, R * R - hw * hw));
    float top = mix(u.H + 90.0, -sag - 90.0, g);
    float live = smoothstep(0.0, 0.10, g);
    float a = length(p - float2(u.pillX, top + R)) - R;
    float dx = p.x - u.pillX;
    float o = max(a, 0.0);
    float in1 = 1.0 - smoothstep(-1.2, 1.2, a);
    float sun = exp(-dx * dx / (u.W * u.W * 0.035));
    float wide = exp(-abs(dx) / (u.W * 0.42));
    float rise = smoothstep(0.06, 0.40, g);
    float fade = 1.0 - smoothstep(0.88, 1.0, g);
    float3 low = mix(sky, float3(1.0, 0.66, 0.34), sun * rise);
    float3 deep = mix(float3(0.07, 0.20, 0.85), float3(0.85, 0.24, 0.34), sun * rise * 0.75);
    float3 L = (1.0 - in1) * wide * (
        exp(-o / 2.2) * 1.1 * pearl * mix(1.0, u.peak, sun)
        + exp(-o / 15.0) * 0.80 * low
        + exp(-o / 58.0) * 0.50 * deep
        + exp(-o / 190.0) * 0.20 * deep
    );
    float w = max(-a, 0.0);
    L += in1 * wide * (exp(-w / 2.0) * 0.9 * pearl + exp(-w / 26.0) * 0.30 * low + exp(-w / 120.0) * 0.10 * low);
    float2 sp = float2(dx, p.y - top + 3.0);
    float sr = length(sp);
    L += rise * (exp(-sr / 20.0) * 1.5 * u.peak + exp(-sr / 85.0) * 0.55) * float3(1.0, 0.90, 0.74);
    L += rise * exp(-abs(sp.y) / 1.4) * exp(-abs(dx) / 210.0) * 0.75 * float3(1.0, 0.86, 0.72);
    float an = atan2(sp.x, -sp.y);
    L += rise * (1.0 - in1) * exp(-sr / 230.0) * pow(n1(an * 9.0 + u.t * 0.8 + 20.0), 3.0) * 0.55 * float3(1.0, 0.74, 0.50);
    float2 cell = floor(p / 38.0);
    float2 f = fract(p / 38.0) - 0.5;
    float h = hash(cell.x * 17.3 + cell.y * 59.1);
    if (h > 0.62) {
        float2 j = float2(hash(h * 91.0), hash(h * 47.0)) * 0.7 - 0.35;
        float r = length((f - j) * 38.0);
        L += (1.0 - in1) * exp(-r * r / (0.5 + h)) * (h - 0.55) * 2.0 * (0.7 + 0.3 * sin(u.t * 12.0 + h * 90.0)) * smoothstep(40.0, 200.0, o) * pearl;
    }
    return float4(L * live * fade, 1.0 - in1);
}

fragment float4 lightFragment(V in [[stage_in]], constant U& u [[buffer(0)]]) {
    float2 p = in.p.xy / u.scale + float2(u.ox, u.oy);
    float2 q = p - float2(u.pillX, u.pillY + u.pillH * 0.5);
    float3 L = float3(0.0);
    float dark = 0.0;

    if (u.wakeOn > 0.0) {
        float4 w = u.style < 0.5 ? silk(q, u, u.wake) : (u.style < 1.5 ? ripple(q, u, u.wake) : sunrise(p, u, u.wake));
        L = w.rgb;
        dark = w.a;
    } else {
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
    return float4(L, max(dark, saturate(m * 0.8)));
}
