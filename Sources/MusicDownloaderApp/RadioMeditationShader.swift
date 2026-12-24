let radioMeditationShader = """
constant float3 meditationCenter = float3(0.0, -0.116, 0.231);
constant float3 meditationGalaxyCenter = float3(-1.97, 0.83, -2.80);
constant float3 meditationLowerGalaxy = float3(0.23, -2.39, -2.75);
constant float3 meditationSeat = float3(0.0, -0.506, 0.0);
constant float4 meditationStageOrientation = float4(1.0, 0.0, 0.9781476, 0.2079117);
constant float4 meditationArrayTilt = float4(1.0, 0.0, 0.9935318, -0.1135547);

float meditationCloud(float2 p) {
    return cloudNoise(p) * 0.58 + cloudNoise(p * 2.13 + 4.3) * 0.28
        + cloudNoise(p * 4.52 - 2.6) * 0.14;
}

float2 meditationWind(float2 p, float time) {
    return float2(sin(p.y + p.x * 0.41 + time * 0.23),
                  cos(p.x * 0.81 - p.y * 0.37 - time * 0.19));
}

float meditationRidge(float x, float seed) {
    float summit = exp(-pow(abs(x + 0.31 - seed * 0.26) * 3.4, 1.28));
    return summit * 0.44 + cloudNoise(float2(x * 5.2, seed)) * 0.25
        + cloudNoise(float2(x * 17.0, seed + 3.6)) * 0.087;
}

float4 meditationParallax(constant Globe &g, float response) {
    float yaw = response * g.orientation.y;
    float pitch = response * (g.orientation.w - meditationStageOrientation.w);
    return float4(sqrt(1.0 - yaw*yaw), yaw, sqrt(1.0 - pitch*pitch), pitch);
}

float3 meditationStageView(float3 point, constant Globe &g) {
    return orient(orient(point, meditationStageOrientation), meditationParallax(g, 0.22));
}

float3 meditationFigureView(float3 point, constant Globe &g) {
    return orient(meditationSeat, meditationStageOrientation) + orient(point - meditationSeat, g.orientation);
}

float3 meditationArrayView(float3 point, constant Globe &g) {
    return meditationFigureView(orient(point, meditationArrayTilt), g);
}

float2 meditationScreen(float3 view, constant Globe &g) {
    return g.center + float2(view.x, -view.y) * (g.radius * 4.0 / (4.0 - view.z));
}

float3 meditationUnorient(float3 view, float4 rotation) {
    float y = view.y * rotation.z + view.z * rotation.w;
    float z = view.z * rotation.z - view.y * rotation.w;
    return float3(view.x * rotation.x + z * rotation.y, y,
                  z * rotation.x - view.x * rotation.y);
}

float meditationRockOutline(float a) {
    return 1.0 + 0.086 * cos(a * 3.0 + 1.1) + 0.049 * sin(a * 5.0)
        + 0.027 * sin(a * 11.0 - 0.6) + 0.017 * cos(a * 17.0);
}

float meditationRockShade(float2 screen, constant Globe &g) {
    float2 uv = (screen - g.center) / g.radius;
    if (abs(uv.x) > 1.95 || uv.y < -0.25 || uv.y > 1.85) return 0.0;
    float3 seat = orient(meditationSeat, meditationStageOrientation);
    float3 eye = meditationSeat + meditationUnorient(float3(0.0, 0.0, 4.0) - seat, g.orientation);
    float3 ray = meditationUnorient(float3(uv.x, -uv.y, -4.0), g.orientation);
    float shade = 0.0;
    for (uint layer = 0u; layer < 5u; ++layer) {
        float drop = float(layer) / 4.0;
        float t = (-0.512 - 0.29 * drop - eye.y) / (ray.y - 0.0001);
        if (t <= 0.0) continue;
        float2 rock = (eye + ray * t).xz / float2(1.49, 0.66);
        float a = atan2(rock.y, rock.x);
        float edge = meditationRockOutline(a) * (1.0 - 0.33 * drop);
        shade = max(shade, 1.0 - smoothstep(edge - 0.10, edge + 0.035, length(rock)));
    }
    return shade;
}

float meditationGalaxyArm(float radius) {
    return 3.12 * log(0.27 + radius) - 0.70;
}

float3 meditationGalaxyPlane(float2 p, bool lower) {
    float2 face = rotatePlane(float2(p.x, p.y * (lower ? 0.47 : 0.84)), lower ? -0.21 : 0.23);
    return float3(face, p.y * (lower ? 0.60 : 0.45)) * (lower ? 1.0 : 1.22);
}

float2 meditationPlaneLocal(float2 screen, float3 center, float3 x, float3 y, constant Globe &g) {
    float3 n = cross(x, y);
    float3 eye = float3(0.0, 0.0, 4.0);
    float2 uv = (screen - g.center) / g.radius;
    float3 ray = float3(uv.x, -uv.y, -4.0);
    float divisor = dot(n, ray);
    if (abs(divisor) < 0.055) return float2(20.0);
    float t = dot(n, center - eye) / divisor;
    if (t <= 0.0) return float2(20.0);
    float3 hit = eye + ray * t - center;
    return float2(dot(hit, x) / dot(x, x), dot(hit, y) / dot(y, y));
}

float2 meditationGalaxyLocal(float2 screen, float3 center, bool lower, constant Globe &g) {
    float3 x = meditationStageView(meditationGalaxyPlane(float2(1, 0), lower), g);
    float3 y = meditationStageView(meditationGalaxyPlane(float2(0, 1), lower), g);
    return meditationPlaneLocal(screen, meditationStageView(center, g), x, y, g);
}

float3 meditationGalaxyLight(float2 disk, float time, bool lower) {
    float r = length(disk);
    if (r > (lower ? 2.05 : 3.9)) return float3(0.0);
    float spin = (lower ? -0.017 : 0.024) * time;
    float a = atan2(disk.y, disk.x) - spin;
    float2 dust = rotatePlane(disk, -spin);
    float clouds = meditationCloud(dust * 2.4 + float2(2.1, -1.3));
    float ridge = 2.0 * (a - meditationGalaxyArm(r) + clouds * 0.16);
    float lanes = pow(0.5 + 0.5 * cos(ridge), 6.0);
    float seams = meditationCloud(dust * 11.7 + float2(-3.1, 6.4));
    float filaments = pow(0.5 + 0.5 * cos(ridge + 0.48 + (seams - 0.5) * 0.45), 14.0);
    float taper = exp(-r * (lower ? 1.40 : 0.59)) * (1.0 - smoothstep(2.1, 3.9, r));
    float extent = (0.032 + 0.83 * lanes + 0.31 * filaments)
        * (0.28 + 0.72 * smoothstep(0.28, 0.73, clouds * 0.67 + seams * 0.33));
    float3 arms = mix(float3(0.036, 0.18, 0.43), float3(0.24, 0.12, 0.36), smoothstep(0.39, 0.76, clouds));
    float core = exp(-r * r * (lower ? 12.0 : 10.0));
    float glow = exp(-r * r * (lower ? 5.4 : 3.9));
    return arms * taper * extent * (lower ? 1.17 : 1.69)
        + float3(0.078, 0.084, 0.17) * glow
        + float3(0.72, 0.51, 0.27) * core * (lower ? 0.59 : 0.66);
}

float meditationHeadClearance(float2 screen, constant Globe &g) {
    float2 head = meditationScreen(meditationFigureView(float3(0.0, 0.555, -0.009), g), g);
    float2 offset = (screen - head) / g.radius * float2(1.0, 0.82);
    return 0.24 + 0.76 * smoothstep(0.067, 0.186, length(offset));
}

struct MeditationFigurePoint {
    float4 position;
    float4 normal;
};

float3 meditationGold(float heat) {
    return mix(float3(0.93, 0.39, 0.076), float3(1.0, 0.84, 0.45), saturate(heat));
}

vertex Particle meditationFigureVertex(uint id [[vertex_id]],
                                       const device MeditationFigurePoint *mesh [[buffer(0)]],
                                       constant Globe &g [[buffer(1)]]) {
    MeditationFigurePoint sample = mesh[id];
    float3 p = sample.position.xyz;
    float a = sample.position.w, b = sample.normal.w;
    float trace = max(0.0, b - 1.0);
    b = b < 1.0 ? b : a;
    float breath = sin(g.time * 0.50) * smoothstep(-0.29, 0.20, p.y)
        * (1.0 - smoothstep(0.28, 0.39, p.y)) * 0.004;
    float3 view = meditationFigureView(p + sample.normal.xyz * breath, g);
    float3 normal = orient(sample.normal.xyz, g.orientation);
    float facing = dot(normal, normalize(float3(0, 0, 4) - view));
    float visible = smoothstep(-0.078, 0.17, facing);
    float edge = (1.0 - smoothstep(0.15, 0.56, facing)) * visible;
    float key = saturate(dot(normal, normalize(float3(-0.37, 0.76, 0.53))));

    float chest = smoothstep(0.014, 0.096, p.z) * smoothstep(-0.25, -0.16, p.y)
        * (1.0 - smoothstep(0.28, 0.39, p.y));
    float fold = p.x - 0.60 * p.y + 0.21 * p.y * p.y + 0.62 * p.z * p.z;
    float robe = smoothstep(-0.038, 0.036, fold) * (1.0 - smoothstep(0.25, 0.34, fold));
    float seam = exp(-pow((fold - 0.010) / 0.011, 2.0)) * 0.52;
    float pleats = pow(0.5 + 0.5 * cos(fold * 139.0 + sin(p.y * 6.0) * 1.4), 7.0) * robe * 0.48;
    float lap = (1.0 - smoothstep(-0.34, -0.25, p.y)) * smoothstep(0.045, 0.21, p.z);
    float hem = pow(0.5 + 0.5 * cos((p.y + 0.21 * abs(p.x) - 0.22 * p.z) * 90.0), 6.0) * lap * 0.37;

    float detail = (seam + pleats) * chest + hem;
    float sparkle = pow(a, 11.0) * (0.57 + 0.43 * sin(g.time * (0.49 + 0.36 * b) + a * 185.0));
    float strength = visible * (0.21 + key * 0.35 + detail * 0.88 + sparkle * 0.53 + trace * 1.42)
        + edge * (0.42 + 0.57 * key + 0.38 * b);
    float heat = 0.23 + 0.49 * edge + 0.23 * key + detail * 0.43 + sparkle * 0.30 + trace * 0.56;
    float size = (1.37 + 0.73 * pow(b, 5.0) + 0.48 * edge + 0.52 * sparkle) * g.pixelScale;
    float near = smoothstep(0.24, 0.64, g.zoom);
    return {float4(pixelPosition(meditationScreen(view, g), g), 0, 1),
            size * mix(0.87, 1.0, near) * clamp(4.0 / (4.0 - view.z), 0.86, 1.18),
            meditationGold(heat), strength * mix(0.73, 1.0, near) * g.morph.y};
}

fragment float4 meditationSkyFragment(SkyPixel pixel [[stage_in]], constant Globe &g [[buffer(0)]]) {
    float2 p = (pixel.position.xy - float2(g.viewport.x * 0.5, g.viewport.y * 0.52)) / g.viewport.y;
    p -= 0.035 * float2(g.orientation.y, meditationStageOrientation.w - g.orientation.w);
    float3 color = float3(0.014, 0.019, 0.044);
    float veil = exp(-dot(p * float2(0.92, 1.40), p * float2(0.92, 1.40)) * 2.7);
    float2 wind = meditationWind(p * 5.0, g.time);
    if (g.effects.z == 0.0) {
        float horizon = exp(-abs(p.y + 0.123 + wind.y * 0.031) * 7.0);
        float warmth = exp(-pow((p.x + 0.42 + wind.x * 0.13) * 1.64, 2.0)) * horizon;
        color += float3(0.032, 0.033, 0.076) * veil + float3(0.185, 0.085, 0.047) * warmth;
    } else {
        color += veil * (g.effects.z == 1.0 ? float3(0.017, 0.028, 0.071) : float3(0.033, 0.020, 0.061));
        if (g.effects.z == 1.0) {
            float2 disk = meditationGalaxyLocal(pixel.position.xy, meditationGalaxyCenter, false, g);
            float2 lowerDisk = meditationGalaxyLocal(pixel.position.xy, meditationLowerGalaxy, true, g);
            float3 galaxies = meditationGalaxyLight(disk, g.time, false) + meditationGalaxyLight(lowerDisk, g.time, true);
            float2 dust = rotatePlane(p + float2(0.0, 0.06), 0.71);
            float cloud = meditationCloud(dust * 4.2 + wind * 0.51 + float2(2.7, -1.6));
            float curl = dust.y - sin(dust.x * 3.8 + g.time * 0.085) * 0.24 - wind.y * 0.053;
            float filament = meditationCloud(float2(dust.x * 7.3, curl * 34.0) + wind * 0.49);
            float grain = cloudNoise(dust * float2(26.0, 37.0) + wind * 0.74);
            float nebula = exp(-pow(curl * 2.6, 2.0)) * smoothstep(0.16, 0.85, cloud);
            float3 clouds = mix(float3(0.025, 0.088, 0.28), float3(0.29, 0.127, 0.30), cloud)
                * nebula * (0.13 + 0.68 * smoothstep(0.28, 0.75, filament * 0.74 + grain * 0.26));
            float2 focus = ((pixel.position.xy - g.center) / g.radius + float2(0.0, 0.20)) * float2(1.73, 1.20);
            color += (galaxies + clouds * mix(0.62, 1.0, smoothstep(0.24, 0.65, g.zoom)))
                * (1.0 - 0.66 * exp(-dot(focus, focus) * 2.1));
            color = mix(color, float3(0.023, 0.029, 0.064), 0.86 * meditationRockShade(pixel.position.xy, g));
        } else {
            float3 center = meditationArrayView(float3(0.0, 0.075, 0.0), g);
            float3 x = meditationArrayView(float3(1.0, 0.075, 0.0), g) - center;
            float3 y = meditationArrayView(float3(0.0, 1.075, 0.0), g) - center;
            float2 q = meditationPlaneLocal(pixel.position.xy, center, x, y, g);
            float arc = exp(-pow((length(q) - 1.12) * 4.9, 2.0))
                * smoothstep(0.04, 0.52, abs(cross(x, y).z));
            float a = atan2(-q.y, q.x);
            float heat = smoothstep(-0.65, 0.65, cos(a - g.time * 0.056 + sin(a * 2.0) * 0.53));
            color += arc * mix(float3(0.025, 0.059, 0.105), float3(0.103, 0.054, 0.019), heat);
            float curtain = p.y - 0.19 * sin(p.x * 4.4 + g.time * 0.16) - wind.x * 0.08;
            float folds = meditationCloud(float2(p.x * 4.1, curtain * 9.0) + wind * 0.38);
            float haze = exp(-pow(curtain * 3.4, 2.0)) * smoothstep(0.29, 0.73, folds);
            float edges = smoothstep(0.15, 0.59, abs(p.x - 0.04));
            color += haze * edges * mix(float3(0.018, 0.045, 0.071), float3(0.066, 0.028, 0.094), folds);
        }
    }
    float2 glow = (pixel.position.xy - meditationScreen(meditationFigureView(meditationCenter, g), g)) / g.radius;
    color += float3(0.16, 0.064, 0.012) * exp(-dot(glow, glow) * 38.0);
    float2 halo = (pixel.position.xy - meditationScreen(meditationFigureView(float3(0.0, 0.38, 0.0), g), g)) / g.radius;
    color += float3(0.065, 0.024, 0.004) * exp(-dot(halo, halo) * 3.8);
    float3 neutral = float3(0.018, 0.024, 0.041) + float3(0.044, 0.034, 0.067) * exp(-dot(p,p) * 4.0);
    return float4(mix(color, neutral, smoothstep(0.0, 1.0, g.morph.x)), 1.0);
}

float3 meditationPeripheralColor(uint channel) {
    const float3 colors[7] = {
        float3(1.00, 0.38, 0.35), float3(1.00, 0.65, 0.31), float3(1.00, 0.85, 0.48),
        float3(0.39, 0.95, 0.69), float3(0.44, 0.82, 1.00), float3(0.51, 0.55, 1.00),
        float3(0.85, 0.49, 1.00)
    };
    return colors[channel % 7u];
}

struct MeditationDrift {
    float progress;
    float light;
    float angle;
    uint source;
};

// Each quiet window can release several staggered strands from different directions.
MeditationDrift meditationDrift(float time, uint strand) {
    const float window = 18.5;
    uint cycle = uint(time / window);
    uint group = cycle * 47u + 19u;
    uint count = 2u + uint(3.0 * particleRandom(group + 11u));
    if (strand >= count) return {0, 0, 0, 0};

    float localTime = time - float(cycle) * window;
    uint seed = group + strand * 83u;
    float delay = mix(2.0, 3.9, particleRandom(group + 8u))
        + float(strand) * 0.49 + mix(0.0, 1.18, particleRandom(seed + 65u));
    float duration = mix(7.6, 9.4, particleRandom(seed + 12u));
    float progress = saturate((localTime - delay) / duration);
    float light = smoothstep(0.02, 0.29, progress) * (1.0 - smoothstep(0.76, 1.0, progress));
    float angle = tau * particleRandom(group + 35u) + float(strand) * 2.39996
        + (particleRandom(seed + 20u) - 0.5) * 0.91;
    return {progress, light, angle, (cycle + strand * 3u) % 7u};
}

float3 meditationArrayRing(float a, float radius, float depth = 0.0) {
    return float3(cos(a) * radius, 0.075 + sin(a) * radius * 0.966, depth + sin(a + 0.34) * 0.075);
}

float3 meditationHaloFilament(float a, uint lane, float time) {
    float seed = particleRandom(lane * 17u + 19u);
    float phase = tau * particleRandom(lane * 17u + 37u);
    float winding = float(2u + lane % 3u);
    if (lane % 6u == 0u) winding = -winding;
    float twist = winding * a + phase + time * (0.048 + 0.031 * seed);
    float tube = (0.145 + 0.109 * seed) * (0.87 + 0.13 * cos(a * 3.0 - phase));
    if (lane < 6u) {
        float rim = lane < 3u ? 0.0 : tau * 0.5;
        twist = rim + (float(lane % 3u) - 1.0) * 0.38
            + 0.70 * sin(a * 2.0 + phase + time * 0.064);
        tube = lane < 3u ? 0.192 + 0.052 * seed : 0.157 + 0.040 * seed;
    }
    float radius = 1.076 + tube * cos(twist) + 0.039 * sin(2.0 * a + phase);
    float depth = tube * sin(twist) * 1.21 + 0.102 * cos(2.0 * a - phase);
    return meditationArrayRing(a, radius, depth);
}

float3 meditationHaloTint(float angle, float time, float lane) {
    float heat = smoothstep(-0.47, 0.47, cos(angle + sin(angle * 2.0 + lane) * 0.63 - time * 0.040));
    return mix(float3(0.19, 0.66, 1.0), float3(1.0, 0.57, 0.13), heat);
}

Particle meditationHaloParticle(uint id, constant Globe &g) {
    float a = particleRandom(id * 31u + 1u);
    float b = particleRandom(id * 31u + 7u);
    float c = particleRandom(id * 31u + 9u);
    float d = particleRandom(id * 31u + 17u);
    float time = g.time;
    uint lane = id < 22912u ? id % 16u : 16u + id % 20u;
    float laneSeed = particleRandom(lane * 29u + 11u);
    float scatterPhase = id < 22912u ? (float(id / 16u) + a) / 1432.0 : a;
    float angle = tau * fract(scatterPhase + laneSeed + time * (0.017 + laneSeed * 0.018));
    float3 point = meditationHaloFilament(angle, lane, time);
    float knots = pow(0.5 + 0.5 * cos(angle * 3.0 - time * 0.27 + laneSeed * 4.1), 7.0);
    float crest = pow(0.5 + 0.5 * cos(angle * 2.0 + time * 0.118 + float(lane % 3u)), 4.1);
    float convergence = max(pow(0.5 + 0.5 * cos(angle - time * 0.102 + 0.97), 10.5),
                            0.79 * pow(0.5 + 0.5 * cos(angle + time * 0.071 - 2.37), 8.0));
    float strength, size;

    if (id < 32000u) {
        float scatter = id < 22912u ? 0.010 + 0.010 * b*b : 0.016 + 0.031 * b*b;
        point += (float3(b,c,d) - 0.5) * scatter;
        float spark = pow(d, 12.0);
        float filament = id < 22912u ? 1.0 : 0.61;
        strength = (0.23 + 0.29 * knots + 0.22 * crest + 0.44 * convergence + spark * (0.31 + 0.39 * knots))
            * (0.65 + 0.35 * c) * filament;
        size = 1.49 + 2.67 * spark + 0.41 * knots + 0.54 * convergence;
    } else if (id < 37000u) {
        float scatter = 0.055 + 0.18 * a*a;
        point += (float3(b,c,d) - 0.5) * scatter;
        strength = (0.039 + 0.082 * knots + 0.094 * crest + 0.17 * convergence) * (0.23 + 0.77 * d);
        size = 2.25 + 7.22 * pow(c, 3.2);
    } else {
        lane = id % 11u;
        float seed = particleRandom(lane * 19u + 31u);
        float u = fract(a + time * (0.027 + seed * 0.022));
        float anchor = tau * seed + time * (0.064 + 0.012 * float(lane % 3u));
        angle = anchor + (u - 0.22) * (1.16 + seed * 1.19);
        float bow = pow(max(0.0, sin(u * tau * 0.5)), 1.26);
        float2 from = meditationHaloFilament(anchor, lane, time).xy - float2(0.0, 0.075);
        float radius = mix(length(from), 1.28, u) + bow * (0.23 + 0.20 * abs(cos(angle)));
        point = meditationArrayRing(angle, radius, -0.12 - bow * 0.43 + 0.14 * sin(angle + seed * tau));
        point += (float3(b,c,d) - 0.5) * (0.015 + 0.053 * bow);
        float packet = pow(0.5 + 0.5 * cos(u * tau * 2.0 - time * 0.39 + seed * tau), 8.0);
        strength = bow * (0.13 + 0.37 * packet + 0.49 * pow(d, 9.0));
        size = 1.36 + 2.88 * pow(d, 8.0) + 0.42 * packet;
    }

    float3 view = meditationArrayView(point, g);
    float2 screen = meditationScreen(view, g);
    float breath = 0.89 + 0.11 * cos(time * 0.74);
    float front = 0.68 + 0.32 * smoothstep(-0.46, 0.44, view.z);
    float facing = abs(orient(orient(float3(0.0, 0.0, 1.0), meditationArrayTilt), g.orientation).z);
    float near = smoothstep(0.24, 0.64, g.zoom);
    float exposure = mix(0.54, 1.0, near) * mix(mix(0.35, 0.60, near), 1.0, smoothstep(0.08, 0.58, facing));
    return {float4(pixelPosition(screen, g), 0, 1), size * mix(0.88, 1.0, near) * g.pixelScale,
            meditationHaloTint(angle, time, laneSeed), strength * breath * front * exposure * g.morph.y};
}

float3 meditationDriftView(MeditationDrift event, float u, constant Globe &g) {
    float a = event.angle;
    float3 source;
    float3 tangent;
    if (g.effects.z == 2.0) {
        uint lane = 4u + event.source * 3u;
        source = meditationArrayView(meditationHaloFilament(a, lane, g.time), g);
        tangent = normalize(meditationArrayView(meditationHaloFilament(a + 0.004, lane, g.time), g) - source);
    } else {
        float seed = particleRandom(event.source + 151u);
        float radius = 0.83 + 0.31 * seed;
        source = meditationStageView(meditationArrayRing(a, radius, -0.17), g);
        tangent = normalize(meditationStageView(float3(-sin(a), cos(a), 0.16), g));
    }
    float3 end = meditationFigureView(meditationCenter, g);
    float3 stem = normalize(source - end);
    float3 first = source + tangent * 0.58 - stem * 0.14;
    float3 last = end - stem * 0.19 + tangent * 0.37;
    float v = 1.0 - u;
    return source * (v*v*v) + first * (3.0 * v*v * u) + last * (3.0 * v * u*u) + end * (u*u*u);
}

float3 meditationStarColor(float seed) {
    return mix(float3(0.38, 0.57, 1.0), float3(0.86, 0.68, 0.93), seed);
}

float meditationMountainProfile(float x, float layer) {
    float center = -1.80 + layer * 0.96;
    float main = pow(saturate(1.0 - abs(x - center) / (1.28 + layer * 0.13)), 1.14);
    float alternate = pow(saturate(1.0 - abs(x - center - (layer < 2.0 ? 3.35 : -2.20)) / 1.47), 1.37);
    float foothills = meditationRidge(x * 0.73, layer * 2.18);
    return -0.18 + layer * 0.175 + max(main * (0.91 - layer * 0.044), alternate * 0.49)
        + foothills * 0.35;
}

Particle meditationDistanceParticle(uint id, constant Globe &g) {
    float reveal = 1.0 - smoothstep(0.28, 0.73, g.zoom);
    float3 random = float3(particleRandom(id + 97u), particleRandom(id + 42071u), particleRandom(id + 81911u));
    float spark = particleRandom(id + 123791u);
    float time = g.time;
    float scene = g.effects.z;
    float3 p, color;
    float strength, size;
    if (scene == 0.0 && id < 21300u) {
        float layer = float(id % 5u);
        float x = mix(-22.0, 22.0, random.x);
        if (id < 12000u) {
            float series = 0.5 + 0.5 * cos(x * (0.64 + 0.061 * layer) + layer * 2.11);
            float crest = meditationMountainProfile(x * 0.36, layer) * 1.12
                + pow(series, 1.64) * (0.95 + 0.36 * sin(x * 0.26 + layer)) + 0.28 * meditationRidge(x, layer);
            float fall = pow(random.y, 2.35) * (2.0 + layer * 0.20);
            float snow = exp(-fall * 4.2);
            p = float3(x, crest - fall + (random.z - 0.5) * 0.10, -3.5 - layer * 1.10);
            color = mix(float3(0.41, 0.53, 0.86), float3(0.86, 0.58, 0.42), exp(-layer * 0.56));
            strength = (0.10 + snow * (0.22 + 0.24 * spark)) * (1.0 - layer * 0.11);
            size = 1.24 + 0.67 * snow;
        } else {
            float z = mix(-9.0, -0.45, random.y);
            float y = -0.34 - (1.0 - random.y) * 1.9 - 0.008 * x * x;
            float2 wind = meditationWind(float2(x * 0.24, z * 0.86), time);
            float density = meditationCloud(float2(x * 0.43 - time * 0.044, z * 1.13) + wind * 0.34);
            p = float3(x + wind.x * 0.26, y + density * 0.98 + (random.z - 0.5) * 0.88, z);
            color = mix(float3(0.40, 0.49, 0.70), float3(0.78, 0.53, 0.38), 0.58 - 0.22 * tanh(x * 0.15));
            strength = (0.062 + 0.20 * spark) * smoothstep(0.25, 0.74, density);
            size = mix(2.6, 5.6, spark);
        }
    } else if (scene != 0.0 && id < 22800u) {
        uint body = id < 19200u ? id / 6400u : 3u + (id - 19200u) / 1200u;
        const float3 origins[3] = {float3(-10.3, 3.75, -3.1), float3(9.6, 3.4, -3.9), float3(10.1, -5.9, -4.6)};
        const float3 tints[6] = {float3(0.34, 0.70, 0.96), float3(0.90, 0.64, 0.41), float3(0.71, 0.35, 0.56),
                                 float3(0.54, 0.75, 0.86), float3(0.68, 0.55, 0.49), float3(0.49, 0.68, 0.92)};
        const float radii[6] = {1.13, 1.54, 0.95, 0.26, 0.34, 0.23};
        uint system = body < 3u ? body : body - 3u;
        float3 center = origins[system];
        if (scene == 2.0) center.xy = center.xy * float2(-1.0, 1.0) + float2(0.37, -0.27);
        float3 primary = center;
        float radius = radii[body];
        if (body >= 3u) {
            float a = system == 0u ? 3.3 : 2.40 + 0.34 * float(system);
            float e = 0.16 + 0.033 * float(system);
            float mean = time * (system == 2u ? -1.0 : 1.0) * 0.43 / pow(a, 1.5) + float(system) * 2.13 + 0.6;
            float angle = mean + e * sin(mean) + 0.5 * e * e * sin(mean * 2.0);
            float2 orbit = a * float2(cos(angle) - e, sin(angle) * sqrt(1.0 - e * e));
            float2 tilt = rotatePlane(float2(orbit.x, orbit.y * 0.43), system == 0u ? -0.38 : 0.44);
            center += float3(tilt, orbit.y * 0.56);
        }
        bool ringParticle = body == 0u && id >= 3700u;
        if (ringParticle) {
            float r = mix(1.35, 2.20, random.x);
            float angle = random.y * tau + time * 0.21 / pow(r, 1.5);
            float2 ring = float2(cos(angle), sin(angle)) * r;
            float3 offset = float3(rotatePlane(float2(ring.x, ring.y * 0.32), -0.38), ring.y * 0.90);
            p = center + offset;
            float lanes = exp(-pow((r - 1.77) * 15.0, 2.0));
            color = mix(tints[body], float3(0.82, 0.77, 0.64), 0.45 + 0.20 * spark);
            strength = (0.13 + 0.34 * spark) * (1.0 - 0.85 * lanes);
            size = 1.5 + 0.64 * spark;
        } else {
            float y = random.x * 2.0 - 1.0;
            float angle = random.y * tau + time * (body == 1u ? 0.19 : 0.12 - 0.011 * float(body));
            float span = sqrt(max(0.0, 1.0 - y * y));
            float3 normal = float3(rotatePlane(float2(span * cos(angle), y), body == 1u ? -0.27 : 0.13), span * sin(angle));
            float facing = normal.z;
            if (facing < 0.0) return {float4(2, 2, 0, 1), 1, float3(0), 0};
            float relief = cloudNoise(float2(random.y * 8.0, y * 5.0 + float(body)));
            float belt = body == 1u ? 0.52 + 0.48 * sin(y * 28.0 + relief * 1.70) : relief;
            float light = max(0.0, dot(normal, normalize(float3(0.0, 8.0, 0.1) - center)));
            float rim = exp(-facing * 5.5) * (0.20 + 0.80 * light);
            p = center + normal * radius * (1.0 + (relief - 0.5) * (body == 1u ? 0.007 : 0.035));
            color = mix(tints[body] * 0.61, mix(tints[body], float3(1.0, 0.91, 0.79), 0.53), belt);
            strength = (0.16 + 0.40 * belt) * (0.14 + 0.89 * light + 0.31 * rim);
            size = (body < 3u ? 1.47 : 1.10) + 0.64 * pow(spark, 4.0) + 0.25 * rim;
        }
        if (ringParticle || body >= 3u) {
            float2 offset = p.xy * (4.0 - primary.z) / (4.0 - center.z) - primary.xy;
            float surface = radii[system] * radii[system] - dot(offset, offset);
            if (surface > 0.0 && p.z < primary.z + sqrt(max(0.0, surface))) {
                return {float4(2, 2, 0, 1), 1, float3(0), 0};
            }
        }
        // Use the body's center depth for projection so the wide view keeps distant spheres round.
        p.z = center.z;
    } else {
        float depth = mix(-12.0, -4.3, random.z);
        p = float3((random.xy - 0.5) * float2(49.0, 30.0), depth);
        float band = exp(-pow((p.y - 0.18 * p.x + sin(p.x * 0.49)) * 0.32, 2.0));
        float knots = meditationCloud(p.xy * 0.35 + depth * float2(0.30, 0.78));
        float luminous = pow(spark, 13.0);
        if (scene != 0.0 && id < 27600u) {
            float density = smoothstep(0.33, 0.78, knots) * band;
            float2 wind = meditationWind(p.xy * 0.51, time * 0.52);
            p.xy += wind * 0.29;
            color = mix(float3(0.28, 0.49, 0.88), float3(0.68, 0.36, 0.72), knots);
            strength = (0.032 + 0.23 * spark) * density;
            size = mix(1.5, 4.6, luminous);
        } else {
            color = meditationStarColor(random.y);
            strength = (0.068 + 0.60 * luminous) * (0.49 + 0.26 * knots + 0.25 * band);
            size = 1.15 + 2.92 * luminous;
            if (scene == 0.0) strength *= smoothstep(1.1, 5.1, p.y) * 0.52;
        }
    }
    p.y -= meditationStageOrientation.w * 2.2 * (1.0 + p.z * 0.047);
    p = orient(p, meditationParallax(g, 0.068));
    float2 screen = meditationScreen(p, g);
    float2 focus = (screen - g.center) / g.radius * float2(0.86, 1.15);
    strength *= 1.0 - 0.78 * exp(-dot(focus, focus) * 0.75);
    if (scene == 1.0) strength *= 1.0 - 0.96 * meditationRockShade(screen, g);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, size * g.pixelScale), color, strength * reveal * g.morph.y};
}

vertex Particle meditationVertex(uint id [[vertex_id]], constant Globe &g [[buffer(1)]]) {
    if (id >= 118000u) return meditationDistanceParticle(id - 118000u, g);
    if (id >= 76000u) return meditationHaloParticle(id - 76000u, g);

    float a = particleRandom(id * 13u + 1u);
    float b = particleRandom(id * 13u + 3u);
    float c = particleRandom(id * 13u + 5u);
    float d = particleRandom(id * 13u + 9u);
    float time = g.time;
    float scene = g.effects.z;
    float3 point, color;
    float strength, size;
    bool viewSpace = false;
    if (id < 20000u) {
        float angle = a * tau;
        float r = sqrt(b);
        if (scene == 2.0) {
            r = 0.43 + 0.33 * r;
            point = float3(cos(angle) * r, -0.51 - 0.028 * c, sin(angle) * r * 0.76);
            strength = 0.115 + 0.17 * pow(c, 3.0);
            color = mix(float3(0.46, 0.70, 1.0), float3(0.95, 0.69, 0.34), a);
        } else if (scene == 1.0) {
            uint layer = id % 16u;
            bool edgePoints = layer == 0u || layer == 8u;
            bool top = layer < 7u;
            float tier = top ? 0.0 : pow(b, 1.42);
            float edge = meditationRockOutline(angle);
            if (layer == 8u) tier = 0.77 + 0.23 * b;
            if (layer == 0u) r = 0.95 + 0.05 * b;
            float reach = top ? r : (1.0 - 0.33 * tier - 0.051 * tier * cos(angle * 7.0));
            float2 rock = float2(cos(angle) * 1.49, sin(angle) * 0.66) * edge * reach;
            float grain = meditationCloud(rock * 9.0 + floor(tier * 8.0) * 0.67);
            float relief = top ? 0.016 * smoothstep(0.47, 1.08, r) * (grain - 0.58)
                : 0.079 * tier * (sin(angle * 6.0) + 0.38 * cos(angle * 11.0)) + (c - 0.5) * 0.045;
            point = float3(rock.x, -0.506 - tier * 0.30 + relief, rock.y);
            float seam = exp(-abs(fract(tier * 4.4 + rock.x * 0.37 + rock.y * 0.38) - 0.22) * 10.0);
            float rim = top ? smoothstep(0.87, 1.0, r) : exp(-tier * 12.0) * 0.70;
            float sheen = (0.65 + 0.35 * cos(time * 0.32 + angle * 2.0)) * (0.45 + 0.55 * grain);
            color = mix(float3(0.28, 0.35, 0.58), float3(0.68, 0.82, 1.0),
                        0.21 * grain + 0.53 * rim + 0.18 * seam);
            float fractures = pow(smoothstep(0.39, 0.79, grain), 2.6);
            strength = (0.25 + 0.28 * grain + 0.41 * rim * sheen + 0.28 * seam) * (1.0 - 0.47 * tier);
            if (edgePoints) strength += 0.14 + 0.66 * sheen + 0.28 * fractures;
        } else {
            float ridge = 0.48 + 0.6 * meditationCloud(float2(cos(angle), sin(angle)) * 3.2);
            float x = cos(angle) * r * ridge * 1.17;
            float z = sin(angle) * r * 1.14 + r*r * 0.30;
            float rock = cloudNoise(float2(x, z) * 11.0) * 0.092;
            point = float3(x, -0.50 - r*r * (0.44 + 0.43 * max(0.0, z)) - rock, z);
            color = mix(float3(0.22, 0.21, 0.27), float3(0.75, 0.54, 0.40), (1.0 - r) * 0.72 + c * 0.26);
            strength = (0.26 + 0.38 * c) * (0.52 + 0.48 * (1.0 - r));
        }
        size = (scene == 1.0 ? 1.76 : 1.39) + 1.10 * pow(c, 4.0);
    } else if (id < 23400u) {
        uint arm = id % 4u;
        float progress = fract(a + time * (0.045 + b * 0.030));
        float r = mix(0.196, 0.008, pow(progress, 0.85));
        float phase = float(arm) * tau / 4.0 + progress * 5.7 - time * 0.32 + (b - 0.5) * 0.48;
        point = meditationCenter + float3(cos(phase) * r, sin(phase) * r * 0.63,
                                         sin(phase) * r * 0.57 + (c - 0.5) * r * 0.35);
        color = meditationGold(0.44 + 0.52 * progress + 0.17 * d);
        strength = (0.16 + 0.40 * pow(d, 3.3)) * smoothstep(0.0, 0.18, progress)
                 * (1.0 - smoothstep(0.93, 1.0, progress));
        size = 1.11 + 1.66 * pow(c, 4.0);
    } else if (id < 25200u) {
        MeditationDrift event = meditationDrift(time, id % 4u);
        if (event.light <= 0.0) return {float4(2, 2, 0, 1), 1, float3(0), 0};
        float lag = mix(0.025, 0.26, pow(a, 1.75));
        float u = saturate(event.progress - lag);
        float emergence = smoothstep(lag, lag + 0.13, event.progress);
        float spread = mix(0.067, 0.008, u) * (scene == 2.0 ? 1.24 : 1.0);
        point = meditationDriftView(event, u, g) + (float3(b, c, d) - 0.5) * spread;
        viewSpace = true;
        float glint = pow(c, 7.0);
        float spectral = (1.0 - smoothstep(0.06, 0.68, u)) * 0.19;
        color = mix(meditationGold(0.41 + 0.57 * glint), meditationPeripheralColor(event.source), spectral);
        strength = event.light * emergence * (0.19 + 0.71 * glint);
        size = 1.23 + 2.27 * pow(d, 7.0);
    } else if (id >= 32400u && id < 33600u && scene == 2.0) {
        uint glyph = (id - 32400u) / 100u;
        uint marker = (id - 32400u) % 100u;
        float phase = float(glyph) * tau / 12.0 + 0.13 - time * 0.023;
        float u = float(marker % 50u) / 50.0;
        float theta = u * tau;
        float scale = 0.049;
        float2 symbol = float2(cos(theta), sin(theta)) * scale;
        if (marker >= 50u) {
            float sides = 3.0 + float(glyph % 4u);
            float edge = floor(u * sides);
            float a0 = edge * tau / sides + tau * 0.25;
            float a1 = a0 + tau / sides;
            symbol = mix(float2(cos(a0), sin(a0)), float2(cos(a1), sin(a1)), fract(u * sides)) * scale * 0.71;
            if (glyph % 3u == 0u) symbol.x *= 0.55;
        }
        symbol = rotatePlane(symbol, phase - tau * 0.25);
        point = meditationArrayView(meditationArrayRing(phase, 1.296, 0.032) + float3(symbol, 0.0), g);
        viewSpace = true;
        color = meditationHaloTint(phase, time, 0.24);
        float reveal = 0.50 + 0.50 * cos(time * 0.31 + float(glyph) * 1.73);
        strength = (0.095 + reveal * 0.25) * (marker < 50u ? 0.54 : 0.88);
        size = 1.54;
    } else if (id < 33600u) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    } else if (scene == 0.0 && id < 56000u) {
        float layer = float(id % 4u);
        float x = mix(-4.8, 4.8, a);
        float z = -1.37 - layer * 0.88 - b * 0.27;
        float crest = meditationMountainProfile(x, layer);
        float fall = pow(b, 2.08) * (0.76 + layer * 0.11);
        float fluting = (sin(x * (9.4 + layer) + fall * 12.0) + sin(x * 20.0 - fall * 15.0)) * 0.025;
        point = float3(x, crest - fall + fluting + (c - 0.5) * 0.027, z);
        float rim = exp(-fall * 7.5);
        float ridgeLight = 0.60 + 0.40 * sin(x * 4.5 - fall * 8.0 + layer * 2.7);
        float passingLight = 0.78 + 0.22 * sin(x * 1.87 + layer * 0.91 - time * 0.32);
        color = mix(float3(0.46, 0.55, 0.74), float3(0.98, 0.66, 0.40),
                    (1.0 - layer * 0.21) * (0.32 + 0.52 * ridgeLight));
        strength = (0.082 + 0.54 * rim * (0.68 + 0.32 * d)) * (1.0 - layer * 0.103) * passingLight;
        size = 1.47 + 1.16 * pow(c, 4.0) + rim * 0.55;
    } else if (scene == 0.0) {
        float x = mix(-4.7, 4.7, a);
        float z = mix(-5.0, 1.53, b);
        float near = smoothstep(-5.0, 1.53, z);
        float2 wind = meditationWind(float2(x * 0.82, z * 1.37), time);
        x += wind.x * mix(0.11, 0.37, near);
        z += wind.y * 0.16;
        float2 patch = float2(x * 1.07 - time * mix(0.065, 0.164, near), z * 1.54 + time * 0.038);
        float cloud = meditationCloud(patch + 0.39 * wind);
        float shelf = 0.117 * sin(z * 2.4 + x * 1.34 - time * 0.31)
            + 0.062 * sin(z * 5.4 - x * 1.62 + time * 0.22);
        float y = -0.65 - 0.086 * max(0.0, z) + cloud * 0.47 + shelf + (c - 0.5) * 0.19;
        point = float3(x, y, z);
        float bank = smoothstep(0.31, 0.65, cloud);
        float warmth = 0.28 + 0.58 * exp(-abs(x + 1.52 + wind.x * 0.62) * 0.64);
        color = mix(float3(0.66, 0.67, 0.86), float3(1.0, 0.73, 0.52), warmth);
        strength = (0.068 + 0.38 * pow(d, 2.0)) * bank;
        size = 3.0 + 5.2 * pow(d, 2.5);
    } else if (scene == 1.0 && id >= 41600u && id < 51600u) {
        bool lower = id % 5u == 0u;
        float r = 0.026 + (lower ? 1.87 : 3.58) * pow(a, 1.55);
        float arm = id % 2u == 0u ? 0.0 : tau * 0.50;
        float turn = time * (lower ? -0.017 : 0.024);
        float angle = arm + meditationGalaxyArm(r) + (b - 0.5) * (0.29 + r * 0.19) + turn;
        if (id % 7u == 0u) angle = b * tau + turn;
        if (id % 23u <= 1u) {
            r = 0.36 * pow(a, 1.18);
            angle = b * tau + turn;
        }
        float2 disk = float2(cos(angle) * r, sin(angle) * r);
        float2 stars = rotatePlane(disk, -turn);
        float knots = meditationCloud(stars * 4.3 + float2(2.34, -0.66));
        float lanes = smoothstep(0.29, 0.71, meditationCloud(stars * 2.8 + float2(-4.82, 2.44)));
        float core = exp(-r * 3.8);
        point = (lower ? meditationLowerGalaxy : meditationGalaxyCenter) + meditationGalaxyPlane(disk, lower)
            + (float3(c,b,d) - 0.5) * (0.039 + r * 0.051);
        float3 arms = mix(float3(0.35, 0.73, 1.0), float3(0.81, 0.56, 0.98), knots);
        color = mix(arms, float3(1.0, 0.83, 0.62), core * 0.91);
        float taper = exp(-r * (lower ? 0.90 : 0.47));
        strength = (0.11 + knots * 0.30 + 0.43 * pow(d, 5.5) + 0.17 * core) * taper * (0.51 + 0.49 * lanes);
        size = 1.17 + 2.11 * pow(d, 6.0) + 0.69 * core;
    } else if (scene == 1.0 && id >= 51600u && id < 58000u) {
        const float3 groups[6] = {
            float3(2.93, 1.14, -3.24), float3(1.74, 1.99, -4.53), float3(3.44, 0.61, -4.71),
            float3(-3.24, -0.66, -3.88), float3(-3.33, 1.97, -3.82), float3(2.17, -0.66, -3.05)
        };
        uint group = id % 6u;
        float angle = b * tau + time * (0.012 + float(group) * 0.003);
        float r = 0.029 + pow(a, 1.65) * (0.16 + float(group % 3u) * 0.14);
        float2 disc = rotatePlane(float2(cos(angle), sin(angle) * (0.33 + 0.39 * c)) * r, float(group) * 1.18);
        float stragglers = id % 8u == 0u ? 1.8 : 1.0;
        float phase = time * 0.17 + float(group) * 2.4;
        point = groups[group] + float3(disc * stragglers + float2(sin(phase), cos(phase)) * 0.077,
                                       (c - 0.5) * 0.31);
        color = mix(meditationStarColor(c), float3(0.88, 0.81, 0.98), 0.34);
        strength = (0.095 + 0.38 * pow(d, 5.0)) * (1.0 - a * 0.77) * (0.62 + 0.38 * c);
        size = 1.01 + 2.23 * pow(d, 8.0);
    } else if (scene == 1.0 && id >= 58000u) {
        const float3 banks[3] = {float3(-2.77, -0.83, -3.2), float3(2.15, 0.92, -3.36),
                                 float3(2.14, -1.21, -2.77)};
        uint bank = id % 3u;
        float turn = b * tau;
        float r = sqrt(a);
        float2 veil = float2(cos(turn) * (bank == 1u ? 1.89 : 1.34), sin(turn) * 0.54) * r;
        veil.y += 0.31 * sin(veil.x * 1.9 + float(bank) * 2.6);
        veil = rotatePlane(veil, bank == 1u ? -0.39 : 0.51);
        point = banks[bank] + float3(veil.x, veil.y, (c - 0.5) * 1.61 + veil.x * 0.41);
        if (id % 4u == 0u) {
            float x = mix(-5.74, 5.62, a);
            float y = 0.16 + x * 0.29 + 0.41 * sin(x * 1.33) + (b - 0.5) * 1.53;
            point = float3(x, y, mix(-5.3, -3.18, c));
        }
        float2 wind = meditationWind(point.xy + point.z * float2(0.52, 0.71), time);
        point.xy += wind * float2(0.29, 0.21);
        float knots = meditationCloud(point.xy * 1.29 + float2(point.z * 0.33, point.z * 0.76)
                                      + wind * 0.48 - float2(time * 0.048, time * 0.023));
        float wisps = meditationCloud(point.xy * float2(2.1, 3.8) - point.z * 0.63 + wind * 0.47);
        float opacity = smoothstep(0.33, 0.79, knots) * (0.31 + 0.69 * wisps) * (1.0 - smoothstep(0.58, 1.0, r));
        color = mix(float3(0.29, 0.51, 0.97), float3(0.73, 0.37, 0.71), smoothstep(0.22, 0.82, wisps));
        float sparkle = pow(d, 6.4);
        strength = (0.043 + 0.30 * pow(d, 3.1) + 0.32 * sparkle) * opacity;
        size = 1.58 + 4.33 * pow(d, 3.2);
    } else if (id >= 58000u || (scene == 2.0 && id % 4u == 0u)) {
        float side = id % 2u == 0u ? -1.0 : 1.0;
        float x = side * mix(0.49, 4.12, a);
        float z = mix(-4.8, -1.82, c);
        float ribbon = float(id % 3u);
        float phase = time * (0.22 + ribbon * 0.037) + side * 1.57 + ribbon * 2.07;
        float y = -0.12 + ribbon * 0.54 + sin(x * (1.19 + 0.16 * ribbon) - phase) * 0.48
            + (b - 0.5) * (0.58 + 0.41 * ribbon);
        float2 wind = meditationWind(float2(x + z * 0.62, y + ribbon), time);
        float density = meditationCloud(float2(x * 1.12 - time * 0.063, y * 1.95 + z * 0.29) + wind * 0.55);
        float vapor = smoothstep(0.30, 0.74, density) * (1.0 - abs(b - 0.5) * 1.87);
        point = float3(x + wind.x * 0.22, y + wind.y * 0.19, z);
        float tint = 0.5 + 0.5 * sin(phase * 0.49 + x * 0.79 + density * 2.5);
        color = mix(float3(0.28, 0.63, 0.92), float3(0.73, 0.42, 0.90), tint);
        strength = (0.024 + 0.22 * d * d) * vapor * (0.64 + 0.36 * tint);
        size = 3.03 + 7.56 * pow(d, 2.45);
    } else if (scene == 1.0) {
        float depth = pow(c, 0.69);
        point = float3(mix(-7.35, 7.35, a), mix(-4.21, 4.21, b), mix(-7.4, -0.73, depth));
        float field = meditationCloud(point.xy * 0.38 + float2(point.z * 0.37, -point.z * 0.23));
        float extinction = smoothstep(0.19, 0.60, field);
        float glint = pow(d, 18.0) * mix(0.48, 1.0, depth);
        color = mix(float3(0.57, 0.67, 0.93), float3(0.96, 0.86, 0.81), a);
        float glimmer = 0.5 + 0.5 * cos(time * (0.27 + b * 0.24) + a * 73.0);
        float flicker = d > 0.94 ? 0.72 + 0.28 * glimmer : 1.0;
        strength = (0.059 + 0.62 * glint) * (0.58 + 0.42 * extinction) * flicker;
        size = 1.08 + 4.03 * glint;
    } else {
        point = float3(mix(-5.8, 5.8, a), mix(-3.3, 3.3, b), mix(-5.8, -0.85, c));
        float glint = pow(d, 13.0);
        color = meditationStarColor(b);
        strength = (0.058 + 0.49 * glint) * (0.83 + 0.17 * sin(time * (0.26 + d*0.19) + b * 73.0));
        size = 1.10 + 3.70 * glint;
    }
    float3 view = point;
    if (!viewSpace) {
        view = id < 23400u ? meditationFigureView(point, g) : meditationStageView(point, g);
    }
    if (view.z >= 3.85) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float2 screen = meditationScreen(view, g);
    if (id >= 23400u && id < 25200u) strength *= meditationHeadClearance(screen, g);
    if (id >= 33600u) {
        float2 focus = ((screen - g.center) / g.radius + float2(0.0, 0.12)) * float2(1.82, 1.12);
        strength *= 1.0 - 0.58 * exp(-dot(focus, focus) * 2.8);
        strength *= mix(scene == 0.0 ? 0.46 : 0.58, 1.0, smoothstep(0.24, 0.65, g.zoom));
        if (scene == 1.0) strength *= 1.0 - 0.96 * meditationRockShade(screen, g);
    }
    size *= clamp(4.0 / (4.0 - view.z), 0.70, 1.36) * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), max(size, 1.0), color, strength * g.morph.y};
}

float3 meditationTrailView(float u, MeditationDrift event, constant Globe &g) {
    float tail = g.effects.z == 2.0 ? 0.30 : 0.37;
    return meditationDriftView(event, saturate(event.progress - (1.0 - u) * tail), g);
}

vertex OrbitPixel meditationTrailVertex(uint vertexID [[vertex_id]], uint channel [[instance_id]],
                                         constant Globe &g [[buffer(1)]]) {
    MeditationDrift event = meditationDrift(g.time, channel);
    if (event.light <= 0.0) return {float4(2, 2, 0, 1), 0, 0, float3(0), 0, 0};
    float u = float(vertexID / 2u) / 120.0;
    float across = vertexID % 2u == 0u ? -1.0 : 1.0;
    float2 screen = meditationScreen(meditationTrailView(u, event, g), g);
    float2 before = meditationScreen(meditationTrailView(u - 0.001, event, g), g);
    float2 next = meditationScreen(meditationTrailView(u + 0.001, event, g), g);
    float2 direction = next - before;
    float2 normal = float2(-direction.y, direction.x) / max(0.001, length(direction));
    float gate = smoothstep(0.02, 0.63, u) * (1.0 - smoothstep(0.82, 1.0, u));
    float width = 2.08 + 1.20 * u;
    float light = event.light * gate * (g.effects.z == 2.0 ? 0.51 : 0.72) * meditationHeadClearance(screen, g);
    screen += normal * across * width * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), across, u, meditationGold(0.66 + u * 0.17), light * g.morph.y, 0};
}

fragment float4 meditationTrailFragment(OrbitPixel arc [[stage_in]]) {
    float x = abs(arc.across);
    float glow = exp(-x*x*3.7) * (1.0 - smoothstep(0.68, 1.0, x));
    float core = 1.0 - smoothstep(0.02, 0.33, x);
    return float4(arc.color * arc.strength * (glow * 0.58 + core * 0.56), 0.0);
}
"""
