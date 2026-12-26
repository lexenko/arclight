import Foundation

extension SoundSynth {
    private static func ease(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    // Slowly wandering pressure or air speed. Interpolate between irregularly
    // spaced targets so that a long bed has no repeating modulation cycle.
    private struct Drift {
        let interval: Double
        var from: Double
        var to: Double
        var start = 0.0
        var end: Double

        init(_ interval: Double, _ rng: inout SplitMix) {
            self.interval = interval
            from = rng.unit()
            to = rng.unit()
            end = interval * (0.5 + rng.unit())
        }

        mutating func value(_ t: Double, _ rng: inout SplitMix) -> Double {
            if t >= end {
                start = end
                end += interval * (0.5 + rng.unit())
                from = to
                to = rng.unit()
            }
            return from + (to - from) * ease((t - start) / (end - start))
        }
    }

    /// The motor cuts before the air stops. Pressure fluctuations follow the blades,
    /// while the grille and the bearing keep their own resonances through the coast.
    static func renderRotor(into c: inout RenderContext) {
        var load = Drift(0.43, &c.rng), eddy = Drift(0.066, &c.rng)
        var intake = SVF(), grille = SVF(), shell = SVF(), floor = SVF()
        let speedRatio = min(4, max(0.25, c.k))
        let size = sqrt(speedRatio)
        floor.cutoff(50, sr: c.sr, q: 0.72)
        shell.cutoff(196 * size, sr: c.sr, q: 2.4)
        grille.cutoff(1190 * size, sr: c.sr, q: 1.05)
        let motor = ContactBank.rotor ?? []
        var position = Double(motor.count) * c.rng.unit()
        var phase = c.rng.unit() * 2 * .pi
        let shaft = 20.35 * speedRatio
        for i in 0..<c.n {
            let t = c.t(i), coast = max(0, (c.u(i) - 0.75) * 4)
            let drive = load.value(t, &c.rng)
            let speed = (0.996 + 0.008 * drive) / (1 + 1.85 * coast)
            let energy = (1 - ease(coast)) * speed
            phase += 2 * .pi * shaft * speed / c.sr
            let buffeting = 0.83 + 0.13 * sin(phase) + 0.08 * cos(3 * phase) + 0.16 * eddy.value(t, &c.rng)
            intake.cutoff((108 + 240 * speed) * size, sr: c.sr, q: 0.78)
            let air = floor.high(intake.low(c.rng.noise())) + 0.066 * speed * grille.band(c.rng.noise())
            let power = 1 - ease(coast * 8)
            let bearing = shell.band(c.rng.noise()) * 0.14 * power
            var blades = 0.055 * sin(3 * phase)
            if !motor.isEmpty {
                let j = Int(position), x = position - Double(j)
                let next = j + 1 == motor.count ? 0 : j + 1
                blades = 0.52 * (Double(motor[j]) * (1 - x) + Double(motor[next]) * x)
                position += speed * speedRatio
                if position >= Double(motor.count) { position.formTruncatingRemainder(dividingBy: Double(motor.count)) }
            }
            c.out[i] = Float((air * buffeting * 0.55 + bearing + blades) * energy)
        }
    }

    /// A moving contact slips over grains of different sizes. Travel controls the rate
    /// of collisions while the two surfaces retain a fixed pitch.
    static func renderDrag(into c: inout RenderContext) {
        var load = Drift(0.049, &c.rng), grain = Drift(0.011, &c.rng)
        var body = SVF(), shell = SVF(), grit = SVF(), edge = SVF()
        let size = sqrt(c.k)
        body.cutoff(142 * size, sr: c.sr, q: 1.7)
        shell.cutoff(388 * size, sr: c.sr, q: 1.1)
        grit.cutoff(1360 * size, sr: c.sr, q: 1.2)
        edge.cutoff(3420 * size, sr: c.sr, q: 0.82)
        var slip = 0.0, distance = 0.0
        let decay = exp(-1 / (0.00057 * c.sr))
        for i in 0..<c.n {
            let t = c.t(i), x = c.u(i)
            let speed = ease(x / 0.26) * (1 - ease((x - 0.48) / 0.52))
            let pressure = ease(x / 0.085) * (1 - ease((x - 0.72) / 0.28)) * (0.58 + 0.42 * load.value(t, &c.rng))
            distance += (47 + 850 * speed) / c.sr
            if distance > 0 {
                distance -= 0.16 + c.rng.unit() * 1.9
                slip += c.rng.noise() * (0.52 + 0.48 * grain.value(t, &c.rng))
            }
            slip *= decay
            let contact = slip + 0.12 * c.rng.noise() * speed
            let rub = 0.57 * body.band(contact) + 0.38 * shell.band(contact)
            let detail = grit.band(contact) + 0.45 * edge.high(contact)
            c.out[i] = Float(pressure * (rub + 0.23 * detail * speed))
        }
    }

    static func renderStroke(chalk: Bool, into c: inout RenderContext) {
        var pressure = Drift(chalk ? 0.075 : 0.24, &c.rng)
        var board = SVF(), grain = SVF(), squeak = SVF(), dust = SVF(), surface = SVF()
        surface.cutoff((chalk ? 5900 : 3450) * c.k, sr: c.sr, q: 0.8)
        board.cutoff(430 * c.k, sr: c.sr, q: 4)
        grain.cutoff((chalk ? 3200 : 1650) * c.k, sr: c.sr, q: 1.8)
        dust.cutoff(1150 * c.k, sr: c.sr, q: 0.9)
        let release = min(chalk ? 0.09 : 0.32, c.duration * 0.32)
        var nextGrain = 0.0, burst = 0.0, nextSlip = 0.0, slip = 0.0
        let grainDecay = exp(-1 / (0.003 * c.sr))
        let slipDecay = exp(-1 / (0.017 * c.sr))
        for i in 0..<c.n {
            let t = c.t(i), remaining = c.duration - t
            let load = 0.42 + 0.58 * pressure.value(t, &c.rng)
            if t >= nextGrain {
                nextGrain = t + 0.001 + 0.009 * c.rng.unit()
                burst = 0.3 + c.rng.unit()
            }
            if chalk && t >= nextSlip {
                nextSlip = t + 0.055 + 0.15 * c.rng.unit()
                squeak.cutoff((2800 + 1700 * c.rng.unit()) * c.k, sr: c.sr, q: 65)
                slip = 0.4 + 0.6 * c.rng.unit()
            }
            let noise = c.rng.noise()
            let friction = surface.low(noise) * (chalk ? 0.18 + burst : 0.7 + 0.35 * burst)
            let rub = grain.band(friction) + board.band(friction) * (chalk ? 0.95 : 1.05)
            let stickSlip = chalk ? 0.28 * slip * squeak.band(friction) : 0
            let contact = ease(remaining / release)
            let powder = dust.low(noise) * (1 - contact) * 0.32 * ease(remaining / (0.8 * release))
            let attack = ease(t / min(chalk ? 0.003 : 0.045, 0.15 * c.duration))
            c.out[i] = Float(((rub + stickSlip) * contact + powder) * load * attack)
            burst *= grainDecay
            slip *= slipDecay
        }
    }

    static func renderBreath(into c: inout RenderContext) {
        var flutter = Drift(0.08, &c.rng)
        var throat = SVF(), mouth = SVF(), lips = SVF()
        var slow = 0.0, mid = 0.0, fast = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            let inhale = ease(x / 0.27) * ease((0.45 - x) / 0.18)
            let exhale = ease((x - 0.47) / 0.11) * ease((1 - x) / 0.42)
            let flow = (inhale + 0.83 * exhale) * (0.8 + 0.2 * flutter.value(c.t(i), &c.rng))
            // Three leaky integrators approximate pink excitation before the tract.
            let white = c.rng.noise()
            slow = 0.99765 * slow + 0.099046 * white
            mid = 0.963 * mid + 0.2965164 * white
            fast = 0.57 * fast + 1.0526913 * white
            let air = slow + mid + fast + white * 0.1848
            throat.cutoff((410 + 190 * flow) * c.k, sr: c.sr, q: 2.5)
            mouth.cutoff((1150 + 610 * inhale + 160 * exhale) * c.k, sr: c.sr, q: 3)
            lips.cutoff((2600 + 640 * inhale) * c.k, sr: c.sr, q: 2)
            let voice = throat.band(air) * 0.65 + mouth.band(air) + lips.band(air) * (0.28 + 0.4 * inhale)
            c.out[i] = Float(voice * flow)
        }
    }

    static func renderBowl(into c: inout RenderContext) {
        let vary = c.variation()
        let base = 246.94 * c.k * vary.detune
        let bow = min(1.6, c.duration * 0.34)
        // Slightly asymmetric rim: each bending mode splits into two close
        // frequencies. Higher modes build later and dissipate faster.
        let modes = [(1.0, 1.0, 0.44), (2.71, 0.37, 0.71), (5.13, 0.16, 1.1), (8.26, 0.075, 1.8)]
        for (ratio, gain, damping) in modes {
            let hz = base * ratio
            guard hz < 0.45 * c.sr else { continue }
            let split = (0.55 + c.rng.unit() * 0.25) * sqrt(ratio)
            let phase = c.rng.noise() * Double.pi
            let attack = bow * (0.45 + 0.06 * ratio)
            for i in 0..<c.n {
                let t = c.t(i)
                let env = ease(t / attack) * exp(-max(0, t - bow) * damping * vary.decay)
                let angle = 2 * Double.pi * hz * t
                let mode = sin(angle) + 0.31 * sin(angle + 2 * .pi * split * t + phase)
                c.out[i] += Float(gain * mode * env)
            }
        }
        var rim = SVF()
        rim.cutoff(base * 3, sr: c.sr, q: 5)
        for i in 0..<c.n {
            let t = c.t(i)
            let rub = rim.band(c.rng.noise()) * 0.035 * ease(t / (0.12 * bow)) * ease((bow - t) / (0.6 * bow))
            c.out[i] = Float((Double(c.out[i]) + rub) * ease((c.duration - t) / min(0.8, c.duration * 0.22)))
        }
    }

    private static func bedEnvelope(_ t: Double, duration: Double) -> Double {
        ease(min(t, duration - t) / min(0.32, duration * 0.15))
    }

    static func renderWind(into c: inout RenderContext) {
        var gust = Drift(1.9, &c.rng), eddy = Drift(0.46, &c.rng)
        var air = SVF(), sweep = SVF(), veil = SVF(), floor = SVF()
        floor.cutoff(48 * c.k, sr: c.sr, q: 0.75)
        for i in 0..<c.n {
            let t = c.t(i)
            let speed = 0.75 * gust.value(t, &c.rng) + 0.25 * eddy.value(t, &c.rng)
            air.cutoff((180 + 240 * speed) * c.k, sr: c.sr, q: 0.85)
            sweep.cutoff((690 + 650 * speed) * c.k, sr: c.sr, q: 1.7)
            veil.cutoff((1250 + 1200 * speed) * c.k, sr: c.sr, q: 0.85)
            let current = air.low(c.rng.noise()) + 0.38 * sweep.band(c.rng.noise())
            c.out[i] = Float(floor.high(veil.low(current)) * (0.32 + speed) * bedEnvelope(t, duration: c.duration))
        }
    }

    static func renderRain(into c: inout RenderContext) {
        var shower = Drift(1.6, &c.rng)
        var patter = SVF(), pane = SVF()
        patter.cutoff(1900 * c.k, sr: c.sr, q: 1.3)
        pane.cutoff(2950 * c.k, sr: c.sr, q: 0.85)
        for i in 0..<c.n {
            let level = 0.55 + 0.45 * shower.value(c.t(i), &c.rng)
            c.out[i] = Float(pane.low(patter.band(c.rng.noise())) * level * 0.4)
        }
        // Overlapping drops excite a common pane mode and a shorter, size-dependent ping.
        var at = c.rng.unit() * 0.02
        while at < c.duration {
            let start = Int(at * c.sr)
            let size = c.rng.unit()
            let hz = (3100 - 2200 * size) * c.k
            let gain = 0.045 + 0.2 * size * size
            for i in start..<min(c.n, start + Int(0.09 * c.sr)) {
                let dt = c.t(i - start)
                let ping = sin(2 * .pi * dt * hz) * exp(-dt * 185)
                let glass = sin(2 * .pi * dt * 610 * c.k) * exp(-dt * 78)
                c.out[i] += Float(gain * (ping + 0.48 * glass) * ease(dt / 0.0007))
            }
            at += 0.002 - log(1 - c.rng.unit()) / 42
        }
        for i in 0..<c.n {
            c.out[i] *= Float(bedEnvelope(c.t(i), duration: c.duration))
        }
    }

    static func renderNight(into c: inout RenderContext) {
        var drift = Drift(3.4, &c.rng)
        var room = SVF(), air = SVF(), wall = SVF()
        room.cutoff(92 * c.k, sr: c.sr, q: 3.6)
        air.cutoff(460 * c.k, sr: c.sr, q: 0.75)
        wall.cutoff(230 * c.k, sr: c.sr, q: 0.8)
        for i in 0..<c.n {
            let t = c.t(i)
            let floor = air.low(c.rng.noise()) * 0.26 + wall.low(room.band(c.rng.noise()))
            let level = 0.84 + 0.16 * drift.value(t, &c.rng)
            c.out[i] = Float(floor * level * bedEnvelope(t, duration: c.duration))
        }
    }

    static func renderClockwork(into c: inout RenderContext) {
        var whir = SVF()
        whir.cutoff(1240 * c.k, sr: c.sr, q: 3.2)
        for i in 0..<c.n {
            let gear = 0.014 + 0.006 * sin(2 * .pi * 26 * c.t(i))
            c.out[i] = Float(whir.band(c.rng.noise()) * gear)
        }
        let period = Int(0.5 * c.sr)
        for start in stride(from: 0, to: c.n, by: period) {
            let tick = (start / period).isMultiple(of: 2)
            let hz = (tick ? 3250 : 2180) * c.k * c.variation().detune
            let rebound = 0.005 + c.rng.unit() * 0.002
            var contact = SVF()
            contact.cutoff(hz, sr: c.sr, q: 3)
            for i in start..<min(c.n, start + Int(0.08 * c.sr)) {
                let dt = c.t(i - start)
                let snap = exp(-dt * 510) + 0.4 * exp(-abs(dt - rebound) * 1100)
                let lever = sin(2 * .pi * hz * dt) * exp(-dt * 155)
                let caseRing = sin(2 * .pi * 830 * c.k * dt) * exp(-dt * 92)
                let sound = contact.band(c.rng.noise()) * snap + 0.48 * lever + (tick ? 0.14 : 0.24) * caseRing
                c.out[i] += Float(sound * ease(dt / 0.00065))
            }
        }
    }

    static func renderThunder(into c: inout RenderContext) {
        var roll = Drift(0.42, &c.rng)
        var rumble = SVF(), body = SVF(), distance = SVF(), floor = SVF()
        floor.cutoff(24 * c.k, sr: c.sr, q: 0.8)
        rumble.cutoff(53 * c.k, sr: c.sr, q: 1.8)
        body.cutoff(105 * c.k, sr: c.sr, q: 1.6)
        distance.cutoff(365 * c.k, sr: c.sr, q: 0.8)
        for i in 0..<c.n {
            let t = c.t(i)
            let energy = 0.3 + roll.value(t, &c.rng)
            let low = rumble.low(c.rng.noise()) * 8
            let mid = body.band(c.rng.noise()) * 5
            let wave = distance.low(low + 0.58 * tanh(mid * 1.8) + 0.16 * mid * mid)
            let env = ease(t / min(0.12, c.duration * 0.08)) * exp(-3.2 * c.u(i))
            c.out[i] = Float(floor.high(wave) * energy * env)
        }
        let direct = c.out
        for (delay, gain) in [(0.19, 0.54), (0.47, 0.38), (0.83, 0.29), (1.32, 0.18)] {
            let lag = Int((delay + 0.04 * c.rng.unit()) * c.sr)
            guard lag < c.n else { continue }
            var wall = SVF()
            wall.cutoff(210 * c.k / (1 + delay), sr: c.sr, q: 0.8)
            for i in lag..<c.n {
                c.out[i] += Float(gain * wall.low(Double(direct[i - lag])))
            }
        }
        for i in 0..<c.n {
            c.out[i] *= Float(ease((c.duration - c.t(i)) / min(1.2, 0.3 * c.duration)))
        }
    }
}
