import Foundation
import Testing

@testable import ArclightCore

struct RoomBusTests {
    @Test(arguments: RoomSpace.Preset.allCases)
    func firstReflectionsFollowThePresetAndStayDecorrelated(_ preset: RoomSpace.Preset) throws {
        var impulse = Stereo(count: 16384)
        impulse.l[0] = 1
        let room = RoomSpace(preset: preset, mix: 1, width: 1)
        let wet = RoomBus.renderReturn(impulse, room: room)
        let delay = room.defaults.preDelayMs * (0.65 + 0.70 * room.effectiveSize)
        func arrival(_ ms: Double) -> Int {
            Int(((delay + ms * (0.5 + room.effectiveSize)) * Stereo.rate / 1000).rounded())
        }
        #expect(wet.l.firstIndex(where: { abs($0) > 0.00001 }) == arrival(7.3))
        #expect(wet.r.firstIndex(where: { abs($0) > 0.00001 }) == arrival(9.1))
        #expect(wet.l[12000...].contains { abs($0) > 0.000001 })
        #expect(wet.r[12000...].contains { abs($0) > 0.000001 })
        #expect(wet.count == impulse.count)
    }

    @Test func zeroWidthFoldsBothChannelsToTheMidAndStateIsPrivateToOneRender() {
        var bus = Stereo(count: 12289)
        bus.l[0] = 1
        bus.r[271] = -0.7
        let room = RoomSpace(preset: .hall, mix: 0.72, size: 0.42, damping: 0.2, width: 0)
        let mono = RoomBus.renderReturn(bus, room: room)
        #expect(mono.l == mono.r)
        #expect(mono.peak > 0.001)
        let silent = Stereo(count: bus.count)
        #expect(RoomBus.renderReturn(silent, room: room) == silent)
        #expect(RoomBus.renderReturn(bus, room: RoomSpace(mix: 0)) == silent)
        #expect(RoomBus.renderReturn(bus, room: room) == mono)
        #expect(RoomBus.renderReturn(Stereo(count: 0), room: room).count == 0)
    }
}
