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
    precondition(pairing.shouldSwallow(button: 2, pressed: true, at: 1) { true })
    precondition(!pairing.shouldSwallow(button: 4, pressed: true, at: 1) { false })
    precondition(pairing.shouldSwallow(button: 2, pressed: false, at: 2) { false })
    precondition(!pairing.shouldSwallow(button: 4, pressed: false, at: 2) { true })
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
                case (.unified, 0): data = [4,2]
                case (.unified, 1): data = [power,2,0]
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
    let hardware = MXHardware()
    let mouse = SimulatedDevice(.mouse)
    let keys = SimulatedDevice(.keyboard)
    var warnings = 0
    hardware.onLow = { _ in warnings += 1 }
    hardware.attach(mouse.session, id: "mx-master-3")
    hardware.attach(keys.session, id: "mx-keys-s")
    mouse.session.receive([0x11,0xff,0,3])
    mouse.session.receive([0x11,0xff,0,7] + Array(repeating: 0, count: 16))
    precondition(mouse.sent.count == 1)
    mouse.respond()
    keys.respond()
    precondition(warnings == 1 && keys.session.status.low && mouse.session.status.battery == "Full")
    precondition(mouse.session.status.speeds.count == 73)
    precondition(keys.session.status.speeds.isEmpty)
    let count = mouse.sent.count
    mouse.session.apply(.dpi(403))
    precondition(count == mouse.sent.count)
    for change in [MXChange.dpi(1600), .wheel(2,255), .wheel(2,15)] {
        mouse.session.apply(change)
        mouse.respond()
        precondition(change.matches(mouse.session.status) && !mouse.session.status.busy)
    }
    mouse.acceptWrites = false
    mouse.session.apply(.dpi(800))
    mouse.respond()
    precondition(mouse.session.status.notice?.contains("unconfirmed") == true)
    precondition(keys.session.status.fn == true && keys.fn == 0)
    keys.session.apply(.fn(false))
    keys.respond()
    precondition(keys.session.status.fn == false && keys.fn == 1)
    for change in [MXChange.fn(true), .light(true, 120), .light(false, 120)] {
        keys.session.apply(change)
        keys.respond()
        precondition(change.matches(keys.session.status))
    }
    precondition(keys.light[8..<14].elementsEqual([6,0,60,0,0,0]))
    keys.power = 50
    keys.session.refresh()
    keys.respond()
    precondition(!keys.session.status.low && warnings == 1)
    precondition(MXStatus.dpiList([0,0xe0,10]).isEmpty)
    let sent = mouse.sent.count
    hardware.switchBoth(mouse: 0, keyboard: 1)
    precondition(sent == mouse.sent.count)
    hardware.switchBoth(mouse: 1, keyboard: 2)
    precondition(mouse.sent.last?.2 == [1] && keys.sent.last?.2 == [2])
    hardware.detach(keys.session, id: "mx-keys-s")
    precondition(hardware.states["mx-keys-s"] == nil)
    print("Device discovery, battery warnings, DPI, SmartShift, Fn, backlight, readback and separate host slots passed.")
}

testEvents()
testProfiles()
MainActor.assumeIsolated { testDevices() }
