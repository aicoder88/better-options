import Foundation

let wheel = WheelCoalescer()
wheel.sensitivity = 3
var batches: [WheelCoalescer.Batch] = []
wheel.onBatch = { batches.append($0) }
wheel.add(direction: .left, deviceID: "a")
wheel.add(direction: .left, deviceID: "a")
wheel.flush()
wheel.add(direction: .right, deviceID: "a")
wheel.flush()
precondition(batches.isEmpty, "Opposite directions must never combine")
wheel.add(direction: .right, deviceID: "b")
wheel.add(direction: .right, deviceID: "b")
wheel.flush()
precondition(batches.isEmpty, "Different devices must never combine")
wheel.add(direction: .right, deviceID: "b")
wheel.flush()
precondition(batches == [.init(direction: .right, deviceID: "b", steps: 1)])
// Two old ticks can still complete a step with ticks queued before removal.
// Only the remainder must stop at a reconnect of the same model.
for queued in 0...6 {
    let pending = WheelCoalescer()
    pending.sensitivity = 3
    var steps = 0
    var schedules = 0
    pending.onBatch = { steps += $0.steps }
    pending.scheduleFlush = { schedules += 1 }
    for _ in 0..<2 { pending.add(direction: .left, deviceID: "a", immediate: true) }
    for _ in 0..<queued { pending.add(direction: .left, deviceID: "a") }
    pending.discardRemainder(for: "a")
    precondition(steps == 0 && schedules == (queued == 0 ? 0 : 1))

    pending.add(direction: .left, deviceID: "a")
    pending.flush()
    precondition(steps == (2 + queued) / 3, "The new tick must not complete an old step")
    pending.add(direction: .left, deviceID: "a", immediate: true)
    precondition(steps == (2 + queued) / 3, "Two new ticks are still short of a step")
    pending.add(direction: .left, deviceID: "a", immediate: true)
    precondition(steps == (2 + queued) / 3 + 1, "The new connection keeps its own ticks")
}

// A different model leaving must not interrupt this model's input.
batches.removeAll()
wheel.add(direction: .left, deviceID: "a")
wheel.flush()
wheel.add(direction: .left, deviceID: "a")
wheel.discardRemainder(for: "b")
wheel.add(direction: .left, deviceID: "a")
wheel.discardRemainder(for: "a")
precondition(batches.isEmpty)
wheel.add(direction: .right, deviceID: "a")
precondition(batches == [.init(direction: .left, deviceID: "a", steps: 1)])
wheel.flush()
precondition(batches.count == 1)
print("Wheel remainder ownership passed")
