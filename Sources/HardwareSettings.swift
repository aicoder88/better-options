import AppKit
import SwiftUI

/// Capture only while this control has focus. Never install a global key monitor.
struct ShortcutButton: NSViewRepresentable {
    let save: (Action) -> Void

    func makeNSView(context: Context) -> Recorder {
        let button = Recorder(title: "Shortcut…", target: nil, action: nil)
        button.bezelStyle = .rounded
        button.target = button
        button.action = #selector(Recorder.beginCapture)
        button.toolTip = "Click, then press a key combination. Escape cancels."
        return button
    }

    func updateNSView(_ button: Recorder, context: Context) { button.save = save }

    final class Recorder: NSButton {
        var save: ((Action) -> Void)?
        private var capturing = false
        override var acceptsFirstResponder: Bool { true }

        @objc func beginCapture() {
            if capturing { stop(); return }
            if window?.makeFirstResponder(self) == true {
                capturing = true
                title = "Press keys…"
            }
        }

        private func stop() { capturing = false; title = "Shortcut…" }

        override func resignFirstResponder() -> Bool {
            stop()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard capturing, window?.firstResponder === self, event.type == .keyDown else {
                return super.performKeyEquivalent(with: event)
            }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard capturing else { super.keyDown(with: event); return }
            stop()
            guard event.keyCode != 53 else { return }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let symbols: [(NSEvent.ModifierFlags, String)] = [(.control,"⌃"),(.option,"⌥"),(.shift,"⇧"),(.command,"⌘")]
            let prefix = symbols.filter { flags.contains($0.0) }.map { $0.1 }.joined()
            let names: [UInt16: String] = [36:"Return",48:"Tab",49:"Space",51:"Delete",123:"←",124:"→",125:"↓",126:"↑"]
            let key = names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
            let label = prefix + (key.isEmpty ? "Key \(event.keyCode)" : key)
            let action = Action.shortcut(code: event.keyCode, modifiers: UInt64(flags.rawValue), label: label)
            if action.shortcut != nil { save?(action) }
        }
    }
}

struct HardwareSettings: View {
    @ObservedObject var hardware: MXHardware
    @State private var mouseTarget = -1
    @State private var keyboardTarget = -1
    @State private var selectedMouse = ""
    @State private var selectedKeyboard = ""
    @State private var pendingSwitch: MXTarget?

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Bluetooth devices").font(.headline)
                    Spacer()
                    Button("Refresh") { hardware.refresh() }
                }
                Text("Only settings reported by your devices appear here. A low battery warning appears at 20% or when a device reports Low.")
                    .foregroundStyle(.secondary).font(.caption)
            }
            ForEach(KnownDevice.all, id: \.id) { device in
                let ids = hardware.ids(for: device.id)
                if ids.isEmpty {
                    Section(device.model) {
                        Text("No device reply. Check Bluetooth and Input Monitoring.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(ids, id: \.self) { id in
                    Section(hardware.name(id)) {
                        if let state = hardware.states[id] {
                            LabeledContent("Battery", value: state.batteryLabel)
                            Group {
                                if device.type == .mouse {
                                    mouseControls(state, id: id)
                                } else {
                                    keyboardControls(state, id: id)
                                }
                            }.disabled(state.busy)
                            if let notice = state.notice {
                                Text(notice).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            switchControls
        }
        .formStyle(.grouped)
        .onAppear { hardware.controlsVisible = true }
        .onDisappear { hardware.controlsVisible = false }
    }

    @ViewBuilder private func mouseControls(_ state: MXStatus, id: String) -> some View {
        if let dpi = state.dpi, !state.speeds.isEmpty {
            Picker("Pointer speed", selection: Binding(get: { dpi }, set: {
                hardware.apply(.dpi($0), id: id)
            })) {
                ForEach(Set(state.speeds + [dpi]).sorted(), id: \.self) { value in
                    Text("\(value) DPI").tag(value)
                }
            }
            HStack {
                Text("Presets")
                Spacer()
                ForEach([400, 800, 1200, 1600, 2400].filter(state.speeds.contains), id: \.self) { value in
                    Button(String(value)) { hardware.apply(.dpi(value), id: id) }
                }
            }
        }
        if let mode = state.mode, let threshold = state.threshold {
            Picker("Main wheel", selection: Binding(get: {
                mode == 1 ? 0 : (threshold == 255 ? 1 : 2)
            }, set: { choice in
                let value: MXChange = choice == 0 ? .wheel(1, 0) : choice == 1 ? .wheel(2, 255) : .wheel(2, 20)
                hardware.apply(value, id: id)
            })) {
                Text("Free spin").tag(0)
                Text("Ratchet").tag(1)
                Text("SmartShift").tag(2)
            }
            if mode == 2 && threshold != 255 {
                Picker("Speed to enter free spin", selection: Binding(get: { Int(threshold) }, set: {
                    hardware.apply(.wheel(2, UInt8($0)), id: id)
                })) {
                    ForEach(Set([5,10,15,20,25,30,40,50,Int(threshold)]).sorted(), id: \.self) { n in
                        Text("\(n) quarter turns/sec").tag(n)
                    }
                }
            }
        }
    }

    @ViewBuilder private func keyboardControls(_ state: MXStatus, id: String) -> some View {
        if let fn = state.fn, state.host != nil {
            Toggle("Fn lock · use F1–F12 without holding Fn", isOn: Binding(get: { fn }, set: {
                hardware.apply(.fn($0), id: id)
            }))
        }
        if let p = state.light {
            let enabled = p[0] & 1 == 1
            let seconds = (Int(p[6]) + 256 * Int(p[7])) * 5
            Toggle("Keyboard backlight", isOn: Binding(get: { enabled }, set: {
                hardware.apply(.light($0, seconds == 0 ? 10 : seconds), id: id)
            }))
            Picker("Turn off after hands move away", selection: Binding(get: { seconds }, set: {
                hardware.apply(.light(enabled, $0), id: id)
            })) {
                ForEach(Set([5,10,15,30,60,120,300,600,seconds]).sorted(), id: \.self) { n in
                    Text("\(n) seconds").tag(n)
                }
            }.disabled(!enabled)
        }
    }

    @ViewBuilder private var switchControls: some View {
        let mice = hardware.ids(for: "mx-master-3")
        let keyboards = hardware.ids(for: "mx-keys-s")
        let m = mice.count == 1 ? mice[0] : selectedMouse
        let k = keyboards.count == 1 ? keyboards[0] : selectedKeyboard
        let mouse = hardware.states[m]?.targets ?? []
        let keyboard = hardware.states[k]?.targets ?? []
        let pair = MXTarget(mouseID: m, keyboardID: k, mouse: mouseTarget, keyboard: keyboardTarget)
        Section("Easy-Switch") {
            if mice.count > 1 { devicePicker("Mouse", mice, $selectedMouse) }
            if keyboards.count > 1 { devicePicker("Keyboard", keyboards, $selectedKeyboard) }
            if !mouse.isEmpty && !keyboard.isEmpty {
                slotPicker("Mouse", choices: mouse, selection: $mouseTarget)
                slotPicker("Keyboard", choices: keyboard, selection: $keyboardTarget)
                Text("Choose two slots already paired to the same computer. Slot numbers can differ. Use the physical buttons to return.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Save these slots for one-click switching in the menu bar") {
                    hardware.saveTarget(pair)
                }.disabled(!hardware.ready(pair))
                Button("Switch both devices…") { pendingSwitch = pair }
                    .disabled(!hardware.ready(pair))
                    .confirmationDialog("Disconnect both devices from this Mac?",
                        isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } }),
                        presenting: pendingSwitch) { target in
                        Button("Switch mouse to \(target.mouse + 1) and keyboard to \(target.keyboard + 1)") {
                            hardware.switchBoth(target)
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { _ in Text("Pairing cannot be verified. One device may switch without the other.") }
            } else {
                Text("Choose two connected devices with available host slots.").foregroundStyle(.secondary)
            }
            if hardware.hasSavedTarget {
                if hardware.quickTarget == nil {
                    Text("Reconnect the saved devices or save the slots again.")
                }
                Button("Remove quick switch") { hardware.clearTarget() }
            }
            if !hardware.switchNotice.isEmpty { Text(hardware.switchNotice) }
        }
        .onChange(of: m) { _ in mouseTarget = -1 }
        .onChange(of: k) { _ in keyboardTarget = -1 }
    }

    private func devicePicker(_ title: String, _ ids: [String], _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Select device").tag("")
            ForEach(ids, id: \.self) { id in Text(hardware.name(id)).tag(id) }
        }
    }

    private func slotPicker(_ title: String, choices: [Int], selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            Text("Select slot").tag(-1)
            ForEach(choices, id: \.self) { slot in Text("Slot \(slot + 1)").tag(slot) }
        }
    }
}
