import Foundation
import Combine

enum MXFeature: UInt16, CaseIterable {
    case battery = 0x1000, unified = 0x1004, host = 0x1814, light = 0x1982
    case shift = 0x2110, dpi = 0x2201, fn = 0x40a3

    // Distinct software IDs also disambiguate delayed replies to root lookups.
    // 0xA belongs to the gesture-button channel.
    var tag: UInt8 { UInt8(Self.allCases.firstIndex(of: self)! + 1) }
    var lookup: [UInt8] { [UInt8(rawValue >> 8), UInt8(truncatingIfNeeded: rawValue)] }
}

struct MXStatus: Equatable {
    var battery: String?
    var low = false
    var sampled: Date?
    var dpi: Int?
    var speeds: [Int] = []
    var mode: UInt8?
    var threshold: UInt8?
    var fn: Bool?
    var light: [UInt8]?
    var host: UInt8?
    var count: UInt8 = 0
    var notice: String?
    var busy = false

    var batteryLabel: String {
        guard let battery, let sampled else { return "Battery unavailable" }
        return Date().timeIntervalSince(sampled) > 660 ? "\(battery) (last known)" : battery
    }

    var targets: [Int] {
        guard let host, count > 1 else { return [] }
        return (0..<Int(count)).filter { $0 != Int(host) }
    }

    static func dpiList(_ bytes: [UInt8]) -> [Int] {
        guard bytes.first == 0 else { return [] }
        var values = [Int]()
        var step: Int?
        for i in stride(from: 1, to: bytes.count - 1, by: 2) {
            let n = Int(bytes[i]) * 256 + Int(bytes[i+1])
            if n == 0 { break }
            if n >= 0xe000 {
                guard !values.isEmpty, step == nil, n > 0xe000 else { return [] }
                step = n - 0xe000
            } else if let increment = step, let start = values.last {
                guard start < n, (n-start) % increment == 0, (n-start)/increment <= 1000 else { return [] }
                values += stride(from: start + increment, through: n, by: increment)
                step = nil
            } else {
                values.append(n)
            }
        }
        return step == nil ? Set(values).sorted() : []
    }

    static func lightCommand(from current: [UInt8], enabled: Bool, seconds: Int) -> [UInt8]? {
        guard current.count >= 14, (5...7200).contains(seconds), seconds % 5 == 0 else { return nil }
        // Read and write layouts differ. Preserve manual level, other timers and option bits.
        let units = seconds / 5
        var output: [UInt8] = [enabled ? 1 : 0, current[1], 0xff, current[5],
                               UInt8(truncatingIfNeeded: units), UInt8(units >> 8)]
        output += current[8..<14]
        return output
    }
}

enum MXChange: Equatable {
    case dpi(Int), wheel(UInt8, UInt8), fn(Bool), light(Bool, Int)

    func matches(_ s: MXStatus) -> Bool {
        switch self {
        case .dpi(let value): return s.dpi == value
        case .wheel(let mode, let threshold):
            return s.mode == mode && (threshold == 0 || s.threshold == threshold)
        case .fn(let on): return s.fn == on
        case .light(let on, let seconds):
            guard let p = s.light else { return false }
            return (p[0] & 1 == 1) == on && (Int(p[6]) + 256 * Int(p[7])) * 5 == seconds
        }
    }
}

/// One in-flight settings request per Bluetooth device. No blocking waits.
/// Gesture notifications are independent and always have priority.
@MainActor
final class MXSession {
    typealias Send = (UInt8, UInt8, [UInt8]) -> Bool
    private struct Request {
        let feature: MXFeature
        let function: UInt8
        let params: [UInt8]
        let discovery: Bool
        let completion: ([UInt8]?) -> Void
    }
    let kind: DeviceType
    private let send: Send
    private var indices = [MXFeature: UInt8]()
    private var versions = [MXFeature: UInt8]()
    private var pending = [Request]()
    private var current: Request?
    private var timer: DispatchWorkItem?
    private var sequence = 0
    private var percentage = false
    private(set) var status = MXStatus()
    var changed: ((MXStatus) -> Void)?

    init(kind: DeviceType, send: @escaping Send) {
        self.kind = kind
        self.send = send
    }

    func refresh() {
        guard current == nil, pending.isEmpty, !status.busy else { return }
        status.notice = nil
        status.busy = true
        changed?(status)
        indices.removeAll()
        versions.removeAll()
        status.host = nil
        status.count = 0
        status.dpi = nil
        status.speeds = []
        status.mode = nil
        status.threshold = nil
        status.light = nil
        status.fn = nil
        let features: [MXFeature] = kind == .mouse ? [.host, .battery, .unified, .dpi, .shift] :
            [.host, .unified, .battery, .fn, .light]
        for feature in features {
            request(feature, 0, feature.lookup, discovery: true) { [weak self] p in
                guard let self, let p, p[0] > 0, p[0] < 0xff else { return }
                self.indices[feature] = p[0]
                self.versions[feature] = p[2]
            }
        }
        // Read only after discovery. A feature index is local to this connection.
        afterDiscovery = { [weak self] in
            guard let self else { return }
            for f in features where self.indices[f] != nil {
                if f == .battery && self.indices[.unified] != nil { continue }
                if f == .battery || f == .unified {
                    self.request(f, f == .battery ? 1 : 0) { [weak self] p in
                        guard let p else { return }
                        self?.percentage = p[1] & 2 != 0 && (f == .unified || p[0] >= 10)
                    }
                }
                if f == .dpi {
                    self.request(f, 1) { [weak self] p in self?.status.speeds = p.map(MXStatus.dpiList) ?? [] }
                }
                self.read(f)
            }
        }
        pump()
    }

    private var afterDiscovery: (() -> Void)?

    private func request(_ f: MXFeature, _ fn: UInt8, _ bytes: [UInt8] = [], discovery: Bool = false,
                         completion: @escaping ([UInt8]?) -> Void) {
        pending.append(Request(feature: f, function: fn, params: bytes, discovery: discovery, completion: completion))
    }

    private func pump() {
        guard current == nil else { return }
        if pending.isEmpty, let finish = afterDiscovery {
            afterDiscovery = nil
            finish()
        }
        guard !pending.isEmpty else {
            if status.busy {
                status.busy = false
                if indices.isEmpty { status.notice = "No device reply. Check Bluetooth and refresh." }
                changed?(status)
            }
            return
        }
        let r = pending.removeFirst()
        current = r
        sequence += 1
        let id = sequence
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.sequence == id else { return }
            self.finish(nil)
        }
        timer = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: timeout)
        let index = r.discovery ? 0 : indices[r.feature]
        guard let index, send(index, r.function << 4 | r.feature.tag, r.params) else {
            finish(nil)
            return
        }
    }

    private func finish(_ bytes: [UInt8]?) {
        guard let request = current else { return }
        timer?.cancel()
        timer = nil
        current = nil
        request.completion(bytes)
        pump()
    }

    func receive(_ report: [UInt8]) {
        guard report.count == 20, report[0] == 0x11, report[1] == 0xff else { return }
        if report[3] == 0, let f = indices.first(where: { $0.value == report[2] })?.key {
            if f == .battery || f == .unified { decode(f, Array(report.dropFirst(4))) }
            return
        }
        guard let r = current, let index = r.discovery ? 0 : indices[r.feature] else { return }
        let command = r.function << 4 | r.feature.tag
        if report[2] == 0xff, report[3] == index, report[4] == command {
            finish(nil)
        } else if report[2] == index, report[3] == command {
            finish(Array(report.dropFirst(4)))
        }
    }

    private func read(_ f: MXFeature, verify: MXChange? = nil) {
        let fn: UInt8 = f == .dpi ? 2 : f == .unified ? 1 : 0
        request(f, fn, f == .fn ? [0xff] : []) { [weak self] p in
            guard let self else { return }
            let valid = p.map { self.decode(f, $0) } ?? false
            if let verify {
                self.status.busy = false
                self.status.notice = valid && verify.matches(self.status) ? "Confirmed by device" : "Change unconfirmed. Refresh and retry."
                self.changed?(self.status)
            }
        }
    }

    @discardableResult
    private func decode(_ f: MXFeature, _ p: [UInt8]) -> Bool {
        switch f {
        case .host:
            guard (1...3).contains(p[0]), p[1] < p[0] else { return false }
            status.count = p[0]
            status.host = p[1]
        case .dpi:
            guard p[0] == 0 else { return false }
            status.dpi = Int(p[1]) * 256 + Int(p[2])
        case .shift:
            guard [1,2].contains(p[0]) else { return false }
            status.mode = p[0]
            status.threshold = p[1]
        case .fn:
            guard p[1] < 2, p[0] == 0xff || p[0] == status.host else { return false }
            // The wire bit means media keys first. The UI shows F-keys first.
            status.fn = p[1] == 0
        case .light:
            guard (versions[f] ?? 0) >= 3, p[0] <= 1, p[5] <= 7 else { return false }
            status.light = p
        case .battery, .unified:
            let charging = (1...3).contains(p[2])
            let label: String
            if percentage {
                guard p[0] <= 100 else { return false }
                label = "\(p[0])%"
                status.low = p[0] <= 20 && !charging
            } else {
                let level = f == .unified ? Int(p[1]) : (p[0] <= 10 ? 1 : p[0] <= 25 ? 2 : p[0] < 90 ? 4 : 8)
                guard let text = [1:"Critical", 2:"Low", 4:"Good", 8:"Full"][level] else { return false }
                label = text
                status.low = level <= 2 && !charging
            }
            status.battery = label + (charging ? " • External power" : "")
            status.sampled = Date()
        }
        changed?(status)
        return true
    }

    func apply(_ change: MXChange) {
        guard !status.busy, current == nil, pending.isEmpty else {
            status.notice = "Device busy. Retry when the refresh finishes."
            changed?(status)
            return
        }
        let f: MXFeature
        let bytes: [UInt8]
        switch change {
        case .dpi(let value):
            guard status.speeds.contains(value) else { return }
            f = .dpi
            bytes = [0, UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
        case .wheel(let mode, let threshold):
            guard status.mode != nil, [1,2].contains(mode) else { return }
            f = .shift
            bytes = [mode, threshold, 0]
        case .fn(let enabled):
            guard status.fn != nil, let slot = status.host else { return }
            f = .fn
            bytes = [slot, enabled ? 0 : 1]
        case .light(let enabled, let seconds):
            guard let current = status.light,
                  let args = MXStatus.lightCommand(from: current, enabled: enabled, seconds: seconds) else { return }
            f = .light
            bytes = args
        }
        guard indices[f] != nil else { return }
        status.busy = true
        status.notice = "Waiting for device…"
        changed?(status)
        request(f, f == .dpi ? 3 : 1, bytes) { [weak self] _ in self?.read(f, verify: change) }
        pump()
    }

    func canSwitch(_ target: Int) -> Bool {
        current == nil && pending.isEmpty && indices[.host] != nil && status.targets.contains(target)
    }

    func switchHost(_ target: Int) -> Bool {
        guard canSwitch(target), let index = indices[.host] else { return false }
        return send(index, 0x10 | MXFeature.host.tag, [UInt8(target)])
    }
}

@MainActor
final class MXHardware: ObservableObject {
    @Published private(set) var states: [String: MXStatus] = [:]
    @Published var switchNotice = ""
    var onChange: (() -> Void)?
    var onLow: ((String) -> Void)?
    private var sessions = [String: MXSession]()
    private var warned = Set<String>()

    func attach(_ session: MXSession, id: String) {
        sessions[id] = session
        session.changed = { [weak self, weak session] status in
            guard let self, self.sessions[id] === session else { return }
            self.states[id] = status
            if status.low {
                if self.warned.insert(id).inserted { self.onLow?(id) }
            } else if status.sampled != nil { self.warned.remove(id) }
            self.onChange?()
        }
        session.refresh()
    }

    func detach(_ session: MXSession, id: String) {
        guard sessions[id] === session else { return }
        sessions[id] = nil
        states[id] = nil
        onChange?()
    }

    func refresh() { sessions.values.forEach { $0.refresh() } }
    func apply(_ change: MXChange, id: String) { sessions[id]?.apply(change) }

    var quickTarget: (mouse: Int, keyboard: Int)? {
        guard let pair = UserDefaults.standard.array(forKey: "mxQuickSwitch") as? [Int], pair.count == 2,
              (0...2).contains(pair[0]), (0...2).contains(pair[1]) else { return nil }
        return (pair[0], pair[1])
    }

    func saveTarget(mouse: Int, keyboard: Int) {
        guard sessions["mx-master-3"]?.canSwitch(mouse) == true,
              sessions["mx-keys-s"]?.canSwitch(keyboard) == true else { return }
        UserDefaults.standard.set([mouse,keyboard], forKey: "mxQuickSwitch")
        switchNotice = "Quick switch added to the menu bar menu."
        onChange?()
    }

    func clearTarget() {
        UserDefaults.standard.removeObject(forKey: "mxQuickSwitch")
        switchNotice = ""
        onChange?()
    }

    func switchBoth(mouse: Int, keyboard: Int) {
        guard let m = sessions["mx-master-3"], let k = sessions["mx-keys-s"],
              m.canSwitch(mouse), k.canSwitch(keyboard) else {
            switchNotice = "Check that both devices are connected and ready."
            return
        }
        guard m.switchHost(mouse) else { switchNotice = "Mouse request failed. Keyboard stayed here."; return }
        switchNotice = k.switchHost(keyboard)
            ? "Requests sent. Use the physical buttons to return."
            : "Keyboard request failed. Use the mouse’s physical button to return."
    }
}
