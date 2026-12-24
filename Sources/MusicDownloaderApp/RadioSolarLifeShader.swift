// Life on the Moon and Mars, drawn as particles. Appended last so it can reuse
// the solar projectors, planet table and particle helpers defined above.
let radioSolarLifeShader = """
constant uint lifeMoonBody = 9u;
constant uint lifeMarsBody = 4u;

struct LifeGround {
    float3 center;
    float3 normal;
    float3 east;
    float3 north;
    float3 centerView;
    float radius;
    float detail;
};

// Spin a body-fixed direction exactly like solarBodyVertex turns its surface
// particles: rotate around the local axis, then apply the axial tilt.
float3 lifeSpin(uint body, float3 local, float time) {
    const float spins[10] = {0.12, 0.08, -0.07, 0.23, 0.21, 0.40, 0.34, -0.28, 0.30, 0.09};
    float angle = time * spins[body];
    float c = cos(angle), sn = sin(angle);
    float3 turned = float3(local.x * c + local.z * sn, local.y, local.z * c - local.x * sn);
    return solarAxis(turned, body);
}

// Pin the figures to body-fixed ground so they ride the planet's spin, and fade
// them in only once the host planet is large enough on screen.
LifeGround lifeGround(uint body, constant Globe &g, constant SolarSystem &s,
                      constant float4 *bodies) {
    LifeGround ground;
    ground.center = bodies[body].xyz;
    ground.radius = bodies[body].w;
    float3 anchor = solarSphere(0.906, 0.0);
    ground.normal = anchor;
    ground.east = normalize(cross(float3(0.0, 1.0, 0.0), anchor));
    ground.north = normalize(cross(anchor, ground.east));
    ground.centerView = solarView(ground.center, s);
    float apparent = ground.radius * solarScale(ground.centerView.z, s) / g.pixelScale;
    ground.detail = smoothstep(9.0, 52.0, apparent) * s.projection.w;
    return ground;
}

// How squarely a surface point faces the camera; figures fade out well before
// the limb so nothing hangs past the horizon as the planet spins.
float lifeFacing(LifeGround ground, float3 worldNormal, constant SolarSystem &s) {
    float3 eye = normalize(float3(0.0, 0.0, s.target.w) - ground.centerView);
    return dot(orient(worldNormal, s.orientation), eye);
}

// Particles the spin has carried past the limb sit behind the planet.
bool lifeBackside(float3 view, LifeGround ground) {
    return view.z < ground.centerView.z;
}

float lifeRim(float3 view, LifeGround ground) {
    return smoothstep(0.0, 0.12, (view.z - ground.centerView.z) / max(ground.radius, 0.0001));
}

float lifeVisible(LifeGround ground, float3 worldNormal, float3 view, constant SolarSystem &s) {
    return smoothstep(0.25, 0.50, lifeFacing(ground, worldNormal, s)) * lifeRim(view, ground);
}

float3 lifeWander(LifeGround ground, float3 anchor, float w, float amplitude, float seed) {
    float x = amplitude * (0.35 * sin(w * 0.21 + seed) + 0.14 * sin(w * 0.57 + seed * 2.3 + 1.7));
    float z = amplitude * (0.22 * sin(w * 0.17 + seed * 1.4 + 0.9) + 0.09 * sin(w * 0.63 + seed * 3.1));
    return normalize(anchor + ground.east * x + ground.north * z);
}

float3 lifeHeading(LifeGround ground, float3 anchor, float3 normal, float w,
                   float amplitude, float seed) {
    float3 ahead = lifeWander(ground, anchor, w + 0.09, amplitude, seed);
    float3 tangent = ahead - normal * dot(ahead, normal);
    return length(tangent) > 0.00001 ? normalize(tangent) : ground.east;
}

float3 lifePlace(LifeGround ground, float3 normal, float3 forward, float3 side,
                 float3 local, float scale) {
    float angle = scale / max(ground.radius, 0.0001);
    float3 direction = normalize(normal + forward * (local.x * angle) + side * (local.z * angle));
    return ground.center + direction * (ground.radius + local.y * scale);
}

// A Chinese flag planted on the Moon: white pole and dust, red cloth, golden stars.
// The base is fixed to the ground and rides the Moon's spin; the cloth ripples
// outward from the pole.
vertex Particle solarFlagVertex(uint id [[vertex_id]],
                                const device float4 *points [[buffer(0)]],
                                constant Globe &g [[buffer(1)]],
                                constant SolarSystem &s [[buffer(2)]],
                                constant float4 *bodies [[buffer(3)]]) {
    LifeGround ground = lifeGround(lifeMoonBody, g, s, bodies);
    if (ground.detail < 0.004) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float4 model = points[id];
    uint part = uint(model.w + 0.5);
    float3 p = model.xyz;
    float3 normal = normalize(ground.normal + ground.east * 0.10);
    float3 forward = ground.east;
    float3 side = cross(normal, forward);
    if (part == 1u || part == 2u) {
        float reach = clamp((p.x - 0.05) / 0.90, 0.0, 1.0);
        float ripple = reach * reach;
        p.z += ripple * (0.075 * sin(g.time * 2.1 - p.x * 6.2)
                         + 0.028 * sin(g.time * 4.7 + p.y * 7.5));
        p.y += ripple * 0.025 * sin(g.time * 3.3 - p.x * 3.7);
        p.x += ripple * 0.018 * sin(g.time * 4.1 - p.y * 6.0);
    }
    float scale = ground.radius * 0.32;
    float3 worldNormal = lifeSpin(lifeMoonBody, normal, g.time);
    float3 world = lifePlace(ground, worldNormal,
                             lifeSpin(lifeMoonBody, forward, g.time),
                             lifeSpin(lifeMoonBody, side, g.time), p, scale);
    float3 view = solarView(world, s);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || lifeBackside(view, ground)
        || solarHidden(screen, view.z, lifeMoonBody, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float3 sunward = normalize(bodies[0].xyz - ground.center);
    float lit = saturate(dot(worldNormal, sunward));
    float3 color = float3(1.0);
    float strength;
    float size;
    if (part == 1u) {
        color = float3(0.92, 0.14, 0.11);
        strength = ground.detail * (0.36 + 0.20 * lit);
        size = (0.94 + 0.24 * ground.detail) * g.pixelScale;
    } else if (part == 2u) {
        color = float3(1.0, 0.83, 0.30);
        float twinkle = 0.5 + 0.5 * sin(g.time * 2.2 + particleRandom(id + 43u) * 6.2831853);
        strength = ground.detail * (0.66 + 0.30 * twinkle);
        size = (1.30 + 0.20 * twinkle) * g.pixelScale;
    } else if (part == 3u) {
        strength = ground.detail * (0.16 + 0.08 * lit);
        size = (0.84 + 0.16 * ground.detail) * g.pixelScale;
    } else {
        strength = ground.detail * (0.58 + 0.26 * lit);
        size = (1.02 + 0.32 * ground.detail) * g.pixelScale;
    }
    return {float4(pixelPosition(screen, g), 0, 1), size, color,
            strength * lifeVisible(ground, worldNormal, view, s)};
}

// The rover circles a body-fixed spot clear of the base, riding the spin.
float3 lifeRoverAnchor(LifeGround ground) {
    return normalize(ground.normal - ground.east * 0.62 - ground.north * 0.30);
}

vertex Particle solarRoverVertex(uint id [[vertex_id]],
                                 const device float4 *points [[buffer(0)]],
                                 constant Globe &g [[buffer(1)]],
                                 constant SolarSystem &s [[buffer(2)]],
                                 constant float4 *bodies [[buffer(3)]]) {
    LifeGround ground = lifeGround(lifeMarsBody, g, s, bodies);
    if (ground.detail < 0.004) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float4 model = points[id];
    float3 anchor = lifeRoverAnchor(ground);
    float w = g.time * 0.5;
    float3 normal = lifeWander(ground, anchor, w, 0.55, 1.7);
    float3 forward = lifeHeading(ground, anchor, normal, w, 0.55, 1.7);
    float3 side = normalize(cross(normal, forward));
    float3 p = model.xyz;
    uint part = uint(model.w + 0.5);
    p.y += 0.012 * sin(w * 11.0) + 0.008 * sin(w * 23.0 + 1.2);
    if (part == 2u) {
        p.y += 0.012 * sin(w * 30.0 + p.x * 9.0);
    } else if (part == 3u) {
        p.z += 0.05 * sin(g.time * 0.8);
    }
    float scale = ground.radius * 0.130;
    float3 worldNormal = lifeSpin(lifeMarsBody, normal, g.time);
    float3 world = lifePlace(ground, worldNormal,
                             lifeSpin(lifeMarsBody, forward, g.time),
                             lifeSpin(lifeMarsBody, side, g.time), p, scale);
    float3 view = solarView(world, s);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || lifeBackside(view, ground)
        || solarHidden(screen, view.z, lifeMarsBody, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float3 sunward = normalize(bodies[0].xyz - ground.center);
    float lit = saturate(dot(worldNormal, sunward));
    float shimmer = pow(particleRandom(id * 7u + 83u), 8.0);
    float strength = ground.detail * (0.58 + 0.46 * lit + 0.40 * shimmer);
    float size = (1.02 + 0.40 * ground.detail + 0.8 * shimmer) * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), size, float3(1.0),
            strength * lifeVisible(ground, worldNormal, view, s)};
}

// Wheel tracks trail the rover by sampling its path at past times. Prints fade over
// about twenty seconds, with tread blocks and grit so the ruts read as disturbed dust.
vertex Particle solarTrailVertex(uint id [[vertex_id]],
                                 constant Globe &g [[buffer(1)]],
                                 constant SolarSystem &s [[buffer(2)]],
                                 constant float4 *bodies [[buffer(3)]]) {
    LifeGround ground = lifeGround(lifeMarsBody, g, s, bodies);
    if (ground.detail < 0.05) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float lane = (id & 1u) == 0u ? -1.0 : 1.0;
    float age = 0.4 + float(id / 2u) * 0.082;
    float3 anchor = lifeRoverAnchor(ground);
    float w = (g.time - age) * 0.5;
    float3 normal = lifeWander(ground, anchor, w, 0.55, 1.7);
    float3 forward = lifeHeading(ground, anchor, normal, w, 0.55, 1.7);
    float3 side = normalize(cross(normal, forward));
    float scale = ground.radius * 0.130;
    float grit = particleRandom(id * 3u + 17u) - 0.5;
    float tread = 0.5 + 0.5 * sin(age * 9.0 + lane * 1.9);
    float3 direction = normalize(normal + side * ((lane * 0.46 + grit * 0.09) * scale / ground.radius));
    float3 worldNormal = lifeSpin(lifeMarsBody, direction, g.time);
    float3 world = ground.center
        + worldNormal * (ground.radius + ground.radius * (0.004 + 0.002 * (grit + 0.5)));
    float3 view = solarView(world, s);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || lifeBackside(view, ground)
        || solarHidden(screen, view.z, lifeMarsBody, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float fade = smoothstep(0.4, 1.3, age) * (1.0 - smoothstep(11.0, 20.0, age));
    float strength = ground.detail * fade * (0.38 + 0.20 * tread);
    float size = (1.0 + 0.26 * tread) * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), size, float3(1.0),
            strength * lifeVisible(ground, worldNormal, view, s)};
}

// A human base under construction: finished domes, a half-built shell with ribs and
// scaffolding, a slewing crane, beacons and welding sparks. All particles are white.
vertex Particle solarBaseVertex(uint id [[vertex_id]],
                                const device float4 *points [[buffer(0)]],
                                constant Globe &g [[buffer(1)]],
                                constant SolarSystem &s [[buffer(2)]],
                                constant float4 *bodies [[buffer(3)]]) {
    LifeGround ground = lifeGround(lifeMarsBody, g, s, bodies);
    if (ground.detail < 0.004) return {float4(2, 2, 0, 1), 1, float3(0), 0};
    float4 model = points[id];
    uint part = uint(model.w + 0.5);
    float3 p = model.xyz;
    float3 normal = normalize(ground.normal + ground.east * 0.48 + ground.north * 0.30);
    float3 forward = cross(float3(0.0, 1.0, 0.0), normal);
    forward = length(forward) < 0.001 ? ground.east : normalize(forward);
    float3 side = cross(normal, forward);
    float scale = ground.radius * 0.26;
    float sparkle = 0.0;
    if (part == 5u) {
        float slewing = 0.62 * sin(g.time * 0.17);
        float2 pivot = float2(0.85, -0.12);
        float2 rel = p.xz - pivot;
        float c = cos(slewing), sn = sin(slewing);
        p.xz = pivot + float2(rel.x * c - rel.y * sn, rel.x * sn + rel.y * c);
    } else if (part == 8u) {
        float phase = particleRandom(id + 977u);
        sparkle = pow(0.5 + 0.5 * sin(g.time * (2.6 + 4.2 * phase) + phase * 24.0), 8.0);
    } else if (part == 7u || part == 3u) {
        float phase = particleRandom(id + 31u);
        sparkle = 0.22 + 0.55 * pow(0.5 + 0.5 * sin(g.time * 1.35 + phase * 20.0), 4.0);
    }
    float3 worldNormal = lifeSpin(lifeMarsBody, normal, g.time);
    float3 world = lifePlace(ground, worldNormal,
                             lifeSpin(lifeMarsBody, forward, g.time),
                             lifeSpin(lifeMarsBody, side, g.time), p, scale);
    float3 view = solarView(world, s);
    float2 screen = solarScreen(view, s);
    if (any(abs(pixelPosition(screen, g)) > 1.05) || lifeBackside(view, ground)
        || solarHidden(screen, view.z, lifeMarsBody, s, bodies)) {
        return {float4(2, 2, 0, 1), 1, float3(0), 0};
    }
    float weight = part == 1u ? 0.58 : (part == 0u ? 0.78 : 0.92);
    float3 sunward = normalize(bodies[0].xyz - ground.center);
    float lit = saturate(dot(worldNormal, sunward));
    float shimmer = pow(particleRandom(id * 5u + 61u), 7.0);
    float strength = ground.detail * (weight * (0.30 + 0.55 * lit) + 0.75 * sparkle + 0.20 * shimmer);
    float size = (1.06 + 0.5 * ground.detail + 1.3 * sparkle + 0.5 * shimmer) * g.pixelScale;
    return {float4(pixelPosition(screen, g), 0, 1), size, float3(1.0),
            strength * lifeVisible(ground, worldNormal, view, s)};
}
"""