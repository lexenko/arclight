import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore

@Suite struct BezierGeometryTests {
    private let arch = BezierCurve(
        p1: CGPoint(x: 0, y: 100), p2: CGPoint(x: 100, y: 100), p3: CGPoint(x: 100, y: 0))
    private let straight = BezierCurve(
        p1: CGPoint(x: 50, y: 0), p2: CGPoint(x: 150, y: 0), p3: CGPoint(x: 200, y: 0))

    private func polyLength(_ pts: [CGPoint]) -> CGFloat {
        zip(pts, pts.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    @Test func endpointsAndMidpoint() {
        #expect(arch.point(at: 0) == .zero)
        #expect(arch.point(at: 1) == CGPoint(x: 100, y: 0))
        let mid = arch.point(at: 0.5)
        #expect(abs(mid.x - 50) < 1e-9 && abs(mid.y - 75) < 1e-9)
    }

    @Test func exactBoundsFromDerivativeRoots() {
        #expect(arch.bounds == CGRect(x: 0, y: 0, width: 100, height: 75))
        #expect(straight.bounds == CGRect(x: 0, y: 0, width: 200, height: 0))
    }

    @Test func collinearTrimIsExact() {
        let pts = straight.trimmed(from: 0.25, to: 0.75)
        #expect(pts.count >= 2)
        #expect(abs(pts.first!.x - 50) < 1e-6)
        #expect(abs(pts.last!.x - 150) < 1e-6)
        #expect(pts.allSatisfy { abs($0.y) < 1e-9 })
        #expect(abs(polyLength(pts) - 100) < 0.5)
        #expect(abs(straight.length - 200) < 1e-6)
    }

    @Test func emptyAndDegenerateTrims() {
        #expect(arch.trimmed(from: 0.5, to: 0.5).isEmpty)
        #expect(arch.trimmed(from: 0.8, to: 0.2).isEmpty)
        let dot = BezierCurve(p1: .zero, p2: .zero, p3: .zero)
        #expect(dot.trimmed(from: 0, to: 1).isEmpty)
    }

    @Test func trimClampsToUnitRange() {
        let full = arch.trimmed(from: -1, to: 2)
        #expect(abs(polyLength(full) - arch.length) < 1e-9)
        #expect(full.first == arch.p0)
        #expect(full.last == arch.p3)
    }

    @Test func halfTrimIsHalfTheArcLength() {
        let half = arch.trimmed(from: 0, to: 0.5)
        #expect(abs(polyLength(half) - arch.length / 2) < arch.length * 0.01)
        let tail = arch.trimmed(from: 0.5, to: 1)
        #expect(abs(polyLength(tail) - arch.length / 2) < arch.length * 0.01)
    }

    @Test func flattenStaysBetweenChordAndControlPolygon() {
        let pts = arch.flattened()
        #expect(pts.count >= 2)
        #expect(pts.first == arch.p0)
        #expect(pts.last == arch.p3)
        let len = polyLength(pts)
        #expect(len > 100 && len < 300)
    }

    @Test func trimmedPointsStayInsideFullBounds() {
        let b = arch.bounds.insetBy(dx: -0.5, dy: -0.5)
        for p in arch.trimmed(from: 0.2, to: 0.8) { #expect(b.contains(p)) }
    }
}

private func bezierPixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
    let d = CFDataGetBytePtr(img.dataProvider!.data!)!
    let i = y * img.bytesPerRow + x * 4
    return (Int(d[i + 2]), Int(d[i + 1]), Int(d[i]))
}

private func bezierLitCount(_ img: CGImage, threshold: Int = 128) -> Int {
    var n = 0
    for y in 0..<img.height {
        for x in 0..<img.width where bezierPixel(img, x, y).g > threshold { n += 1 }
    }
    return n
}

private func bezierScene(_ json: String) throws -> ArclightCore.Scene {
    try JSONDecoder().decode(ArclightCore.Scene.self, from: Data(json.utf8))
}

private func bezierRender(
    _ r: Renderer, _ json: String, size: [Int] = [400, 200], time: Double = 0
) throws -> CGImage {
    let proj = Project(name: "t", size: size)
    return try r.image(scene: try bezierScene(json), project: proj, assets: nil, time: time)
}

@Suite(.requiresMetal) struct BezierRenderTests {
    private func archScene(_ extras: String = "") -> String {
        """
        {"id":"s","duration":1,"background":"#000000","nodes":[
          {"id":"b","type":"shape","shape":"bezier","x":50,"y":100,"c1":[50,-80],"c2":[150,-80],
           "to":[200,0],"stroke":"#FFFFFF","strokeWidth":6\(extras)}]}
        """
    }

    @Test func bezierDrawsAlongCurve() throws {
        let r = try Renderer()
        let img = try bezierRender(r, archScene())
        #expect(bezierPixel(img, 50, 100).g > 100)
        #expect(bezierPixel(img, 249, 100).g > 100)
        #expect(bezierPixel(img, 150, 40).g > 100)
        #expect(bezierPixel(img, 350, 150).g == 0)
        #expect(bezierPixel(img, 150, 100).g == 0)
    }

    @Test func trimDrawsOn() throws {
        let r = try Renderer()
        let head = try bezierRender(r, archScene(#","trim":[0,0.5]"#))
        #expect(bezierPixel(head, 50, 100).g > 100)
        #expect(bezierPixel(head, 249, 100).g < 20)
        let tail = try bezierRender(r, archScene(#","trim":[0.5,1]"#))
        #expect(bezierPixel(tail, 50, 100).g < 20)
        #expect(bezierPixel(tail, 249, 100).g > 100)
        let full = try bezierRender(r, archScene())
        #expect(bezierLitCount(head) < bezierLitCount(full))
        #expect(bezierLitCount(tail) < bezierLitCount(full))
    }

    @Test func collinearBezierMatchesLine() throws {
        let r = try Renderer()
        let curve = try bezierRender(
            r,
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"b","type":"shape","shape":"bezier","x":50,"y":100,"c1":[50,0],"c2":[150,0],
               "to":[200,0],"stroke":"#FFFFFF","strokeWidth":6}]}
            """)
        let line = try bezierRender(
            r,
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"l","type":"shape","shape":"line","x":50,"y":100,"to":[200,0],
               "stroke":"#FFFFFF","strokeWidth":6}]}
            """)
        let a = bezierLitCount(curve), b = bezierLitCount(line)
        #expect(a > 0 && b > 0)
        #expect(abs(a - b) <= max(a, b) / 10)
        #expect(bezierPixel(curve, 150, 100).g > 200)
        #expect(bezierPixel(line, 150, 100).g > 200)
    }

    @Test func strokeColorAndWidth() throws {
        let r = try Renderer()
        let red = try bezierRender(
            r, archScene().replacingOccurrences(of: "#FFFFFF", with: "#FF0000"))
        let p = bezierPixel(red, 150, 40)
        #expect(p.r > 150 && p.g < 80)
        func litRows(_ sw: Int) throws -> Int {
            let img = try bezierRender(
                r, archScene().replacingOccurrences(of: "\"strokeWidth\":6", with: "\"strokeWidth\":\(sw)"))
            return (20..<70).filter { bezierPixel(img, 150, $0).g > 128 }.count
        }
        let thin = try litRows(4), thick = try litRows(12)
        #expect(thick >= thin + 6)
    }

    @Test func roundCapExtendsPastStart() throws {
        let r = try Renderer()
        func scene(_ cap: String) -> String {
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"b","type":"shape","shape":"bezier","x":50,"y":100,"c1":[50,0],"c2":[150,0],
               "to":[200,0],"stroke":"#FFFFFF","strokeWidth":10,"cap":"\(cap)"}]}
            """
        }
        let round = try bezierRender(r, scene("round"))
        let butt = try bezierRender(r, scene("butt"))
        #expect(bezierPixel(round, 47, 100).g > 100)
        #expect(bezierPixel(butt, 47, 100).g < 20)
        #expect(bezierPixel(round, 44, 100).g < 20)
    }

    @Test func emptyTrimOrZeroWidthDrawsNothing() throws {
        let r = try Renderer()
        for extras in [#", "trim":[0,0]"#, #","trim":[1,1]"#, #","strokeWidth":0"#] {
            let json = archScene(extras).replacingOccurrences(
                of: #""strokeWidth":6,"strokeWidth":0"#, with: #""strokeWidth":0"#)
            let img = try bezierRender(r, json)
            #expect(bezierLitCount(img, threshold: 16) == 0)
        }
    }

    @Test func bezierLocalBounds() throws {
        let r = try Renderer()
        let sc = try bezierScene(archScene())
        let n = try #require(r.evaluator.evaluate(sc, T: 0).first { $0.node.id == "b" })
        let b = try #require(r.localBounds(n))
        #expect(abs(b.minX - (-3)) < 0.5)
        #expect(abs(b.maxX - 203) < 0.5)
        #expect(abs(b.minY - (-63)) < 0.5)
        #expect(abs(b.maxY - 3) < 0.5)
    }

    @Test func bezierWorksIn3D() throws {
        let r = try Renderer()
        let img = try bezierRender(r, archScene(#","3d":true"#))
        #expect(bezierPixel(img, 150, 40).g > 50)
        #expect(bezierPixel(img, 350, 150).g == 0)
    }
}
