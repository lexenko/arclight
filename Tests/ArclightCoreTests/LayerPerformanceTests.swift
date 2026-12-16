import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct LayerPerformanceTests {
    @Test func groupedLayers() {
        var scene = Scene(id: "grouped")
        for group in 0..<50 {
            let parent = "group-\(group)"
            scene.nodes.append(Node(id: parent, type: "group"))
            for index in 0..<20 {
                scene.nodes.append(Node(id: "item-\(group)-\(index)", type: "shape", parent: parent))
            }
        }
        let selection = Set(scene.nodes.map(\.id))
        measure("filter", expected: 1050) {
            LayerTree.rows(scene, selection: nil, filter: "item", pinned: false).count
        }
        measure("selection roots", expected: 50) {
            LayerTree.topLevel(scene, selection).count
        }
    }

    private func measure(_ name: String, expected: Int, operation: () -> Int) {
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0..<9 {
            let start = clock.now
            let count = operation()
            samples.append(start.duration(to: clock.now))
            #expect(count == expected)
        }
        print("Layer tree \(name) median \(samples.sorted()[4])")
    }
}
