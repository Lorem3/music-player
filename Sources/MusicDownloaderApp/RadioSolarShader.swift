let radioSolarShader = """
struct SolarSystem {
    float4 target;
    float4 orientation;
    float4 projection;
    float2 focus;
};

struct SolarSatellite {
    float4 body;
    float4 path;
    float4 style;
};

constant uint solarMoon = 9u;
constant uint solarBodyCount = 10u;

float3 solarView(float3 point, constant SolarSystem &s) {
    return orient(point - s.target.xyz, s.orientation);
}

float solarScale(float depth, constant SolarSystem &s) {
    return s.projection.z * s.target.w / (s.target.w - depth);
}

float2 solarScreen(float3 view, constant SolarSystem &s) {
    return s.projection.xy + float2(view.x, -view.y) * solarScale(view.z, s);
}

float2 solarOffset(float2 screen, float3 center, float radius, constant SolarSystem &s) {
    return (screen - solarScreen(center, s)) / max(radius * solarScale(center.z, s), 0.01);
}

bool solarHidden(float2 screen, float depth, uint except, constant SolarSystem &s,
                 constant float4 *bodies) {
    for (uint body = 0u; body < solarBodyCount; ++body) {
        if (body == except) continue;
        float3 center = solarView(bodies[body].xyz, s);
        float radius = bodies[body].w;
        if (depth >= center.z + radius) continue;
        float2 p = solarOffset(screen, center, radius, s);
        float inside = 1.0 - dot(p, p);
        if (inside > 0.0 && depth < center.z + radius * sqrt(inside)) return true;
    }
    return false;
}

float solarGrain(float3 normal, float frequency) {
    return 0.57 * cloudNoise(frequency * (normal.xz + normal.y * float2(0.53, -0.24)))
        + 0.43 * cloudNoise(frequency * (normal.zy + normal.x * float2(-0.33, 0.61)) + 13.2);
}

float3 solarPlasma(float3 n, float time) {
    float3 flow = float3(sin(n.z * 9.0 + time * 0.76), cos(n.x * 7.0 - time * 0.59),
                         sin(n.y * 8.0 + time * 0.63)) * 0.092;
    float cells = solarGrain(n + flow, 21.0);
    float convection = solarGrain(n + flow * 0.74, 5.5);
    float lanes = 0.5 + 0.5 * sin(convection * 19.0 + cells * 4.5 - time * 1.42);
    float heat = smoothstep(0.29, 0.79, 0.56 * cells + 0.29 * lanes + 0.15 * convection);
    float active = smoothstep(0.43, 0.73, convection) * pow(lanes, 2.8);
    float spot = smoothstep(0.51, 0.72, solarGrain(n, 7.0)) * (1.0 - smoothstep(0.32, 0.59, cells));
    return mix(float3(0.79, 0.13, 0.018), float3(1.0, 0.84, 0.37), heat)
        * (0.70 + 0.70 * active) * (1.0 - 0.54 * spot);
}

fragment float4 solarSkyFragment(SkyPixel pixel [[stage_in]], constant Globe &g [[buffer(0)]],
                                 constant SolarSystem &s [[buffer(2)]],
                                 constant float4 *bodies [[buffer(3)]]) {
    float2 screen = pixel.position.xy;
    float2 p = (screen - 0.5 * g.viewport) / g.viewport.y;
    p -= s.orientation.yw * float2(0.075, -0.060);
    float2 veil = rotatePlane(p + float2(0.0, 0.10), -0.42);
    float band = veil.y + 0.10 * sin(veil.x * 3.0);
    float dust = cloudNoise(veil * float2(5.0, 9.0));
    float3 sky = float3(0.013, 0.020, 0.034)
        + mix(float3(0.027, 0.036, 0.074), float3(0.049, 0.027, 0.066), dust)
            * exp(-band * band * 26.0) * (0.30 + 0.70 * dust);
    float3 sun = solarView(bodies[0].xyz, s);
    float2 sunUV = solarOffset(screen, sun, bodies[0].w, s);
    float edge = max(length(sunUV) - 1.0, 0.0);
    sky += float3(0.17, 0.071, 0.018) * exp(-edge * 5.4)
         + float3(0.094, 0.037, 0.010) * exp(-edge * 1.35);
    float nearest = -100.0;
    float3 shade = sky;
    for (uint body = 0u; body < solarBodyCount; ++body) {
        if (body == solarMoon && s.projection.w < 0.89) continue;
        float3 view = solarView(bodies[body].xyz, s);
        float2 uv = solarOffset(screen, view, bodies[body].w, s);
        float r = dot(uv, uv);
        if (r >= 1.0 || view.z < nearest) continue;
        nearest = view.z;
        float3 sunward = body == 0u ? float3(0, 0, 1) : normalize(sun - view);
        float light = max(0.0, dot(sunward, float3(uv.x, -uv.y, sqrt(1.0 - r))));
        float3 bodyShade = float3(0.010, 0.015, 0.028) + float3(0.030, 0.041, 0.057) * light;
        if (body == 0u) {
            float depth = sqrt(1.0 - r);
            float3 normal = float3(uv.x, -uv.y, depth);
            float y = normal.y * s.orientation.z + normal.z * s.orientation.w;
            float z = normal.z * s.orientation.z - normal.y * s.orientation.w;
            float3 facing = float3(normal.x * s.orientation.x + z * s.orientation.y,
                                   y, z * s.orientation.x - normal.x * s.orientation.y);
            facing.xz = rotatePlane(facing.xz, g.time * (0.12 - 0.0384 * facing.y * facing.y));
            float close = smoothstep(22.0, 100.0, bodies[0].w * solarScale(view.z, s) / g.pixelScale);
            bodyShade = mix(float3(0.28, 0.081, 0.014), solarPlasma(facing, g.time) * 0.48, 0.77 * close)
                * (0.66 + 0.34 * depth);
        }
        shade = mix(sky, bodyShade, 1.0 - smoothstep(0.86, 1.0, r));
    }
    float3 color = mix(skyColor(screen, g).rgb, shade, s.projection.w);
    return float4(mix(color, float3(0.018, 0.024, 0.041), smoothstep(0.0, 1.0, g.morph.x)), 1.0);
}

vertex Particle solarStarVertex(uint id [[vertex_id]], const device float4 *points [[buffer(0)]],
                                constant Globe &g [[buffer(1)]], constant SolarSystem &s [[buffer(2)]],
                                constant float4 *bodies [[buffer(3)]]) {
    float3 star = points[id].xyz;
    float depth = star.z;
    float2 drift = float2(g.time * (0.0007 + depth * 0.0012), -g.time * 0.00026);
    float2 parallax = s.orientation.yw * float2(-0.047, 0.029) * (0.23 + 0.77 * depth) * s.projection.w;
    float2 screen = fract(star.xy + drift + parallax) * g.viewport;
    float globeMask = smoothstep(0.98, 1.04, distance(screen, g.center) / g.radius);
    float solarMask = solarHidden(screen, -100.0, solarBodyCount, s, bodies) ? 0.0 : 1.0;
    float flicker = 0.69 + 0.31 * sin(g.time * 1.25 + star.x * 86.0 + star.y * 57.5);
    float strength = mix(globeMask, solarMask, s.projection.w) * flicker * (0.07 + 0.37 * pow(depth, 5.0));
    return {float4(pixelPosition(screen, g), 0, 1), (1.0 + 3.1 * pow(depth, 8.0)) * g.pixelScale,
            mix(float3(0.46, 0.61, 0.97), float3(0.93, 0.95, 1.0), depth), strength};
}

float3 solarSphere(float y, float angle) {
    float span = sqrt(max(0.0, 1.0 - y * y));
    return float3(span * sin(angle), y, span * cos(angle));
}

float solarCraters(float3 normal, uint body) {
    float relief = 0.0;
    for (uint k = 0u; k < 9u; ++k) {
        uint seed = k + 9u * body;
        float3 center = solarSphere(1.82 * particleRandom(seed * 13u + 97u) - 0.91,
                                    tau * particleRandom(seed * 17u + 13u));
        float width = mix(0.022, 0.097, particleRandom(seed * 41u + 31u));
        float r = (1.0 - dot(normal, center)) / width;
        relief += 0.28 * exp(-pow((r - 0.9) * 5.2, 2.0)) - 0.27 * (1.0 - smoothstep(0.24, 0.83, r));
    }
    return relief;
}

float3 solarMaterial(uint body, float3 n, float time, texture2d<float> land) {
    if (body == 0u) return solarPlasma(n, time);
    float grain = solarGrain(n, 7.0);
    float fine = solarGrain(n, 32.0);
    float latitude = asin(n.y);
    if (body == 1u || body == solarMoon) {
        float basins = solarCraters(n, body);
        float albedo = saturate(0.32 + grain * 0.49 + fine * 0.20 + basins);
        float3 tint = body == solarMoon ? float3(0.79, 0.84, 0.90) : float3(0.72, 0.64, 0.56);
        return tint * mix(0.48, 1.0, albedo);
    }
    if (body == 2u) {
        float wind = 0.50 + 0.50 * sin(latitude * 19.0 + grain * 6.0 + time * 0.06);
        return mix(float3(0.66, 0.43, 0.23), float3(0.98, 0.82, 0.60), wind * 0.55 + 0.39 * fine);
    }
    if (body == 3u) {
        constexpr sampler coast(s_address::repeat, t_address::clamp_to_edge, filter::linear);
        float2 uv = float2(atan2(n.x, n.z) / tau + 0.5, latitude / (tau * 0.5) + 0.5);
        float landMask = smoothstep(0.14, 0.84, land.sample(coast, uv, level(0)).r);
        float3 landColor = mix(float3(0.22, 0.59, 0.40), float3(0.75, 0.66, 0.37), grain);
        float3 water = mix(float3(0.13, 0.30, 0.70), float3(0.20, 0.67, 1.0), fine * 0.68);
        float clouds = smoothstep(0.55, 0.79, solarGrain(n + sin(time * 0.061) * 0.084, 12.0));
        float ice = smoothstep(0.87, 0.96, abs(n.y) + grain * 0.065);
        return mix(mix(water, landColor, landMask), float3(0.79, 0.89, 1.0), max(ice, clouds * 0.73));
    }
    if (body == 4u) {
        float3 rock = mix(float3(0.36, 0.10, 0.053), float3(1.0, 0.48, 0.26), saturate(grain + fine * 0.20));
        float ice = smoothstep(0.90, 0.975, abs(n.y) + grain * 0.065);
        return mix(rock, float3(0.89, 0.85, 0.78), ice);
    }
    float belt = 0.5 + 0.5 * sin(latitude * (body == 5u ? 30.0 : 37.0) + grain * 2.6 + fine);
    if (body == 5u) {
        float band = belt * 0.66 + 0.34 * smoothstep(-0.50, 0.53, cos(latitude * 12.0));
        float3 clouds = mix(float3(0.49, 0.22, 0.12), float3(1.0, 0.84, 0.65), band);
        float2 oval = float2((atan2(n.x, n.z) + 0.58) * 4.0, (latitude + 0.24) * 8.3);
        float swirl = length(oval) + grain * 0.12;
        float eye = 1.0 - smoothstep(0.82, 1.11, swirl);
        return mix(clouds, mix(float3(0.99, 0.35, 0.20), float3(0.79, 0.52, 0.32), sin(swirl * 12.0) * 0.5 + 0.5), eye);
    }
    if (body == 6u) {
        return mix(float3(0.55, 0.39, 0.24), float3(0.96, 0.80, 0.56), belt * 0.6 + grain * 0.35);
    }
    if (body == 7u) {
        return mix(float3(0.22, 0.57, 0.66), float3(0.64, 0.90, 0.88), 0.33 * belt + 0.50 * grain);
    }
    float gust = smoothstep(0.53, 0.80, fine * 0.64 + grain * 0.36) * (0.44 + 0.56 * belt);
    return mix(mix(float3(0.15, 0.28, 0.72), float3(0.34, 0.55, 1.0), belt), float3(0.73, 0.86, 1.0), gust);
}

float3 solarAxis(float3 p, uint body) {
    const float tilts[10] = {0.126, 0.001, 0.031, 0.409, 0.44, 0.055, 0.466, 1.706, 0.494, 0.116};
    return float3(rotatePlane(p.xy, -tilts[body]), p.z);
}

vertex Particle solarBodyVertex(uint id [[vertex_id]], uint body [[instance_id]],
                                constant Globe &g [[buffer(1)]], constant SolarSystem &s [[buffer(2)]],
                                constant float4 *bodies [[buffer(3)]],
                                texture2d<float> land [[texture(0)]]) {
    const float rotations[10] = {0.12, 0.08, -0.07, 0.23, 0.21, 0.40, 0.34, -0.28, 0.30, 0.09};
    float a = particleRandom(id + body * 29311u);
    float b = particleRandom(id * 19u + body * 329u);
    float lon = float(id) * 2.39996323 + (b - 0.5) * 0.025;
    float y = 1.0 - 2.0 * (float(id) + a) / 16000.0;
    float3 materialPoint = solarSphere(y, lon);
    float angularSpeed = rotations[body] * (body == 0u ? 1.0 - 0.32 * y * y : 1.0);
    float3 normal = solarAxis(solarSphere(y, lon + g.time * angularSpeed), body);
    float3 origin = bodies[body].xyz;
    float3 center = solarView(origin, s);
    float3 viewNormal = orient(normal, s.orientation);
    float3 eye = normalize(float3(0.0, 0.0, s.target.w) - center);
    float facing = dot(eye, viewNormal);
    if (facing < 0.0) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float radius = bodies[body].w;
    float relief = solarGrain(materialPoint, 19.0) - 0.5;
    float3 view = center + viewNormal * radius * (1.0 + relief * (body < 5u || body == solarMoon ? 0.018 : 0.004));
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || solarHidden(screen, view.z, body, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float lit = body == 0u ? 1.0 : saturate(dot(normal, normalize(bodies[0].xyz - origin)));
    float rim = exp(-facing * 8.0);
    float sparkle = pow(b, 12.0);
    float fill = max(0.0, dot(viewNormal, normalize(float3(-0.42, 0.46, 0.91))));
    float tonal = body == 0u ? 0.95 + 0.60 * facing
        : 0.21 + 0.87 * pow(lit, 0.58) + 0.53 * pow(fill, 0.85) + rim * (0.22 + 0.26 * lit);
    float apparentRadius = radius * solarScale(center.z, s) / g.pixelScale;
    float detail = smoothstep(7.0, 112.0, apparentRadius);
    float exposure = mix(0.14, 0.98, detail);
    float size = (mix(1.07, 1.93, detail) + 0.8 * sparkle + (body == 0u ? 0.25 * detail : 0.0)) * g.pixelScale;
    float3 color = solarMaterial(body, materialPoint, g.time, land);
    float light = tonal * exposure * (0.60 + 0.48 * a + sparkle * 0.24) * s.projection.w;
    if (body == solarMoon) light *= smoothstep(0.86, 0.998, s.projection.w);
    return {float4(pixelPosition(screen, g), 0, 1), size, color, light};
}

float3 solarOrbitPoint(float4 path, float a) {
    float2 site = path.x * float2(cos(a) - path.y, sin(a) * sqrt(1.0 - path.y * path.y));
    float2 plane = rotatePlane(site, path.w);
    return float3(plane.x, plane.y * sin(path.z), plane.y * cos(path.z));
}

struct SolarOrbitPixel {
    float4 position [[position]];
    float across;
    float depth;
    float3 color;
    float strength;
};

float3 solarTrackPoint(float4 path, float3 origin, float2 tilt, float angle) {
    float3 p = solarOrbitPoint(path, angle);
    p.xy = float2(p.x * tilt.x - p.y * tilt.y, p.y * tilt.x + p.x * tilt.y);
    return origin + p;
}

vertex SolarOrbitPixel solarTrackVertex(uint id [[vertex_id]], uint index [[instance_id]],
                                       constant Globe &g [[buffer(1)]], constant SolarSystem &s [[buffer(2)]],
                                       constant float4 *bodies [[buffer(3)]], constant float4 *orbits [[buffer(4)]],
                                       constant SolarSatellite *moons [[buffer(5)]]) {
    uint body = index + 1u;
    bool satellite = body >= solarMoon;
    uint parent = body == solarMoon ? 3u : 0u;
    float2 tilt = float2(1.0, 0.0);
    float4 path, traveler;
    if (body > solarMoon) {
        SolarSatellite moon = moons[index - solarMoon];
        parent = uint(moon.style.x);
        tilt = moon.style.zw;
        path = moon.path;
        traveler = moon.body;
    } else {
        path = orbits[body];
        traveler = bodies[body];
    }
    float3 origin = bodies[parent].xyz;
    float angle = tau * float(id / 2u) / 320.0;
    float across = id % 2u == 0u ? -1.0 : 1.0;
    float3 point = solarTrackPoint(path, origin, tilt, angle);
    float3 view = solarView(point, s);
    float3 anchor = solarView(origin, s);
    float2 screen = solarScreen(view, s);
    float2 ahead = solarScreen(solarView(solarTrackPoint(path, origin, tilt, angle + 0.003), s), s);
    float2 behind = solarScreen(solarView(solarTrackPoint(path, origin, tilt, angle - 0.003), s), s);
    float2 tangent = ahead - behind;
    float2 normal = float2(-tangent.y, tangent.x) / max(0.001, length(tangent));
    float nearby = exp(-distance(point, traveler.xyz) * (satellite ? 3.8 : 2.1) / sqrt(max(path.x, 0.5)));
    float front = smoothstep(-path.x * 0.68, path.x * 0.68, view.z - anchor.z);
    float selected = satellite && s.focus.x == float(parent) ? s.focus.y : 0.0;
    float footprint = path.x * solarScale(anchor.z, s) / g.pixelScale;
    float resolution = smoothstep(20.0, 100.0, footprint);
    float strength = satellite
        ? (0.05 + 0.11 * resolution + 0.10 * selected + 0.16 * nearby)
            * smoothstep(0.46, 0.94, s.projection.w)
        : (0.29 + 0.34 * nearby) * (1.0 - 0.65 * s.focus.y);
    if (body == solarMoon) strength *= smoothstep(0.88, 1.0, s.projection.w);
    float3 tint = satellite ? float3(0.42, 0.63, 0.83) : float3(0.38, 0.54, 0.74);
    tint = mix(tint, satellite ? float3(0.69, 0.86, 1.0) : float3(0.91, 0.73, 0.48), 0.75 * nearby);
    float halfWidth = satellite ? mix(0.96, 1.30, max(resolution, selected)) : 1.52;
    screen += normal * (across * halfWidth * g.pixelScale);
    return {float4(pixelPosition(screen, g), 0, 1), across, view.z, tint,
            strength * mix(0.64, 1.0, front) * s.projection.w};
}

fragment float4 solarTrackFragment(SolarOrbitPixel line [[stage_in]],
                                   constant SolarSystem &s [[buffer(2)]],
                                   constant float4 *bodies [[buffer(3)]]) {
    if (solarHidden(line.position.xy, line.depth, solarBodyCount, s, bodies)) return float4(0);
    float x = abs(line.across);
    float core = 1.0 - smoothstep(0.08, 0.62, x);
    float glow = exp(-x*x * 4.4) * (1.0 - smoothstep(0.70, 1.0, x));
    return float4(line.color * line.strength * (0.78 * core + 0.22 * glow), 0.0);
}

vertex Particle solarSatelliteVertex(uint id [[vertex_id]], uint index [[instance_id]],
                                     constant Globe &g [[buffer(1)]], constant SolarSystem &s [[buffer(2)]],
                                     constant float4 *bodies [[buffer(3)]],
                                     constant SolarSatellite *moons [[buffer(5)]]) {
    SolarSatellite moon = moons[index];
    float4 parent = bodies[uint(moon.style.x)];
    float3 center = solarView(moon.body.xyz, s);
    float apparentRadius = moon.body.w * solarScale(center.z, s) / g.pixelScale;
    float detail = smoothstep(1.3, 15.0, apparentRadius);
    float a = particleRandom(id + index * 7039u);
    float b = particleRandom(id * 11u + index * 347u);
    float3 stone = mix(float3(0.90, 0.63, 0.40), float3(0.65, 0.84, 1.0), moon.style.y);
    float y = 1.0 - 2.0 * (float(id) + a) / 704.0;
    float phase = float(id) * 2.39996323 + (b - 0.5) * 0.035;
    float3 local = solarSphere(y, phase);
    float3 normal = solarSphere(y, phase + g.time * 0.26);
    float3 turned = orient(normal, s.orientation);
    if (dot(turned, normalize(float3(0.0, 0.0, s.target.w) - center)) < 0.0) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float rugged = solarGrain(local, 15.4) - 0.5;
    float3 view = center + turned * moon.body.w * (1.0 + rugged * (moon.style.x == 4.0 ? 0.20 : 0.07));
    float3 sunward = normalize(-moon.body.xyz);
    float3 toPlanet = parent.xyz - moon.body.xyz;
    float nearest = dot(toPlanet, sunward);
    float shadow = nearest > 0.0 ? smoothstep(parent.w * 0.86, parent.w * 1.10,
                                              length(toPlanet - nearest * sunward)) : 1.0;
    float lit = saturate(dot(normal, sunward));
    float3 color = stone * (0.76 + 0.48 * rugged);
    float strength = mix(0.023, 0.66, detail) * (0.48 + 0.72 * lit * shadow) * (0.72 + 0.45 * b);
    float size = 1.08 + detail * 0.56 + 0.39 * pow(a, 9.0);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || solarHidden(screen, view.z, solarBodyCount, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    return {float4(pixelPosition(screen, g), 0, 1), size * g.pixelScale, color,
            strength * s.projection.w * smoothstep(0.27, 0.93, s.projection.w)};
}

struct SolarProminence {
    float3 point;
    float strength;
    float heat;
};

SolarProminence solarProminence(uint lane, float u, float strand, float scatter, float time) {
    float interval = mix(5.6, 12.8, particleRandom(lane + 31u));
    float clock = time + interval * particleRandom(lane + 71u);
    uint cycle = uint(floor(clock / interval));
    uint seed = lane * 199u + 7907u * cycle + 101u;
    float duration = mix(2.9, 5.2, particleRandom(seed + 119u));
    float age = fmod(clock, interval) - 0.67 * particleRandom(seed + 41u);
    float stage = saturate(age / duration);
    float activity = smoothstep(0.0, 0.23, stage) * (1.0 - smoothstep(0.58, 1.0, stage));
    if (activity <= 0.0) return {float3(0), 0, 0};
    float longitude = tau * particleRandom(seed + 3u) + time * 0.10;
    float3 anchor = solarSphere(1.68 * particleRandom(seed + 89u) - 0.84, longitude);
    float3 tangent = normalize(cross(float3(0.0, 1.0, 0.0), anchor));
    float3 lateral = cross(anchor, tangent);
    float azimuth = tau * particleRandom(seed + 51u);
    float3 along = tangent * cos(azimuth) + lateral * sin(azimuth);
    float3 across = cross(anchor, along);
    float span = mix(0.18, 0.43, particleRandom(seed + 58u));
    float height = mix(0.20, 0.64, pow(particleRandom(seed + 33u), 1.38));
    float arch = pow(max(0.0, sin(u * tau * 0.5)), 0.84);
    float flow = 0.5 + 0.5 * cos(tau * (u * 2.2 - age * 0.61 + strand * 0.42));
    float bend = (0.037 + height * 0.13) * arch * sin(u * tau * 0.65 + stage * 2.6);
    float3 axis = normalize(anchor + along * (u * 2.0 - 1.0) * span + across * (bend + (strand - 0.5) * 0.10 * arch));
    float expansion = (0.41 + 0.59 * smoothstep(0.0, 0.65, stage)) * (0.73 + 0.37 * strand);
    float radius = 1.016 + arch * (height * expansion + (scatter - 0.5) * 0.073);
    float strength = activity * (0.24 + 0.64 * pow(flow, 3.1)) * (0.31 + 0.69 * arch);
    return {axis * radius, strength, 0.36 + 0.64 * flow};
}

vertex Particle solarDustVertex(uint id [[vertex_id]], constant Globe &g [[buffer(1)]],
                                constant SolarSystem &s [[buffer(2)]], constant float4 *bodies [[buffer(3)]]) {
    float a = particleRandom(id * 17u + 1u);
    float b = particleRandom(id * 29u + 3u);
    float c = particleRandom(id * 39u + 7u);
    float d = particleRandom(id * 57u + 9u);
    float3 point, color;
    float size, strength;
    if (id < 11500u) {
        float r = mix(6.05, 6.94, a);
        float phase = b * tau + g.time * 0.045 / pow(r / 6.2, 1.5);
        float spread = (c - 0.5) * (0.20 + d * 0.26);
        point = float3(r * cos(phase), spread, r * sin(phase));
        color = mix(float3(0.43, 0.49, 0.60), float3(0.86, 0.73, 0.54), d);
        strength = (0.029 + 0.30 * pow(d, 11.0)) * (0.59 + 0.41 * sin(phase * 3.0 + r * 4.0));
        size = 0.92 + 1.55 * pow(d, 10.0);
    } else if (id < 23200u) {
        uint body = id < 20900u ? 6u : 7u;
        bool saturn = body == 6u;
        float inner = saturn ? 1.25 : 1.61;
        float outer = saturn ? 2.42 : 2.03;
        float r = mix(inner, outer, a);
        float angle = b * tau + g.time * (saturn ? 0.32 : 0.20) / pow(r, 1.5);
        float gap = smoothstep(0.012, 0.087, abs(r - 1.99));
        float lanes = saturn ? gap * (0.44 + 0.56 * pow(0.5 + 0.5 * sin(r * 87.0), 0.56))
            : pow(0.5 + 0.5 * cos(r * 99.0), 7.0);
        float3 local = solarAxis(float3(cos(angle) * r, (c - 0.5) * 0.032, sin(angle) * r), body);
        point = bodies[body].xyz + local * bodies[body].w;
        color = mix(float3(0.62, 0.73, 0.86), float3(1.0, 0.79, 0.51), saturn ? 0.46 + 0.43 * a : 0.08);
        float3 sunward = normalize(-point);
        float distanceAlong = dot(-local, sunward);
        float shadow = distanceAlong > 0.0 ? smoothstep(0.83, 1.06, length(local + distanceAlong * sunward)) : 1.0;
        float footprint = bodies[body].w * solarScale(solarView(bodies[body].xyz, s).z, s) / g.pixelScale;
        float exposure = mix(0.22, 0.76, smoothstep(10.0, 90.0, footprint));
        strength = lanes * shadow * exposure * (0.46 + 0.53 * pow(d, 3.0)) * (saturn ? 1.0 : 0.61);
        size = 0.97 + 1.05 * pow(d, 7.0);
    } else if (id < 29200u) {
        float r = 1.013 + pow(a, 2.6) * 0.76;
        float angle = b * tau + g.time * 0.063 / r;
        float3 normal = solarSphere(2.0 * c - 1.0, angle);
        float cluster = solarGrain(normal, 5.0);
        float structure = exp(-abs(normal.y + sin(angle * 4.0 - g.time * 0.08) * 0.17) * 5.0);
        point = normal * (r * bodies[0].w);
        color = mix(float3(0.86, 0.27, 0.07), float3(1.0, 0.72, 0.23), 1.0 - a);
        strength = exp(-a * 4.1) * (0.048 + 0.23 * structure + 0.16 * pow(d, 8.0)) * smoothstep(0.27, 0.63, cluster);
        size = 1.31 + 2.1 * pow(d, 7.0);
    } else {
        uint lane = (id - 29200u) / 880u;
        float u = fract((float((id - 29200u) % 880u) + a) / 880.0 + g.time * (0.11 + b * 0.07));
        SolarProminence flare = solarProminence(lane, u, c, d, g.time);
        if (flare.strength <= 0.0) return {float4(2, 2, 0, 1), 1, float3(0), 0};
        point = flare.point * bodies[0].w;
        float footprint = bodies[0].w * solarScale(solarView(float3(0), s).z, s) / g.pixelScale;
        float exposure = mix(0.23, 1.29, smoothstep(14.0, 108.0, footprint));
        color = mix(float3(0.98, 0.25, 0.054), float3(1.0, 0.78, 0.39), flare.heat);
        strength = flare.strength * exposure * (0.52 + 0.61 * pow(a, 5.0));
        size = 1.23 + 1.96 * pow(b, 6.0);
    }
    float3 view = solarView(point, s);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || solarHidden(screen, view.z, solarBodyCount, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    return {float4(pixelPosition(screen, g), 0, 1), size * g.pixelScale, color, strength * s.projection.w};
}
"""
