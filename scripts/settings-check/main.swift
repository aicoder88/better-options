// Checks the settings file can be read and written back without a single byte
// changing, so the file the 0.2 build left behind keeps working.
//
// Run it with: ./scripts/check-settings.sh
//
// Only fixture data is used. No live settings are read or written.

import Foundation

/// The exact text the 0.2 build left in
/// `~/Library/Application Support/BetterOptions/settings.json` on 2026-03-25.
/// Kept here so the check still runs on a Mac that does not have that file.
/// `wisprPTT` names a dictation app this build no longer talks to, and it has to
/// survive a read and write untouched.
let recoveredSettingsJSON = """
{
  "bindings" : [
    {
      "action" : "volumeUp",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "thumbWheelLeft" : {

        }
      }
    },
    {
      "action" : "volumeDown",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "thumbWheelRight" : {

        }
      }
    },
    {
      "action" : "wisprPTT",
      "deviceID" : "mx-master-3",
      "trigger" : {
        "sideButton" : {

        }
      }
    }
  ],
  "enabled" : true,
  "version" : 1
}
"""

var failures: [String] = []

func expect(_ passed: Bool, _ what: String) {
    if passed {
        print("  ok   \(what)")
    } else {
        print("  FAIL \(what)")
        failures.append(what)
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ wanted: T, _ what: String) {
    if actual == wanted {
        print("  ok   \(what)")
    } else {
        print("  FAIL \(what) — got \(actual), wanted \(wanted)")
        failures.append(what)
    }
}

let temporaryRoot = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? FileManager.default.temporaryDirectory
let scratch = temporaryRoot
    .appendingPathComponent("better-options-settings-check-" + UUID().uuidString, isDirectory: true)
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }

var copyCount = 0
func workingCopy(of data: Data?) throws -> URL {
    copyCount += 1
    let url = scratch.appendingPathComponent("copy-\(copyCount)", isDirectory: true)
        .appendingPathComponent("settings.json")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let data {
        try data.write(to: url)
    }
    return url
}

/// Reads a settings file, writes it straight back, and expects the same bytes.
func checkRoundTripKeepsEveryByte(of original: Data, _ what: String) throws {
    let copy = try workingCopy(of: original)
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "\(what): the file loads")
    try store.save()

    let rewritten = try Data(contentsOf: copy)
    if rewritten == original {
        print("  ok   \(what): saving changed nothing (\(original.count) bytes)")
    } else {
        print("  FAIL \(what): saving changed the file")
        failures.append(what)
    }
}

if CommandLine.arguments.dropFirst().first == "--mismatch-probe" {
    // Whitespace changes on save. The marker must never appear in either output stream.
    let compact = #"{"bindings":[{"deviceID":"test","trigger":{"newKey":{}},"action":"SYNTHETIC_PRIVACY_MARKER"}],"enabled":true,"version":1}"#
    try checkRoundTripKeepsEveryByte(of: Data(compact.utf8), "synthetic mismatch")
    try FileManager.default.removeItem(at: scratch)
    exit(failures.isEmpty ? 0 : 1)
}

print("Settings round trip")
try checkRoundTripKeepsEveryByte(of: Data(recoveredSettingsJSON.utf8), "recovered 0.2 file")

print("Reading the saved bindings")
do {
    let copy = try workingCopy(of: Data(recoveredSettingsJSON.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "loads")
    expect(store.isEnabled, "remapping is on")
    expectEqual(store.settings.version, 1, "version is 1")
    expectEqual(store.settings.bindings.count, 3, "three bindings")
    expectEqual(store.action(for: .thumbWheelLeft, deviceID: "mx-master-3"), .volumeUp, "wheel left turns volume up")
    expectEqual(store.action(for: .thumbWheelRight, deviceID: "mx-master-3"), .volumeDown, "wheel right turns volume down")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3").rawValue, "wisprPTT", "the side button keeps its old name")
    expectEqual(store.action(for: .sideButton, deviceID: "another-mouse"), .passThrough, "another mouse is left alone")
}

// Read straight out of the 0.2 app. If any of these spellings drift, a setup
// saved by 0.2 quietly stops working on the key it was saved for.
print("The names 0.2 wrote into the file")
do {
    expectEqual(Action.passThrough.rawValue, "passthrough", "Default (Pass Through)")
    expectEqual(Action.volumeUp.rawValue, "volumeUp", "Volume Up")
    expectEqual(Action.volumeDown.rawValue, "volumeDown", "Volume Down")
    expectEqual(Action.toggleMute.rawValue, "volumeMute", "Toggle Mute")
    expectEqual(Action.brightnessUp.rawValue, "brightnessUp", "Brightness Up")
    expectEqual(Action.brightnessDown.rawValue, "brightnessDown", "Brightness Down")
    expectEqual(Action.playPause.rawValue, "mediaPlayPause", "Play / Pause")
    expectEqual(Action.previousTrack.rawValue, "mediaPrevious", "Previous Track")
    expectEqual(Action.nextTrack.rawValue, "mediaNext", "Next Track")

    expect(Action(rawValue: "wisprPTT").isPushToTalk, "the old dictation name still starts dictation")
    expect(Action(rawValue: "gvoicePTT").isPushToTalk, "and so does the GVoice name")
    expect(Action.handyPTT.isPushToTalk, "and so does the current one")
    expect(!Action.volumeUp.isPushToTalk, "turning the volume up does not")
    expect(!Action(rawValue: "somethingNewer").isPushToTalk, "nor does a name from a future build")

    // A whole setup saved by 0.2, every action it had, loading here.
    let everyAction = """
    {"bindings":[\
    {"action":"volumeMute","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":226}}},\
    {"action":"mediaNext","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":181}}},\
    {"action":"mediaPlayPause","deviceID":"mx-master-3","trigger":{"sideButton":{}}},\
    {"action":"passthrough","deviceID":"mx-master-3","trigger":{"thumbWheelLeft":{}}}\
    ],"enabled":true,"version":1}
    """
    let copy = try workingCopy(of: Data(everyAction.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "a full 0.2 setup loads")
    expectEqual(store.action(for: .consumerKey(0xE2), deviceID: "mx-keys-s"), .toggleMute, "its mute key still mutes")
    expectEqual(store.action(for: .consumerKey(0xB5), deviceID: "mx-keys-s"), .nextTrack, "its next-track key still skips")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3"), .playPause, "its side button still plays")
    expectEqual(store.action(for: .thumbWheelLeft, deviceID: "mx-master-3"), .passThrough, "its wheel is still left alone")
}

print("Changing a binding")
do {
    let copy = try workingCopy(of: Data(recoveredSettingsJSON.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "loads")
    store.setAction(.toggleMute, for: .sideButton, deviceID: "mx-master-3")

    let reopened = SettingsStore(fileURL: copy)
    expect(reopened.load(), "loads again after the change")
    expectEqual(reopened.action(for: .sideButton, deviceID: "mx-master-3"), .toggleMute, "the change was saved")
    expectEqual(reopened.settings.bindings.count, 3, "still three bindings")

    store.isEnabled = false
    let reopenedAgain = SettingsStore(fileURL: copy)
    expect(reopenedAgain.load(), "loads after switching remapping off")
    expect(!reopenedAgain.isEnabled, "remapping stays off")
}

print("No settings file yet")
do {
    let missing = try workingCopy(of: nil)
    let store = SettingsStore(fileURL: missing)
    expect(!store.load(), "reports there was nothing to load")
    expect(!FileManager.default.fileExists(atPath: missing.path), "writes nothing on its own")
    expectEqual(store.action(for: .thumbWheelLeft, deviceID: "mx-master-3"), .volumeUp, "falls back to wheel left = volume up")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3"), .previousApp, "falls back to side button = Switch to Last App")
    expectEqual(store.action(for: .thumbButton, deviceID: "mx-master-3"), .handyPTT, "and thumb button = Handy")
    store.isEnabled = false
    let reopened = SettingsStore(fileURL: missing)
    expect(reopened.load() && !reopened.isEnabled, "first edit creates a new file")
}

print("Failed settings loads")
for trigger in [#"{}"#, #"{"sideButton":{},"futureKey":{}}"#] {
    let data = Data("""
    {"bindings":[{"deviceID":"test","trigger":\(trigger),"action":"volumeUp"}],"enabled":true,"version":1}
    """.utf8)
    let copy = try workingCopy(of: data)
    let store = SettingsStore(fileURL: copy)
    expect(!store.load(), "a trigger must name exactly one control")
    store.isEnabled = false
    store.resetToDefaults()
    expect(try Data(contentsOf: copy) == data, "edit and reset preserve an invalid trigger")
    do {
        try store.save()
        expect(false, "direct save rejects an invalid trigger")
    } catch {
        expect(try Data(contentsOf: copy) == data, "direct save preserves an invalid trigger")
    }
}

do {
    let bad = Data("{\"bindings\":".utf8)
    let copy = try workingCopy(of: bad)
    let store = SettingsStore(fileURL: copy)
    var failuresReported = 0
    store.onSaveFailure = { _ in failuresReported += 1 }
    expect(!store.load(), "malformed settings are rejected")
    let before = store.settings
    store.setAction(.toggleMute, for: .sideButton, deviceID: store.defaultDeviceID)
    expect(try Data(contentsOf: copy) == bad, "an edit preserves malformed bytes")
    expect(store.settings == before, "the failed edit is rolled back")
    store.resetToDefaults()
    expect(try Data(contentsOf: copy) == bad, "reset preserves malformed bytes")
    expectEqual(failuresReported, 2, "each rejected change reports once")
    do {
        try store.save()
        expect(false, "direct save rejects a failed load")
    } catch {
        expect(try Data(contentsOf: copy) == bad, "direct save preserves malformed bytes")
    }

    let repaired = Data("""
    {"bindings":[{"deviceID":"test","trigger":{"futureKey":{}},"action":"futureAction"}],"enabled":false,"version":1}
    """.utf8)
    try repaired.write(to: copy)
    expect(store.load(), "a repaired file reloads")
    store.reverseWheel = true
    let reopened = SettingsStore(fileURL: copy)
    expect(reopened.load() && reopened.reverseWheel, "editing works after recovery")
    expect(reopened.action(for: Trigger(rawValue: "futureKey"), deviceID: "test").rawValue == "futureAction",
           "an unknown trigger and action survive recovery and editing")

    try bad.write(to: copy)
    expect(!store.load(), "a later malformed file also fails to load")
    store.isEnabled = true
    expect(try Data(contentsOf: copy) == bad && !store.isEnabled, "failed reload protects disk and restores the toggle")
}

do {
    // A directory in place of the file causes a real read error. Restore a
    // readable file before editing to distinguish the error from a failed write.
    let path = try workingCopy(of: nil)
    try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
    let store = SettingsStore(fileURL: path)
    expect(!store.load(), "a read error is reported")
    try FileManager.default.removeItem(at: path)
    let original = Data(recoveredSettingsJSON.utf8)
    try original.write(to: path)
    store.reverseWheel = true
    expect(try Data(contentsOf: path) == original, "a read failure blocks later overwrites")
    expect(!store.reverseWheel, "the rejected change is undone")
    expect(store.load(), "a readable file restores access")
    store.reverseWheel = true
    expect(store.load() && store.reverseWheel, "the recovered file can be edited")
}

do {
    let late = try workingCopy(of: nil)
    let second = SettingsStore(fileURL: late)
    expect(!second.load(), "another new file is missing")
    let original = Data(recoveredSettingsJSON.utf8)
    try original.write(to: late)
    second.resetToDefaults()
    expect(try Data(contentsOf: late) == original, "a file created since first use is not replaced")
}

// A name this build has never heard of has to be left alone rather than
// swallowed: swallowing it and then not knowing what to do kills the key.
print("An action name this build does not know")
do {
    expect(!Action.passThrough.isSupported, "Pass Through is left alone")
    expect(Action.volumeUp.isSupported, "Volume Up is carried out")
    expect(Action.handyPTT.isSupported, "Handy dictation is carried out")
    expect(Action(rawValue: "wisprPTT").isSupported, "the old dictation name is carried out")
    expect(!Action(rawValue: "somethingNewer").isSupported, "a name from a future build is left alone")

    let futureBuild = """
    {"bindings":[\
    {"action":"somethingNewer","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":233}}},\
    {"action":"somethingNewer","deviceID":"mx-master-3","trigger":{"sideButton":{}}}\
    ],"enabled":true,"version":1}
    """
    let copy = try workingCopy(of: Data(futureBuild.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "a file from a future build loads")
    expect(!store.action(for: .consumerKey(233), deviceID: "mx-keys-s").isSupported, "its key is left alone")
    expect(!store.action(for: .sideButton, deviceID: "mx-master-3").isSupported, "its side button is left alone")
    try store.save()
    let rewritten = String(data: try Data(contentsOf: copy), encoding: .utf8) ?? ""
    expect(rewritten.contains("somethingNewer"), "and the name is still in the file after a save")
}

print("Mice")
do {
    expectEqual(Device.identifier(for: "MX Master 3"), "mx-master-3", "the mouse name matches the one in the saved file")
    expectEqual(Device.identifier(for: "MX Master 3S"), "mx-master-3s", "a newer mouse gets its own name")
    for product in ["MX Master 3S", "MX Master 3 Mac", "mx master 3 mac"] {
        expectEqual(KnownDevice.matching(productName: product)?.id, "mx-master-3", "\(product) uses the saved Master 3 bindings")
    }
    expectEqual(KnownDevice.matching(productName: "MX KEYS S MAC")?.id, "mx-keys-s", "the keyboard keeps its own bindings")
    expect(KnownDevice.matching(productName: "MX Anywhere 3") == nil, "an unknown model stays unmatched")

    let registry = DeviceRegistry()
    var changes = 0
    registry.onChange = { changes += 1 }

    expect(registry.displayName == nil, "no mouse connected yet")
    let device = registry.register(name: "MX Master 3")
    expectEqual(device.id, "mx-master-3", "connecting gives the saved name")
    expectEqual(registry.displayName ?? "", "MX Master 3", "the menu name reads plainly")
    expectEqual(registry.activeDevice?.id ?? "", "mx-master-3", "it is the active mouse")

    registry.register(name: "MX Master 3")
    expectEqual(registry.connected.count, 1, "the same mouse is not counted twice")
    expectEqual(changes, 1, "and is not announced twice")

    registry.register(name: "MX Anywhere 3")
    expectEqual(registry.displayName ?? "", "MX Master 3, MX Anywhere 3", "two mice list in the order they connected")

    registry.remove(id: "mx-master-3")
    expectEqual(registry.activeDevice?.id ?? "", "mx-anywhere-3", "unplugging one leaves the other")
}

// The mouse's controls must never be looked up under the keyboard's name.
print("Keyboards are not mice")
do {
    let registry = DeviceRegistry()
    registry.register(name: "MX Keys S", type: .keyboard)
    expect(registry.activeDevice == nil, "a keyboard on its own is not the active mouse")
    expectEqual(registry.activeKeyboard?.id ?? "", "mx-keys-s", "it is the active keyboard")

    registry.register(name: "MX Master 3", type: .mouse)
    expectEqual(registry.activeDevice?.id ?? "", "mx-master-3", "plugging the mouse in makes it the active mouse")
    expectEqual(registry.activeKeyboard?.id ?? "", "mx-keys-s", "and the keyboard is still the keyboard")
}

// Resetting one device used to throw away every other device's bindings along
// with it, because it replaced the whole file with a fresh set of defaults.
print("Resetting one device leaves the others alone")
do {
    let twoDevices = """
    {"bindings":[\
    {"action":"mediaPlayPause","deviceID":"mx-master-3","trigger":{"sideButton":{}}},\
    {"action":"passthrough","deviceID":"mx-master-3","trigger":{"thumbWheelLeft":{}}},\
    {"action":"volumeMute","deviceID":"mx-anywhere-3","trigger":{"sideButton":{}}},\
    {"action":"mediaNext","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":181}}}\
    ],"enabled":true,"version":1}
    """
    let copy = try workingCopy(of: Data(twoDevices.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "a file with two mice and a keyboard loads")

    store.resetToDefaults(deviceID: "mx-master-3")

    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3"), .previousApp, "the reset mouse gets app switching back")
    expectEqual(store.action(for: .thumbButton, deviceID: "mx-master-3"), .handyPTT, "and dictation back on the thumb button")
    expectEqual(store.action(for: .thumbWheelLeft, deviceID: "mx-master-3"), .volumeUp, "and its wheel back on volume")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-anywhere-3"), .toggleMute, "the other mouse is untouched")
    expectEqual(store.action(for: .consumerKey(0xB5), deviceID: "mx-keys-s"), .nextTrack, "the keyboard is untouched")

    let reopened = SettingsStore(fileURL: copy)
    expect(reopened.load(), "the reset was written")
    expectEqual(reopened.action(for: .sideButton, deviceID: "mx-anywhere-3"), .toggleMute, "and the other mouse is still untouched on disk")
}

// A keyboard has no defaults of its own: its keys go back to doing what they
// are printed with, which is a key nobody has bound.
print("Resetting a keyboard gives its keys back")
do {
    let withKeyboard = """
    {"bindings":[\
    {"action":"volumeMute","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":226}}},\
    {"action":"mediaNext","deviceID":"mx-keys-s","trigger":{"consumerKey":{"usage":181}}},\
    {"action":"mediaPlayPause","deviceID":"mx-master-3","trigger":{"sideButton":{}}}\
    ],"enabled":false,"version":1}
    """
    let copy = try workingCopy(of: Data(withKeyboard.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "loads")

    store.resetToDefaults(deviceID: "mx-keys-s")

    expectEqual(store.action(for: .consumerKey(0xE2), deviceID: "mx-keys-s"), .passThrough, "the mute key is left alone again")
    expectEqual(store.action(for: .consumerKey(0xB5), deviceID: "mx-keys-s"), .passThrough, "and so is the next-track key")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3"), .playPause, "the mouse is untouched")
    expect(!store.isEnabled, "remapping stays switched off")
}

// The wheel's two new settings are written only once they are moved off what
// the wheel has always done, so an older file is not rewritten just for being
// opened.
print("Thumb wheel settings")
do {
    let copy = try workingCopy(of: Data(recoveredSettingsJSON.utf8))
    let store = SettingsStore(fileURL: copy)
    expect(store.load(), "loads")
    expectEqual(store.wheelSensitivity, 1, "the wheel acts on every tick")
    expect(!store.reverseWheel, "and is not reversed")

    var notifications: [String] = []
    store.onChange = { notifications.append("change") }
    store.onBindingsChanged = { notifications.append("bindings") }
    store.wheelSensitivity = 3
    expectEqual(notifications, ["change", "bindings"], "a successful save notifies each listener once in order")
    store.reverseWheel = true

    let reopened = SettingsStore(fileURL: copy)
    expect(reopened.load(), "loads again after both were changed")
    expectEqual(reopened.wheelSensitivity, 3, "three ticks per step was saved")
    expect(reopened.reverseWheel, "reversed was saved")

    store.wheelSensitivity = 1
    store.reverseWheel = false
    expectEqual(try Data(contentsOf: copy), Data(recoveredSettingsJSON.utf8), "putting both back leaves the file exactly as it was")

    store.wheelSensitivity = 99
    expectEqual(store.wheelSensitivity, 5, "a number past the end is pulled back to the highest offered")
    store.wheelSensitivity = 0
    expectEqual(store.wheelSensitivity, 1, "and a number below the start to the lowest")
}

// A change that cannot be written used to vanish at quit with nothing said.
print("A settings file that cannot be written")
do {
    let blocked = scratch.appendingPathComponent("blocked", isDirectory: false)
    let unwritable = blocked.appendingPathComponent("settings.json")

    let store = SettingsStore(fileURL: unwritable)
    var notifications: [String] = []
    store.onSaveFailure = { _ in notifications.append("failure") }
    store.onChange = { notifications.append("change") }
    store.onBindingsChanged = { notifications.append("bindings") }

    expect(!store.load(), "there is nothing to load")
    // Block the directory only after loading so this still tests a write failure.
    try Data("not a folder".utf8).write(to: blocked)
    store.setAction(.toggleMute, for: .sideButton, deviceID: "mx-master-3")

    expectEqual(notifications, ["failure", "change", "bindings"], "a failed save reports once before notifying each listener")
    expectEqual(store.action(for: .sideButton, deviceID: "mx-master-3"), .previousApp, "and the change is undone rather than left only in memory")
    expect(!FileManager.default.fileExists(atPath: unwritable.path), "nothing was written")
}

// One flick of the wheel should move the volume once, not once per tick — but
// a flick the other way must never be swallowed into the flick before it.
print("Gathering up a flick of the wheel")
do {
    let coalescer = WheelCoalescer()
    var batches: [WheelCoalescer.Batch] = []
    coalescer.onBatch = { batches.append($0) }

    for _ in 0..<5 {
        coalescer.add(direction: .right, deviceID: "mx-master-3")
    }
    expect(batches.isEmpty, "nothing fires while the flick is still going")
    coalescer.flush()
    expectEqual(batches.count, 1, "the whole flick is handed over at once")
    expectEqual(batches.first?.steps ?? 0, 5, "and every tick still counts")

    batches.removeAll()
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.add(direction: .left, deviceID: "mx-master-3")
    expectEqual(batches.count, 1, "turning the wheel the other way hands over what was waiting")
    expectEqual(batches.first?.direction ?? .left, .right, "and hands over the way it was going first")
    coalescer.flush()
    expectEqual(batches.count, 2, "then the new direction")
    expectEqual(batches.last?.direction ?? .right, .left, "which is the other way")

    batches.removeAll()
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.add(direction: .right, deviceID: "mx-anywhere-3")
    expectEqual(batches.count, 1, "a second mouse does not join the first one's flick")
    expectEqual(batches.first?.deviceID ?? "", "mx-master-3", "the first mouse's flick is the one handed over")

    batches.removeAll()
    coalescer.reset()
    coalescer.sensitivity = 3
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.flush()
    expect(batches.isEmpty, "two ticks are not a step when three are needed")
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.flush()
    expectEqual(batches.count, 1, "the third tick finishes the step")
    expectEqual(batches.first?.steps ?? 0, 1, "one step, not three")

    batches.removeAll()
    coalescer.reset()
    coalescer.add(direction: .right, deviceID: "mx-master-3")
    coalescer.add(direction: .left, deviceID: "mx-master-3")
    coalescer.add(direction: .left, deviceID: "mx-master-3")
    coalescer.add(direction: .left, deviceID: "mx-master-3")
    coalescer.flush()
    expectEqual(batches.count, 1, "a part-finished step one way never adds to a flick the other way")
    expectEqual(batches.first?.direction ?? .right, .left, "only the completed flick fires")
}

if failures.isEmpty {
    print("\nAll checks passed.")
} else {
    print("\n\(failures.count) check(s) failed:")
    for failure in failures {
        print("  - \(failure)")
    }
    exit(1)
}
