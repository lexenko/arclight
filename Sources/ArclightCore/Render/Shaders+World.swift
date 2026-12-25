extension ShaderSource {
    static let world = """
        // ---- Instanced 3D: sprites, shadows, beams, light pools -----------------
        // Quad instance: base point + two world-space edge vectors.
        // extra: rim colour (linear rgb), rim-layer v offset in the atlas (0 = none).
        struct QuadI { float4 pos; float4 a; float4 b; float4 uv; float4 color; float4 extra; };

        // Sprite/shadow/beam: corner = pos + a * (u - 0.5) + b * v  (v = 0 at the base).
        vertex IOut quad_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                            const device QuadI* inst [[buffer(0)]], constant float4x4& vp [[buffer(2)]]) {
            QuadI q = inst[iid];
            float2 c = float2((vid & 1) ? 1.0 : 0.0, (vid & 2) ? 1.0 : 0.0);
            float3 p = q.pos.xyz + q.a.xyz * (c.x - 0.5) + q.b.xyz * c.y;
            IOut o;
            o.pos = vp * float4(p, 1);
            o.vz = o.pos.w;
            o.uv = float2(mix(q.uv.x, q.uv.z, c.x), mix(q.uv.w, q.uv.y, c.y));
            o.color = q.color;
            o.params = float4(c, q.pos.w, 0);
            o.extra = q.extra;
            return o;
        }

        fragment FOut sprite_fs(IOut in [[stage_in]], constant FrameU& f [[buffer(1)]],
                                texture2d<float> atlas [[texture(0)]], sampler s [[sampler(0)]]) {
            float4 t = atlas.sample(s, in.uv);
            float4 c = t * in.color;
            float rim = in.params.z;  // lit * rim strength
            if (in.extra.w > 0) {
                // Drawn highlight strokes along the top edges (vector items), composited over the ink.
                float ra = atlas.sample(s, in.uv + float2(0, in.extra.w)).a * rim * in.color.a;
                c = float4(in.extra.rgb * ra, ra) + c * (1.0 - ra);
            } else {
                // Fallback for glyph/image items: brighten the top of the sprite.
                c.rgb += t.a * in.color.a * rim * pow(saturate(in.params.y), 3.0);
            }
            return finish(c, in.vz, in.pos.xy, f);
        }

        static float dustHash(float2 cell) {
            return fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);
        }

        static float shaftDust(float2 uv, float time) {
            float2 p = uv * float2(19.0, 31.0) + time * float2(0.12, -0.24);
            float2 cell = floor(p), f = smoothstep(float2(0), float2(1), fract(p));
            float a = mix(dustHash(cell), dustHash(cell + float2(1, 0)), f.x);
            float b = mix(dustHash(cell + float2(0, 1)), dustHash(cell + float2(1, 1)), f.x);
            return 0.89 + 0.22 * mix(a, b, f.y);
        }

        // Soft-edged atmospheric beam. Aimed beams use interpolated UVs and scene time for dust.
        fragment FOut beam_fs(IOut in [[stage_in]], constant FrameU& f [[buffer(1)]]) {
            float2 uv = in.extra.w > 0.0 ? in.uv : in.params.xy;
            float x = abs(uv.x * 2.0 - 1.0);
            float v = uv.y;
            float a;
            if (in.extra.w > 0.0) {
                float w = mix(0.32, 1.0, v);
                a = (1.0 - smoothstep(w * 0.18, w, x)) * smoothstep(0.0, 0.08, v) * pow(1.0 - v, 1.25);
                a *= shaftDust(uv, in.extra.x);
            } else {
                float w = mix(1.0, 0.35, v);
                a = (1.0 - smoothstep(w * 0.25, w, x)) * pow(1.0 - v, 1.4);
            }
            return finish(in.color * a, in.vz, in.pos.xy, f);
        }

        // Ground decal centred on pos with half-axes a and b.
        vertex IOut decal_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                             const device QuadI* inst [[buffer(0)]], constant float4x4& vp [[buffer(2)]]) {
            QuadI q = inst[iid];
            float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
            float3 p = q.pos.xyz + q.a.xyz * c.x + q.b.xyz * c.y;
            IOut o;
            o.pos = vp * float4(p, 1);
            o.vz = o.pos.w;
            o.uv = c;
            o.color = q.color;
            o.params = q.uv; // x: softness, y: falloff power
            o.extra = q.extra;
            return o;
        }

        fragment FOut pool_fs(IOut in [[stage_in]], constant FrameU& f [[buffer(1)]]) {
            float d = length(in.uv);
            float a = 1.0 - smoothstep(1.0 - in.params.x, 1.0, d);
            a *= pow(saturate(1.0 - d * d * 0.35), in.params.y);
            return finish(in.color * a, in.vz, in.pos.xy, f);
        }

        // Light cones: convex hull of the lamp point and the pool circle, built on the CPU in clip space.
        // pos = (ndc.x, ndc.y, gradient coordinate 0 at lamp -> 1 at pool centre, view depth).
        struct ConeV { float4 pos; float4 color; };
        struct ConeOut { float4 pos [[position]]; float g [[center_no_perspective]]; float vz; float4 color [[flat]]; };

        vertex ConeOut cone_vs(uint vid [[vertex_id]], const device ConeV* v [[buffer(0)]]) {
            ConeV q = v[vid];
            ConeOut o; o.pos = float4(q.pos.xy, 0.5, 1); o.g = q.pos.z; o.vz = q.pos.w; o.color = q.color; return o;
        }

        fragment FOut cone_fs(ConeOut in [[stage_in]], constant FrameU& f [[buffer(1)]]) {
            // Cone gradient: 0 at the lamp, 0.05 at 55%, 0.14 at the pool (scaled by color.a = intensity).
            float g = saturate(in.g);
            float a = g < 0.55 ? mix(0.0, 0.05, g / 0.55) : mix(0.05, 0.14, (g - 0.55) / 0.45);
            return finish(float4(in.color.rgb * a * in.color.a, 0), in.vz, in.pos.xy, f);
        }

        struct LightConeU {
            float4x4 viewProj;
            float4 originLength, directionRadius, rightTime, eyeInside, color;
        };
        struct LightConeOut {
            float4 pos [[position]];
            float3 wpos;
            float3 normal [[flat]];
            float vz;
        };

        // The closed cone bounds rasterization and supplies scene depth. Each sector has one side and one cap triangle.
        vertex LightConeOut light_cone_vs(uint vid [[vertex_id]], constant LightConeU& u [[buffer(0)]]) {
            const float step = 6.283185307 / 32.0;
            uint corner = vid % 3;
            bool cap = vid % 6 >= 3;
            float sector = float(vid / 6);
            float angle = (sector + (corner == 2 ? 1.0 : 0.0)) * step;
            float middle = (sector + 0.5) * step;
            float3 axis = u.directionRadius.xyz, right = u.rightTime.xyz, up = cross(axis, right);
            float3 origin = u.originLength.xyz;
            float3 end = origin + axis * u.originLength.w;
            float3 rim = (right * cos(angle) + up * sin(angle)) * u.directionRadius.w;
            LightConeOut o;
            o.wpos = corner == 0 ? (cap ? end : origin) : end + rim;
            o.normal = cap ? axis : right * cos(middle) + up * sin(middle)
                - axis * (cos(step * 0.5) * u.directionRadius.w / u.originLength.w);
            o.pos = u.viewProj * float4(o.wpos, 1);
            o.vz = o.pos.w;
            return o;
        }

        static void coneHit(float t, float axial, thread float2& span) {
            if (t >= 0.0 && axial >= -1e-5 && axial <= 1.0 + 1e-5) {
                span = float2(min(span.x, t), max(span.y, t));
            }
        }

        fragment FOut light_cone_fs(LightConeOut in [[stage_in]], constant LightConeU& u [[buffer(0)]],
                                    constant FrameU& f [[buffer(1)]]) {
            float3 ray = normalize(in.wpos - u.eyeInside.xyz);
            bool inside = u.eyeInside.w > 0.0;
            if ((dot(in.normal, ray) > 0.0) != inside) discard_fragment();

            // Work in cone lengths. Intersect the ray with the side and the circular end cap.
            float3 axis = u.directionRadius.xyz;
            float3 origin = (u.eyeInside.xyz - u.originLength.xyz) / u.originLength.w;
            float slope = u.directionRadius.w / u.originLength.w, slope2 = slope * slope;
            float h = dot(origin, axis), dh = dot(ray, axis);
            float3 radial = origin - h * axis, dr = ray - dh * axis;
            float a = dot(dr, dr) - slope2 * dh * dh;
            float b = dot(radial, dr) - slope2 * h * dh;
            float c = dot(radial, radial) - slope2 * h * h;
            float2 span = float2(inside ? 0.0 : INFINITY, 0.0);
            float d = b * b - a * c;
            if (abs(a) > 1e-7 && d >= 0.0) {
                float root = sqrt(d);
                float t0 = (-b - root) / a, t1 = (-b + root) / a;
                coneHit(t0, h + t0 * dh, span);
                coneHit(t1, h + t1 * dh, span);
            } else if (abs(a) <= 1e-7 && abs(b) > 1e-7) {
                float t = -c / (2.0 * b);
                coneHit(t, h + t * dh, span);
            }
            if (abs(dh) > 1e-7) {
                float t = (1.0 - h) / dh;
                float3 cap = radial + t * dr;
                if (dot(cap, cap) <= slope2) coneHit(t, 1.0, span);
            }
            if (span.y <= span.x) discard_fragment();

            float3 samplePoint = origin + ray * (0.5 * (span.x + span.y));
            float v = saturate(dot(samplePoint, axis));
            float thickness = 1.0 - exp(-1.5 * (span.y - span.x) / max(slope, 0.01));
            float dust = shaftDust(float2(dot(samplePoint, u.rightTime.xyz) / slope, v), u.rightTime.w);
            float scatter = thickness * smoothstep(0.0, 0.06, v) * pow(1.0 - v, 1.25) * dust;
            return finish(u.color * scatter, in.vz, in.pos.xy, f);
        }
        """
}
