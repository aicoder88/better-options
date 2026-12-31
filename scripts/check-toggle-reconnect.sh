#!/bin/sh
# Replay the real queue and removal handlers without importing AppKit or IOKit.
# Extract by declaration so moving a handler cannot silently change the line range.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:?}/toggle-reconnect.XXXXXXXX")
trap 'rm -f "$work/main.swift" "$work/probe"; rmdir "$work"' EXIT

{
sed -n '/^final class WheelCoalescer /,$p' Sources/WheelCoalescer.swift
printf '%s\n' 'import func Darwin.exit

typealias UUID = Int
enum DeviceType { case keyboard, mouse }
struct KnownDevice: Equatable {
    let type: DeviceType
    let id: String
    static let all = [KnownDevice(type: .mouse, id: "M"), KnownDevice(type: .keyboard, id: "K")]
}
final class IOHIDDevice {}
struct DeviceInfo {
    let known: KnownDevice
    let owner: UUID
    var id: String { known.id }
}
struct Lock { func withLock<T>(_ body: () -> T) -> T { body() } }
final class DispatchQueue {
    static let main = DispatchQueue()
    var events = [() -> Void]()
    func async(_ body: @escaping () -> Void) { events.append(body) }
    func drain() { while !events.isEmpty { events.removeFirst()() } }
}
final class HIDDeviceMonitor {
    let lock = Lock()
    var buttonPresses = [Int: DeviceInfo]()
    var trackedDevices = [OpaquePointer: DeviceInfo]()
    var onDisconnect: ((UUID) -> Void)?
    var onStateChange: (() -> Void)?
    var onThumbWheelEvent: ((Int, String, Bool) -> Void)?
    var onConsumerKeyEvent: ((UInt32, Bool, String, Bool) -> Void)?
    var isButtonHoldActive: (() -> Bool)?
    func recordConsumerPress(_ u: UInt32) {}
    func attach(_ device: IOHIDDevice, _ type: KnownDevice, _ owner: UUID) {
        trackedDevices[OpaquePointer(Unmanaged.passUnretained(device).toOpaque())] = DeviceInfo(
            known: type, owner: owner)
    }
    func unplug(_ d: IOHIDDevice) { remove(d) }
    func report(_ deviceID: String, _ thumbWheelDelta: Int?, _ consumerKeyUsage: UInt32?) {
        let integerValue = 1'
sed -n '/^        if let thumbWheelDelta {/,/^    }$/p' Sources/HIDDeviceMonitor.swift
sed -En '
    /^    var onLast(Mouse)?InterfaceRemoved:/p
    /^    var connectedKnownDevices:/,/^    }$/p
    /^    (private func remove|func disconnect)\(/,/^    }$/p
' Sources/HIDDeviceMonitor.swift
printf '%s\n' '}
enum Trigger {
    case thumbWheelLeft, thumbWheelRight
    case consumerKey(UInt32)
}
enum Action {
    case ptt, volumeUp, volumeDown, other
    var isPushToTalk: Bool { self == .ptt }
}
struct Settings {
    var wheelSensitivity = 3, reverseWheel = false
    var left: Action = .other
    func resolved(_ trigger: Trigger, deviceID: String) -> Action {
        switch trigger {
        case .thumbWheelLeft: return left
        default: return .ptt
        }
    }
}
final class Handy {
    var isHolding = false, isReady = true, starts = 0, stops = 0
    func startHold() {
        isHolding = true
        starts += 1
    }
    func releaseHold() {
        if isHolding {
            isHolding = false
            stops += 1
        }
    }'
sed -n '/^    func togglePTT(/,/^    }$/p' Sources/HandyIntegration.swift
printf '%s\n' '}
struct Sender { func perform(_ a: Action) -> Int? { fatalError() } }
struct HUD { func show(volume: Int) { fatalError() } }
final class Deadline {
    var cancelled = false
    func cancel() { cancelled = true }
}
final class Coordinator {
    var holdingTrigger: Trigger?, holdingOwner: UUID?, holdingDeviceID: String?
    var wheelDeadline: Deadline?, fastVolume = false
    let handy = Handy(), deviceMonitor = HIDDeviceMonitor(), wheelCoalescer = WheelCoalescer()
    var settingsStore = Settings(), remappingEnabled = true, systemActionSender = Sender(),
        volumeHUDController = HUD()
    func syncThumbButton() {}
    func syncDeviceRegistry() {}
    func updateMenu() {}
    func wire() {'
sed -n '/^        deviceMonitor\.isButtonHoldActive = /p' Sources/AppCoordinator.swift
sed -En '/^        deviceMonitor\.(onStateChange|onThumbWheelEvent|onLast(Mouse)?InterfaceRemoved|onDisconnect|onConsumerKeyEvent) = /,/^        }$/p' Sources/AppCoordinator.swift
echo '    }'
sed -En '
    /^    (private )?func (releaseHeldControls|releaseHeldControlsIfDeviceGone|fireMomentaryTrigger|handleWheelTick|resetWheel|wheelTrigger)\(/,/^    }$/p
' Sources/AppCoordinator.swift
printf '%s\n' '}
// A right tick or key toggles dictation. Left ticks build an independent wheel batch.
func exercise(_ known: KnownDevice, _ order: String, _ queued: Bool, _ next: Bool, _ ticks: Int) {
    let q = DispatchQueue.main
    let c = Coordinator()
    let initial = IOHIDDevice()
    let backup = IOHIDDevice()
    let fresh = IOHIDDevice()
    let monitor = c.deviceMonitor
    let other = KnownDevice.all.first { $0 != known }!
    var batches = 0
    let deadline = Deadline()
    c.wire()
    c.wheelCoalescer.onBatch = { batches += $0.steps }
    c.wheelCoalescer.scheduleFlush = { [weak c] in c?.wheelDeadline = deadline }
    monitor.attach(initial, known, 1)
    monitor.attach(backup, order == "sibling" ? known : other, 2)
    func press(_ k: KnownDevice) {
        monitor.report(k.id, k.type == .mouse ? 1 : nil, k.type == .keyboard ? 233 : nil)
    }
    switch order {
    case "idle": break
    case "otherOwnerSameModel":
        c.holdingOwner = 4
        c.holdingDeviceID = known.id
        c.handy.startHold()
    case "owned":
        c.holdingOwner = 2
        c.holdingDeviceID = other.id
        c.handy.startHold()
    case "different": press(other)
    default: press(known)
    }
    if !queued { q.drain() }
    for _ in 0..<ticks { monitor.report("M", -1, nil) }
    func replace() {
        monitor.attach(fresh, known, 3)
        if next { press(known) }
    }
    if order == "during" {
        let cb = monitor.onDisconnect
        monitor.onDisconnect = { owner in
            cb?(owner)
            replace()
        }
    }
    monitor.unplug(initial)
    if order == "early" || order == "otherOwnerSameModel" { replace() }
    if order == "sibling" && next { press(known) }
    q.drain()
    if order == "late" {
        replace()
        q.drain()
    }
    monitor.onDisconnect = nil
    let keep = ["owned", "otherOwnerSameModel", "different", "sibling"].contains(order)
    let expected = keep ? !next : next
    let expectedStarts = order == "idle" ? 0 : (next && !keep ? 2 : 1)
    let expectedStops = expectedStarts - (expected ? 1 : 0)
    if c.handy.isHolding != expected || c.handy.starts != expectedStarts || c.handy.stops != expectedStops {
        failures[known.id + " " + order + " next=" + String(next), default: 0] += 1
    }
    if !expected && !c.handy.isHolding { verify(c.holdingTrigger == nil && c.holdingDeviceID == nil) }
    verify(batches == 0)
    if ["early", "during"].contains(order) {
        verify(!deadline.cancelled && (ticks == 0 || c.wheelDeadline === deadline))
        c.wheelCoalescer.flush()
        verify(batches == ticks / 3)
        // A keyboard loss must leave mouse carry alone. A mouse loss must drop it.
        monitor.report("M", -1, nil)
        q.drain()
        c.wheelCoalescer.flush()
        verify(batches == (known.type == .mouse ? ticks / 3 : (ticks + 1) / 3))
        correctWheel += 1
    }
    withExtendedLifetime((backup, fresh)) {}
    runs += 1
}
var failures = [String: Int]()
func verify(_ ok: Bool, line: Int = #line) {
    if !ok { failures["fixture line \(line)", default: 0] += 1 }
}
var runs = 0
var correctWheel = 0
for known in KnownDevice.all {
    for order in [
        "absent", "late", "early", "during", "sibling", "different", "owned", "otherOwnerSameModel", "idle",
    ] {
        for queued in [false, true] {
            for next in [false, true] {
                if next && !["early", "during", "late", "sibling"].contains(order) { continue }
                for ticks in [0, 2, 3, 5, 6] { exercise(known, order, queued, next, ticks) }
            }
        }
    }
}
verify(runs == 260 && correctWheel == 80)
// Replace a keyboard just before the queued state check. If two callbacks are
// pending, let the earlier one run first to expose the old cancellation gap.
for replace in [false, true] {
    let c = Coordinator(), keyboard = IOHIDDevice(), mouse = IOHIDDevice(), fresh = IOHIDDevice()
    let q = DispatchQueue.main, m = c.deviceMonitor, deadline = Deadline()
    var steps = 0
    c.wire()
    c.wheelCoalescer.scheduleFlush = { [weak c] in c?.wheelDeadline = deadline }
    c.wheelCoalescer.onBatch = { steps += $0.steps }
    m.attach(keyboard, KnownDevice.all[1], 1)
    m.attach(mouse, KnownDevice.all[0], 2)
    m.report("K", nil, 233)
    for _ in 0..<5 { m.report("M", -1, nil) }
    q.drain()
    m.unplug(keyboard)
    verify(q.events.count == 1)
    if q.events.count > 1 { q.events.removeFirst()() }
    if replace { m.attach(fresh, KnownDevice.all[1], 3) }
    q.drain()
    verify(c.handy.stops == 1 && deadline.cancelled == !replace && steps == 0)
    c.wheelCoalescer.flush()
    verify(steps == (replace ? 1 : 0))
    withExtendedLifetime((keyboard, mouse, fresh)) {}
}
// A later removal must not end the first recording before its queued stop.
// The replacement starts a separate recording that must stay active.
for first in KnownDevice.all {
    let c = Coordinator(), a = IOHIDDevice(), b = IOHIDDevice(), fresh = IOHIDDevice()
    let second = KnownDevice.all.first { $0 != first }!
    let q = DispatchQueue.main, m = c.deviceMonitor
    c.wire()
    m.attach(a, first, 1)
    m.attach(b, second, 2)
    func tap(_ model: KnownDevice) {
        m.report(model.id, model.type == .mouse ? 1 : nil, model.type == .keyboard ? 233 : nil)
    }
    tap(first)
    q.drain()
    m.unplug(b)
    m.attach(fresh, second, 3)
    tap(first)
    tap(second)
    m.unplug(a)
    q.drain()
    verify(c.handy.starts == 2 && c.handy.stops == 1 && c.holdingDeviceID == second.id)
    withExtendedLifetime((a, b, fresh)) {}
}
// A tap made while a button holds dictation stays ignored even when the button
// is up again before the tap runs. The next tap after the release still works.
for known in KnownDevice.all {
    let c = Coordinator(), device = IOHIDDevice()
    let q = DispatchQueue.main, m = c.deviceMonitor
    c.wire()
    m.attach(device, known, 1)
    func tap() {
        m.report(known.id, known.type == .mouse ? 1 : nil, known.type == .keyboard ? 233 : nil)
    }
    c.holdingOwner = 4
    c.holdingDeviceID = known.id
    c.handy.startHold()
    tap()
    c.releaseHeldControls()
    q.drain()
    verify(!c.handy.isHolding && c.handy.starts == 1 && c.handy.stops == 1)
    tap()
    q.drain()
    verify(c.handy.isHolding && c.handy.starts == 2)
    withExtendedLifetime(device) {}
}
// A dictation tick must never cancel an earned volume step.
for mode in ["held", "released", "replacement", "partialHeld", "partialReleased"] {
    let partial = mode.hasPrefix("partial")
    let c = Coordinator(), old = IOHIDDevice(), new = IOHIDDevice()
    let q = DispatchQueue.main, m = c.deviceMonitor
    let mouse = KnownDevice.all.first { $0.type == .mouse }!
    let deadline = Deadline()
    var steps = 0
    c.wire()
    c.settingsStore.left = .volumeDown
    c.settingsStore.wheelSensitivity = partial ? 3 : 1
    c.wheelCoalescer.onBatch = { steps += $0.steps }
    c.wheelCoalescer.scheduleFlush = { [weak c] in c?.wheelDeadline = deadline }
    m.attach(old, mouse, 1)
    if mode == "replacement" {
        m.report(mouse.id, 1, nil)
        q.drain()
    } else {
        c.holdingOwner = 4
        c.holdingDeviceID = mouse.id
        c.handy.startHold()
    }
    m.report(mouse.id, -1, nil)
    m.report(mouse.id, -1, nil)
    q.drain()
    verify(steps == (partial ? 0 : 1))
    if mode == "replacement" {
        m.unplug(old)
        m.attach(new, mouse, 2)
    }
    m.report(mouse.id, 1, nil)
    if mode == "released" || mode == "partialReleased" {
        c.holdingOwner = nil
        c.holdingDeviceID = nil
        c.handy.releaseHold()
    }
    q.drain()
    if partial {
        // Two ticks before reversal and one after must never make a step.
        m.report(mouse.id, -1, nil)
        q.drain()
        c.wheelCoalescer.flush()
        verify(steps == 0 && c.handy.starts == 1)
    } else {
        verify(!deadline.cancelled && c.wheelDeadline === deadline && steps == 1)
        c.wheelCoalescer.flush()
        verify(steps == 2 && c.handy.starts == (mode == "replacement" ? 2 : 1))
    }
    withExtendedLifetime((old, new)) {}
}
print("runs", runs, "extra timing cases", 11, "mismatches", failures.values.reduce(0, +), "wheel and deadline checks", correctWheel)
for k in failures.keys.sorted() { print(k, failures[k]!) }
if !failures.isEmpty { exit(1) }'
} > "$work/main.swift"
swiftc -O "$work/main.swift" -o "$work/probe"
"$work/probe"
