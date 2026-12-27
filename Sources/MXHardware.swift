import Foundation
import CryptoKit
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
    var hasReading = false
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
        // Mode 2 is entered only by the keyboard's brightness keys.
        let options = current[1] & 0x18 == 0x10 ? (current[1] & ~0x18) | 0x08 : current[1]
        var output: [UInt8] = [enabled ? 1 : 0, options, 0xff, current[5],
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
    private var batteryReadFailed = false
    private(set) var status = MXStatus()
    var changed: ((MXStatus) -> Void)?

    init(kind: DeviceType, send: @escaping Send) {
        self.kind = kind
        self.send = send
    }

    func pollBattery() {
        guard current == nil, pending.isEmpty, !status.busy else { return }
        let feature: MXFeature = indices[.unified] == nil ? .battery : .unified
        guard !batteryReadFailed, indices[feature] != nil, status.sampled != nil else { refresh(); return }
        status.busy = true
        changed?(status)
        read(feature)
        pump()
    }

    func refresh() {
        guard current == nil, pending.isEmpty, !status.busy else { return }
        status.notice = nil
        status.hasReading = false
        percentage = false
        status.busy = true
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
        changed?(status)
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
                if !status.hasReading { status.notice = "No device reply. Check Bluetooth and refresh." }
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
            if valid { self.status.hasReading = true }
            if f == .battery || f == .unified { self.batteryReadFailed = !valid }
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
            let charge = p[2]
            guard charge <= 7 else { return false }
            if f == .unified && ![1, 2, 4, 8].contains(p[1]) { return false }
            if f == .battery && charge == 0 && p[0] > 100 { return false }
            let charging = (1...4).contains(charge)
            let label: String
            var low = false
            if charge >= 5 {
                label = "Battery error"
            } else if charge == 3 {
                label = "Full"
            } else if f == .battery && charging {
                // Legacy devices report zero instead of a measurement on power.
                label = charge == 4 ? "Charging slowly" : "Charging"
            } else if percentage {
                guard p[0] <= 100 else { return false }
                label = "\(p[0])%"
                low = p[0] <= 20 || (f == .unified && (p[1] == 1 || p[1] == 2))
            } else {
                let level = f == .unified ? Int(p[1]) : (p[0] <= 10 ? 1 : p[0] <= 25 ? 2 : p[0] < 90 ? 4 : 8)
                guard let text = [1:"Critical", 2:"Low", 4:"Good", 8:"Full"][level] else { return false }
                label = text
                low = level <= 2
            }
            status.low = low && !charging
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
            guard let previous = status.light, indices[.light] != nil else { return }
            beginWrite()
            request(.light, 0) { [weak self] reply in
                guard let self else { return }
                guard let p = reply, self.decode(.light, p) else {
                    self.status.notice = "Could not read the current backlight. Refresh and retry."
                    return
                }
                let toggling = enabled != (previous[0] == 1)
                let timeout = (Int(p[6]) + 256 * Int(p[7])) * 5
                let desiredSeconds = toggling && timeout != 0 ? timeout : seconds
                let power = toggling ? enabled : p[0] == 1
                guard let bytes = MXStatus.lightCommand(from: p, enabled: power, seconds: desiredSeconds) else {
                    self.status.notice = "Unsupported backlight timeout."
                    return
                }
                self.write(.light, bytes, verify: .light(power, desiredSeconds))
            }
            pump()
            return
        }
        guard indices[f] != nil else { return }
        beginWrite()
        write(f, bytes, verify: change)
        pump()
    }

    private func beginWrite() {
        status.busy = true
        status.notice = "Waiting for device…"
        changed?(status)
    }

    private func write(_ f: MXFeature, _ bytes: [UInt8], verify change: MXChange) {
        request(f, f == .dpi ? 3 : 1, bytes) { [weak self] _ in self?.read(f, verify: change) }
    }

    func canSwitch(_ target: Int) -> Bool {
        !status.busy && current == nil && pending.isEmpty && indices[.host] != nil && status.targets.contains(target)
    }

    func switchHost(_ target: Int) -> Bool {
        guard canSwitch(target), let index = indices[.host] else { return false }
        return send(index, 0x10 | MXFeature.host.tag, [UInt8(target)])
    }
}

struct MXTarget: Codable, Equatable {
    let mouseID: String
    let keyboardID: String
    let mouse: Int
    let keyboard: Int
}

@MainActor
final class MXHardware: ObservableObject {
    @Published private(set) var states: [String: MXStatus] = [:]
    @Published var switchNotice = ""
    var onChange: (() -> Void)?
    var onLow: ((String) -> Void)?
    var onSwitch: (() -> Void)?
    var controlsVisible = false
    var windowVisible: () -> Bool = { false }
    private var sessions = [String: MXSession]()
    private var models = [String: String]()
    private var identities = [String: String]()
    private var warned = Set<String>()
    private let ambiguousKey = "mxAmbiguousSerials"
    private var ambiguousSerials = Set<String>()
    private var sharedFingerprints: Set<Data>
    private let defaults: UserDefaults
    private let targetKey = "mxQuickSwitch"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sharedFingerprints = Set(defaults.array(forKey: ambiguousKey) as? [Data] ?? [])
    }

    func ids(for model: String) -> [String] {
        models.keys.filter { models[$0] == model }.sorted()
    }

    func name(_ id: String) -> String {
        guard let model = models[id], let known = KnownDevice.all.first(where: { $0.id == model }) else { return id }
        return ids(for: model).count == 1 ? known.model : "\(known.model) · \(id.suffix(6))"
    }

    var diagnosticPassed: Bool {
        !states.isEmpty && states.values.allSatisfy { !$0.busy && $0.hasReading }
    }

    // Bindings are shared by model. Every hardware action addresses one connection.
    func attach(_ session: MXSession, id: String, model: String, serial: String? = nil) {
        sessions[id] = session
        models[id] = model
        let identity = serial.flatMap { $0.isEmpty ? nil : model + ":" + $0 } ?? id
        identities[id] = identity
        // Remember only a fingerprint for future connections with this shared serial.
        if identity != id {
            let fingerprint = Data(SHA256.hash(data: Data(identity.utf8)))
            if hasTwin(id, identity),
               sharedFingerprints.insert(fingerprint).inserted {
                defaults.set(Array(sharedFingerprints), forKey: ambiguousKey)
            }
            if sharedFingerprints.contains(fingerprint) { ambiguousSerials.insert(identity) }
        }
        if ambiguousSerials.contains(identity) {
            if warned.remove(identity) != nil {
                for (other, value) in identities where value == identity && other != id {
                    warned.insert(other)
                }
            }
            if let saved = savedTarget, [saved.mouseID, saved.keyboardID].contains(where: {
                $0 == identity || identities[$0] == identity
            }) {
                defaults.removeObject(forKey: targetKey)
                switchNotice = "Two devices share an identifier. Save the switch again after disconnecting one."
            }
        }
        session.changed = { [weak self, weak session] status in
            guard let self, self.sessions[id] === session else { return }
            self.states[id] = status
            guard let warningKey = self.connectionIdentity(id) else { return }
            if status.low {
                if self.warned.insert(warningKey).inserted { self.onLow?(id) }
            } else if status.sampled != nil { self.warned.remove(warningKey) }
            self.onChange?()
        }
        session.refresh()
    }

    func detach(_ session: MXSession) {
        guard let id = sessions.first(where: { $0.value === session })?.key else { return }
        sessions[id] = nil
        models[id] = nil
        identities[id] = nil
        warned.remove(id)
        states[id] = nil
        onChange?()
    }

    func refresh() { sessions.values.forEach { $0.refresh() } }
    func pollBattery() {
        if controlsVisible && windowVisible() { refresh() }
        else { sessions.values.forEach { $0.pollBattery() } }
    }
    func apply(_ change: MXChange, id: String) { sessions[id]?.apply(change) }

    var hasSavedTarget: Bool { defaults.object(forKey: targetKey) != nil }

    // A serial known to be shared stays unsafe after a restart. Like a device
    // without a serial, the chosen twin is addressable only for this connection.
    private func connectionIdentity(_ id: String) -> String? {
        guard let identity = identities[id] else { return nil }
        return ambiguousSerials.contains(identity) ? id : identity
    }

    private func hasTwin(_ id: String, _ identity: String) -> Bool {
        identities.contains { $0.key != id && $0.value == identity }
    }

    private func connection(_ identity: String) -> String? {
        guard let id = identities.keys.first(where: { connectionIdentity($0) == identity }),
              let serial = identities[id], !hasTwin(id, serial) else { return nil }
        return id
    }

    private var savedTarget: MXTarget? {
        guard let data = defaults.data(forKey: targetKey) else { return nil }
        return try? JSONDecoder().decode(MXTarget.self, from: data)
    }

    var quickTarget: MXTarget? {
        guard let pair = savedTarget,
              (0...2).contains(pair.mouse), (0...2).contains(pair.keyboard),
              let m = connection(pair.mouseID), let k = connection(pair.keyboardID) else { return nil }
        return MXTarget(mouseID: m, keyboardID: k, mouse: pair.mouse, keyboard: pair.keyboard)
    }

    func ready(_ pair: MXTarget) -> Bool {
        sessions[pair.mouseID]?.kind == .mouse && sessions[pair.keyboardID]?.kind == .keyboard &&
            sessions[pair.mouseID]?.canSwitch(pair.mouse) == true &&
            sessions[pair.keyboardID]?.canSwitch(pair.keyboard) == true
    }

    func saveTarget(_ pair: MXTarget) {
        guard ready(pair), let m = connectionIdentity(pair.mouseID), let k = connectionIdentity(pair.keyboardID),
              connection(m) == pair.mouseID, connection(k) == pair.keyboardID,
              let data = try? JSONEncoder().encode(MXTarget(mouseID: m, keyboardID: k,
                                                           mouse: pair.mouse, keyboard: pair.keyboard)) else {
            switchNotice = "Could not save. Check that both devices are ready and identifiable."
            return
        }
        defaults.set(data, forKey: targetKey)
        switchNotice = "Quick switch added to the menu bar menu."
        onChange?()
    }

    func clearTarget() {
        defaults.removeObject(forKey: targetKey)
        switchNotice = ""
        onChange?()
    }

    func switchBoth(_ pair: MXTarget) {
        guard ready(pair), let m = sessions[pair.mouseID], let k = sessions[pair.keyboardID] else {
            switchNotice = "Check that both devices are connected and ready."
            return
        }
        guard m.switchHost(pair.mouse) else { switchNotice = "Mouse request failed. Keyboard stayed here."; return }
        onSwitch?()
        switchNotice = k.switchHost(pair.keyboard)
            ? "Requests sent. Use the physical buttons to return."
            : "Keyboard request failed. Use the mouse’s physical button to return."
    }
}
