// Builds the real settings window against a throwaway settings file and checks
// that picking a different action writes that file straight away, and that a
// fresh start reads the change back.
//
// Run it with: ./scripts/check-settings-window.sh
//
// It never touches the real settings file, and the window is never put on
// screen: the app runs with no Dock icon and nothing is brought to the front.

import AppKit
import SwiftUI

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

/// The file the 0.2 build left behind, copied so the real one is never written.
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

@MainActor
func runChecks() throws {
    let application = NSApplication.shared
    application.setActivationPolicy(.prohibited)

    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("better-options-window-check-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let settingsFile = scratch.appendingPathComponent("settings.json")
    try Data(recoveredSettingsJSON.utf8).write(to: settingsFile)

    func registerMouse(in registry: DeviceRegistry) {
        registry.register(name: "MX Master 3")
    }

    let registry = DeviceRegistry()
    registerMouse(in: registry)

    let store = SettingsStore(fileURL: settingsFile)
    expect(store.load(), "the window opens on the saved file")

    let controller = SettingsWindowController(store: store, deviceRegistry: registry)
    let window = controller.window

    print("The window itself")
    expect(window != nil, "there is a window")
    let hostingView = window?.contentView as? NSHostingView<SettingsView>
    expect(hostingView != nil, "it is holding the settings view")
    guard let hostingView else { return }
    window?.contentView?.layoutSubtreeIfNeeded()
    let size = window?.contentView?.fittingSize ?? .zero
    expect(size.width > 100 && size.height > 100, "the view lays out at \(Int(size.width))x\(Int(size.height))")

    let viewModel = hostingView.rootView.viewModel
    viewModel.profileSelection.wrappedValue = "example.editor"
    viewModel.setAction(.shortcut(code: 8, modifiers: 1 << 20, label: "⌘C"), for: .forwardButton)
    expect(viewModel.overrides.contains(.forwardButton), "the profile marks an override")
    expectEqual(viewModel.actionsByTrigger[.forwardButton]?.shortcut?.label, "⌘C", "the shortcut label is shown")
    viewModel.inherit(.forwardButton)
    expect(!viewModel.overrides.contains(.forwardButton), "the arrow restores the global action")
    viewModel.profileSelection.wrappedValue = ""
    expectEqual(viewModel.actionsByTrigger[.forwardButton], .passThrough, "the default forward button remains native")

    print("What it offers")
    expectEqual(viewModel.selectedDeviceID, "mx-master-3", "it opens on the connected mouse")
    expectEqual(viewModel.devices.count, 2, "the mouse and the keyboard are both listed")
    expectEqual(viewModel.devices.first?.isConnected ?? false, true, "shown as connected")
    let expectedMouseTriggers: [Trigger] = [
        .thumbWheelLeft, .thumbWheelRight, .sideButton, .forwardButton, .middleButton, .thumbButton
    ]
    expect(viewModel.triggers == expectedMouseTriggers, "the mouse controls appear in order")
    expectEqual(viewModel.triggers.map(\.displayName).joined(separator: ", "),
                "Thumb Wheel Left, Thumb Wheel Right, Back Button, Forward Button, Middle Click, Thumb Button",
                "all four controls are offered")
    let expectedActions: [Action] = [
        .passThrough, .volumeUp, .volumeDown, .toggleMute, .brightnessUp, .brightnessDown,
        .playPause, .previousTrack, .nextTrack, .handyPTT, .previousApp
    ]
    expect(viewModel.choices(for: .thumbWheelLeft) == expectedActions, "the wheel actions appear in order")
    expect(viewModel.choices(for: .thumbWheelLeft).contains(.handyPTT), "Handy is one of them")
    expect(viewModel.choices(for: .sideButton).contains(Action(rawValue: "wisprPTT")),
           "an action name from an older build stays on the list instead of vanishing")

    print("Changing a binding")
    let editedAction: Action = .playPause
    viewModel.setAction(editedAction, for: .thumbWheelLeft)
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft] ?? .passThrough, .playPause, "the window shows the new choice")

    let afterChange = SettingsStore(fileURL: settingsFile)
    expect(afterChange.load(), "the file still loads after the change")
    expectEqual(afterChange.action(for: .thumbWheelLeft, deviceID: "mx-master-3"), .playPause,
                "the change is in the file, with no Save button pressed")
    expectEqual(afterChange.action(for: .sideButton, deviceID: "mx-master-3").rawValue, "wisprPTT",
                "the other controls were left alone")

    print("Starting up again")
    let restartedRegistry = DeviceRegistry()
    registerMouse(in: restartedRegistry)
    let restartedViewModel = SettingsViewModel(store: afterChange, deviceRegistry: restartedRegistry)
    expectEqual(restartedViewModel.actionsByTrigger[.thumbWheelLeft] ?? .passThrough, .playPause,
                "the change survived the restart")

    // A selection change refreshes the model and could hide a missing callback.
    let mouseID = viewModel.selectedDeviceID
    registry.remove(id: mouseID)
    expect(viewModel.devices.first { $0.id == mouseID }?.isConnected == false, "disconnect updates the hosted model")
    registerMouse(in: registry)
    expect(viewModel.devices.first { $0.id == mouseID }?.isConnected == true, "reconnect updates the hosted model")

    print("Reset to Defaults")
    viewModel.profileSelection.wrappedValue = "example.inherited"
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft], afterChange.action(for: .thumbWheelLeft, deviceID: mouseID),
                "the profile inherits the edited action before reset")
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft], editedAction, "the inherited action differs from the reset value")
    store.resetToDefaults(deviceID: "mx-master-3")
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft], .volumeUp, "menu reset updates inherited rows immediately")
    viewModel.profileSelection.wrappedValue = ""
    // The store reset above already restored the defaults. Give the window a change to undo.
    viewModel.setAction(editedAction, for: .thumbWheelLeft)
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft], editedAction, "the window shows the edit before its own reset")
    viewModel.resetToDefaults()
    expectEqual(viewModel.actionsByTrigger[.thumbWheelLeft] ?? .passThrough, .volumeUp, "wheel left is volume again")
    expectEqual(viewModel.actionsByTrigger[.thumbWheelRight] ?? .passThrough, .volumeDown, "wheel right is volume again")
    expectEqual(viewModel.actionsByTrigger[.sideButton] ?? .passThrough, .previousApp, "the side button switches apps again")
    expectEqual(viewModel.actionsByTrigger[.thumbButton] ?? .passThrough, .handyPTT, "the thumb button is Handy again")

    let afterReset = SettingsStore(fileURL: settingsFile)
    expect(afterReset.load(), "the file loads after the reset")
    expectEqual(afterReset.action(for: .thumbWheelLeft, deviceID: mouseID), .volumeUp, "the window reset saved the wheel default")
    expectEqual(afterReset.action(for: .sideButton, deviceID: "mx-master-3"), .previousApp, "the reset was written too")
    expectEqual(afterReset.action(for: .thumbButton, deviceID: "mx-master-3"), .handyPTT, "and so was the thumb button")

    print("The thumb wheel rows")
    expect(viewModel.showsWheelOptions, "a mouse gets the wheel rows")
    expectEqual(viewModel.wheelSensitivity, 1, "the wheel starts on every tick")
    expectEqual(viewModel.wheelSensitivityLabel(1), "Every tick", "which reads plainly")
    expectEqual(viewModel.wheelSensitivityLabel(3), "Every 3 ticks", "and so does a slower one")
    expect(!viewModel.reverseWheel, "and is not reversed")

    viewModel.wheelSensitivitySelection.wrappedValue = 3
    viewModel.reverseWheelSelection.wrappedValue = true
    expectEqual(viewModel.wheelSensitivity, 3, "picking three ticks shows three ticks")
    expect(viewModel.reverseWheel, "and the switch stays where it was put")

    let afterWheel = SettingsStore(fileURL: settingsFile)
    expect(afterWheel.load(), "the file loads after both were changed")
    expectEqual(afterWheel.wheelSensitivity, 3, "three ticks was written, with no Save button pressed")
    expect(afterWheel.reverseWheel, "and so was reversed")

    viewModel.wheelSensitivitySelection.wrappedValue = 1
    viewModel.reverseWheelSelection.wrappedValue = false

    print("A mouse that is not plugged in")
    let unpluggedStore = SettingsStore(fileURL: settingsFile)
    expect(unpluggedStore.load(), "loads")
    let disconnectedViewModel = SettingsViewModel(store: unpluggedStore, deviceRegistry: DeviceRegistry())
    expectEqual(disconnectedViewModel.devices.count, 2, "the mouse and the keyboard are both listed")
    expectEqual(disconnectedViewModel.devices.first?.menuLabel ?? "", "MX Master 3 (not connected)", "and says so")
    expectEqual(disconnectedViewModel.selectedDeviceID, "mx-master-3", "its bindings can still be edited")

    print("The keyboard")
    disconnectedViewModel.deviceSelection.wrappedValue = "mx-keys-s"
    let expectedKeyboardTriggers: [Trigger] = [
        .consumerKey(ConsumerKey.brightnessDown), .consumerKey(ConsumerKey.brightnessUp),
        .consumerKey(ConsumerKey.previousTrack), .consumerKey(ConsumerKey.playPause),
        .consumerKey(ConsumerKey.nextTrack), .consumerKey(ConsumerKey.mute),
        .consumerKey(ConsumerKey.volumeDown), .consumerKey(ConsumerKey.volumeUp)
    ]
    expect(disconnectedViewModel.triggers == expectedKeyboardTriggers, "the keyboard controls appear in order")
    expectEqual(
        disconnectedViewModel.triggers.first?.displayName ?? "",
        "Brightness Down Key",
        "and names the keys"
    )
    expectEqual(
        disconnectedViewModel.actionsByTrigger[.consumerKey(ConsumerKey.volumeUp)] ?? .volumeUp,
        .passThrough,
        "an untouched key is left alone"
    )

    print("Pointing a key somewhere else")
    disconnectedViewModel.setAction(.playPause, for: .consumerKey(ConsumerKey.mute))
    let reloadedStore = SettingsStore(fileURL: settingsFile)
    expect(reloadedStore.load(), "the change was written")
    expectEqual(
        reloadedStore.action(for: .consumerKey(ConsumerKey.mute), deviceID: "mx-keys-s"),
        .playPause,
        "and comes back after a restart"
    )
    expectEqual(
        reloadedStore.action(for: .consumerKey(ConsumerKey.volumeUp), deviceID: "mx-keys-s"),
        .passThrough,
        "without touching the key next to it"
    )
    expectEqual(
        reloadedStore.action(for: .thumbWheelLeft, deviceID: "mx-master-3"),
        .volumeUp,
        "or anything on the mouse"
    )
}

try MainActor.assumeIsolated { try runChecks() }

if failures.isEmpty {
    print("\nAll checks passed.")
} else {
    print("\n\(failures.count) check(s) failed:")
    for failure in failures {
        print("  - \(failure)")
    }
    exit(1)
}
