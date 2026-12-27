import Foundation
import CoreGraphics

func testEvents() {
    let handler = EventTapController(deviceMonitor: HIDDeviceMonitor())
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
    let before = CFGetRetainCount(event)
    for _ in 0..<10000 {
        let passed = handler.handle(type: .scrollWheel, event: event)!
        precondition(passed.toOpaque() == Unmanaged.passUnretained(event).toOpaque())
    }
    precondition(CFGetRetainCount(event) == before, "Passing an input event through must not retain it")
    precondition(Trigger.mouseButton(2) == .middleButton && Trigger.mouseButton(3) == .sideButton)
    precondition(Trigger.mouseButton(4) == .forwardButton && Trigger.mouseButton(1) == nil)
    var pairing = SideButtonPairing()
    precondition(pairing.shouldSwallow(button: 2, pressed: true) { true })
    precondition(!pairing.shouldSwallow(button: 4, pressed: true) { false })
    precondition(pairing.shouldSwallow(button: 2, pressed: false) { false })
    precondition(!pairing.shouldSwallow(button: 4, pressed: false) { true })
    let monitor = HIDDeviceMonitor()
    let tap = EventTapController(deviceMonitor: monitor)
    let button = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                         mouseCursorPosition: .zero, mouseButton: .center)!
    button.setIntegerValueField(.mouseEventButtonNumber, value: 3)
    var releases = [Int64]()
    let first = UUID(), second = UUID()
    monitor.onButtonRelease = { number, _, _ in releases.append(number) }
    var actions = 0
    tap.onButton = { _, _, _ in actions += 1 }
    precondition(tap.handle(type: .otherMouseDown, event: button) != nil)
    monitor.recordButton(3, pressed: true, deviceID: "test", owner: first)
    precondition(tap.handle(type: .otherMouseUp, event: button) != nil)
    monitor.recordButton(3, pressed: false, deviceID: "test", owner: first)
    precondition(monitor.consumeButtonPress(3, within: 1) == nil && actions == 0 && releases == [3])
    tap.shouldHandleSideButton = { _, held in !held }
    monitor.recordButton(3, pressed: true, deviceID: "test", owner: first)
    monitor.recordButton(3, pressed: false, deviceID: "test", owner: first)
    precondition(tap.handle(type: .otherMouseDown, event: button) == nil && actions == 1)
    precondition(tap.handle(type: .otherMouseUp, event: button) == nil)
    tap.shouldHandleSideButton = { _, held in held }
    monitor.recordButton(3, pressed: true, deviceID: "test", owner: first)
    precondition(tap.handle(type: .otherMouseDown, event: button) == nil)
    _ = tap.handle(type: .tapDisabledByTimeout, event: button)
    precondition(actions == 4)
    precondition(tap.handle(type: .otherMouseUp, event: button) == nil)
    precondition(tap.handle(type: .otherMouseDown, event: button) != nil)
    monitor.recordButton(3, pressed: true, deviceID: "test", owner: first)
    monitor.recordButton(3, pressed: false, deviceID: "test", owner: second)
    let press = monitor.consumeButtonPress(3, within: 1)
    precondition(press?.state == .held && press?.owner == first)
    var disconnected: UUID?
    monitor.onDisconnect = { disconnected = $0 }
    monitor.recordButton(3, pressed: true, deviceID: "test", owner: first)
    monitor.disconnect(first)
    precondition(disconnected == first && monitor.consumeButtonPress(3, within: 1) == nil)
    monitor.recordConsumerPress(0xe9)
    monitor.recordConsumerPress(0xea)
    precondition(monitor.consumeConsumerPress(0xe9, within: 1))
    precondition(!monitor.consumeConsumerPress(0xe9, within: 1))
    precondition(monitor.consumeConsumerPress(0xea, within: 1))
    print("10,000 pass-through events, zero extra references. Independent button pairing passed.")
}

func testProfiles() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = SettingsStore(fileURL: url)
    let id = store.defaultDeviceID
    let key = Action.shortcut(code: 8, modifiers: 1 << 20, label: "⌘C")
    precondition(key.isSupported && key.shortcut?.code == 8)
    precondition(!Action(rawValue: "key:4:999:bad").isSupported)
    for raw in ["key::4:0:bad", "key:4::0:label", "key:4:0:"] {
        guard !Action(rawValue: raw).isSupported else {
            print("FAIL: accepted a shortcut with an empty field")
            exit(1)
        }
    }
    precondition(Action.shortcut(code: 41, modifiers: 1 << 17, label: "⇧:").shortcut?.label == "⇧:")
    store.setAction(key, for: .forwardButton, deviceID: id, app: "editor")
    store.setAction(.passThrough, for: .sideButton, deviceID: id, app: "browser")
    let next = SettingsStore(fileURL: url)
    precondition(next.load())
    next.activeApp = "editor"
    precondition(next.resolved(.forwardButton, deviceID: id) == key)
    precondition(next.resolved(.sideButton, deviceID: id) == .previousApp)
    next.activeApp = "browser"
    precondition(next.resolved(.forwardButton, deviceID: id) == .passThrough)
    precondition(next.resolved(.sideButton, deviceID: id) == .passThrough)
    next.clearOverrides(app: "browser", deviceID: id, trigger: .sideButton)
    precondition(next.resolved(.sideButton, deviceID: id) == .previousApp)
    precondition(next.settings.profiles.count == 1)
    for trigger in [Trigger.consumerKey(233), .thumbWheelRight] {
        next.setAction(.handyPTT, for: trigger, deviceID: id, app: "editor")
        next.activeApp = "editor"
        precondition(!next.losesToggle(trigger, deviceID: id))
        next.activeApp = "browser"
        precondition(next.losesToggle(trigger, deviceID: id))
        precondition(!next.losesToggle(.sideButton, deviceID: id))
    }
    let wheel = WheelCoalescer()
    var steps = [Int]()
    wheel.onBatch = { steps.append($0.steps) }
    wheel.add(direction: .left, deviceID: id, immediate: true)
    precondition(steps == [1])
    for _ in 0..<4 { wheel.add(direction: .left, deviceID: id) }
    wheel.flush()
    precondition(steps == [1,4])
    wheel.reset()
    wheel.sensitivity = 2
    var deadlines = 0
    wheel.scheduleFlush = { deadlines += 1 }
    wheel.add(direction: .right, deviceID: id, immediate: true)
    precondition(deadlines == 0)
    wheel.add(direction: .right, deviceID: id, immediate: true)
    precondition(steps == [1,4,1] && deadlines == 1)
    print("Custom shortcuts, profile fallback, pass through, reset and immediate volume passed.")
}

@MainActor
final class SimulatedDevice {
    var sent: [(UInt8,UInt8,[UInt8])] = []
    var position = 0
    var power: UInt8 = 15
    var level: UInt8 = 2
    var dpi: [UInt8] = [0,3,232]
    var mode: [UInt8] = [2,10,20]
    var fn: UInt8 = 0
    var light: [UInt8] = [1,13,61,3,0,2,6,0,6,0,60,0,0,0,0,0]
    var acceptWrites = true
    let kind: DeviceType
    lazy var session = MXSession(kind: kind) { [weak self] index, cmd, bytes in
        self?.sent.append((index,cmd,bytes))
        return true
    }
    init(_ kind: DeviceType) { self.kind = kind }

    // Compare the actual requests with fixed examples from the supported behavior.
    // The simulator below uses the app's own feature tags and lookup values.
    func checkRequests(_ expected: [[UInt8]], since start: Int, _ label: String) {
        let actual = sent.dropFirst(start).map { [$0.0, $0.1] + $0.2 }
        guard actual == expected else {
            print("FAIL: \(label) requests differ. Expected \(expected), got \(actual)")
            exit(1)
        }
    }

    func respond() {
        while position < sent.count {
            let (index, cmd, bytes) = sent[position]
            position += 1
            let f = MXFeature.allCases.first { $0.tag == cmd & 15 }!
            let function = cmd >> 4
            var data: [UInt8] = []
            if index == 0 {
                precondition(bytes == f.lookup)
                let unsupported = kind == .mouse ? f == .unified : f == .battery
                data = [unsupported ? 0 : f.tag + 20,0,3]
            } else {
                precondition(index == f.tag + 20)
                switch (f, function) {
                case (.host, 0): data = [3,0,0]
                case (.unified, 0): data = [15,2]
                case (.unified, 1): data = [power,level,0]
                case (.battery, 1): data = [4,0]
                case (.battery, 0): data = [100,0,0]
                case (.dpi, 1): data = [0,1,144,0xe0,50,15,160]
                case (.dpi, 2): data = dpi
                case (.dpi, 3): if acceptWrites { dpi = bytes }
                case (.shift, 0): data = mode
                case (.shift, 1): mode = bytes
                case (.fn, 0): data = [0,fn,0,1]
                case (.fn, 1): precondition(bytes[0] == 0); fn = bytes[1]
                case (.light, 0): data = light
                case (.light, 1):
                    precondition(bytes.count == 12 && bytes[2] == 0xff && bytes[3] == 2)
                    light[0] = bytes[0]
                    light.replaceSubrange(6..<14, with: bytes[4..<12])
                default: fatalError("unexpected command")
                }
            }
            data += Array(repeating: 0, count: 16-data.count)
            session.receive([0x11,0xff,index,cmd] + data)
        }
    }
}

@MainActor
func testDevices() {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let hardware = MXHardware(defaults: defaults)
    let silent = MXSession(kind: .mouse) { _,_,_ in false }
    hardware.attach(silent, id: "silent", model: "mx-master-3")
    precondition(!silent.status.busy && !hardware.diagnosticPassed)
    hardware.detach(silent)
    let mouse = SimulatedDevice(.mouse)
    let keys = SimulatedDevice(.keyboard)
    var warnings = 0
    hardware.onLow = { _ in warnings += 1 }
    hardware.attach(mouse.session, id: "m", model: "mx-master-3", serial: "A")
    hardware.attach(keys.session, id: "k", model: "mx-keys-s", serial: "K")
    mouse.session.receive([0x11,0xff,0,3])
    mouse.session.receive([0x11,0xff,0,7] + Array(repeating: 0, count: 16))
    precondition(mouse.sent.count == 1)
    mouse.respond()
    keys.respond()
    // Each row is the simulated index, command byte and transmitted parameters.
    mouse.checkRequests([
        [0,3,0x18,0x14], [0,1,0x10,0], [0,2,0x10,4], [0,6,0x22,1], [0,5,0x21,0x10],
        [23,3], [21,0x11], [21,1], [26,0x16], [26,0x26], [25,5]
    ], since: 0, "Mouse discovery")
    keys.checkRequests([
        [0,3,0x18,0x14], [0,2,0x10,4], [0,1,0x10,0], [0,7,0x40,0xa3], [0,4,0x19,0x82],
        [23,3], [22,2], [22,0x12], [27,7,0xff], [24,4]
    ], since: 0, "Keyboard discovery")
    precondition(warnings == 1 && keys.session.status.low && mouse.session.status.battery == "Full")
    precondition(mouse.session.status.speeds.count == 73)
    precondition(keys.session.status.speeds.isEmpty)
    let count = mouse.sent.count
    mouse.session.apply(.dpi(403))
    precondition(count == mouse.sent.count)
    let mouseWrites: [(MXChange, [[UInt8]])] = [
        (.dpi(1600), [[26,0x36,0,6,64], [26,0x26]]),
        (.wheel(2,255), [[25,0x15,2,255,0], [25,5]]),
        (.wheel(2,15), [[25,0x15,2,15,0], [25,5]])
    ]
    for (change, requests) in mouseWrites {
        let start = mouse.sent.count
        mouse.session.apply(change)
        mouse.respond()
        mouse.checkRequests(requests, since: start, "Mouse write and readback")
        precondition(change.matches(mouse.session.status) && !mouse.session.status.busy)
    }
    let mouseStatus = mouse.session.status
    guard mouseStatus.dpi == 1600, mouseStatus.mode == 2, mouseStatus.threshold == 15,
          !MXChange.dpi(800).matches(mouseStatus), !MXChange.wheel(1,15).matches(mouseStatus),
          !MXChange.wheel(2,16).matches(mouseStatus), MXChange.wheel(2,0).matches(mouseStatus) else {
        print("FAIL: mouse readback accepted the wrong DPI, wheel mode or threshold")
        exit(1)
    }
    mouse.acceptWrites = false
    mouse.session.apply(.dpi(800))
    mouse.respond()
    precondition(mouse.session.status.notice?.contains("unconfirmed") == true)
    precondition(keys.session.status.fn == true && keys.fn == 0)
    keys.session.apply(.fn(false))
    keys.respond()
    precondition(keys.session.status.fn == false && keys.fn == 1)
    let keyWrites: [(MXChange, [[UInt8]])] = [
        (.fn(true), [[27,0x17,0,0], [27,7,0xff]]),
        (.light(true,120), [[24,4], [24,0x14,1,13,0xff,2,24,0,6,0,60,0,0,0], [24,4]]),
        (.light(false,120), [[24,4], [24,0x14,0,13,0xff,2,24,0,6,0,60,0,0,0], [24,4]])
    ]
    for (change, requests) in keyWrites {
        let start = keys.sent.count
        keys.session.apply(change)
        keys.respond()
        keys.checkRequests(requests, since: start, "Keyboard write and readback")
        precondition(change.matches(keys.session.status))
    }
    let keyStatus = keys.session.status
    guard keyStatus.fn == true, keyStatus.light == [0,13,61,3,0,2,24,0,6,0,60,0,0,0,0,0],
          !MXChange.fn(false).matches(keyStatus), !MXChange.light(true,120).matches(keyStatus),
          !MXChange.light(false,125).matches(keyStatus) else {
        print("FAIL: keyboard readback accepted the wrong Fn setting, light state or timeout")
        exit(1)
    }
    precondition(keys.light[8..<14].elementsEqual([6,0,60,0,0,0]))
    keys.power = 50
    keys.level = 4
    keys.session.refresh()
    keys.respond()
    precondition(!keys.session.status.low && warnings == 1)
    precondition(MXStatus.dpiList([0,0xe0,10]).isEmpty)
    precondition(hardware.diagnosticPassed)
    let start = mouse.sent.count + keys.sent.count
    hardware.pollBattery()
    mouse.respond()
    keys.respond()
    precondition(mouse.sent.count + keys.sent.count == start + 2)
    hardware.controlsVisible = true
    hardware.windowVisible = { true }
    hardware.pollBattery()
    precondition(mouse.sent.last?.0 == 0 && keys.sent.last?.0 == 0)
    mouse.respond()
    keys.respond()
    hardware.controlsVisible = false
    mouse.session.pollBattery()
    let last = mouse.sent.last!
    mouse.position += 1
    mouse.session.receive([0x11,0xff,0xff,last.0,last.1,1] + Array(repeating: 0, count: 14))
    mouse.session.pollBattery()
    precondition(mouse.sent.last?.0 == 0)
    mouse.respond()
    func battery(_ state: UInt8) {
        mouse.session.receive([0x11,0xff,MXFeature.battery.tag + 20,0,0,0,state] + Array(repeating: 0, count: 13))
    }
    battery(3)
    precondition(mouse.session.status.batteryLabel.hasPrefix("Full") && !mouse.session.status.low)
    battery(4)
    precondition(mouse.session.status.batteryLabel.hasPrefix("Charging slowly") && !mouse.session.status.low)
    mouse.session.receive([0x11,0xff,MXFeature.battery.tag + 20,0,255,0,0] + Array(repeating: 0, count: 13))
    precondition(mouse.session.status.batteryLabel.hasPrefix("Charging slowly"))
    keys.session.receive([0x11,0xff,MXFeature.unified.tag + 20,0,24,255,0] + Array(repeating: 0, count: 13))
    precondition(keys.session.status.battery == "50%")
    keys.power = 24
    keys.level = 2
    keys.session.pollBattery()
    keys.respond()
    precondition(keys.session.status.low && warnings == 2)
    keys.light[1] = 0x95
    keys.light[8] = 42
    keys.session.apply(.light(false, 60))
    keys.respond()
    let command = keys.sent.last { $0.1 == 0x10 | MXFeature.light.tag }!.2
    precondition(command[1] == 0x8d && command[6] == 42)
    let pair = MXTarget(mouseID: "m", keyboardID: "k", mouse: 1, keyboard: 2)
    let alternate = MXTarget(mouseID: "m", keyboardID: "k", mouse: 2, keyboard: 1)
    var releases = 0
    hardware.onSwitch = { releases += 1 }
    defaults.set([1,2], forKey: "mxQuickSwitch")
    precondition(hardware.quickTarget == nil)
    hardware.saveTarget(pair)
    precondition(hardware.quickTarget == pair)
    let saved = defaults.data(forKey: "mxQuickSwitch")!
    // Keep both saved device identities valid so only the slot can reject the pair.
    let ids = try! JSONDecoder().decode(MXTarget.self, from: saved)
    let slots = [(Int.max, false), (Int.min, false), (-1, false), (3, false), (0, true), (1, true), (2, true)]
    for (slot, valid) in slots {
        for (m, k) in [(slot, 1), (1, slot)] {
            let target = MXTarget(mouseID: ids.mouseID, keyboardID: ids.keyboardID, mouse: m, keyboard: k)
            defaults.set(try! JSONEncoder().encode(target), forKey: "mxQuickSwitch")
            let expected = valid ? MXTarget(mouseID: "m", keyboardID: "k", mouse: m, keyboard: k) : nil
            guard hardware.quickTarget == expected else {
                print("FAIL: wrong menu target for switch slots \(m), \(k)")
                exit(1)
            }
        }
    }
    defaults.set(saved, forKey: "mxQuickSwitch")
    let stable = MXHardware(defaults: defaults)
    let stableMouse = SimulatedDevice(.mouse), stableKeys = SimulatedDevice(.keyboard)
    stable.attach(stableMouse.session, id: "mouse", model: "mx-master-3", serial: "A")
    stable.attach(stableKeys.session, id: "keys", model: "mx-keys-s", serial: "K")
    stableMouse.respond()
    stableKeys.respond()
    precondition(stable.quickTarget == MXTarget(mouseID: "mouse", keyboardID: "keys", mouse: 1, keyboard: 2))
    mouse.session.apply(.dpi(800))
    precondition(!hardware.ready(alternate))
    hardware.saveTarget(alternate)
    precondition(hardware.quickTarget == pair && hardware.switchNotice.contains("Could not save"))
    hardware.switchBoth(pair)
    precondition(releases == 0)
    mouse.respond()
    let second = SimulatedDevice(.mouse)
    hardware.attach(second.session, id: "m2", model: "mx-master-3", serial: "B")
    second.respond()
    let sent = mouse.sent.count
    hardware.apply(.dpi(1600), id: "m2")
    second.respond()
    precondition(second.session.status.dpi == 1600 && mouse.sent.count == sent)
    hardware.detach(second.session)
    precondition(hardware.states["m"] != nil && hardware.states["m2"] == nil)
    hardware.switchBoth(MXTarget(mouseID: "m", keyboardID: "k", mouse: 0, keyboard: 1))
    precondition(sent == mouse.sent.count && releases == 0)
    hardware.switchBoth(pair)
    precondition(releases == 1 && mouse.sent.last?.2 == [1] && keys.sent.last?.2 == [2])
    let duplicate = SimulatedDevice(.mouse)
    hardware.attach(duplicate.session, id: "m3", model: "mx-master-3", serial: "A")
    duplicate.respond()
    precondition(hardware.quickTarget == nil)
    hardware.saveTarget(pair)
    precondition(!hardware.hasSavedTarget && hardware.quickTarget == nil)
    hardware.detach(mouse.session)
    precondition(hardware.quickTarget == nil && hardware.states["m3"] != nil)
    hardware.detach(keys.session)
    hardware.switchBoth(pair)
    precondition(releases == 1 && hardware.quickTarget == nil && hardware.states["k"] == nil)
    let reconnect = SimulatedDevice(.keyboard)
    hardware.attach(reconnect.session, id: "k2", model: "mx-keys-s", serial: "K")
    reconnect.respond()
    precondition(reconnect.session.status.low && warnings == 2, "Repeated warning on reconnect")
    let twin = SimulatedDevice(.keyboard)
    hardware.attach(twin.session, id: "k3", model: "mx-keys-s", serial: "K")
    twin.respond()
    reconnect.session.pollBattery()
    reconnect.respond()
    precondition(warnings == 3)
    hardware.detach(twin.session)
    reconnect.session.pollBattery()
    reconnect.respond()
    precondition(warnings == 3)
    // A user follows the prompt to save again after disconnecting one twin.
    let chosen = MXTarget(mouseID: "m3", keyboardID: "k2", mouse: 1, keyboard: 2)
    hardware.saveTarget(chosen)
    precondition(hardware.quickTarget == chosen && hardware.ready(chosen))
    hardware.detach(reconnect.session)
    let other = SimulatedDevice(.keyboard)
    hardware.attach(other.session, id: "k4", model: "mx-keys-s", serial: "K")
    other.respond()
    guard hardware.quickTarget == nil else {
        print("FAIL: quick switch followed a shared serial to another keyboard")
        exit(1)
    }
    // Even an older saved pair cannot revive a serial known to be shared.
    defaults.set(saved, forKey: "mxQuickSwitch")
    let reopened = MXHardware(defaults: defaults)
    let nextMouse = SimulatedDevice(.mouse), nextKeys = SimulatedDevice(.keyboard)
    reopened.attach(nextMouse.session, id: "m5", model: "mx-master-3", serial: "A")
    reopened.attach(nextKeys.session, id: "k5", model: "mx-keys-s", serial: "K")
    nextMouse.respond()
    nextKeys.respond()
    precondition(!reopened.hasSavedTarget && reopened.quickTarget == nil)
    let next = MXTarget(mouseID: "m5", keyboardID: "k5", mouse: 1, keyboard: 2)
    reopened.saveTarget(next)
    precondition(reopened.quickTarget == next)
    let returningTwin = SimulatedDevice(.mouse)
    reopened.attach(returningTwin.session, id: "returning", model: "mx-master-3", serial: "A")
    returningTwin.respond()
    precondition(!reopened.hasSavedTarget && reopened.quickTarget == nil)
    reopened.detach(returningTwin.session)
    reopened.saveTarget(next)
    precondition(reopened.quickTarget == next)
    reopened.detach(nextMouse.session)
    let otherMouse = SimulatedDevice(.mouse)
    reopened.attach(otherMouse.session, id: "m6", model: "mx-master-3", serial: "A")
    otherMouse.respond()
    precondition(reopened.quickTarget == nil)
    print("Shared serials, saved switches and stable reconnects passed.")
    print("Device discovery, battery warnings, DPI, SmartShift, Fn, backlight, readback and separate host slots passed.")
}

testEvents()
testProfiles()
MainActor.assumeIsolated { testDevices() }
