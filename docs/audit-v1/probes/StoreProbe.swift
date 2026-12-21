// Local timings for ProjectStore only. Compile with the Release object as described in ../architecture.md.
import ArclightCore
import Foundation

func sample(_ label: String, rounds: Int = 40, _ body: () throws -> Void) rethrows {
    var times: [Double] = []
    for _ in 0..<rounds {
        let t = DispatchTime.now().uptimeNanoseconds
        try body()
        times.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
    }
    times.sort()
    let p50 = (times[rounds / 2 - 1] + times[rounds / 2]) / 2
    let p95 = times[Int(ceil(0.95 * Double(rounds))) - 1]
    print(label, String(format: "p50 %.2f ms, p95 %.2f ms", p50, p95))
}

func project(_ body: (ProjectStore) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(ProjectStore.create(at: dir, name: "Measurement"))
}

print("Arclight", ArclightVersion.display)
for count in [10, 250, 1000] {
    try project { store in
        let nodes = (0..<count).map { index in
            Node(
                id: "item-\(index)", type: "shape",
                props: [
                    "x": .value(.number(Double(index))), "y": .value(200),
                    "width": .value(20), "height": .value(20), "fill": .value("#ffffff"),
                ])
        }
        var scene = try store.save(scene: Scene(id: "a", duration: 3, nodes: nodes))
        try sample("Save scene with \(count) layers") {
            scene.nodes[0].props["x"] = .value(.number(Double(scene.rev)))
            scene = try store.save(scene: scene, expectedRev: scene.rev)
        }
    }
}
try project { store in
    for i in 1...250 {
        try store.save(scene: Scene(id: "s\(i)", duration: 3))
        if [1, 25, 250].contains(i) {
            try store.reload()
            try sample("Warm reload of \(i) empty scenes") { try store.reload() }
        }
    }
}
try project { store in
    var scene = try store.save(scene: Scene(id: "a", duration: 3))
    for i in 2...1000 {
        scene.duration = Double(i % 10 + 1)
        scene = try store.save(scene: scene, expectedRev: scene.rev)
        if [200, 1000].contains(i) {
            let retained = store.history("a").count
            sample("Read history after \(i) saves (\(retained) retained)") { _ = store.history("a") }
        }
    }
}
