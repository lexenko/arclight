extension ShaderSource {
    static let space = """
        // ---- Depth for 3D cards ------------------------------------------------
        // Each 3D card is drawn in list order (colour, depth tested), then again into depth only: where it is at
        // least half covered it writes its depth, pushed back by FrameU.misc.z (a fraction of the view depth) so
        // layers stacked on the same plane still draw over it in list order.
        // FrameU.misc: x = far/(far-near), y = near*far/(far-near) (view depth -> window depth), z = push.
        struct DOut { float depth [[depth(any)]]; };

        static DOut pushedDepth(float vz, constant FrameU& f) {
            DOut o;
            float v = max(vz * (1.0 + f.misc.z), 1e-4);
            o.depth = saturate(f.misc.x - f.misc.y / v);
            return o;
        }

        fragment DOut tex_depth_fs(VOut in [[stage_in]], constant TexU& u [[buffer(0)]], constant FrameU& f [[buffer(1)]],
                                   texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]]) {
            if (in.local.x < u.clip.x || in.local.y < u.clip.y || in.local.x > u.clip.z || in.local.y > u.clip.w) discard_fragment();
            float4 t = tex.sample(s, in.uv);
            float a = u.mode.x < 0.5 ? u.color.a * t.r : t.a * u.color.a;
            if (a < 0.5) discard_fragment();
            return pushedDepth(in.vz, f);
        }

        struct WorldLight { float4 positionRange; float4 colorInner; float4 directionOuter; };
        struct LightsU {
            float4 sky;       // rgb: hemisphere tint, w: enhanced shading enabled
            float4 ground;
            float4 eyeCount;  // xyz: world camera, w: active light count
            WorldLight lights[8];
        };
        struct MOut { float4 pos [[position]]; float3 n; float3 wpos; float2 uv; float vz; };

        static float lightSpecular(float3 N, float3 L, float3 V, float roughness) {
            float3 halfDir = L + V;
            float3 H = halfDir * rsqrt(max(dot(halfDir, halfDir), 1e-8));
            float fresnel = 0.04 + 0.96 * powr(1.0 - saturate(dot(V, H)), 5.0);
            float highlight = powr(saturate(dot(N, H)), mix(80.0, 8.0, roughness));
            return fresnel * highlight * (1.0 - 0.65 * roughness);
        }

        static float3 litSurface(float4 base, float3 wpos, float3 N, float3 V, float3 key, float shade,
                                 float roughness, constant LightsU& u, thread const float* visibility = nullptr) {
            float3 hemisphere = mix(u.ground.rgb, u.sky.rgb, saturate(0.5 - 0.5 * N.y)); // negative Y is up
            float wrap = saturate((dot(N, key) + 0.35) / 1.35);
            float3 diffuse = (1.0 - shade) * hemisphere + shade * wrap;
            float3 spec = float3(0.35 * shade * saturate(dot(N, key)) * lightSpecular(N, key, V, roughness));
            for (uint i = 0; i < uint(u.eyeCount.w); ++i) {
                WorldLight light = u.lights[i];
                float3 delta = light.positionRange.xyz - wpos;
                float d2 = dot(delta, delta);
                float3 normalizedDelta = delta / light.positionRange.w;
                float ratio = dot(normalizedDelta, normalizedDelta);
                if (ratio >= 1.0) continue;
                float3 L = delta * rsqrt(max(d2, 1e-8));
                float lambert = saturate(dot(N, L));
                if (lambert <= 0.0) continue;
                // Soften the inverse-square singularity at the fixture and ease to zero at the range limit.
                float cutoff = 1.0 - ratio * ratio;
                float attenuation = 0.04 * cutoff * cutoff / (ratio + 0.01);
                if (light.directionOuter.w >= 0.0) {
                    float angle = dot(light.directionOuter.xyz, -L);
                    attenuation *= smoothstep(light.directionOuter.w, light.colorInner.w, angle);
                    if (attenuation <= 0.0) continue;
                }
                float3 energy = light.colorInner.rgb * (attenuation * lambert);
                if (visibility) energy *= visibility[i];
                diffuse += energy;
                spec += energy * lightSpecular(N, L, V, roughness);
            }
            return base.rgb * diffuse + base.a * spec;
        }

        struct BoxU {
            float4x4 mvp, world;
            float4 rect, color, normal, light, params; // light.w: shade; params: tile.xy, roughness
        };

        vertex MOut box_vs(uint vid [[vertex_id]], constant BoxU& u [[buffer(0)]]) {
            float2 uv = float2((vid & 1) ? 1.0 : 0.0, (vid & 2) ? 1.0 : 0.0);
            float4 p = float4(u.rect.xy + uv * u.rect.zw, 0, 1);
            MOut o;
            o.pos = u.mvp * p;
            o.wpos = (u.world * p).xyz;
            o.n = u.normal.xyz;
            o.uv = uv;
            o.vz = o.pos.w;
            return o;
        }

        // Take gradients before wrapping the tile coordinates to avoid seams at mip boundaries.
        static float4 boxSample(float2 uv, constant BoxU& u, texture2d<float> tex, sampler s) {
            float2 t = uv * max(u.params.xy, float2(1e-3));
            return tex.sample(s, fract(t), gradient2d(dfdx(t), dfdy(t)));
        }

        fragment DOut box_depth_fs(MOut in [[stage_in]], constant BoxU& u [[buffer(0)]],
                                   constant FrameU& f [[buffer(1)]], texture2d<float> tex [[texture(0)]],
                                   sampler s [[sampler(0)]]) {
            if (boxSample(in.uv, u, tex, s).a * u.color.a < 0.5) discard_fragment();
            return pushedDepth(in.vz, f);
        }

        fragment FOut box_tex_fs(MOut in [[stage_in]], constant BoxU& u [[buffer(0)]], constant FrameU& f [[buffer(1)]],
                                 constant LightsU& lights [[buffer(2)]], texture2d<float> tex [[texture(0)]],
                                 sampler s [[sampler(0)]]) {
            float4 c = boxSample(in.uv, u, tex, s);
            float4 base = float4(c.rgb * c.a, c.a) * u.color;
            float3 V = normalize(lights.eyeCount.xyz - in.wpos);
            c.rgb = litSurface(base, in.wpos, in.n, V, u.light.xyz, u.light.w, u.params.z, lights);
            if (u.params.w > 0.0) c.rgb += base.rgb * u.params.w;
            return finish(float4(c.rgb, base.a), in.vz, in.pos.xy, f);
        }

        // The original box path uses a premultiplied per-face tint and the textured card's interpolation.
        fragment FOut box_legacy_fs(VOut in [[stage_in]], constant TexU& u [[buffer(0)]],
                                    constant FrameU& f [[buffer(1)]], texture2d<float> tex [[texture(0)]],
                                    sampler s [[sampler(0)]]) {
            float2 t = in.uv * max(u.mode.yz, float2(1e-3));
            float4 c = tex.sample(s, fract(t), gradient2d(dfdx(t), dfdy(t)));
            c = float4(c.rgb * c.a, c.a) * u.color;
            return finish(c, in.vz, in.pos.xy, f);
        }

        // A relief image: a cols x rows grid over the picture's rect (TexU.mode.y, .z), each vertex pushed towards
        // the camera (local -z) by the depth map (white = near) times mode.w px. Six vertices per cell.
        vertex VOut relief_vs(uint vid [[vertex_id]], constant TexU& u [[buffer(0)]],
                              texture2d<float> depth [[texture(0)]], sampler s [[sampler(0)]]) {
            uint cols = uint(max(u.mode.y, 1.0)), rows = uint(max(u.mode.z, 1.0));
            uint cell = vid / 6, k = vid % 6;
            uint cx = cell % cols, cy = cell / cols;
            // Two triangles: (0,0) (1,0) (0,1) and (1,0) (1,1) (0,1).
            const uint2 corner[6] = { uint2(0, 0), uint2(1, 0), uint2(0, 1), uint2(1, 0), uint2(1, 1), uint2(0, 1) };
            float2 uv = float2(float(cx + corner[k].x) / float(cols), float(cy + corner[k].y) / float(rows));
            float d = depth.sample(s, uv, level(0)).r;
            float4 p = u.unit * float4(u.rect.xy + uv * u.rect.zw, -d * u.mode.w, 1);
            VOut o;
            o.pos = u.mvp * p;
            o.local = p.xy;
            o.uv = uv;
            o.vz = o.pos.w;
            return o;
        }

        // ---- Models -------------------------------------------------------------
        struct MeshV { float4 pos; float4 normal; float4 uv; };
        struct MeshU {
            float4x4 mvp;
            float4x4 world;
            float4 color;   // premultiplied tint
            float4 light;   // direction towards the light (world), w: textured
            float4 eye;     // camera position (world), w: material (0 matte, 1 glossy, 2 clay)
            float4 params;  // shade, rim, roughness, enhanced shading flag
            float4 extra;   // x: emissive
        };

        static float3 transformNormal(float4x4 world, float3 n) {
            // Inverse transpose up to length, including the sign of a mirrored transform.
            float3 a = world[0].xyz, b = world[1].xyz, c = world[2].xyz;
            float3 x = cross(b, c);
            float3 result = float3x3(x, cross(c, a), cross(a, b)) * n;
            return dot(a, x) < 0.0 ? -result : result;
        }

        vertex MOut mesh_vs(uint vid [[vertex_id]], constant MeshU& u [[buffer(0)]],
                            const device MeshV* v [[buffer(1)]]) {
            MeshV x = v[vid];
            MOut o;
            o.pos = u.mvp * float4(x.pos.xyz, 1);
            o.wpos = (u.world * float4(x.pos.xyz, 1)).xyz;
            o.n = u.params.w > 0.0 ? transformNormal(u.world, x.normal.xyz) : (u.world * float4(x.normal.xyz, 0)).xyz;
            o.uv = x.uv.xy;
            o.vz = o.pos.w;
            return o;
        }

        // A moving model: each vertex is carried by up to four matrices of the pose's palette.
        struct SkinV { float4 pos; float4 normal; float4 uv; float4 slots; float4 weights; };

        vertex MOut mesh_skin_vs(uint vid [[vertex_id]], constant MeshU& u [[buffer(0)]],
                                 const device SkinV* v [[buffer(1)]], const device float4x4* pal [[buffer(2)]]) {
            SkinV x = v[vid];
            float4x4 m = pal[uint(x.slots.x)] * x.weights.x + pal[uint(x.slots.y)] * x.weights.y
                       + pal[uint(x.slots.z)] * x.weights.z + pal[uint(x.slots.w)] * x.weights.w;
            float3 p = (m * float4(x.pos.xyz, 1)).xyz;
            // Inverse transpose (cofactors), so normals stay right under uneven scale.
            float3 n = transformNormal(m, x.normal.xyz);
            n = length(n) > 1e-12 ? normalize(n) : float3(0);
            MOut o;
            o.pos = u.mvp * float4(p, 1);
            o.wpos = (u.world * float4(p, 1)).xyz;
            o.n = u.params.w > 0.0 ? transformNormal(u.world, n) : (u.world * float4(n, 0)).xyz;
            o.uv = x.uv.xy;
            o.vz = o.pos.w;
            return o;
        }

        fragment FOut mesh_fs(MOut in [[stage_in]], constant MeshU& u [[buffer(0)]], constant FrameU& f [[buffer(1)]],
                              constant LightsU& lights [[buffer(2)]], texture2d<float> tex [[texture(0)]],
                              sampler s [[sampler(0)]]) {
            float4 base = u.color;
            if (u.light.w > 0.5) {
                float4 t = tex.sample(s, in.uv);
                base = float4(t.rgb * t.a, t.a) * u.color;
            }
            float3 V = normalize(u.eye.xyz - in.wpos);
            float3 N = length(in.n) > 1e-6 ? normalize(in.n) : V;
            if (dot(N, V) < 0) N = -N;  // two-sided
            float3 L = normalize(u.light.xyz);
            float shade = u.params.x;
            float m = u.eye.w;
            float3 c;
            if (lights.sky.w > 0.0) {
                c = litSurface(base, in.wpos, N, V, L, shade, u.params.z, lights);
            } else {
                float diff = saturate((dot(N, L) + 0.35) / 1.35);
                c = base.rgb * ((1.0 - shade) + shade * diff);
                if (m > 0.5 && m < 1.5) {
                    float spec = pow(saturate(dot(N, normalize(L + V))), 40.0);
                    c += spec * 0.45 * base.a;
                }
            }
            float rim = u.params.y + (m > 1.5 ? 0.35 : 0.0);
            if (rim > 0) c += pow(1.0 - saturate(dot(N, V)), 3.0) * rim * base.a * 0.6;
            if (u.extra.x > 0.0) c += base.rgb * u.extra.x;
            return finish(float4(c, base.a), in.vz, in.pos.xy, f);
        }

        fragment DOut shape_depth_fs(VOut in [[stage_in]], constant ShapeU& u [[buffer(0)]], constant FrameU& f [[buffer(1)]]) {
            float2 h = max(u.geom.xy * 0.5, float2(1e-3));
            float2 p = in.local;
            float d;
            if (u.extra.x > 0.5) {
                float k0 = length(p / h);
                float k1 = length(p / (h * h));
                d = k1 > 0 ? k0 * (k0 - 1.0) / k1 : -min(h.x, h.y);
            } else {
                float r = min(u.geom.z, min(h.x, h.y));
                float2 q = abs(p) - h + r;
                d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
            }
            float aa = max(length(float2(length(dfdx(p)), length(dfdy(p)))) * 0.7071, 1e-4);
            float fa = u.gradInfo.x > 0.5 ? gradientColor(u, p).a : u.fill.a;
            float a = fa * saturate(0.5 - d / aa);
            float sw = u.geom.w;
            if (sw > 0 && u.stroke.a > 0) a = max(a, u.stroke.a * saturate(0.5 - (abs(d) - sw * 0.5) / aa));
            if (a < 0.5) discard_fragment();
            return pushedDepth(in.vz, f);
        }
        """
}
