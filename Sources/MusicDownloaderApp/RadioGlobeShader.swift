let radioGlobeShader = """
#include <metal_stdlib>
using namespace metal;

struct Globe {
    float2 viewport;
    float2 center;
    float4 orientation;
    float radius;
    float time;
    float pixelScale;
    float zoom;
    float4 pointer;
    float4 wake;
    float4 low;
    float4 middle;
    float4 high;
    float4 effects;
    float4 morph;
    float4 pulseAges[2];
    float4 pulseStrengths[2];
    float4 lunarOrbit;
    float4 lunarGeometry;
    float4 lunarPulseAges;
    float4 lunarPulseStrengths;
};

struct SkyPixel { float4 position [[position]]; };
struct Particle {
    float4 position [[position]];
    float size [[point_size]];
    float3 color;
    float strength;
};
struct OrbitPixel {
    float4 position [[position]];
    float across;
    float along;
    float3 color;
    float strength;
    float comet;
};
struct LensedStarPixel {
    float4 position [[position]];
    float2 uv;
    float3 color;
    float strength;
};
struct AuroraPixel {
    float4 position [[position]];
    float3 view;
    float angle;
    float height;
    float layer;
};

constant float tau = 6.2831853;
constant float galaxyMode = 1.0;
constant float orbitMode = 2.0;
constant float blackHoleMode = 3.0;
constant float galaxyTilt = 0.64;
constant float galaxyDistance = 5.0;
constant float galaxyRoll = -0.27;
constant float blackHoleShadow = 0.397;
constant float blackHoleLensRadius = 0.59;
constant float blackHoleTilt = -0.14;
constant float blackHoleToward = 0.99015;
constant float blackHoleDistance = 5.5;
constant float blackHoleRoll = -0.18;
constant uint blackHoleCaptureCount = 98u;
constant uint blackHoleStarCount = 850u;

vertex SkyPixel skyVertex(uint id [[vertex_id]]) {
    const float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    return {float4(corners[id], 0, 1)};
}

float hash2(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float cloudNoise(float2 p) {
    float2 tile = floor(p), uv = fract(p);
    uv = uv * uv * (3.0 - 2.0 * uv);
    return mix(mix(hash2(tile), hash2(tile + float2(1, 0)), uv.x),
               mix(hash2(tile + float2(0, 1)), hash2(tile + float2(1, 1)), uv.x), uv.y);
}

float2 rotatePlane(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c*p.x - s*p.y, s*p.x + c*p.y);
}

float3 orient(float3 point, float4 rotation) {
    float x = point.x * rotation.x - point.z * rotation.y;
    float z = point.z * rotation.x + point.x * rotation.y;
    return float3(x, point.y * rotation.z - z * rotation.w, point.y * rotation.w + z * rotation.z);
}

float2 earthProjection(float3 view, constant Globe &g) {
    return g.center + float2(view.x, -view.y) * (g.radius * 3.873 / (4.0 - view.z));
}

float3 earthOrbitInView(float2 plane, float tilt, float roll, constant Globe &g) {
    float2 inclined = rotatePlane(float2(plane.x, plane.y * tilt), roll);
    float3 point = float3(inclined.x, -inclined.y, plane.y * sqrt(1.0 - tilt * tilt));
    return orient(point, g.orientation);
}

float earthOrbitVisibility(float3 view, float2 screen, constant Globe &g) {
    float beyondLimb = smoothstep(0.989, 1.016, length(screen - g.center) / g.radius);
    float inFront = smoothstep(-0.08, 0.06, view.z);
    return mix(beyondLimb * 0.50, 1.0, inFront);
}

float3 lunarOrbitPosition(float2 anomaly, constant Globe &g) {
    float e = g.lunarGeometry.y;
    float x = g.lunarGeometry.z * (anomaly.x - e);
    float z = g.lunarGeometry.z * sqrt(1.0 - e * e) * anomaly.y;
    float inclination = g.lunarGeometry.w;
    return float3(x, -z * sin(inclination), z * cos(inclination));
}

float visibilityPastEarth(float3 view) {
    const float3 eye = float3(0.0, 0.0, 4.0);
    float3 ray = view - eye;
    float closest = saturate(-dot(eye, ray) / dot(ray, ray));
    return smoothstep(0.985, 1.016, length(eye + closest * ray));
}

float3 lunarGlass(float2 screen, constant Globe &g) {
    float4 rotation = float4(g.lunarOrbit.xy, g.orientation.zw);
    float3 center = orient(lunarOrbitPosition(g.lunarOrbit.zw, g), rotation);
    float radius = g.lunarGeometry.x;
    float nearScale = g.radius * 3.873 / (4.0 - center.z);
    float2 local = (screen - earthProjection(center, g)) / (radius * nearScale);
    float radial = length(local);
    if (radial >= 1.12) return float3(0.0);
    float depth = sqrt(saturate(1.0 - radial * radial));
    float3 normal = float3(local.x, -local.y, depth);
    float key = saturate(dot(normal, float3(-0.52, 0.60, 0.60)));
    float fineRim = exp(-abs(radial - 0.987) * 29.0);
    float inside = 1.0 - smoothstep(0.96, 1.01, radial);
    float visibility = visibilityPastEarth(center + radius * normal);
    return visibility * (float3(0.026, 0.062, 0.069) * inside * (0.21 + key * 0.79)
                       + float3(0.13, 0.32, 0.33) * fineRim * (0.08 + key * 0.29));
}

float galaxyBarAngle(float time) {
    return 0.28 + time * 0.090;
}

float galaxyArmAngle(float radius, float barAngle) {
    return barAngle + 1.47 * log(1.0 + max(radius - 0.36, 0.0) / 0.235);
}

float3 galaxyGlow(float2 p, constant Globe &g) {
    float2 tilted = rotatePlane(p, -galaxyRoll);
    float toward = sqrt(1.0 - galaxyTilt * galaxyTilt);
    float3 normal = orient(float3(0.0, toward, -galaxyTilt), g.orientation);
    float3 eye = float3(0.0, 0.0, galaxyDistance);
    float3 ray = float3(tilted.x, -tilted.y, -galaxyDistance);
    float incidence = dot(ray, normal);
    if (abs(incidence) < 0.001 || abs(normal.z) < 0.015) return float3(0.0);
    float hit = -dot(eye, normal) / incidence;
    if (hit <= 0.0) return float3(0.0);
    float3 position = eye + hit * ray;
    float2 disk = float2(dot(position, orient(float3(1, 0, 0), g.orientation)),
                         dot(position, orient(float3(0, galaxyTilt, toward), g.orientation)));
    float radius = length(disk);
    if (radius > 1.72) return float3(0.0);

    float barAngle = galaxyBarAngle(g.time);
    float2 bar = rotatePlane(disk, -barAngle);
    float core = exp(-dot(disk, disk) * 50.0);
    float barLight = exp(-bar.x*bar.x * 9.0 - bar.y*bar.y * 77.0);
    float phase = 2.0 * (atan2(disk.y, disk.x) - galaxyArmAngle(radius, barAngle));
    float arm = pow(0.5 + 0.5 * cos(phase), 4.1);
    float spur = pow(0.5 - 0.5 * cos(phase + 0.68), 13.0) * 0.18;
    float dustLane = pow(0.5 + 0.5 * cos(phase - 0.53), 22.0);
    float cloud = cloudNoise(disk * 5.4) * 0.72 + cloudNoise(disk * 15.0) * 0.28;
    float edge = (1.0 - smoothstep(1.24, 1.71, radius)) * exp(-radius * 0.72);
    float gas = edge * smoothstep(0.25, 0.55, radius)
        * (arm + spur) * (0.31 + cloud * 0.76) * (1.0 - dustLane * 0.73);
    float3 coldGas = mix(float3(0.18, 0.34, 0.61), float3(0.53, 0.25, 0.42),
                        smoothstep(0.42, 0.85, cloud));
    float3 glow = coldGas * gas * 0.87
        + edge * float3(0.033, 0.040, 0.071)
        + float3(0.63, 0.35, 0.17) * (core * 0.56 + barLight * 0.21);
    return glow * smoothstep(0.015, 0.20, abs(normal.z));
}

float blackHoleDiskVisibility(float radius, float depth) {
    float silhouette = smoothstep(blackHoleShadow - 0.006, blackHoleShadow + 0.006, radius);
    return max(silhouette, smoothstep(0.35, 0.57, depth));
}

float blackHoleAngularSpeed(float radius) {
    return 0.36 / pow(max(radius, 0.45), 1.36);
}

float blackHoleGasPhase(float radius, float time) {
    float bulkSpeed = blackHoleAngularSpeed(0.82);
    // Bound the radial shear so fine texture cannot wind below a pixel as uptime grows.
    float shear = 1.45 * sin(time * 0.41) + 0.65 * sin(time * 0.17);
    return fmod(time * bulkSpeed, tau) + (blackHoleAngularSpeed(radius) - bulkSpeed) * shear;
}

float blackHoleImageRadius(float source, float lensRadius, bool secondary) {
    float split = 0.5 * sqrt(source * source + 4.0 * lensRadius * lensRadius);
    return secondary ? split - source * 0.5 : split + source * 0.5;
}

float blackHoleGasDensity(float radius, float angle, float time) {
    angle -= blackHoleGasPhase(radius, time);
    float2 flow = float2(cos(angle), sin(angle));
    float clouds = cloudNoise(flow * 3.6 + radius * float2(5.2, -2.5));
    float ripples = sin(radius * 17.0 + 2.3 * clouds + sin(angle * 2.0 + radius * 4.2));
    return 0.80 + 0.24 * clouds + 0.12 * ripples;
}

float3 blackHoleRadiance(float heat) {
    return mix(float3(0.29, 0.093, 0.025), float3(5.0, 3.64, 2.11), heat * heat);
}

float3 blackHoleColor(float2 p, float3 background, constant Globe &g) {
    float radius = length(p);
    float edge = smoothstep(blackHoleShadow - 0.004, blackHoleShadow + 0.005, radius);
    float2 diskScreen = rotatePlane(p, -blackHoleRoll);
    float bend = blackHoleLensRadius * blackHoleLensRadius / max(radius * radius, 0.14);
    float2 nebula = diskScreen * (1.0 - bend) * float2(0.82, 1.32) + float2(0.31, -0.30);
    float cloud = cloudNoise(nebula * 2.2 + float2(g.time * 0.009, 0.3));
    float veil = exp(-dot(nebula, nebula) * 0.75) * smoothstep(0.24, 0.84, cloud);
    float3 sky = background * float3(0.33, 0.34, 0.38) + veil * float3(0.022, 0.044, 0.050);
    float3 color = mix(float3(0.009, 0.006, 0.004), sky, edge);
    if (radius > 2.05) return color;

    float3 normal = orient(float3(0, blackHoleToward, -blackHoleTilt), g.orientation);
    float2 radial = diskScreen / max(radius, 0.001);
    float across = length(normal.xy);
    float nearSide = -dot(radial, float2(normal.x, -normal.y)) / max(across, 0.001);
    nearSide *= 2.0 * smoothstep(-0.08, 0.08, normal.z) - 1.0;
    float farSide = saturate(-nearSide);
    float frontSide = saturate(nearSide);
    float beaming = 0.90 - 0.18 * radial.x;
    float arcRadius = blackHoleShadow + 0.035 + 0.031 * farSide + 0.019 * frontSide;
    float offset = radius - arcRadius;
    float width = mix(0.032, 0.061, smoothstep(-0.012, 0.043, offset)) + farSide * 0.006;
    float profile = offset / width;
    float ring = exp(-profile * profile);
    float angle = atan2(radial.y, radial.x);
    float gas = blackHoleGasDensity(0.62 + offset * 2.7, angle, g.time);
    float flow = angle - g.time * 0.54;
    float fold = offset + 0.005 * sin(flow * 4.0 + 1.2 * cos(flow * 3.0)) + 0.024 * (gas - 0.93);
    float crest = (fold + 0.008) / 0.013;
    float seam = (fold - 0.013) / 0.008;
    float shoulder = (fold - 0.030) / 0.016;
    float texture = cloudNoise(14.0 * float2(cos(flow), sin(flow)) + offset * float2(127.0, -190.0));
    float layers = ring * (1.0 - 0.23 * exp(-seam * seam))
        + (0.33 + 0.31 * texture) * exp(-crest * crest) + 0.19 * exp(-shoulder * shoulder);
    float farGlow = exp(-abs(offset) * 10.5) * (0.08 + 0.058 * farSide);
    float rimOffset = radius - blackHoleShadow - 0.012;
    float rim = exp(-abs(rimOffset) * 53.0) * (0.34 + 0.19 * gas);
    float glow = (layers * gas * (0.33 + 0.31 * farSide + 0.19 * frontSide) + rim)
        * mix(0.52, 1.0, across) * beaming;
    color += edge * (blackHoleRadiance(0.92 + 0.075 * farSide) * glow
                    + blackHoleRadiance(0.26) * farGlow);

    // Integrate the foreground gas through a thin slab so it partially absorbs the light behind it.
    float3 eye = float3(0, 0, blackHoleDistance);
    float3 ray = normalize(float3(diskScreen.x, -diskScreen.y, -blackHoleDistance));
    float closest = -dot(eye, ray);
    const float outerRadius = 1.84;
    float chord = closest * closest - dot(eye, eye) + outerRadius * outerRadius;
    if (chord <= 0.0) return 1.0 - exp(-color);

    float altitude = dot(eye, normal);
    float incidence = dot(ray, normal);
    float slope = copysign(max(abs(incidence), 0.0001), incidence);
    float2 slab = (float2(-0.105, 0.105) - altitude) / slope;
    float entry = max(closest - sqrt(chord), min(slab.x, slab.y));
    float exit = min(closest + sqrt(chord), max(slab.x, slab.y));
    if (entry >= exit) return 1.0 - exp(-color);

    float3 diskX = orient(float3(1, 0, 0), g.orientation);
    float3 diskY = orient(float3(0, blackHoleTilt, blackHoleToward), g.orientation);
    const int samples = 12;
    float stepSize = (exit - entry) / float(samples);
    float transmittance = 1.0;
    float3 emission = float3(0.0);
    for (int i = 0; i < samples; ++i) {
        float3 position = eye + ray * (entry + (float(i) + 0.5) * stepSize);
        float2 disk = float2(dot(position, diskX), dot(position, diskY));
        float r = length(disk);
        float height = dot(position, normal);
        float volume = 1.0 - smoothstep(0.036, 0.104, abs(height));
        float envelope = smoothstep(0.42, 0.59, r) * (1.0 - smoothstep(0.77, outerRadius, r));
        float visible = blackHoleDiskVisibility(radius, position.z);
        float density = volume * envelope * visible;
        if (density < 0.001) continue;
        float azimuth = atan2(disk.y, disk.x);
        float eddies = blackHoleGasDensity(r, azimuth, g.time);
        float skinHeight = 0.054 + 0.022 * sin(azimuth * 4.0 - g.time * 0.83 + r * 4.0) + 0.032 * (eddies - 0.92);
        float skinOffset = (height - skinHeight) / 0.031;
        float hotSkin = exp(-skinOffset * skinOffset);
        float heat = (1.0 - smoothstep(0.53, 1.46, r)) * (0.30 + 0.64 * hotSkin);
        float opacity = 1.0 - exp(-density * eddies * stepSize * 3.0);
        emission += transmittance * opacity * blackHoleRadiance(heat) * beaming;
        transmittance *= 1.0 - opacity;
    }
    float surfaceHit = (0.045 - altitude) / slope;
    if (surfaceHit >= entry && surfaceHit <= exit && abs(incidence) > 0.012) {
        float3 position = eye + ray * surfaceHit;
        float2 disk = float2(dot(position, diskX), dot(position, diskY));
        float r = length(disk);
        float azimuth = atan2(disk.y, disk.x) - blackHoleGasPhase(r, g.time);
        float shear = r + 0.023 * sin(azimuth * 3.0 + r * 6.0) + 0.014 * sin(azimuth * 7.0 - r * 4.0);
        float inner = (shear - 0.58) / 0.034;
        float outer = (shear - 0.77) / 0.023;
        float hotStreams = exp(-inner * inner) * 0.65 + exp(-outer * outer) * 0.27;
        float visible = blackHoleDiskVisibility(radius, position.z) * smoothstep(0.012, 0.11, abs(incidence));
        float knots = cloudNoise(12.0 * float2(cos(azimuth), sin(azimuth)) + r * float2(37.0, 23.0));
        float nearLight = 0.23 + 0.77 * smoothstep(-0.57, 0.23, position.z);
        emission += visible * nearLight * hotStreams * blackHoleRadiance(0.79) * beaming * (0.44 + 0.66 * knots);
    }
    return 1.0 - exp(-(color * transmittance + emission));
}

float4 skyColor(float2 screen, constant Globe &g) {
    float2 p = (screen - g.center) / g.radius;
    float distance = length(p);
    float light = clamp(dot(p / max(distance, 0.001), normalize(float2(-0.72, -0.69))), 0.0, 1.0);
    float2 q = float2(0.72*p.x - 0.64*p.y, 0.64*p.x + 0.72*p.y);
    float silk = exp(-pow((q.y + 0.18 + 0.20*sin(q.x*1.35)) * 2.9, 2.0)) * exp(-q.x*q.x*0.29);
    float noise = 0.58*cloudNoise(q*2.1 + float2(g.time*0.012, 0.5)) + 0.30*cloudNoise(q*5.6);
    float3 color = float3(0.018, 0.026, 0.048);
    color += silk * (0.45 + noise) * float3(0.038, 0.073, 0.112);
    color += exp(-dot(p-float2(0.40, 0.57),p-float2(0.40, 0.57))*0.85) * float3(0.044, 0.027, 0.077);

    if (g.effects.x == orbitMode) {
        float halo = exp(-dot(p, p) * 0.37);
        float core = exp(-distance * 8.0);
        return float4(float3(0.023, 0.027, 0.038) * (0.58 + 0.42 * halo)
                      + float3(0.065, 0.045, 0.028) * (core + halo * 0.15), 1.0);
    }
    if (g.effects.x == galaxyMode) {
        return float4(color * 0.68 + galaxyGlow(p, g), 1.0);
    }
    if (g.effects.x == blackHoleMode) {
        return float4(blackHoleColor(p, color, g), 1.0);
    }

    float outside = max(distance - 1.0, 0.0);
    float atmosphere = exp(-outside * 29.0) * smoothstep(0.88, 1.02, distance);
    float broadHalo = exp(-outside * 6.3) * smoothstep(0.60, 1.15, distance);
    float3 rimColor = mix(float3(0.22, 0.27, 0.79), float3(0.33, 0.82, 0.96), light);
    color += rimColor * (atmosphere * (0.045 + 0.15 * pow(light, 1.6)) + broadHalo * (0.09 + 0.12 * light));

    if (distance < 1.0) {
        float sphereDepth = sqrt(max(0.0, 1.0 - distance*distance));
        float lit = max(0.0, dot(float3(p, sphereDepth), normalize(float3(-0.58, -0.48, 0.51))));
        float shading = pow(lit, 1.6);
        float innerRim = pow(1.0 - sphereDepth, 3.0);
        float3 sphere = mix(float3(0.023, 0.033, 0.073), float3(0.075, 0.135, 0.172), shading);
        sphere += rimColor * innerRim * (0.10 + 0.30 * pow(light, 2.0));
        color = mix(color, sphere, (1.0 - smoothstep(0.983, 0.998, distance)));
    }
    color += rimColor * (0.09 + 0.43 * pow(light, 3.8)) * exp(-abs(distance - 1.0) * 370.0);
    color += lunarGlass(screen, g);
    return float4(color, 1.0);
}

fragment float4 skyFragment(SkyPixel pixel [[stage_in]], constant Globe &g [[buffer(0)]]) {
    if (g.morph.x <= 0.0) return skyColor(pixel.position.xy, g);
    float2 p = (pixel.position.xy - g.center) / (0.52 * min(g.viewport.x, g.viewport.y));
    float haze = exp(-dot(p, p) * 1.25);
    float3 neutral = float3(0.018, 0.024, 0.041) + float3(0.044, 0.034, 0.067) * haze;
    if (g.morph.x >= 1.0) return float4(neutral, 1.0);
    return mix(skyColor(pixel.position.xy, g), float4(neutral, 1.0), smoothstep(0.0, 1.0, g.morph.x));
}

float spectrumLevel(constant Globe &g, float position) {
    float energy[12] = {g.low.x, g.low.y, g.low.z, g.low.w,
                        g.middle.x, g.middle.y, g.middle.z, g.middle.w,
                        g.high.x, g.high.y, g.high.z, g.high.w};
    float band = clamp(position, 0.0, 1.0) * 11.0;
    int index = int(band);
    return mix(energy[index], energy[min(index + 1, 11)], fract(band));
}

// Evaluate the crest and its following trough at a point's distance from the source.
float2 rhythmWave(float distance, constant Globe &g) {
    float travel = clamp(distance, 0.0, 1.0) * 1.32;
    float2 wave = float2(0.0);
    for (uint index = 0; index < uint(g.effects.w); ++index) {
        uint group = index / 4u, lane = index % 4u;
        float age = g.pulseAges[group][lane] - travel;
        if (age <= 0.0 || age >= 0.33) continue;
        float crest = smoothstep(0.0, 0.09, age) * (1.0 - smoothstep(0.106, 0.24, age));
        float trough = smoothstep(0.13, 0.224, age) * (1.0 - smoothstep(0.24, 0.33, age));
        wave += float2(crest - trough * 0.28, crest) * g.pulseStrengths[group][lane];
    }
    return clamp(wave, float2(-0.28, 0.0), float2(1.0)) * (1.0 - 0.26 * smoothstep(0.74, 1.0, distance));
}

float2 pixelPosition(float2 screen, constant Globe &g) {
    return screen / g.viewport * float2(2.0, -2.0) + float2(-1.0, 1.0);
}

vertex LensedStarPixel blackHoleStarVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                           const device float4 *points [[buffer(0)]],
                                           constant Globe &g [[buffer(1)]]) {
    float3 star = points[instance / 2u].xyz;
    bool secondary = (instance & 1u) != 0u;
    float heading = tau * fract(star.x * 29.7 + star.y * 12.4);
    float rate = mix(0.00018, 0.0036, star.z * star.z) * mix(0.53, 1.24, star.x);
    float2 velocity = float2(cos(heading), sin(heading)) * rate;
    float2 commonDrift = float2(0.0007 + star.z * 0.0012, -0.00026);
    float2 field = fract(star.xy + g.time * mix(velocity, commonDrift, g.morph.x));
    float2 source = (field * g.viewport - g.center) / g.radius;
    float sourceRadius = length(source);
    float lensWeight = (1.0 - smoothstep(0.97, 2.1, sourceRadius)) * (1.0 - g.morph.x);
    float stretch = lensWeight * (1.0 - smoothstep(0.34, 0.94, sourceRadius));
    float imageRadius = blackHoleImageRadius(sourceRadius, blackHoleLensRadius, secondary);
    if (secondary && (imageRadius <= blackHoleShadow || lensWeight < 0.001)) {
        return {float4(2, 2, 0, 1), float2(0), float3(0), 0};
    }
    if (!secondary) imageRadius = mix(sourceRadius, imageRadius, lensWeight);

    float glint = pow(star.z, 5.0);
    float magnification = min(13.0, imageRadius / max(0.036, sourceRadius));
    float radialWidth = g.pixelScale * (0.80 + 1.5 * glint) * mix(1.0, 0.73, stretch);
    float tangentWidth = g.pixelScale * (0.91 + 1.9 * glint) * mix(1.0, 1.74 * magnification, stretch);
    float halfAngle = min(0.18, tangentWidth / max(1.0, imageRadius * g.radius));
    float along = float(id / 2u) * 0.25 - 1.0;
    float across = (id & 1u) == 0u ? -1.0 : 1.0;
    float angle = atan2(source.y, source.x) + halfAngle * along + (secondary ? tau * 0.5 : 0.0);
    float2 p = float2(cos(angle), sin(angle)) * (imageRadius * g.radius + across * radialWidth);

    float temperature = fract(star.x * 35.19 + star.y * 81.21);
    float3 tint = mix(float3(0.60, 0.72, 0.82), float3(1.0, 0.84, 0.66), temperature);
    float flicker = 0.80 + 0.20 * sin(g.time * mix(0.57, 1.52, star.z) + star.x * 86.0 + star.y * 57.5);
    float edge = smoothstep(0.0, 0.037, min(min(field.x, 1.0 - field.x), min(field.y, 1.0 - field.y)));
    float outsideShadow = smoothstep(blackHoleShadow + 0.006, blackHoleShadow + 0.034, imageRadius);
    float light = edge * flicker * mix(0.029 + 0.27 * glint, 0.068 + 0.49 * glint, g.morph.x)
        * mix(outsideShadow, 1.0, g.morph.x);
    light *= secondary ? 0.23 * lensWeight : (0.82 + stretch * 0.18);
    return {float4(pixelPosition(g.center + p, g), 0, 1), float2(along, across), tint, light};
}

fragment float4 blackHoleStarFragment(LensedStarPixel star [[stage_in]]) {
    float radius = abs(star.uv.y);
    float arc = (1.0 - smoothstep(0.08, 1.0, abs(star.uv.x))) * (1.0 - smoothstep(0.21, 1.0, radius));
    float core = exp(-dot(star.uv * float2(2.8, 1.8), star.uv * float2(2.8, 1.8))) * arc;
    return float4(star.color * star.strength * (0.61 * arc + 0.55 * core), 0.0);
}

vertex AuroraPixel auroraVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                constant Globe &g [[buffer(0)]], constant uint2 &mesh [[buffer(1)]]) {
    float angle = tau * float(vertexID / 2u) / float(mesh.x);
    float height = float(instanceID / 3u + (vertexID & 1u)) / float(mesh.y);
    float layer = float(instanceID % 3u);
    float sway = g.time * (0.24 + 0.057 * layer) + layer * 1.29;
    float curl = height * height;
    float swell = sin(angle * 3.0 - sway) * 0.075 + sin(angle * 6.0 + sway * 0.69) * 0.032;
    float latitude = 1.10 + layer * 0.052 + swell
        + height * (0.010 + 0.024 * sin(angle * 2.0 + sway))
        + curl * (0.023 + 0.044 * sin(angle * 4.0 - sway * 0.80));
    float curtain = 0.07 + 0.087 * (0.5 + 0.5 * sin(angle * 3.0 + 0.68 * sin(angle * 5.0) - sway * 1.4));
    float radius = 1.010 + layer * 0.004 + height * curtain;
    float longitude = angle + height * 0.060 * sin(angle * 3.0 - sway * 0.76)
        + curl * (0.055 + 0.061 * sin(angle * 5.0 + sway));
    float3 point = float3(sin(longitude) * cos(latitude), sin(latitude), cos(longitude) * cos(latitude));
    float3 view = orient(point * radius, g.orientation);
    float w = 4.0 - view.z;
    return {float4(pixelPosition(earthProjection(view, g), g) * w, 0.0, w), view, angle, height, layer};
}

fragment float4 auroraFragment(AuroraPixel curtain [[stage_in]], constant Globe &g [[buffer(0)]]) {
    float h = curtain.height;
    float angle = curtain.angle;
    float layer = curtain.layer;
    float flow = g.time * (0.31 + 0.064 * layer) + layer * 1.71;
    float fold = angle * 23.0 + 1.75 * sin(angle * 7.0 + flow * 0.71) - flow * 1.08
        + h * (2.5 + sin(angle * 4.0 - flow) * 1.7);
    float filaments = 0.38 + 0.62 * pow(0.5 + 0.5 * cos(fold), 2.2);
    float envelope = 0.57 * sin(angle * 3.0 - flow + h * 1.1)
        + 0.43 * sin(angle * 5.0 + flow * 0.84 - h * 2.3);
    float activity = smoothstep(-0.57, 0.62, envelope);
    float lift = 0.115 + 0.11 * (0.5 + 0.5 * sin(angle * 6.0 + flow * 0.72));
    float profile = smoothstep(0.0, lift, h) * pow(1.0 - smoothstep(lift, 1.0, h), 1.46);
    float upper = smoothstep(0.21, 0.86, h + 0.08 * sin(angle * 4.0 - flow));
    float3 base = mix(float3(0.10, 0.83, 0.55), float3(0.12, 0.66, 0.85), layer * 0.38);
    float3 light = mix(base, float3(0.36, 0.36, 0.93), upper);
    float strength = profile * filaments * activity * (0.24 - 0.052 * layer);
    strength *= visibilityPastEarth(curtain.view) * (1.0 - smoothstep(0.0, 0.45, g.morph.x));
    return float4(light * strength, 0.0);
}

float2 lunarCurrent(float distance, constant Globe &g) {
    float2 current = float2(0.0);
    float arrival = distance * 4.15;
    for (uint index = 0; index < 4; ++index) {
        float strength = g.lunarPulseStrengths[index];
        float age = g.lunarPulseAges[index] - arrival;
        float head = smoothstep(-0.12, 0.045, age) * (1.0 - smoothstep(0.075, 0.31, age));
        float tail = smoothstep(0.06, 0.24, age) * (1.0 - smoothstep(0.31, 0.94, age));
        current = max(current, float2(head, tail) * strength);
    }
    return current;
}

float3 orientLunarBody(float3 point, float phase, float4 rotation) {
    point.xy = rotatePlane(point.xy, 0.27);
    point.yz = rotatePlane(point.yz, -0.67);
    point.xz = rotatePlane(point.xz, phase + 1.17);
    return orient(point, rotation);
}

void avoidPointer(thread float2 &screen, thread float &strength, thread float &size,
                  uint id, float layer, constant Globe &g) {
    if (g.pointer.w <= 0.0) return;
    float2 away = screen - g.pointer.xy;
    float distance = length(away);
    float seed = fract(float(id) * 0.6180339);
    float radius = g.pointer.z * mix(0.78, 1.10, seed);
    if (distance > radius && (g.wake.z <= 0.0 || length(screen - g.wake.xy) > radius * 1.35)) return;
    float weight = pow(1.0 - smoothstep(0.0, radius, distance), 1.35);
    float2 radial = away / (distance + radius * 0.16);
    float2 tangent = float2(-radial.y, radial.x);
    float feather = mix(0.55, 1.22, seed);
    float curl = (seed - 0.42) * 0.34 + sin(g.time * 2.7 + seed * 9.0) * 0.12;
    float displacement = weight * radius * g.pointer.w * layer * feather;
    screen += (radial + tangent * curl) * displacement;

    float2 wakeDirection = g.pointer.xy - g.wake.xy;
    wakeDirection /= length(wakeDirection) + radius * 0.20;
    float wakeDistance = length(screen - g.wake.xy) / radius;
    float current = (0.25 + 0.75 * smoothstep(0.13, 0.51, wakeDistance))
        * (1.0 - smoothstep(0.51, 1.35, wakeDistance)) * g.wake.z;
    screen += (tangent * 0.24 - wakeDirection * 0.46) * (current * radius * layer);
    strength *= 1.0 + (weight * (seed - 0.60) * 0.18 * g.pointer.w + current * 0.36) * layer;
    size *= 1.0 + current * layer * 0.14;
}

struct StarOrbit {
    float radius;
    float angle;
    float span;
    float light;
    float3 color;
    float tilt;
    float roll;
};

StarOrbit starOrbit(uint id, constant Globe &g) {
    if (g.effects.x < 0.5) {
        if (id == 1) {
            return {1.19, 0.55 + g.time * 0.21, 0.45, 0.40, float3(1.0), 0.32, -0.29};
        }
        return {1.37, 4.45 + g.time * 0.25, 0.40, 0.37, float3(1.0), 0.26, 1.14};
    }
    if (id == 0) {
        float crest = rhythmWave(0.0, g).y;
        return {0.0, 0.0, 0.0, 0.82 + crest * 0.18, float3(1.0, 0.84, 0.61), 0.985, 0.0};
    }
    float index = float(id);
    float brightness = hash2(float2(index, 5.73));
    float offset = hash2(float2(index, 2.07));
    float radius = 0.14 + 2.09 * pow((index - 0.8 + offset * 0.7) / g.effects.z, 0.74);
    float speed = mix(0.34, 0.057, smoothstep(0.12, 2.55, radius)) * mix(0.83, 1.16, offset);
    float angle = tau * hash2(float2(index, 0.86)) + g.time * speed;
    float span = mix(0.11, 0.63, hash2(float2(index, 7.62))) * (0.91 + 0.09 * offset);
    float sparkle = 0.84 + 0.16 * sin(g.time * mix(0.55, 1.55, offset) + index);
    float2 pulse = rhythmWave(radius / 2.23, g);
    float light = (0.27 + 0.66 * pow(brightness, 1.65)) * sparkle * (1.0 + pulse.y * 0.66);
    radius += pulse.x * 0.013;
    float3 color = mix(float3(0.70, 0.77, 0.89), float3(1.0, 0.90, 0.75), offset);
    return {radius, angle, span, light, color, 0.985, 0.0};
}

float orbitModelScale(uint id, constant Globe &g) {
    float ratio = id == 1u ? 0.043 : 0.040;
    float points = clamp(g.radius / g.pixelScale * ratio, 7.0, 17.0);
    return points * g.pixelScale / g.radius;
}

float2 orbitPosition(StarOrbit orbit, float along, constant Globe &g, thread float &visibility) {
    float angle = orbit.angle + orbit.span * (along - 1.0);
    float2 plane = float2(cos(angle), sin(angle)) * orbit.radius;
    if (g.effects.x >= 0.5) {
        visibility = 1.0;
        return g.center + float2(plane.x, plane.y * orbit.tilt) * g.radius;
    }

    float3 view = earthOrbitInView(plane, orbit.tilt, orbit.roll, g);
    float2 screen = earthProjection(view, g);
    visibility = visibilityPastEarth(view);
    return screen;
}

vertex OrbitPixel orbitVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                              constant Globe &g [[buffer(0)]]) {
    uint id = instanceID + 1;
    StarOrbit orbit = starOrbit(id, g);
    bool cometTail = g.effects.x < 0.5;
    if (cometTail) {
        float modelRear = id == 1u ? 0.78 : 0.36;
        orbit.angle -= modelRear * orbitModelScale(id, g) / orbit.radius;
    }
    float along = float(vertexID / 2) / g.effects.y;
    float across = (vertexID & 1u) == 0u ? -1.0 : 1.0;
    float visible;
    float2 screen = orbitPosition(orbit, along, g, visible);
    float2 outward;
    if (cometTail) {
        float nextVisible;
        float2 direction = orbitPosition(orbit, along + 0.008, g, nextVisible) - screen;
        outward = float2(-direction.y, direction.x) / max(length(direction), 0.001);
    } else {
        outward = normalize(screen - g.center);
    }
    float width = cometTail ? mix(2.22, 0.87, along) : mix(0.65, 1.44, clamp(orbit.light, 0.0, 1.0));
    float light = orbit.light * visible * (1.0 - smoothstep(0.0, 0.32, g.morph.x));
    if (!cometTail) avoidPointer(screen, light, width, id, 0.23, g);
    screen += outward * (across * width * g.pixelScale);
    return {float4(pixelPosition(screen, g), 0, 1), across, along, orbit.color, light, cometTail ? 1.0 : 0.0};
}

fragment float4 orbitFragment(OrbitPixel arc [[stage_in]]) {
    if (arc.comet > 0.5) {
        float distance = abs(arc.across);
        float halo = (1.0 - smoothstep(0.06, 1.0, distance)) * 0.38;
        float core = (1.0 - smoothstep(0.056, 0.28, distance)) * 0.82;
        float fade = pow(arc.along, 1.32);
        return float4(arc.color * (arc.strength * fade * (halo + core)), 0.0);
    }
    float edge = 1.0 - smoothstep(0.06, 1.0, abs(arc.across));
    float fade = pow(arc.along, 1.28);
    return float4(arc.color * (arc.strength * fade * edge * 0.81), 0.0);
}

float particleRandom(uint value) {
    value ^= value >> 16;
    value *= 0x7feb352du;
    value ^= value >> 15;
    value *= 0x846ca68bu;
    return float((value ^ (value >> 16)) >> 8) * (1.0 / 16777216.0);
}

vertex Particle orbitModelVertex(uint vertexID [[vertex_id]], const device float4 *points [[buffer(0)]],
                                 constant Globe &g [[buffer(1)]]) {
    float4 source = points[vertexID];
    float3 local = source.xyz;
    uint code = uint(source.w);
    uint id = code / 4u;
    uint material = code % 4u;
    StarOrbit orbit = starOrbit(id, g);
    float2 phase = float2(cos(orbit.angle), sin(orbit.angle));
    float3 radial = earthOrbitInView(phase, orbit.tilt, orbit.roll, g);
    float3 tangent = earthOrbitInView(float2(-phase.y, phase.x), orbit.tilt, orbit.roll, g);
    float3 normal = cross(tangent, radial);
    float bank = id == 2u ? -0.48 * phase.y + 0.30 * cos(g.time * 0.36)
                          : -0.26 - phase.y * 0.66;
    float3 across = radial * cos(bank) + normal * sin(bank);
    float3 depth = normal * cos(bank) - radial * sin(bank);

    float3 offset = tangent * local.x + across * local.y + depth * local.z;
    float3 view = radial * orbit.radius + offset * orbitModelScale(id, g);
    float perspective = 3.873 / (4.0 - view.z);
    float seed = particleRandom(vertexID * 3u + 29u);
    float glint = pow(seed, 7.0);
    const float exposure[4] = {0.86, 0.52, 0.82, 0.74};
    float fade = visibilityPastEarth(view) * (1.0 - smoothstep(0.0, 0.32, g.morph.x));
    float lighting = 0.73 + 0.27 * smoothstep(-0.47, 0.65, dot(offset, float3(-0.48, 0.61, 0.63)));
    float strength = (0.26 + 0.22 * seed + 0.20 * glint) * exposure[material] * lighting * fade;
    float size = (1.05 + 0.43 * glint) * clamp(perspective, 0.82, 1.28) * g.pixelScale;
    return {float4(pixelPosition(earthProjection(view, g), g), 0, 1), size, float3(1.0), strength};
}

struct WhalePose {
    float4 centerAndLight;
    float4 heading;
};

struct WhalePoint {
    float3 surface;
    float3 view;
    float2 screen;
};

WhalePoint whalePoint(float4 source, constant Globe &g, constant WhalePose &pose) {
    float3 point = source.xyz;
    float t = g.time;
    float stroke = t * 1.38 + 0.24 * sin(t * 0.47);
    float bend = 1.0 - smoothstep(-0.55, 0.38, point.x);
    float tail = smoothstep(0.03, 0.69, -point.x);
    point.y += (0.009 + 0.028 * bend + 0.122 * tail * tail) * sin(stroke + point.x * 3.2);
    point.z += (0.014 * bend + 0.061 * tail) * sin(t * 0.89 + point.x * 3.4);
    if (source.w == 2.0) {
        float span = smoothstep(0.116, 0.35, abs(point.z));
        float fin = sin(stroke - 0.65 + sign(point.z) * 0.72 - span * 0.87);
        point.y += span * (0.053 * fin + pose.heading.w * sign(point.z) * 0.20);
        point.x += span * 0.020 * fin;
    }
    float roll = pose.heading.w + 0.105 * sin(t * 0.79 + 0.30) + 0.071 * bend * sin(stroke - 1.16);
    point.yz = rotatePlane(point.yz, roll);
    point.xy = rotatePlane(point.xy, 0.037 * sin(t * 0.87 - 0.72) + 0.026 * sin(stroke - 0.62));

    float3 normal = pose.centerAndLight.xyz;
    float3 heading = pose.heading.xyz;
    float3 side = normalize(cross(normal, heading));
    float3 position = normalize(normal + 0.195 * (heading * point.x + side * point.z));
    float elevation = 1.031 + point.y * 0.195 + 0.010 * sin(t * 0.49);
    float3 view = orient(position * elevation, g.orientation);
    return {position, view, earthProjection(view, g)};
}

float whaleVisibility(WhalePoint point, constant Globe &g, constant WhalePose &pose, texture2d<float> landMask) {
    float3 position = point.surface;
    float2 angular = float2(atan2(position.x, position.z), asin(clamp(position.y, -1.0, 1.0)));
    float2 uv = angular * float2(1.0 / tau, 2.0 / tau) + 0.5;
    uv.y = clamp(uv.y, 0.5 / float(landMask.get_height()), 1.0 - 0.5 / float(landMask.get_height()));
    constexpr sampler coast(coord::normalized, address::repeat, filter::linear);
    float water = 1.0 - smoothstep(0.02, 0.59, landMask.sample(coast, uv, level(0.0)).r);
    float surface = 1.0 - smoothstep(0.94, 0.998, length(point.screen - g.center) / g.radius);
    float facing = smoothstep(0.23, 0.58, point.view.z);
    float opacity = pose.centerAndLight.w;
    return water * surface * facing * opacity * (0.96 - 0.18 * opacity)
        * (1.0 - smoothstep(0.0, 0.48, g.morph.x));
}

vertex Particle whaleVertex(uint id [[vertex_id]], const device float4 *points [[buffer(0)]],
                            constant Globe &g [[buffer(1)]], constant WhalePose &pose [[buffer(2)]],
                            texture2d<float> landMask [[texture(0)]]) {
    float4 source = points[id];
    WhalePoint point = whalePoint(source, g, pose);
    float seed = particleRandom(id);
    float sparkle = (0.43 + 0.57 * seed) * (0.84 + 0.16 * sin(g.time * 0.88 + seed * 61.0));
    float backLight = 0.63 + 0.37 * smoothstep(-0.085, 0.10, source.y);
    float light = 0.236 * sparkle * backLight * whaleVisibility(point, g, pose, landMask);
    float3 tint = mix(float3(0.27, 0.63, 0.79), float3(0.55, 0.84, 0.93), seed);
    float size = (1.03 + seed * 0.74) * (3.873 / (4.0 - point.view.z));
    return {float4(pixelPosition(point.screen, g), 0.0, 1.0), max(1.0, size * g.pixelScale), tint, light};
}

vertex OrbitPixel whaleContourVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                     const device float4 *points [[buffer(0)]], constant Globe &g [[buffer(1)]],
                                     constant WhalePose &pose [[buffer(2)]], constant uint2 &mesh [[buffer(3)]],
                                     texture2d<float> landMask [[texture(0)]]) {
    uint index = vertexID / 2u;
    uint start = mesh.x + instanceID * mesh.y;
    float4 source = points[start + index];
    WhalePoint point = whalePoint(float4(source.xyz, 0.0), g, pose);
    float2 before = whalePoint(float4(points[start + max(index, 1u) - 1u].xyz, 0.0), g, pose).screen;
    float2 after = whalePoint(float4(points[start + min(index + 1u, mesh.y - 1u)].xyz, 0.0), g, pose).screen;
    float2 tangent = after - before;
    float2 normal = float2(-tangent.y, tangent.x) / max(0.002, length(tangent));
    float across = (vertexID & 1u) == 0u ? -1.0 : 1.0;
    float progress = source.w;
    float taper = smoothstep(0.0, 0.18, progress) * (1.0 - smoothstep(0.72, 1.0, progress));
    float width = (0.66 + 0.45 * taper) * g.pixelScale;
    float2 screen = point.screen + normal * (across * width);
    float drift = 0.81 + 0.19 * sin(g.time * 0.88 + progress * 5.7 + float(instanceID) * 1.4);
    float light = taper * drift * 0.153 * whaleVisibility(point, g, pose, landMask);
    return {float4(pixelPosition(screen, g), 0.0, 1.0), across, progress, float3(0.36, 0.67, 0.79), light, 0.0};
}

fragment float4 whaleContourFragment(OrbitPixel stroke [[stage_in]]) {
    float blur = 1.0 - smoothstep(0.0, 1.0, abs(stroke.across));
    return float4(stroke.color * (stroke.strength * blur * blur), 0.0);
}

void scatterParticle(thread float2 &screen, thread float &strength, thread float &size,
                     uint id, constant Globe &g) {
    if (g.morph.x <= 0.0) return;
    float seed = particleRandom(id * 5u + 27u);
    float lag = particleRandom(id * 5u + 59u) * 0.26;
    float travel = smoothstep(lag, lag + 0.73, g.morph.x);
    float angle = (seed * tau + g.morph.w * g.morph.z);
    float stage = 0.48 * min(g.viewport.x, g.viewport.y);
    float2 offset = (screen - g.center) / stage;
    float2 wind = float2(cos(angle), sin(angle));
    float turn = travel * g.morph.z * mix(0.40, 1.24, seed);
    offset = rotatePlane(offset, turn) * (1.0 + travel * mix(0.13, 0.49, seed));
    offset += (wind + 0.4 * float2(-wind.y, wind.x)) * (travel * mix(0.06, 0.59, seed));
    screen = g.center + offset * stage;
    size *= 1.0 - 0.31 * travel;
    strength *= g.morph.y * (1.0 - 0.24 * travel);
}

float2 transitionFlight(uint id, float progress, constant Globe &g, thread float &perspective,
                        thread float &envelope, thread float3 &tint) {
    float seed = particleRandom(id * 7u + 5u);
    float spread = particleRandom(id * 7u + 17u);
    float lift = particleRandom(id * 7u + 25u);
    float warmth = particleRandom(id * 7u + 37u);
    float local = clamp((progress - seed * 0.13) / (0.87 - seed * 0.08), 0.0, 1.0);
    envelope = smoothstep(0.04, 0.48, local) * (1.0 - smoothstep(0.52, 0.91, local));
    float swell = sin(local * 3.14159265);
    float radius = (0.18 + 1.36 * sqrt(spread)) * (0.46 + 0.66 * swell);
    float stream = float(id % 3u) * (tau / 3.0) + radius * 1.55;
    float angle = stream + (seed - 0.5) * mix(0.66, 2.23, spread) + g.morph.z * (local * 2.35 - 0.8);
    float3 dust = float3(radius * cos(angle), radius * sin(angle) * 0.69 + (lift - 0.5) * 0.37,
                         sin(angle) * radius * 0.30 + (lift - 0.5) * 0.44);
    perspective = 3.4 / (3.4 - dust.z);
    tint = mix(float3(0.37, 0.72, 1.0), float3(0.67, 0.50, 0.95), spread);
    tint = mix(tint, float3(1.0, 0.77, 0.48), smoothstep(0.76, 0.99, warmth));
    return g.center + rotatePlane(dust.xy, -0.24) * (0.54 * min(g.viewport.x, g.viewport.y) * perspective);
}

vertex Particle transitionDustVertex(uint id [[vertex_id]], constant Globe &g [[buffer(1)]]) {
    float perspective, envelope;
    float3 tint;
    float2 screen = transitionFlight(id, g.morph.w, g, perspective, envelope, tint);
    float sparkle = pow(particleRandom(id * 7u + 49u), 13.0);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, (0.9 + 3.4 * sparkle) * perspective * g.pixelScale),
            tint, envelope * (0.15 + 0.48 * sparkle)};
}

vertex OrbitPixel transitionSparkVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                        constant Globe &g [[buffer(1)]]) {
    uint id = instanceID * 139u + 71u;
    float along = float(vertexID >> 1u) / 8.0;
    float across = (vertexID & 1u) == 0u ? -1.0 : 1.0;
    float progress = g.morph.w - (1.0 - along) * mix(0.028, 0.071, particleRandom(id));
    float perspective, envelope, nextPerspective, nextEnvelope;
    float3 tint, nextTint;
    float2 screen = transitionFlight(id, progress, g, perspective, envelope, tint);
    float2 next = transitionFlight(id, progress + 0.005, g, nextPerspective, nextEnvelope, nextTint);
    float2 motion = next - screen;
    float2 normal = float2(-motion.y, motion.x) / max(0.001, length(motion));
    float width = mix(0.38, 1.22, along) * perspective * g.pixelScale;
    float light = envelope * mix(0.23, 0.56, particleRandom(id + 2u));
    screen += normal * across * width;
    return {float4(pixelPosition(screen, g), 0, 1), across, along, tint, light, 1.0};
}

float earthWave(float3 point, float time) {
    return sin(dot(point, float3(7.0, 10.0, -6.0)) + time * 0.78);
}

float3 earthSurface(float3 point, float seed, float time, float wave) {
    float curl = sin(dot(point, float3(-8.0, 5.0, 3.0)) - time * 0.57);
    float3 tangent = cross(point, normalize(float3(0.57, 0.83, -0.46)));
    float sway = 0.004 + 0.004 * seed;
    point = normalize(point + tangent * (sway * wave) + cross(point, tangent) * (sway * curl));
    return point * (1.0 + max(0.0, wave * curl) * pow(seed, 12.0) * 0.015);
}

struct EarthPulsePixel {
    float4 position [[position]];
    float across;
    float height;
    float strength;
    float tone;
};

vertex EarthPulsePixel earthPulseVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                       const device float4 *points [[buffer(0)]],
                                       constant Globe &g [[buffer(1)]], constant uint2 &counts [[buffer(2)]],
                                       constant float4 *pulses [[buffer(3)]]) {
    uint particleID = instanceID % counts.y;
    float4 pulse = pulses[instanceID / counts.y];
    uint onset = uint(pulse.z) * 151u;
    uint event = onset + particleID * 7u;
    float seed = particleRandom(event + 37u);
    float location = particleRandom(event + 63u);
    uint index = min(counts.x - 1, uint(location * float(counts.x)));
    float4 particle = points[index];

    float longitude = particleRandom(onset + 147u) * tau;
    float latitude = mix(-0.73, 0.73, particleRandom(onset + 173u));
    float horizontal = sqrt(1.0 - latitude * latitude);
    float3 direction = float3(cos(longitude) * horizontal, latitude, sin(longitude) * horizontal);
    float travel = 0.5 + 0.5 * dot(particle.xyz, direction);
    float stagger = particleRandom(event + 89u);
    bool accent = particleID % 5u == 0u;
    float delay = accent ? 0.050 * stagger : 0.043 + travel * 0.25 + stagger * 0.065;
    float age = pulse.x - delay;
    float duration = accent ? mix(0.14, 0.23, seed) : mix(0.19, 0.28, seed);
    if (age <= 0.0 || age >= duration) return {float4(2, 2, 0, 1), 0, 0, 0, 0};
    float attack = accent ? mix(0.030, 0.059, seed) : mix(0.052, 0.095, seed);
    float envelope = smoothstep(0.0, attack, age) * (1.0 - smoothstep(attack, duration, age));
    float energy = pulse.y;
    float3 anchor = earthSurface(particle.xyz, fract(particle.w), g.time, earthWave(particle.xyz, g.time));
    float3 view = orient(anchor, g.orientation);
    float visible = smoothstep(0.244, 0.37, view.z);
    float extent = mix(0.027, 0.084, energy) * envelope * mix(0.55, 1.13, seed);
    float2 root = earthProjection(view, g);
    float2 tip = earthProjection(view * (1.0 + extent), g);
    float strength = visible * envelope * mix(0.38, 0.80, energy) * mix(0.60, 1.0, seed)
        * (1.0 - smoothstep(0.0, 0.26, g.morph.x)) * g.morph.y;
    float side = (vertexID & 1u) == 0u ? -1.0 : 1.0;
    float height = float(vertexID >> 1u);
    float width = mix(1.14, 2.16, energy) * (1.0 - height * 0.50);
    float ignore = width;
    avoidPointer(root, strength, ignore, index, 0.32, g);
    float tipStrength = strength;
    avoidPointer(tip, tipStrength, width, index, 0.32, g);
    float2 delta = tip - root;
    float distance = length(delta);
    float2 normal = float2(-delta.y, delta.x) / max(distance, 0.001);
    float2 screen = mix(root, tip, height) + normal * side * width * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), side, height,
            strength * smoothstep(0.4, 2.9, distance / g.pixelScale), seed};
}

fragment float4 earthPulseFragment(EarthPulsePixel pulse [[stage_in]]) {
    float distance = abs(pulse.across);
    float halo = (1.0 - smoothstep(0.0, 1.0, distance)) * 0.58;
    float core = (1.0 - smoothstep(0.06, 0.42, distance)) * 0.72;
    float light = 1.0 - smoothstep(0.13, 1.0, pulse.height);
    float3 color = mix(float3(0.29, 0.55, 0.91), float3(0.52, 0.83, 0.94), pulse.tone);
    return float4(color * pulse.strength * light * (core + halo), 0.0);
}

Particle blackHoleCapture(uint id, constant Globe &g) {
    const float interval = 7.8;
    uint event = uint(floor(g.time / interval));
    uint seed = (uint(g.effects.z) << 16u) ^ event;
    float delay = mix(0.52, 2.41, particleRandom(seed * 7u + 21u));
    float duration = mix(3.75, 4.56, particleRandom(seed * 7u + 22u));
    bool head = id < 2u;
    float tail = head ? 0.0 : float(id - 2u) / float(blackHoleCaptureCount - 3u);
    float age = g.time - float(event) * interval - delay - tail * 0.72;
    if (age <= 0.0 || age >= duration) return {float4(2, 2, 0, 1), 1, float3(0), 0};

    float progress = age / duration;
    float distance = mix(1.16, 1.63, particleRandom(seed * 7u + 23u));
    float radius = mix(distance, blackHoleShadow - 0.035, pow(progress, 1.47));
    float direction = particleRandom(seed * 7u + 24u) < 0.5 ? -1.0 : 1.0;
    float turn = mix(2.42, 4.17, particleRandom(seed * 7u + 25u));
    float angle = tau * particleRandom(seed * 7u + 26u) + direction * (progress * 0.48 + pow(progress, 2.65) * turn);
    float2 radial = float2(cos(angle), sin(angle));
    float debris = (particleRandom(id + seed * 301u) - 0.5) * tail * (0.018 + 0.074 * progress);
    float2 screen = g.center + rotatePlane(radial * (radius + debris), blackHoleRoll) * g.radius;
    float visible = smoothstep(0.0, 0.50, age) * smoothstep(blackHoleShadow, blackHoleShadow + 0.056, radius);
    float tearing = smoothstep(0.52, 0.96, progress);
    float3 tint = mix(float3(0.60, 0.82, 1.0), float3(1.0, 0.76, 0.47), particleRandom(seed * 7u + 27u));
    float3 color = mix(tint, float3(1.0, 0.89, 0.71), tearing);
    float strength = visible * (head ? (id == 0u ? 0.86 : 0.23) : pow(1.0 - tail, 1.9) * (0.06 + 0.15 * tearing));
    float size = head ? (id == 0u ? 6.0 + 3.0 * tearing : 22.0 + 10.0 * tearing) : 2.0 + (1.0 - tail) * (3.0 + 3.0 * tearing);
    scatterParticle(screen, strength, size, id, g);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, size * g.pixelScale), color, strength};
}

Particle blackHoleDriftingStar(uint id, constant Globe &g) {
    float u = particleRandom(id * 5u + 11u);
    float v = particleRandom(id * 5u + 12u);
    float layer = particleRandom(id * 5u + 13u);
    float phase = tau * particleRandom(id * 5u + 14u);
    float brilliance = particleRandom(id * 5u + 15u);
    float radius = mix(0.66, 2.68, sqrt(u));
    float speed = mix(0.028, 0.24, v * v) * pow(radius, -0.72);
    float angle = phase + g.time * speed + sin(g.time * (speed * 1.8) + phase) * 0.13;
    float rise = (2.0 * layer - 1.0) * (0.31 + radius * 0.35);
    float3 view = orient(float3(radius * cos(angle), rise + 0.32 * radius * sin(angle + phase),
                                radius * sin(angle) * 0.74), g.orientation);
    float depth = smoothstep(-1.8, 1.8, view.z);
    float perspective = blackHoleDistance / (blackHoleDistance - view.z);
    float2 projected = rotatePlane(float2(view.x, -view.y), blackHoleRoll) * perspective;
    float distance = length(projected);
    float lensRadius = blackHoleLensRadius * (1.0 - depth) * 0.79;
    float bend = blackHoleImageRadius(distance, lensRadius, false) - distance;
    projected *= 1.0 + bend * (1.0 - smoothstep(0.78, 2.1, distance)) / max(distance, 0.001);
    float2 screen = g.center + projected * g.radius;
    float halo = pow(brilliance, 9.0);
    float scintillation = 0.77 + 0.23 * sin(phase + g.time * mix(0.64, 2.7, v));
    float visibility = smoothstep(blackHoleShadow + 0.005, blackHoleShadow + 0.045, length(projected));
    float strength = visibility * scintillation * (0.055 + 0.34 * halo) * (0.50 + 0.50 * depth);
    float size = (1.0 + 3.5 * halo) * perspective;
    float3 color = mix(float3(0.52, 0.64, 0.74), float3(1.0, 0.82, 0.62), smoothstep(0.58, 1.0, v));
    scatterParticle(screen, strength, size, id, g);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, size * g.pixelScale), color, strength};
}

vertex Particle audioParticleVertex(uint id [[vertex_id]], constant Globe &g [[buffer(1)]]) {
    if (g.effects.x == blackHoleMode) {
        if (id < blackHoleCaptureCount) return blackHoleCapture(id, g);
        if (id < blackHoleCaptureCount + blackHoleStarCount) return blackHoleDriftingStar(id, g);
    }
    float u = particleRandom(id * 7u + 1u);
    float v = particleRandom(id * 7u + 2u);
    float detail = particleRandom(id * 7u + 3u);
    float jitter = particleRandom(id * 7u + 4u);
    float group = particleRandom(id * 7u + 5u);
    float flicker = particleRandom(id * 7u + 6u);
    float t = g.time;
    float2 screen;
    float3 color;
    float strength, size;

    if (g.effects.x == galaxyMode) {
        float barAngle = galaxyBarAngle(t);
        float2 disk;
        float thickness, population;
        if (group < 0.12) {
            float radius = 0.36 * pow(v, 0.65);
            float distance = radius / 0.36;
            float swirl = barAngle + t * mix(0.27, 0.06, distance);
            float angle = u * tau + swirl;
            disk = float2(cos(angle), sin(angle)) * radius;
            thickness = 0.24 * sqrt(max(0.0, 1.0 - distance * distance));
            population = mix(0.76, 0.28, smoothstep(0.19, 0.36, radius));
        } else if (group < 0.24) {
            float x = (2.0 * v - 1.0) * 0.49;
            float width = 0.19 * sqrt(max(0.04, 1.0 - abs(x) / 0.53));
            disk = rotatePlane(float2(x, (u + jitter - 1.0) * width), barAngle);
            thickness = 0.18;
            population = 0.82;
        } else {
            float radius = 0.31 + 1.37 * pow(v, 0.86);
            float arm = u < 0.52 ? 0.0 : 0.5 * tau;
            float scatter = (jitter + flicker - 1.0) * mix(0.63, 0.41, smoothstep(0.35, 1.62, radius));
            float angle = galaxyArmAngle(radius, barAngle) + arm + scatter;
            bool spur = group > 0.76 && group < 0.88;
            if (spur) angle += mix(-1.28, -0.46, smoothstep(0.34, 1.36, radius));
            if (group >= 0.88) angle = u * tau + barAngle;
            float cloud = 0.5 + 0.5 * sin(radius * 30.0 + arm * 1.7 + jitter * 2.5);
            radius += (detail - 0.5) * 0.072 * cloud;
            disk = float2(cos(angle), sin(angle)) * radius;
            thickness = 0.064 + 0.10 * cloud;
            population = group >= 0.88 ? 0.31 : ((spur ? 0.57 : 1.0) * (0.64 + 0.52 * cloud));
        }
        float radius = length(disk);
        float2 pulse = rhythmWave(radius / 1.65, g);
        float y = (detail + jitter - 1.0) * thickness + pulse.x * 0.048;
        float toward = sqrt(1.0 - galaxyTilt * galaxyTilt);
        float3 view = orient(float3(disk.x, disk.y * galaxyTilt + y * toward,
                                    disk.y * toward - y * galaxyTilt), g.orientation);
        float depth = view.z;
        float perspective = galaxyDistance / (galaxyDistance - depth);
        float2 projected = float2(view.x, -view.y);
        screen = g.center + rotatePlane(projected, galaxyRoll) * (g.radius * perspective);

        float warm = 1.0 - smoothstep(0.32, 0.83, radius);
        float knot = smoothstep(0.65, 0.92, flicker) * (0.5 + 0.5 * sin(radius * 22.0 + u * 4.8));
        float glint = pow(detail, 12.0);
        float3 armColor = mix(float3(0.33, 0.59, 1.0), float3(0.96, 0.45, 0.60), knot * 0.82);
        color = mix(armColor, float3(1.0, 0.77, 0.52), warm);
        color = mix(color, float3(0.84, 0.93, 1.0), glint * 0.65);
        float fade = (1.0 - smoothstep(1.25, 1.67, radius)) * (0.76 + 0.24 * smoothstep(-1.0, 1.0, depth));
        color = mix(color, float3(0.74, 0.89, 1.0), pulse.y * 0.27);
        strength = fade * population * (0.145 + 0.48 * glint + 0.072 * knot) * (1.0 + pulse.y * 0.64);
        size = (0.82 + 2.61 * glint + pulse.y * 0.20) * perspective;
    } else {
        float radius = 0.49 + 1.35 * pow(v, 1.37);
        float angle = u * tau + t * blackHoleAngularSpeed(radius);
        float distance = (radius - 0.49) / 1.35;
        float pulse = rhythmWave(distance, g).y;
        float energy = spectrumLevel(g, distance);
        float lift = (jitter + flicker - 1.0) * (0.022 + 0.066 * distance);
        float y = radius * sin(angle);
        float3 view = orient(float3(radius * cos(angle), y * blackHoleTilt + lift * blackHoleToward,
                                    y * blackHoleToward - lift * blackHoleTilt), g.orientation);
        float perspective = blackHoleDistance / (blackHoleDistance - view.z);
        float2 projected = rotatePlane(float2(view.x, -view.y), blackHoleRoll) * perspective;
        screen = g.center + projected * g.radius;

        float glint = pow(detail, 10.0);
        float hot = (1.0 - smoothstep(0.55, 1.20, radius)) * (0.46 + 0.54 * jitter);
        float3 dust = mix(float3(0.51, 0.31, 0.21), float3(1.0, 0.62, 0.32), hot);
        color = mix(dust, float3(1.0, 0.83, 0.61), glint * 0.64);
        float fade = (1.0 - smoothstep(0.96, 1.84, radius)) * blackHoleDiskVisibility(length(projected), view.z);
        float brightness = 1.0 - 0.27 * smoothstep(-0.8, 0.2, view.x);
        strength = fade * brightness * (0.045 + 0.16 * glint) * (1.0 + 0.27 * pulse + 0.08 * energy);
        size = (1.0 + 1.35 * glint) * perspective;
    }
    avoidPointer(screen, strength, size, id, 0.50, g);
    scatterParticle(screen, strength, size, id, g);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, size * g.pixelScale), color, strength};
}

vertex Particle particleVertex(uint id [[vertex_id]], const device float4 *points [[buffer(0)]],
                               constant Globe &g [[buffer(1)]]) {
    float4 source = points[id];
    float3 point = source.xyz;
    float2 screen;
    float3 color;
    float strength;
    float size;
    float t = g.time;
    if (source.w == 2.0) {
        float layer = point.z;
        float2 field = fract(point.xy + float2(t * (0.0007 + layer * 0.0012), -t * 0.00026));
        screen = field * g.viewport;
        float2 p = (screen - g.center) / g.radius;
        float occlusion = g.effects.x == orbitMode ? 0.33
            : (g.effects.x > 0.5 ? 0.82 : smoothstep(0.98, 1.04, length(p)));
        occlusion = mix(occlusion, 0.82, g.morph.x);
        float flicker = 0.63 + 0.37 * sin(t * 1.25 + point.x * 86.0 + point.y * 57.5);
        strength = occlusion * (0.07 + 0.39 * pow(layer, 5.0)) * flicker;
        size = 1.0 + 3.7 * pow(layer, 8.0);
        color = mix(float3(0.45, 0.58, 0.98), float3(0.88, 0.93, 1.0), layer);
    } else if (g.effects.x == orbitMode) {
        StarOrbit orbit = starOrbit(id, g);
        float visible;
        screen = orbitPosition(orbit, 1.0, g, visible);
        strength = orbit.light;
        size = id == 0 ? 4.6 : 1.25 + 3.45 * orbit.light;
        color = orbit.color;
    } else if (source.w == 3.0) {
        float orbit = point.x + t * (0.022 + point.z * 0.065);
        float strand = (point.y - 0.5);
        float r = 1.30 + strand * 0.22 + 0.035 * sin(orbit * 3.0 + t * 0.36);
        float2 plane = float2(cos(orbit), sin(orbit)) * r;
        float3 view = earthOrbitInView(plane, 0.24 + point.z * 0.22, -0.51, g);
        screen = earthProjection(view, g);
        float volume = 0.40 + 0.60 * pow(max(0.0, sin(orbit*2.0 - t*0.5 + point.y)), 3.0);
        strength = volume * (0.055 + 0.34 * pow(point.z, 6.0));
        strength *= earthOrbitVisibility(view, screen, g);
        size = 0.9 + 3.0 * pow(point.z, 7.0);
        color = mix(float3(0.46, 0.42, 0.88), float3(0.53, 0.86, 0.98), point.y);
    } else if (source.w >= 5.0) {
        float4 rotation = float4(g.lunarOrbit.xy, g.orientation.zw);
        float3 view;
        if (source.w == 8.0) {
            view = orient(lunarOrbitPosition(point.xy, g), rotation);
            float behindMoon = dot(point.xy, g.lunarOrbit.zw);
            strength = 0.26 + 0.34 * smoothstep(0.70, 1.0, behindMoon);
            size = 1.76;
            color = float3(0.39, 0.64, 0.83);
        } else {
            float3 center = lunarOrbitPosition(g.lunarOrbit.zw, g);
            float phase = atan2(center.z, center.x);
            float3 offset = orientLunarBody(point, phase, rotation);
            float3 moonCenter = orient(center, rotation);
            view = moonCenter + offset * g.lunarGeometry.x;
            float breath = pow(0.5 + 0.5 * cos(g.time * (tau / 5.8) - 0.84), 1.7);
            if (source.w >= 12.0) {
                float3 extent = abs(point);
                float3 normal = extent.z >= max(extent.x, extent.y) ? float3(0, 0, sign(point.z))
                    : (extent.x >= extent.y ? float3(sign(point.x), 0, 0) : float3(0, sign(point.y), 0));
                normal = orientLunarBody(normal, phase, rotation);
                float facing = saturate(dot(normal, normalize(float3(0, 0, 4) - moonCenter)));
                float visible = smoothstep(0.0, 0.17, facing);
                float key = saturate(dot(normal, float3(-0.36, 0.57, 0.74)));
                float data = fract(source.w);
                if (source.w < 13.0) {
                    float die = 1.0 - smoothstep(0.20, 0.43, data);
                    color = mix(float3(0.075, 0.14, 0.22), float3(0.16, 0.33, 0.48), key);
                    color = mix(color, float3(0.22, 0.60, 0.93), die * (0.27 + 0.50 * breath));
                    strength = 0.44 + 0.19 * key + die * (0.13 + breath * 0.31);
                    size = clamp(g.radius / g.pixelScale * g.lunarGeometry.x * 0.028, 1.5, 3.6);
                } else {
                    float2 current = lunarCurrent(data, g);
                    float pin = step(14.0, source.w);
                    color = mix(float3(0.32, 0.64, 0.92), float3(0.92, 0.65, 0.34), pin);
                    color = mix(color, float3(0.57, 0.84, 1.0), 0.24 * breath + 0.48 * current.x);
                    strength = 0.27 + 0.13 * key + 0.20 * breath + 0.35 * current.x + 0.15 * current.y;
                    size = 1.29 + 0.23 * pin + 0.50 * current.x + 0.14 * breath;
                }
                strength *= visible;
            } else {
                float warm = step(9.0, source.w);
                float trace = source.w - warm * 4.0;
                float2 current = lunarCurrent(fract(trace), g);
                float contact = step(7.0, trace);
                float surface = trace < 6.0 ? 1.0 : contact * smoothstep(0.85, 0.99, length(point));
                float facing = smoothstep(-0.52, 0.48, offset.z);
                float key = saturate(dot(offset, float3(-0.58, 0.50, 0.64)));
                float3 interior = mix(float3(0.13, 0.31, 0.55), float3(0.37, 0.50, 0.77),
                                      smoothstep(-0.47, 0.48, point.y));
                float3 copper = float3(0.72, 0.40, 0.23);
                float3 resting = mix(interior, float3(0.25, 0.52, 0.72), surface);
                resting = mix(resting, copper, max(contact * 0.73, warm));
                float3 trail = mix(float3(0.13, 0.50, 0.99), float3(1.0, 0.42, 0.14), warm);
                float3 head = mix(float3(0.40, 0.78, 1.0), float3(1.0, 0.77, 0.43), warm);
                color = mix(resting, trail, saturate(current.y * 1.12 + current.x * 0.38));
                color = mix(color, head, current.x * 0.90);
                float conductor = mix(0.20 + 0.12 * facing, 0.076 + 0.24 * facing + 0.12 * key, surface);
                float light = (0.49 * current.x + 0.27 * current.y) * mix(0.55, 1.0, facing);
                float coreGlow = (1.0 - smoothstep(0.23, 0.58, length(point))) * breath;
                strength = conductor + 0.096 * contact + light + 0.13 * coreGlow;
                size = 1.27 + 0.20 * surface + 0.16 * contact + 0.54 * current.x + 0.23 * current.y;
            }
            size *= (3.873 / (4.0 - view.z)) * min(1.4, sqrt(g.zoom));
        }
        screen = earthProjection(view, g);
        strength *= visibilityPastEarth(view);
    } else {
        float seed = fract(source.w);
        bool land = source.w >= 1.0;
        float wave = earthWave(point, t);
        point = earthSurface(point, seed, t, wave);
        float3 view = orient(point, g.orientation);
        float perspective = 3.873 / (4.0 - view.z);
        screen = earthProjection(view, g);
        float illumination = clamp(dot(normalize(view), normalize(float3(-0.55, 0.43, 0.68))), 0.0, 1.0);
        float flicker = 0.55 + 0.45 * sin(14.0 * seed + t * (0.54 + seed * 0.83) + wave);
        float signal = pow(seed, 11.0) * flicker;
        strength = (land ? (0.12 + 0.13 * illumination + 0.53 * signal) : (0.085 + 0.13 * wave * wave));
        strength *= smoothstep(0.244, 0.34, view.z);
        size = (land ? (1.0 + 1.4 * seed + 3.6 * signal) : (0.77 + 4.6 * seed)) * perspective;
        size *= min(1.28, sqrt(g.zoom));
        color = mix(float3(0.34, 0.58, 0.99), float3(0.61, 0.98, 0.89), illumination);
        color = mix(color, float3(0.93, 0.98, 1.0), signal * 0.57);
    }
    float layer = source.w == 2.0 ? 0.14 : 0.32;
    if (g.effects.x == orbitMode) layer = 0.23;
    avoidPointer(screen, strength, size, id, layer, g);
    if (source.w != 2.0) scatterParticle(screen, strength, size, id, g);
    return {float4(pixelPosition(screen, g), 0, 1), max(1.0, size * g.pixelScale), color, strength};
}

fragment float4 particleFragment(Particle point [[stage_in]], float2 uv [[point_coord]]) {
    float r = length(uv * 2.0 - 1.0);
    float glow = exp(-r*r*4.0) * (1.0 - smoothstep(0.70, 1.0, r));
    float core = 1.0 - smoothstep(0.09, 0.65, r);
    return float4(point.color * point.strength * (0.67*glow + 0.65*core), 0.0);
}
"""
