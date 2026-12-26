extension ShaderSource {
    static let surfaceFinish = """
        struct PixelRays { float3 right, down; };

        struct FinishU {
            float4x4 worldToLocal;
            float4 material;  // metallic, coat, brush, enabled
            float4 grain;     // relief, inverse scale, circular, contact radius
        };

        static float3 schlick(float3 f0, float c) {
            float x = 1.0 - saturate(c);
            return f0 + (1.0 - f0) * (x*x*x*x*x);
        }

        static float3 tangentTo(float3 axis, float3 n) {
            float3 t = axis - n*dot(n,axis);
            if (dot(t,t) < 1e-6) t = cross(n, abs(n.y) < 0.9 ? float3(0,1,0) : float3(0,0,1));
            return normalize(t);
        }

        // Anisotropic GGX / height-correlated Smith. The diffuse convention in Arclight
        // absorbs pi into the light energy, so the specular lobe uses the same units.
        static float gloss(float3 l, float3 v, float2 alpha) {
            float3 h = normalize(l + v);
            float2 u = h.xy / alpha;
            float nh = dot(u,u) + h.z*h.z;
            float den = l.z*length(float3(v.xy*alpha,v.z)) + v.z*length(float3(l.xy*alpha,l.z));
            return 0.5 / max(alpha.x * alpha.y * nh*nh * den, 1e-7);
        }

        // Integrate the reflection over the source rectangle. Use a separable approximation
        // to GGX's projected slope distribution. This keeps narrow strip reflections smooth
        // under motion without a bank of point samples or a baked studio environment.
        static float panelGloss(float3 rel, float3 reflected, float3 axis, ProjectorU p,
                                float3 tangent, float3 bitangent, float2 alpha) {
            float3 q = lightFrame(rel, p, axis);
            float3 r = lightFrame(reflected, p, axis);
            if (r.z >= -1e-4) return 0;
            float dist = q.z / -r.z;
            float2 at = q.xy + dist*r.xy;
            float2 a = float2(dot(p.rightSlope.xyz,tangent), dot(p.downSlice.xyz,tangent));
            float2 b = float2(dot(p.rightSlope.xyz,bitangent), dot(p.downSlice.xyz,bitangent));
            float2 spread = sqrt((a*alpha.x)*(a*alpha.x) + (b*alpha.y)*(b*alpha.y));
            float2 width = 2.0 * dist * max(spread, 0.5 * min(alpha.x,alpha.y));
            float2 extent = max(p.aperture.xy, 0.0005 * q.z);
            float2 lo = at - extent, hi = at + extent;
            float2 mass = 0.5 * (hi*rsqrt(hi*hi + width*width) - lo*rsqrt(lo*lo + width*width));
            float projectedArea = 4.0 * extent.x * extent.y * q.z / max(length(q), 1e-6);
            return max(0.0, mass.x * mass.y) * 3.14159265 * dot(q,q) / max(projectedArea, 1e-8);
        }

        // Intersect one-pixel ray steps with the local tangent plane. Fragment quad
        // derivatives can vary along fine silhouettes where a triangle covers only
        // part of a pixel group. No neighbouring fragments are needed here.
        static float3 pixelStep(float3 rayStep, float3 N, float3 V, float3x3 local, float scale) {
            float nv = dot(N,V);
            float depth = dot(N,rayStep) / copysign(max(abs(nv), 1e-4), nv);
            return (local * (rayStep - V * depth)) * scale;
        }

        static float3 studioSurface(float4 base, MOut in, float3 N, float3 V, float4 key, float roughness,
                                    constant FinishU& u, constant LightsU& lights, constant ProjectorU* projectors,
                                    depth2d_array<float> maps, texture3d<float> noise, constant PixelRays& pixel) {
            float visibility[8];
            for (uint i = 0; i < uint(lights.eyeCount.w); ++i) {
                WorldLight l = lights.lights[i];
                float3 rel = in.wpos - l.positionRange.xyz;
                visibility[i] = 1.0;
                if (projectors[i].downSlice.w < 1 || dot(N,rel) >= 0 || dot(rel,rel) >= l.positionRange.w*l.positionRange.w) continue;
                if (dot(l.directionOuter.xyz,rel) <= length(rel) * l.directionOuter.w) continue;
                visibility[i] = projectedVisibility(maps, projectors[i], l.directionOuter.xyz, rel, N, in.pos.xy);
            }
            if (u.material.w < 0.5) return litSurface(base,in.wpos,N,V,key.xyz,key.w,roughness,lights,visibility);

            float metallic = u.material.x, coat = u.material.y, brush = u.material.z;
            float3 albedo = saturate(base.rgb / max(base.a, 1e-5));
            float3x3 local = float3x3(u.worldToLocal[0].xyz, u.worldToLocal[1].xyz, u.worldToLocal[2].xyz);
            float3 q = (u.worldToLocal * float4(in.wpos,1)).xyz * u.grain.y;
            float3 axis = transpose(local)[brush < 0 ? 1 : 0];
            float3 footprint = 0;
            if (u.grain.x > 0 || u.grain.z > 0.5) {
                float scale = in.vz * u.grain.y;
                float3 dx = pixelStep(pixel.right, N, V, local, scale);
                float3 dy = pixelStep(pixel.down, N, V, local, scale);
                footprint = abs(dx) + abs(dy);
                if (u.grain.z > 0.5) {
                    float2 radial = q.xy / max(length(q.xy), 1e-5);
                    footprint = float3(0, abs(dot(radial,dx.xy)) + abs(dot(radial,dy.xy)), footprint.z);
                }
            }
            if (u.grain.z > 0.5) {
                // A lathe cuts across the radius. Use distance to the spindle for a
                // seamless pattern. Relax the brush near the singularity at its axis.
                float radius = length(q.xy);
                axis = transpose(local) * float3(-q.y, q.x, 0);
                brush = abs(brush) * smoothstep(0.0, max(2.5*footprint.y, 3.0), radius);
                q = float3(0, radius, q.z);
            }
            float3 T = tangentTo(axis, N);
            float3 B = cross(N,T);
            if (u.grain.x > 0) {
                uint along = brush < 0 ? 1 : 0;
                float stretch = exp2(-6.0*abs(brush));
                q[along] *= stretch;
                footprint[along] *= stretch;
                float amount = u.grain.x * (1.0 - smoothstep(0.55, 1.8, length(footprint)));
                float4 g = latticeAt(noise, q) + 0.53*latticeAt(noise, q*0.463 + 7.83);
                float2 bump = float2(g.x*(1.0-abs(brush)),g.y) * (0.28 * amount);
                N = normalize(N + T*bump.x + B*bump.y);
                T = tangentTo(T,N);
                B = cross(N,T);
                roughness = saturate(roughness + g.z * amount * 0.24);
                albedo *= 1.0 + g.w * amount * 0.32;
            }
            float3 R = reflect(-V,N);
            float3 f0 = mix(float3(0.04),albedo,metallic);
            float3 body = albedo * (1.0 - metallic);
            float3 env = mix(lights.ground.rgb, lights.sky.rgb, saturate(0.5 - 0.5*N.y));
            float3 sky = mix(lights.ground.rgb, lights.sky.rgb, saturate(0.5 - 0.5*R.y));
            float nv = max(dot(N,V), 0.001);
            float wrap = saturate((dot(N,key.xyz)+0.35)/1.35);
            float3 c = body * mix(env, float3(wrap), key.w);
            // The legacy shade control replaces diffuse ambient with a local key.
            // A conductor has no diffuse term, so it must keep the reflected sky.
            c += sky * schlick(f0,nv) * (1.0 - 0.65 * roughness) * (1.0 - key.w * (1.0 - metallic));
            float aspect = sqrt(1.0 - 0.92*abs(brush));
            float2 alpha = clamp(roughness*roughness*float2(aspect,1.0/aspect), 0.015, 1.0);
            float3 v = float3(dot(V,T),dot(V,B),nv);

            for (uint i = 0; i < uint(lights.eyeCount.w); ++i) {
                WorldLight light = lights.lights[i];
                float3 rel = in.wpos - light.positionRange.xyz;
                float d2 = dot(rel,rel);
                float r = d2 / (light.positionRange.w * light.positionRange.w);
                if (r >= 1.0 || visibility[i] <= 0.0 || d2 <= 1e-8) continue;
                float3 L = -rel * rsqrt(d2);
                float nl = dot(N,L);
                if (nl <= 0.0) continue;
                float cutoff = 1.0 - r*r;
                float falloff = 0.04 * cutoff*cutoff / (r + 0.01);
                float3 axis = light.directionOuter.xyz;
                if (light.directionOuter.w >= 0.0) falloff *= smoothstep(light.directionOuter.w, light.colorInner.w, dot(axis,-L));
                if (falloff <= 0.0) continue;

                ProjectorU p = projectors[i];
                float3 l = float3(dot(L,T),dot(L,B),nl);
                float vh = sqrt(saturate(0.5 + 0.5 * dot(L,V)));
                bool panel = p.downSlice.w > 0 && max(p.aperture.x,p.aperture.y) > 0;
                float spec = panel ? panelGloss(rel,R,axis,p,T,B,alpha) : nl * gloss(l,v,alpha);
                float3 f = schlick(f0,vh);
                float3 response = body * (1.0 - f) * nl + f * spec;
                if (coat > 0) {
                    float2 glossWidth = float2(0.025);
                    float clear = panel ? panelGloss(rel,R,axis,p,T,B,glossWidth) : nl * gloss(l,v,glossWidth);
                    response = mix(response, float3(clear), coat * schlick(float3(0.04),vh).x);
                }
                c += response * light.colorInner.rgb * (falloff * visibility[i]);
            }
            return min(c, 65504.0) * base.a;
        }

        // Green and blue are unused in the blur buffer. Alongside the radius keep just
        // the error in reconstructed view Z. At grazing angles a 32-bit perspective
        // depth buffer alone can produce horizontal bands when estimating normals.
        static FOut receiver(FOut out, float radius, float z, float deviceZ, constant FrameU& f) {
            if (radius > 0 && out.color.a >= 0.5) {
                float residual = z - f.misc.y / max(f.misc.x - deviceZ, 1e-8);
                out.coc.gb = float2(radius, clamp(residual, -65504.0, 65504.0)) * out.color.a;
            }
            return out;
        }

        fragment FOut studio_box_fs(MOut in [[stage_in]], constant BoxU& u [[buffer(0)]],
                                     constant FrameU& f [[buffer(1)]], constant LightsU& lights [[buffer(2)]],
                                     constant ProjectorU* projectors [[buffer(3)]], constant FinishU& surface [[buffer(4)]],
                                     constant PixelRays& pixel [[buffer(5)]],
                                     texture2d<float> tex [[texture(0)]], depth2d_array<float> maps [[texture(1)]],
                                     texture3d<float> noise [[texture(2)]], sampler s [[sampler(0)]]) {
            float4 t = boxSample(in.uv, u, tex, s);
            float4 base = float4(t.rgb * t.a, t.a) * u.color;
            float3 V = normalize(lights.eyeCount.xyz - in.wpos);
            float3 c = studioSurface(base, in, in.n, V, u.light, u.params.z, surface, lights, projectors, maps, noise, pixel);
            FOut out = finish(float4(c + base.rgb*u.params.w, base.a), in.vz, in.pos.xy, f);
            return receiver(out, surface.grain.w, in.vz, pushedDepth(in.vz,f).depth, f);
        }

        fragment FOut studio_mesh_fs(MOut in [[stage_in]], constant MeshU& u [[buffer(0)]],
                                      constant FrameU& f [[buffer(1)]], constant LightsU& lights [[buffer(2)]],
                                      constant ProjectorU* projectors [[buffer(3)]], constant FinishU& surface [[buffer(4)]],
                                      constant PixelRays& pixel [[buffer(5)]],
                                      texture2d<float> tex [[texture(0)]], depth2d_array<float> maps [[texture(1)]],
                                      texture3d<float> noise [[texture(2)]], sampler s [[sampler(0)]]) {
            float4 t = tex.sample(s, in.uv);
            float4 base = float4(t.rgb*t.a,t.a)*u.color;
            float3 V = normalize(u.eye.xyz - in.wpos);
            float3 N = length(in.n) > 1e-6 ? normalize(in.n) : V;
            if (dot(N,V) < 0) N = -N;
            float4 key = float4(normalize(u.light.xyz),u.params.x);
            float3 c = studioSurface(base, in, N, V, key, u.params.z, surface, lights, projectors, maps, noise, pixel);
            float rim = u.params.y + (u.eye.w > 1.5 ? 0.35 : 0.0);
            if (rim > 0) c += pow(1.0 - saturate(dot(N,V)),3.0)*rim*base.a*0.6;
            FOut out = finish(float4(c + base.rgb*u.extra.x, base.a), in.vz, in.pos.xy, f);
            return receiver(out, surface.grain.w, in.vz, in.pos.z, f);
        }

        // Short-range screen-space contact on opted-in receivers. Reconstruct the camera-space
        // plane from the nearer of each pair of differences to avoid crossing silhouettes.
        static float3 eyePoint(int2 pixel, depth2d<float> depth, texture2d<float> coc, float2 size, float4 p) {
            float z = p.y / max(p.x - depth.read(uint2(pixel)), 1e-8) + coc.read(uint2(pixel)).b;
            return float3((float2(pixel) + 0.5 - 0.5*size) * (z / p.z), z);
        }
        static float3 surfaceDelta(int2 xy, int2 step, float3 center, depth2d<float> depth, texture2d<float> coc,
                                   float2 size, float4 p) {
            int2 last = int2(size) - 1;
            float3 plus = eyePoint(min(xy + step, last),depth,coc,size,p) - center;
            float3 minus = center - eyePoint(max(xy - step, 0),depth,coc,size,p);
            return any(xy < step) || (all(xy + step <= last) && abs(plus.z) < abs(minus.z)) ? plus : minus;
        }

        fragment float4 finish_contact_fs(FS in [[stage_in]], texture2d<float> src [[texture(0)]],
                                          depth2d<float> depth [[texture(1)]], texture2d<float> coc [[texture(2)]],
                                          constant float4& p [[buffer(0)]]) {
            uint2 px = uint2(in.pos.xy);
            float4 c = src.read(px);
            float radius = coc.read(px).g;
            if (radius <= 0.0 || depth.read(px) >= 1.0) return c;
            float2 size = float2(src.get_width(), src.get_height());
            float3 center = eyePoint(int2(px),depth,coc,size,p);
            float3 dx = surfaceDelta(int2(px),int2(2,0),center,depth,coc,size,p);
            float3 dy = surfaceDelta(int2(px),int2(0,2),center,depth,coc,size,p);
            float3 n = cross(dy,dx);
            if (dot(n,n) < 1e-14) return c;
            n = normalize(n);
            float pixels = min(radius * p.z / center.z, 0.5 * max(size.x,size.y));
            float angle = 6.2831853 * phaseAt(in.pos.xy);
            float2 v = float2(cos(angle),sin(angle));
            float4 sum = 0.0;
            for (uint i = 0; i < uint(p.w); ++i) {
                float f = (float(i) + 0.5) / p.w;
                int2 xy = int2(floor(in.pos.xy + v * (pixels*f)));
                v = rotateTap(v);
                if (any(xy < 0) || any(xy >= int2(size))) continue;
                float3 offset = eyePoint(xy,depth,coc,size,p) - center;
                float d2 = dot(offset,offset);
                if (d2 <= 1e-8 || d2 >= radius*radius) continue;
                float facing = saturate(dot(n,offset) * rsqrt(d2) - 0.055);
                float falloff = 1.0 - d2 / (radius*radius);
                float weight = facing * falloff * falloff;
                sum += weight * float4(saturate(src.read(uint2(xy)).rgb),1);
            }
            // Reintroduce a little of the blocked illumination with the neighbour's tint.
            float occlusion = min(0.82, 3.4 * sum.w / p.w);
            float3 bounced = 0.38 * sqrt(saturate(c.rgb)) * sum.rgb / max(sum.w,1e-5);
            c.rgb = mix(c.rgb,bounced,occlusion);
            return c;
        }
        """
}
