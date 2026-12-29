// Run with swift scripts/check-handy-dictation.swift after Handy has been idle
// for more than 30 seconds. Read only. No audio or clipboard content is read.
import AppKit
import CoreAudio

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

struct Store: Decodable {
    struct Settings: Decodable {
        let always_on_microphone: Bool
        let reliable_paste: Bool
        let paste_method: String
    }
    let settings: Settings
}

let store = URL.applicationSupportDirectory.appending(path: "com.pais.handy/settings_store.json")
guard let bytes = try? Data(contentsOf: store),
      let settings = try? JSONDecoder().decode(Store.self, from: bytes).settings else {
    fail("Cannot read the expected Handy settings.")
}
guard settings.always_on_microphone else { fail("Handy can close the microphone between recordings.") }
guard settings.reliable_paste && ["ctrl_v", "ctrl_shift_v", "shift_insert"].contains(settings.paste_method) else {
    fail("Handy is not configured for receipt-based paste.")
}
print("Handy settings passed. Checking the active audio input.")

func hasInput(_ app: NSRunningApplication) -> Bool {
    var pid = app.processIdentifier
    var object = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var property = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property,
            UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object) == noErr,
          object != kAudioObjectUnknown else { return false }
    property.mSelector = kAudioProcessPropertyIsRunningInput
    var running: UInt32 = 0
    return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &running) == noErr && running != 0
}

let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.pais.handy")
guard apps.contains(where: hasInput) else { fail("Core Audio could not confirm an open Handy input.") }
print("Core Audio confirms Handy has an open microphone.")
