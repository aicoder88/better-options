// Compile with Sources/MediaKeySender.swift. This fake implements every I/O operation.
import Foundation

final class FakeOutput: VolumeOutput {
    var levels: [UInt32: Float]
    var unavailable = Set<UInt32>()
    var refused = Set<UInt32>()
    var unavailableAfterWrite = Set<UInt32>()
    var readbackLevel: Float?
    var device: UInt32? = 7
    var switchAfterWrite = false
    var switchOnReadFailure = false
    var switchAfterKey: Int?
    var replacement: UInt32? = 8
    var lookups = 0
    var trace: [String] = []
    var keys: [Int] = []

    init(_ levels: [UInt32: Float] = [1: 0.25, 2: 0.75]) { self.levels = levels }

    func defaultOutputDeviceID() -> UInt32? { lookups += 1; return device }
    func hasVolume(for id: UInt32, channel: UInt32) -> Bool {
        id == 7 && levels[channel] != nil
    }
    func readVolume(for id: UInt32, channel: UInt32) -> Float? {
        trace.append("read \(id).\(channel)")
        guard id == 7, !unavailable.contains(channel) else {
            if switchOnReadFailure { device = replacement }
            return nil
        }
        if device != id { return readbackLevel }
        return levels[channel]
    }
    func writeVolume(_ value: Float, for id: UInt32, channel: UInt32) -> Bool {
        trace.append("write \(id).\(channel)")
        unavailable.formUnion(unavailableAfterWrite)
        if switchAfterWrite { device = replacement }
        guard id == 7, !refused.contains(channel) else { return false }
        levels[channel] = value
        return true
    }
    func clearMuteIfNeeded(for id: UInt32) { trace.append("unmute \(id)") }
    func sendMediaKey(_ keyCode: Int) {
        keys.append(keyCode)
        if keys.count == switchAfterKey { device = replacement }
    }
}

let stereo = ["read 7.1", "read 7.2", "write 7.1", "write 7.2"]
for (steps, left, right) in [(1, Float(0.3125), Float(0.8125)), (-2, 0.125, 0.625),
                             (6, 0.625, 1), (-16, 0, 0), (16, 1, 1)] {
    let output = FakeOutput()
    precondition(output.changeVolume(steps: steps) == right)
    precondition(output.levels == [1: left, 2: right] && output.keys.isEmpty)
    precondition(output.trace == stereo + (right > 0 ? ["unmute 7"] : []))
}

// Clipping at zero must give the same mute decision and display in either order.
for quiet: UInt32 in [1, 2] {
    let loud = 3 - quiet
    let output = FakeOutput([quiet: 0.25, loud: 0.75])
    precondition(output.changeVolume(steps: -4) == 0.5 && output.lookups == 1)
    precondition(output.levels == [quiet: 0, loud: 0.5] && output.trace == stereo + ["unmute 7"])
    precondition(output.currentSystemVolume() == 0.5 && output.lookups == 2)
    output.unavailable = [quiet]
    precondition(output.currentSystemVolume() == nil)
    output.unavailable = [loud]
    precondition(output.currentSystemVolume() == nil)
    output.unavailable = [quiet, loud]
    precondition(output.currentSystemVolume() == nil && output.keys.isEmpty)
}
let clipped = FakeOutput()
precondition(clipped.changeVolume(steps: 6) == 1)
precondition(clipped.changeVolume(steps: -6) == 0.625)
precondition(clipped.levels == [1: 0.25, 2: 0.625])

// Read both original channels after a partial write, including the refused side.
let readback = stereo + ["read 7.1", "read 7.2"]
for failed: UInt32 in [1, 2] {
    let applied = 3 - failed
    for (initial, untouched) in [(Float(0.25), Float(0.75)), (0.75, 0.25)] {
        let output = FakeOutput([applied: initial, failed: untouched])
        output.refused = [failed]
        let result = output.changeVolume(steps: -4)
        let changed = max(0, initial - 0.25)
        precondition(output.levels == [applied: changed, failed: untouched])
        precondition(result == max(changed, untouched) && output.lookups == 1)
        precondition(output.trace == readback && output.keys.isEmpty)
        precondition(output.currentSystemVolume() == result)
    }
    for missing: UInt32? in [nil, 1, 2] {
        let output = FakeOutput()
        output.refused = [failed]
        output.switchAfterWrite = true
        output.readbackLevel = 0.42
        if let missing { output.unavailableAfterWrite = [missing] }
        let result = output.changeVolume(steps: 2)
        precondition(result == (missing == nil ? 0.42 : nil) && output.lookups == 1)
        precondition(output.trace == readback && output.keys.isEmpty)
        precondition(output.levels == (failed == 1 ? [1: 0.25, 2: 0.875] : [1: 0.375, 2: 0.75]))

        let fallback = FakeOutput()
        fallback.refused = [1, 2]
        if let missing { fallback.unavailableAfterWrite = [missing] }
        precondition(fallback.changeVolume(steps: 2) == (missing == nil ? 0.75 : nil))
        precondition(fallback.trace == readback && fallback.keys == [0, 0])
    }
}

for failed: UInt32 in [1, 2] {
    let output = FakeOutput()
    output.unavailable = [failed]
    precondition(output.changeVolume(steps: -2) == nil)
    precondition(output.keys == [1, 1] && output.trace.allSatisfy { $0.hasPrefix("read ") })
}
let blocked = FakeOutput()
blocked.refused = [1, 2]
precondition(blocked.changeVolume(steps: 3) == 0.75)
precondition(blocked.keys == [0, 0, 0] && blocked.trace == stereo + ["read 7.1", "read 7.2"])
for _ in 0..<100 {
    blocked.keys.removeAll()
    precondition(blocked.changeVolume(steps: -3) == 0.75 && blocked.keys == [1, 1, 1])
    precondition(blocked.changeVolume(steps: 2) == 0.75 && blocked.keys == [1, 1, 1, 0, 0])
}

for replacement: UInt32? in [8, nil] {
    let changed = FakeOutput()
    changed.refused = [1, 2]
    changed.switchAfterWrite = true
    changed.replacement = replacement
    precondition(changed.changeVolume(steps: 2) == nil && changed.keys.isEmpty)
    let unreadable = FakeOutput()
    unreadable.unavailable = [2]
    unreadable.switchOnReadFailure = true
    unreadable.replacement = replacement
    precondition(unreadable.changeVolume(steps: -2) == nil && unreadable.keys.isEmpty)

    for steps in [-3, 3] {
        let batch = FakeOutput()
        batch.refused = [1, 2]
        batch.switchAfterKey = 1
        batch.replacement = replacement
        precondition(batch.changeVolume(steps: steps) == nil)
        precondition(batch.keys == [steps > 0 ? 0 : 1])
    }
}

for device: UInt32? in [nil, 7] {
    let absent = FakeOutput([:])
    absent.device = device
    precondition(absent.changeVolume(steps: -2) == nil)
    precondition(absent.keys == [1, 1] && absent.trace.isEmpty)
}

let master = FakeOutput([0: 0.5, 1: 0.25, 2: 0.75])
precondition(master.changeVolume(steps: -1) == 0.4375)
precondition(master.levels == [0: 0.4375, 1: 0.25, 2: 0.75] && master.keys.isEmpty && master.lookups == 1)
precondition(master.trace == ["read 7.0", "write 7.0", "unmute 7"])
let mono = FakeOutput([2: 0.875])
precondition(mono.changeVolume(steps: 4) == 1 && mono.keys.isEmpty && mono.lookups == 1)
precondition(mono.trace == ["read 7.2", "write 7.2", "unmute 7"])

precondition(mono.currentSystemVolume() == 1 && master.currentSystemVolume() == 0.4375)
master.unavailable = [0]
precondition(master.currentSystemVolume() == nil)

let repeated = FakeOutput()
for _ in 0..<1_000 {
    precondition(repeated.changeVolume(steps: 2) == 0.875)
    precondition(repeated.changeVolume(steps: -2) == 0.75)
    precondition(repeated.levels == [1: 0.25, 2: 0.75] && repeated.keys.isEmpty)
    precondition(repeated.trace == (stereo + ["unmute 7"]) + (stereo + ["unmute 7"]))
    repeated.trace.removeAll(keepingCapacity: true)
}
precondition(repeated.lookups == 2_000)
print("Volume controls passed, including 2,000 alternating adjustments.")
