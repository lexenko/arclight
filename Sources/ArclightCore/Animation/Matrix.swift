import Foundation
import simd

public enum M {
    public static func translate(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
        var m = matrix_identity_float4x4; m.columns.3 = SIMD4(x, y, z, 1); return m
    }
    public static func scale(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
        simd_float4x4(diagonal: SIMD4(x, y, z, 1))
    }
    public static func rotateZ(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))
    }
    public static func rotateY(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(0, 0, 0, 1))
    }
    public static func rotateX(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(SIMD4(1, 0, 0, 0), SIMD4(0, c, s, 0), SIMD4(0, -s, c, 0), SIMD4(0, 0, 0, 1))
    }
    public static func ortho(width w: Float, height h: Float) -> simd_float4x4 {
        simd_float4x4(SIMD4(2 / w, 0, 0, 0), SIMD4(0, -2 / h, 0, 0), SIMD4(0, 0, -1 / 20000, 0), SIMD4(-1, 1, 0.5, 1))
    }
    public static func maxScale(_ m: simd_float4x4) -> Float {
        max(
            simd_length(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z)),
            simd_length(SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z)))
    }

    /// Axis-aligned extent of a local rectangle after a planar transform.
    /// Keep each edge in Double until it is fed to the same Float matrix as Metal.
    package static func transformRect(_ rect: CGRect, matrix: simd_float4x4) -> CGRect {
        transformRect(
            minX: rect.minX, minY: rect.minY, maxX: rect.maxX, maxY: rect.maxY, matrix: matrix)
    }

    static func transformRect(
        minX: Double, minY: Double, maxX: Double, maxY: Double, matrix: simd_float4x4
    ) -> CGRect {
        func corner(_ x: Double, _ y: Double) -> SIMD2<Float> {
            let point = matrix * SIMD4<Float>(Float(x), Float(y), 0, 1)
            return SIMD2(point.x, point.y)
        }
        let a = corner(minX, minY), b = corner(maxX, minY)
        let c = corner(minX, maxY), d = corner(maxX, maxY)
        let lo = simd_min(simd_min(a, b), simd_min(c, d))
        let hi = simd_max(simd_max(a, b), simd_max(c, d))
        return CGRect(
            x: Double(lo.x), y: Double(lo.y), width: Double(hi.x) - Double(lo.x), height: Double(hi.y) - Double(lo.y))
    }
}
