import Accelerate
import CoreGraphics
import CoreText
import Foundation

public enum AudioSheet {
    static let maxLanes = 28
    /// The thumbnails and the time guides below them must use the same clock.
    public static func pictureTimes(start: Double, duration: Double, count: Int = 8) -> [Double] {
        guard count > 0 else { return [] }
        return (0..<count).map { start + duration * ((Double($0) + 0.5) / Double(count)) }
    }

    public struct Lane: Sendable {
        public var label: String
        public var from: Double
        public var to: Double
        public var highlight: Bool
        var samples: Stereo?

        public init(stem: SceneMix.Stem) {
            self.init(
                label: stem.id, from: Double(stem.start) / Stereo.rate,
                to: Double(stem.range.upperBound) / Stereo.rate, highlight: stem.isReference)
            samples = stem.audio
        }
        public init(label: String, from: Double, to: Double, highlight: Bool = false) {
            self.label = label; self.from = from; self.to = to; self.highlight = highlight
        }
    }

    public static func render(
        _ s: Stereo, start: Double = 0, lanes: [Lane] = [], marks: [(name: String, t: Double)] = [],
        phrases: [ClosedRange<Double>] = [], pictures: [CGImage] = []
    ) throws -> CGImage {
        let W = 1400, left = 112, right = 12
        let specH = 240, loudH = 110, axisH = 22, laneH = 16
        let shown = Array(lanes.prefix(maxLanes))
        let pictureH = pictures.isEmpty ? 0 : 124
        let H = pictureH + specH + loudH + axisH + shown.count * laneH + (shown.isEmpty ? 0 : 8) + 8
        guard let ctx = ImageData.context(W, H) else { throw RenderError.readback }
        func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
            CGColor(red: r, green: g, blue: b, alpha: a)
        }
        ctx.setFillColor(rgb(0.07, 0.07, 0.08))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let font = CTFontCreateWithName("Menlo" as CFString, 11, nil)
        func label(_ t: String, x: CGFloat, y: CGFloat, color: CGColor = rgb(0.85, 0.85, 0.85)) {
            let attr = NSAttributedString(
                string: t,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                ])
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        }
        let plotW = W - left - right
        let dur = max(s.duration, 1 / Stereo.rate)
        func x(_ t: Double) -> CGFloat { CGFloat(left) + CGFloat((t - start) / dur) * CGFloat(plotW) }
        let top = H - pictureH
        let specY = top - specH, loudY = specY - loudH, axisY = loudY - axisH

        let frame = 2048
        let mono = s.mono
        let fLo = 40.0, fHi = 18000.0
        if let dft = try? vDSP.DiscreteFourierTransform(
            previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        {
            let window = vDSP.window(
                ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
            let zeros = [Float](repeating: 0, count: frame)
            let hz = Stereo.rate / Double(frame)
            let rowsBins: [(Int, Int)] = (0..<specH).map { row in
                let f0 = fLo * pow(fHi / fLo, Double(row) / Double(specH))
                let f1 = fLo * pow(fHi / fLo, Double(row + 1) / Double(specH))
                let a = max(1, Int(f0 / hz)), b = min(frame / 2 - 1, max(a, Int(f1 / hz)))
                return (a, b)
            }
            let colStep = 2
            for col in stride(from: 0, to: plotW, by: colStep) {
                let centre = Int(Double(col) / Double(plotW) * Double(mono.count))
                let a = centre - frame / 2
                var seg = [Float](repeating: 0, count: frame)
                for i in 0..<frame where a + i >= 0 && a + i < mono.count { seg[i] = mono[a + i] }
                var re = [Float](repeating: 0, count: frame), im = [Float](repeating: 0, count: frame)
                dft.transform(
                    inputReal: vDSP.multiply(seg, window), inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
                for (row, (b0, b1)) in rowsBins.enumerated() {
                    var p: Float = 0
                    for b in b0...b1 { p = max(p, re[b] * re[b] + im[b] * im[b]) }
                    let db = 10 * log10(Double(p) / Double(frame * frame / 16) + 1e-12)
                    let v = min(1, max(0, (db + 90) / 90))
                    guard v > 0.02 else { continue }
                    ctx.setFillColor(
                        rgb(
                            min(1, v * 2.2), max(0, v * 1.6 - 0.5),
                            max(0.15 * v, 0.9 - abs(v - 0.35) * 3) * v + max(0, v - 0.85) * 4))
                    ctx.fill(CGRect(x: left + col, y: specY + row, width: colStep, height: 1))
                }
            }
            for f in [100.0, 1000, 5000, 10000] {
                let y = CGFloat(specY) + CGFloat(log(f / fLo) / log(fHi / fLo)) * CGFloat(specH)
                ctx.setFillColor(rgb(1, 1, 1, 0.18))
                ctx.fill(CGRect(x: CGFloat(left), y: y, width: CGFloat(plotW), height: 1))
                label(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))", x: 6, y: y - 4)
            }
            label("Hz", x: 6, y: CGFloat(specY + specH - 14), color: rgb(0.6, 0.6, 0.6))
        }

        ctx.setFillColor(rgb(0.11, 0.11, 0.13))
        ctx.fill(CGRect(x: left, y: loudY, width: plotW, height: loudH - 4))
        for ph in phrases {
            ctx.setFillColor(rgb(0.3, 0.6, 1, 0.22))
            ctx.fill(
                CGRect(
                    x: x(ph.lowerBound), y: CGFloat(loudY), width: x(ph.upperBound) - x(ph.lowerBound),
                    height: CGFloat(loudH - 4)))
        }
        func ly(_ db: Double) -> CGFloat {
            CGFloat(loudY) + CGFloat(min(1, max(0, (db + 60) / 60))) * CGFloat(loudH - 6)
        }
        for db in [-14.0, -30, -45] {
            ctx.setFillColor(rgb(1, 1, 1, 0.15))
            ctx.fill(CGRect(x: CGFloat(left), y: ly(db), width: CGFloat(plotW), height: 1))
            label("\(Int(db))", x: 6, y: ly(db) - 4)
        }
        label("LUFS", x: 6, y: CGFloat(loudY + loudH - 18), color: rgb(0.6, 0.6, 0.6))
        let curve = Loudness.windows(Loudness.kWeighted(s), window: 0.4)
        if curve.count > 1 {
            ctx.setStrokeColor(rgb(1, 0.8, 0.2))
            ctx.setLineWidth(1.5)
            ctx.beginPath()
            for (i, v) in curve.enumerated() {
                let p = CGPoint(x: x(start + 0.2 + Double(i) * 0.1), y: ly(v))
                if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
            }
            ctx.strokePath()
        }

        let tick = dur <= 4 ? 0.25 : dur <= 12 ? 1.0 : dur <= 40 ? 2.0 : dur <= 120 ? 10.0 : 30.0
        var t = (start / tick).rounded(.up) * tick
        while t <= start + dur + 1e-6 {
            ctx.setFillColor(rgb(1, 1, 1, 0.12))
            ctx.fill(CGRect(x: x(t), y: CGFloat(axisY), width: 1, height: CGFloat(top - axisY)))
            label(Format.number(t.rounded(places: 2)) + "s", x: x(t) + 3, y: CGFloat(axisY + 6))
            t += tick
        }
        for m in marks where m.t >= start && m.t <= start + dur {
            ctx.setFillColor(rgb(0.3, 1, 0.5, 0.7))
            ctx.fill(CGRect(x: x(m.t), y: CGFloat(axisY), width: 1, height: CGFloat(top - axisY)))
            label(m.name, x: x(m.t) + 3, y: CGFloat(top - 14), color: rgb(0.4, 1, 0.6))
        }

        // One cell per sample, centred on the same time as the vertical guide.
        if !pictures.isEmpty {
            let cell = CGFloat(plotW) / CGFloat(pictures.count)
            label("Picture", x: 6, y: CGFloat(top + 55))
            let times = pictureTimes(start: start, duration: dur, count: pictures.count)
            for (time, image) in zip(times, pictures) {
                let cx = x(time)
                let factor = min((cell - 3) / CGFloat(image.width), 99 / CGFloat(image.height))
                let w = CGFloat(image.width) * factor, h = CGFloat(image.height) * factor
                ctx.draw(image, in: CGRect(x: cx - w / 2, y: CGFloat(top + 72) - h / 2, width: w, height: h))
                ctx.setFillColor(rgb(1, 1, 1, 0.25))
                ctx.fill(CGRect(x: cx, y: CGFloat(axisY), width: 1, height: CGFloat(top - axisY)))
                label(String(format: "%.3fs", time), x: cx - 21, y: CGFloat(top + 7))
            }
        }
        for (i, lane) in shown.enumerated() {
            let y = CGFloat(axisY - 6 - (i + 1) * laneH)
            let a = x(max(start, lane.from)), b = x(min(start + dur, lane.to))
            guard b > a else { continue }
            ctx.setFillColor(lane.highlight ? rgb(0.3, 0.6, 1, 0.8) : rgb(1, 0.55, 0.2, 0.75))
            ctx.fill(CGRect(x: a, y: y + 2, width: max(2, b - a), height: CGFloat(laneH - 4)))
            if let samples = lane.samples, samples.count > 0 {
                // Shared amplitude scale. A silent lead-in must look different from contact.
                ctx.setFillColor(rgb(1, 1, 1, 0.94))
                let perColumn = dur * Stereo.rate / Double(plotW)
                let origin = (start - lane.from) * Stereo.rate
                for column in max(left, Int(a))..<min(W - right, Int(ceil(b))) {
                    let position = origin + Double(column - left) * perColumn
                    let lo = max(0, Int(position.rounded(.down)))
                    let hi = min(samples.count, Int((position + perColumn).rounded(.up)))
                    guard hi > lo else { continue }
                    var peak: Float = 0
                    for index in lo..<hi {
                        peak = max(peak, abs(samples.l[index]), abs(samples.r[index]))
                    }
                    let height = CGFloat(min(1, peak).squareRoot()) * CGFloat(laneH - 4)
                    ctx.fill(
                        CGRect(x: CGFloat(column), y: y + CGFloat(laneH) / 2 - height / 2, width: 1, height: height))
                }
            }
            label(String(lane.label.prefix(14)), x: 4, y: y + 3)
        }
        guard let out = ctx.makeImage() else { throw RenderError.readback }
        return out
    }
}
