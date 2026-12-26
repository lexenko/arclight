extension ShaderSource {
    static let projection = """
        struct ProjectorU {
            float4 rightSlope;   // world right, tan(outer half angle)
            float4 downSlice;    // world down, 1 + array slice (0 disables projection)
            float4 aperture;     // half extents in world px, shadow strength, haze
            float4 driftScale;   // world drift since in-point, inverse eddy size
            float4 depth;        // perspective A, B, turbulence, near plane
        };

        fragment DOut mesh_shadow_fs(MOut in [[stage_in]], constant MeshU& u [[buffer(0)]],
                                      constant FrameU& f [[buffer(1)]], texture2d<float> tex [[texture(0)]],
                                      sampler s [[sampler(0)]]) {
            float alpha = u.color.a;
            if (u.light.w > 0.5) alpha *= tex.sample(s, in.uv).a;
            if (alpha < 0.5) discard_fragment();
            return pushedDepth(in.vz, f);
        }

        constexpr sampler visibilitySampler(coord::normalized, address::clamp_to_edge, filter::linear,
                                            compare_func::less_equal);
        constexpr sampler blockerSampler(coord::normalized, address::clamp_to_edge, filter::nearest);
        constexpr sampler latticeSampler(coord::normalized, address::repeat, filter::linear);

        static float3 lightFrame(float3 v, ProjectorU p, float3 axis) {
            return float3(dot(v, p.rightSlope.xyz), dot(v, p.downSlice.xyz), dot(v, axis));
        }

        // Tiled, smooth value noise. The lattice has 64 cells in each direction.
        static float4 latticeAt(texture3d<float> noise, float3 q) {
            float3 f = fract(q);
            return noise.sample(latticeSampler, (floor(q) + 0.5 + f*f*(3.0-2.0*f)) / 64.0, level(0)) - 0.5;
        }

        static float phaseAt(float2 pixel) {
            return fract(52.982 * fract(dot(pixel, float2(0.06711056, 0.00583715))));
        }

        static float2 rotateTap(float2 v) {
            return float2(-0.73736888*v.x - 0.67549029*v.y, 0.67549029*v.x - 0.73736888*v.y);
        }

        // Perspective depth is affine across a planar receiver. Compare against the receiver
        // plane at each tap, so broad filters on sloping floors don't shadow the floor itself.
        static float projectedVisibility(depth2d_array<float> maps, ProjectorU p, float3 axis, float3 rel,
                                         float3 normal, float2 pixel) {
            if (p.downSlice.w < 1 || p.aperture.z <= 0.0) return 1.0;
            float3 q = lightFrame(rel, p, axis);
            if (q.z <= p.depth.w) return 1.0;
            uint slice = uint(p.downSlice.w) - 1;
            float slope = 2.0 * p.rightSlope.w;
            float2 uv = 0.5 + q.xy / (slope * q.z);
            float texel = 1.0 / float(maps.get_width());
            float3 n = lightFrame(normal, p, axis);
            float plane = dot(n, q);
            float2 grad = -p.depth.y * slope * n.xy / min(plane, -0.02*q.z);
            float bias = texel * (0.9 * (abs(grad.x) + abs(grad.y)) + 0.2 * p.depth.y * slope / q.z);
            float ref = p.depth.x - p.depth.y / q.z - max(bias, 1.2e-7);
            float center = maps.sample_compare(visibilitySampler, uv, slice, ref);
            float2 sourceUV = p.aperture.xy / (q.z * slope);
            if (max(sourceUV.x, sourceUV.y) < texel * 0.5) return mix(1.0, center, p.aperture.z);

            // Estimate blocker distance, then grow the penumbra with the blocker/receiver gap.
            // A quadratic search puts extra samples near contacts. A fixed phase avoids temporal noise.
            float angle = phaseAt(pixel) * 6.2831853;
            float2 v = float2(cos(angle), sin(angle));
            float2 search = min(sourceUV, 0.09);
            float blocked = 0.0, sum = 0.0;
            for (int i = 0; i < 16; ++i) {
                float f = float(i) / 15.0;
                float2 delta = v * search * f * f;
                float d = maps.sample(blockerSampler, uv + delta, slice, level(0));
                float receiver = min(ref + dot(delta, grad), 1.0);
                if (d < receiver) {
                    // Inverse depths give (receiverZ - blockerZ) / blockerZ directly.
                    sum += min((receiver - d) / max(p.depth.x - receiver, 1e-6), 4.0);
                    blocked += 1.0;
                }
                v = rotateTap(v);
            }
            if (blocked == 0.0) return mix(1.0, center, p.aperture.z);
            float2 radius = clamp(sourceUV * (sum / blocked), 0.65 * texel, 0.12);
            float visibility = 0;
            for (int i = 0; i < 32; ++i) {
                float2 delta = v * radius * sqrt((float(i) + 0.5) / 32.0);
                float receiver = min(ref + dot(delta, grad), 1.0);
                visibility += maps.sample_compare(visibilitySampler, uv + delta, slice, receiver);
                v = rotateTap(v);
            }
            return mix(1.0, visibility / 32.0, p.aperture.z);
        }
        """
}
