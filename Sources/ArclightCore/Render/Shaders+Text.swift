extension ShaderSource {
    static let text = """
        // One tessellated glyph. mode.yz gives the grid dimensions (zero = rigid),
        // mode.w its advance centre after the reveal. Frames are spaced by arc length.
        vertex VOut curve_vs(uint vid [[vertex_id]], constant TexU& u [[buffer(0)]],
                              constant float4* frames [[buffer(1)]], constant float4& path [[buffer(2)]]) {
            const uint2 corners[] = { {0,0}, {1,0}, {0,1}, {1,0}, {1,1}, {0,1} };
            uint2 grid = max(uint2(u.mode.yz), uint2(1));
            uint cell = vid / 6;
            uint2 corner = uint2(cell % grid.x, cell / grid.x) + corners[vid % 6];
            float2 uv = float2(corner) / float2(grid);
            float2 p = (u.unit * float4(u.rect.xy + uv * u.rect.zw, 0, 1)).xy;
            float s = clamp(path.x + (u.mode.y > 0 ? p.x : u.mode.w), 0.0, path.z);
            float q = s / path.z * path.w;
            uint i = min(uint(q), uint(path.w) - 1);
            float4 a = frames[i], b = mix(a, frames[i + 1], q - float(i));
            float2 t = dot(b.zw, b.zw) > 1e-8 ? normalize(b.zw) : a.zw;
            float2 warped = b.xy + t * (p.x + path.x - s) + float2(-t.y, t.x) * (p.y - path.y);
            VOut o;
            o.pos = u.mvp * float4(warped, 0, 1);
            o.local = p;  // Reveal masks clip in line coordinates, before the bend.
            o.uv = uv;
            o.vz = o.pos.w;
            return o;
        }
        """
}
