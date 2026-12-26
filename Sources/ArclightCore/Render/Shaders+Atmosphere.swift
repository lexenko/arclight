extension ShaderSource {
    static let atmosphere = """
        struct ScatterU { float4 right, down, forward, depth; };

        // Keep the interval for which a + b*t >= 0. Clip against the light frustum
        // before marching so even a narrow shaft occupies the full sampling budget.
        static void clipLight(float a, float b, thread float2& interval) {
            if (b > 1e-7) interval.x = max(interval.x, -a/b);
            else if (b < -1e-7) interval.y = min(interval.y, -a/b);
            else if (a < 0) interval.y = -1;
        }

        // The emitter has finite extent in air too. Reproject a pair of points on
        // its aperture through the nearest blocker. A second probe sees blockers
        // beyond a silhouette even when the central ray just misses the edge.
        static float airVisibility(depth2d_array<float> maps, ProjectorU p, float2 uv,
                                   float z, float2 tap) {
            uint slice = uint(p.downSlice.w) - 1;
            float invZ = p.depth.y / z;
            float ref = p.depth.x - invZ - 1.2e-7;
            float2 aperture = p.aperture.xy / (2.0 * p.rightSlope.w * z);
            if (max(aperture.x,aperture.y) < 0.5 / float(maps.get_width()))
                return maps.sample_compare(visibilitySampler, uv, slice, ref);
            float center = maps.sample(blockerSampler, uv, slice, level(0));
            float2 delta = tap * min(aperture, 0.12);
            float visibility = 0;
            for (int i = 0; i < 2; ++i) {
                float edge = maps.sample(blockerSampler, uv + delta, slice, level(0));
                float gap = saturate((ref - min(center, edge)) / invZ);
                visibility += maps.sample_compare(visibilitySampler, uv + gap * delta, slice, ref);
                delta = -delta;
            }
            return 0.5 * visibility;
        }

        static float integrateLight(WorldLight light, ProjectorU p, float3 eye, float3 ray, float2 interval,
                                    depth2d_array<float> maps, texture3d<float> noise, float phase, uint steps) {
            float3 axis = light.directionOuter.xyz;
            float3 origin = lightFrame(eye - light.positionRange.xyz, p, axis);
            float3 d = lightFrame(ray, p, axis);
            float range = light.positionRange.w;
            float slope = p.rightSlope.w;
            clipLight(origin.z - p.depth.w, d.z, interval);
            clipLight(range - origin.z, -d.z, interval);
            for (uint i = 0; i < 2; ++i) {
                clipLight(slope*origin.z - origin[i], slope*d.z - d[i], interval);
                clipLight(slope*origin.z + origin[i], slope*d.z + d[i], interval);
            }
            if (interval.y <= interval.x) return 0.0;
            float stride = (interval.y - interval.x) / float(steps);
            float sum = 0;
            float2 disk = float2(cos(6.2831853*phase), sin(6.2831853*phase));
            for (uint i = 0; i < steps; ++i) {
                // Distribute the aperture samples over the march, not over time.
                disk = rotateTap(disk);
                float t = interval.x + (float(i) + phase) * stride;
                float3 q = origin + t * d;
                float r2 = dot(q,q);
                float ratio = r2 / (range*range);
                float inv = rsqrt(max(r2, 1e-8));
                float cone = smoothstep(light.directionOuter.w, light.colorInner.w, q.z * inv);
                if (ratio >= 1.0 || cone <= 0.0) continue;
                float2 uv = 0.5 + q.xy / (2.0 * slope * q.z);
                float2 tap = disk * sqrt(fract(0.75487767 * float(i) + 2.17 * phase));
                float visible = airVisibility(maps, p, uv, q.z, tap);
                visible = mix(1.0, visible, p.aperture.z);
                if (visible <= 0.0) continue;
                float density = 1.0;
                if (p.depth.z > 0.0) {
                    float3 pt = (eye + t*ray - p.driftScale.xyz) * p.driftScale.w;
                    float4 eddy = latticeAt(noise, pt);
                    float f = eddy.x + 0.52 * latticeAt(noise, 2.1*pt + eddy.yzw).y
                                    + 0.25 * latticeAt(noise, 4.5*pt - eddy.zwx).z;
                    density = exp2(3.0 * p.depth.z * f);
                }
                float cutoff = 1.0 - ratio*ratio;
                float scatter = 0.91 * powr(max(1.09 + 0.6*dot(d, q)*inv, 0.49), -1.5);
                sum += cone * visible * density * scatter * cutoff*cutoff / (ratio + 0.01);
            }
            return 0.04 * p.aperture.w * sum * stride / range;
        }

        static float eyeDistance(float z, float4 depth) {
            return min(depth.w, depth.y / max(depth.x - z, 1e-8));
        }

        fragment float4 scatter_fs(FS in [[stage_in]], constant ScatterU& u [[buffer(0)]],
                                   constant LightsU& lights [[buffer(2)]], constant ProjectorU* projectors [[buffer(3)]],
                                   depth2d<float> depth [[texture(0)]], depth2d_array<float> maps [[texture(1)]],
                                   texture3d<float> noise [[texture(2)]]) {
            float limit = eyeDistance(depth.sample(blockerSampler, in.uv, level(0)), u.depth);
            float3 dir = u.forward.xyz + (in.uv.x - 0.5)*u.right.xyz + (in.uv.y - 0.5)*u.down.xyz;
            float len = length(dir);
            float3 sum = 0;
            for (uint i = 0; i < uint(lights.eyeCount.w); ++i) {
                ProjectorU p = projectors[i];
                if (p.aperture.w <= 0.0) continue;
                WorldLight l = lights.lights[i];
                sum += l.colorInner.rgb * integrateLight(l, p, lights.eyeCount.xyz, dir / len,
                    float2(u.depth.z, limit) * len, maps, noise, phaseAt(in.pos.xy), uint(u.forward.w));
            }
            return float4(min(sum, 65504.0), log2(max(limit, 1e-6)));
        }

        fragment float4 scatter_resolve_fs(FS in [[stage_in]], constant ScatterU& u [[buffer(0)]],
                                           depth2d<float> depth [[texture(0)]], texture2d<float> radiance [[texture(1)]]) {
            float z = log2(max(eyeDistance(depth.read(uint2(in.pos.xy)), u.depth), 1e-6));
            int2 size = int2(radiance.get_width(), radiance.get_height());
            float2 coord = in.uv * float2(size);
            int2 at = int2(coord);
            float3 sum = 0;
            float weight = 0;
            for (int j = -1; j <= 1; ++j) {
                for (int i = -1; i <= 1; ++i) {
                    int2 tap = at + int2(i,j);
                    float4 s = radiance.read(uint2(clamp(tap, int2(0), size-1)));
                    float2 dp = float2(tap) + 0.5 - coord;
                    float w = exp2(-1.8*dot(dp,dp) - 32.0*abs(z - s.a));
                    sum += s.rgb * w;
                    weight += w;
                }
            }
            float3 c = sum / max(weight, 0.001);
            return float4(c, saturate(max(c.x, max(c.y,c.z))));
        }

        struct Mote {
            float4 pos [[position]];
            float size [[point_size]];
            float3 color;
        };

        vertex Mote mote_vs(uint vid [[vertex_id]], constant float4x4& vp [[buffer(0)]],
                            constant LightsU& lights [[buffer(1)]], constant float4& lens [[buffer(2)]],
                            constant ProjectorU& p [[buffer(3)]], constant float2& params [[buffer(4)]],
                            depth2d_array<float> maps [[texture(0)]], texture3d<float> noise [[texture(1)]]) {
            // One drifting world-space point per cell. Only the grid bounds follow the lamp.
            // The extra cells let the grid recenter outside the illuminated volume.
            Mote o = {float4(0,0,-1,1), 1.0, float3(0)};
            WorldLight light = lights.lights[uint(params.x)];
            float range = light.positionRange.w;
            float cell = range / 30.0;
            float3 offset = p.driftScale.xyz;
            float3 grid = floor((light.positionRange.xyz-offset)/cell);
            float3 index = grid + float3(vid & 63, (vid>>6) & 63, vid>>12) - 32.0;
            float4 random = noise.read(uint3(int3(index) & 63));
            float3 pos = (index + random.xyz) * cell + offset;
            float3 rel = pos - light.positionRange.xyz;
            float r2 = dot(rel,rel) / (range*range);
            float3 q = lightFrame(rel,p,light.directionOuter.xyz);
            if (r2 >= 1.0 || q.z <= p.depth.w) return o;
            float angle = q.z * rsqrt(max(dot(q,q),1e-8));
            if (angle <= light.directionOuter.w) return o;
            float4 clip = vp * float4(pos,1);
            if (clip.z <= 0.0 || any(abs(clip.xy) > clip.w)) return o;
            float2 uv = 0.5 + q.xy / (2.0 * p.rightSlope.w * q.z);
            float ref = p.depth.x - p.depth.y / q.z;
            float visible = maps.sample_compare(visibilitySampler,uv,uint(p.downSlice.w)-1,ref,level(0));
            float energy = mix(1.0,visible,p.aperture.z) * smoothstep(light.directionOuter.w,light.colorInner.w,angle);
            float falloff = (1.0-r2*r2);
            float radius = min(9.0, cell * (0.0018 + 0.009 * powr(random.w,5.0)) * lens.x / clip.w);
            float blur = lens.y * saturate(abs(clip.w-lens.z) / lens.w);
            float area = radius*radius;
            float spread = min(1024.0, 1.0 + area + blur*blur);
            o.pos = clip;
            o.size = 2.0 * sqrt(spread);
            o.color = light.colorInner.rgb * (energy * params.y * 0.4 * falloff*falloff * area / ((r2+0.01)*spread));
            return o;
        }

        fragment float4 mote_fs(Mote in [[stage_in]], float2 uv [[point_coord]]) {
            float2 d = uv*2.0-1.0;
            float3 c = in.color * (1.0-smoothstep(0.0,1.0,dot(d,d)));
            return float4(c, saturate(max(c.x,max(c.y,c.z))));
        }
        """
}
