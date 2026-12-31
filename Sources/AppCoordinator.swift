import AppKit
import ApplicationServices

@MainActor
final class AppCoordinator: NSObject {
    private enum DefaultsKey {
        static let hasShownAccessibilityPrompt = "hasShownAccessibilityPrompt"
    }

    private let deviceMonitor = HIDDeviceMonitor()
    private let deviceRegistry = DeviceRegistry()
    private let handy = HandyIntegration()
    private let thumbButton = ThumbButtonDiverter()
    private let mediaKeySender = MediaKeySender()
    private let settingsStore = SettingsStore()
    private let volumeHUDController = VolumeHUDController()
    private let keyboardLockWatch = KeyboardLockWatch()
    private let keyboardLockHUD = KeyboardLockHUD()
    private lazy var batteryHUD = KeyboardLockHUD()
    private var wheelDeadline: DispatchWorkItem?
    private var fastVolume = false
    private let wheelCoalescer = WheelCoalescer()
    private lazy var systemActionSender = SystemActionSender(mediaKeySender: mediaKeySender)
    private lazy var eventTapController = EventTapController(deviceMonitor: deviceMonitor)
    private lazy var settingsWindowController = SettingsWindowController(
        store: settingsStore,
        deviceRegistry: deviceRegistry,
        hardware: thumbButton.hardware
    )

    private lazy var regularIcon = Self.menuBarIcon()
    private var statusItem: NSStatusItem?
    private weak var statusButton: NSStatusBarButton?
    private var statusMenu: NSMenu?
    private var quickItem: NSMenuItem?
    private var deviceStatusItem: NSMenuItem?
    private var remapToggleItem: NSMenuItem?
    private var permissionsItem: NSMenuItem?
    private var handyItem: NSMenuItem?
    private var accessibilitySettingsItem: NSMenuItem?
    private var accessibilityPollingTimer: Timer?
    /// Which control on which device is holding dictation down right now. Only
    /// that control's release ends the hold, and the hold is let go of when
    /// that device goes away.
    private var holdingTrigger: Trigger?
    private var holdingDeviceID: String?
    private var holdingOwner: UUID?
    private var systemObservers: [NSObjectProtocol] = []
    /// A settings file that cannot be written says so once. Saying it on every
    /// keystroke of a settings window would be worse than saying nothing.
    private var hasReportedSaveFailure = false

    private var remappingEnabled = true {
        didSet {
            guard remappingEnabled != oldValue else {
                return
            }

            eventTapController.isEnabled = remappingEnabled
            if !remappingEnabled {
                releaseHeldControls()
            }
            // Switching it off has to survive a quit, or the next launch turns
            // it back on behind the user's back.
            settingsStore.isEnabled = remappingEnabled
            updateMenu()
        }
    }

    /// Exercise the actual menu and read existing grants without starting
    /// remapping, opening a device, changing settings or prompting the user.
    func checkStartup() {
        buildMenu()
        // This temporary process has never loaded the user's settings.
        statusMenu?.autoenablesItems = false
        for item in statusMenu?.items ?? [] {
            item.action = nil
            item.isEnabled = false
        }
        finishMenuSetup(startHardware: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            let menuReady = statusButton?.image != nil && statusItem?.menu === statusMenu
                && statusMenu?.items.allSatisfy { !$0.isEnabled && $0.action == nil } == true
            let accessibility = eventTapController.hasAccessibilityPermission
            let monitoring = deviceMonitor.hasInputMonitoring
            NSLog("BetterOptions startup check menu=%d accessibility=%d monitoring=%d",
                  Int32(menuReady ? 1 : 0), Int32(accessibility ? 1 : 0), Int32(monitoring ? 1 : 0))
            NSApp.terminate(nil)
        }
    }

    func start() {
        settingsStore.load()

        buildMenu()
        wireCallbacks()
        observeSystemEvents()

        // Use the store's current value before input starts, even if it's the default.
        remappingEnabled = settingsStore.isEnabled
        eventTapController.isEnabled = remappingEnabled

        handy.refreshConfiguration()
        deviceMonitor.start()
        startKeyboardLockWatch()
        let shouldPrompt = !UserDefaults.standard.bool(forKey: DefaultsKey.hasShownAccessibilityPrompt)
        evaluateAccessibilityPermissions(promptIfNeeded: shouldPrompt)
        // Retry if the first installation failed or access was just granted.
        eventTapController.start()

        updateMenu()
        finishMenuSetup(startHardware: true)
    }

    /// Lets go of anything being held down — dictation above all.
    ///
    /// A hold that is never released leaves Handy recording with nothing left
    /// to stop it, so every way out of a hold ends here: the mouse unplugged,
    /// the binding changed, remapping switched off, the Mac going to sleep,
    /// the app quitting.
    func releaseHeldControls(preservingWheel: Bool = false) {
        holdingTrigger = nil
        holdingOwner = nil
        holdingDeviceID = nil
        if !preservingWheel { resetWheel() }
        handy.releaseHold()
    }

    /// The Mac going to sleep or shutting down never sends a button release, so
    /// a hold that is up when the screen goes dark would still be up when it
    /// comes back.
    private func observeSystemEvents() {
        let center = NSWorkspace.shared.notificationCenter
        settingsStore.activeApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let focus = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                       object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self.resetWheel()
                self.settingsStore.activeApp = app?.bundleIdentifier ?? ""
                if let trigger = self.holdingTrigger, let id = self.holdingDeviceID,
                   self.settingsStore.losesToggle(trigger, deviceID: id) {
                    self.releaseHeldControls()
                }
                self.syncThumbButton()
            }
        }
        systemObservers.append(focus)
        let names: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.willPowerOffNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]

        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.releaseHeldControls()
                }
            }
            systemObservers.append(token)
        }

        // A mouse that slept along with the Mac may have dropped the thumb
        // button; ask for it back now rather than at the next half minute.
        let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.thumbButton.recoverAfterInterruption()
                self?.thumbButton.hardware.refresh()
            }
        }
        systemObservers.append(wake)
    }

    /// A password box locking the keyboard also cuts this app off from the
    /// thumb button. Say so when it lasts, and take the button back as soon as
    /// it ends.
    private func startKeyboardLockWatch() {
        keyboardLockWatch.onChange = { [weak self] lockingApp in
            guard let self else {
                return
            }
            if let lockingApp {
                // Only worth saying when the thumb button has a job.
                if self.thumbButton.isWanted {
                    self.keyboardLockHUD.show(lockingApp: lockingApp)
                }
            } else {
                self.keyboardLockHUD.hide()
                self.thumbButton.recoverAfterInterruption()
            }
        }
        keyboardLockWatch.start()
    }

    /// Only button holds need this fallback. The live list can reflect a later
    /// removal while a toggle is still waiting for its own queued stop.
    private func releaseHeldControlsIfDeviceGone() {
        guard holdingOwner != nil, handy.isHolding else {
            return
        }

        let connected = Set(deviceMonitor.connectedKnownDevices.map(\.id))
        let stillPluggedIn = holdingDeviceID.map(connected.contains) ?? false

        if !stillPluggedIn {
            releaseHeldControls()
        }
    }

    /// The control being held has just been pointed at something else, so the
    /// release that was coming would go to the new action instead.
    private func releaseHeldControlsIfUnbound() {
        guard handy.isHolding, let holdingTrigger, let holdingDeviceID else {
            return
        }

        if !settingsStore.resolved(holdingTrigger, deviceID: holdingDeviceID).isPushToTalk {
            releaseHeldControls()
        }
    }

    private func wireCallbacks() {
        thumbButton.hardware.onSwitch = { [weak self] in self?.releaseHeldControls() }
        thumbButton.hardware.onChange = { [weak self] in self?.updateBatteryTitle() }
        thumbButton.hardware.onLow = { [weak self] id in
            let model = self?.thumbButton.hardware.name(id) ?? id
            self?.batteryHUD.show(title: "\(model) battery is low", message: "Connect a charging cable soon.")
        }
        deviceMonitor.onStateChange = { [weak self] in
            self?.syncDeviceRegistry()
            self?.releaseHeldControlsIfDeviceGone()
            self?.updateMenu()
        }

        settingsStore.onChange = { [weak self] in
            self?.resetWheel()
            self?.releaseHeldControlsIfUnbound()
            self?.updateMenu()
        }

        deviceMonitor.isButtonHoldActive = { [weak self] in self?.holdingOwner != nil }

        deviceMonitor.onThumbWheelEvent = { [weak self] delta, deviceID, duringHold in
            guard let self, self.remappingEnabled else {
                return
            }

            self.handleWheelTick(direction: delta > 0 ? .right : .left, deviceID: deviceID, duringHold: duringHold)
        }

        deviceMonitor.onLastInterfaceRemoved = { [weak self] deviceID in
            guard let self else { return }
            self.wheelCoalescer.discardRemainder(for: deviceID)
            guard self.holdingOwner == nil, self.holdingDeviceID == deviceID, self.handy.isHolding else { return }
            // A replacement can already be in the live device list.
            // End the old toggle without cancelling wheel steps already due on a quick reconnect.
            let reconnected = self.deviceMonitor.connectedKnownDevices.contains { $0.id == deviceID }
            self.releaseHeldControls(preservingWheel: reconnected)
        }

        wheelCoalescer.scheduleFlush = { [weak self] in
            guard let self, self.wheelDeadline == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.wheelDeadline = nil
                self?.wheelCoalescer.flush()
            }
            self.wheelDeadline = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (self.fastVolume ? 0.016 : 0.03), execute: work)
        }

        wheelCoalescer.onBatch = { [weak self] batch in
            MainActor.assumeIsolated {
                self?.fireWheelBatch(batch)
            }
        }

        settingsStore.onSaveFailure = { [weak self] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.reportSettingsSaveFailure(message)
                }
            }
        }

        deviceMonitor.onDisconnect = { [weak self] owner in
            guard let self, self.holdingOwner == owner else { return }
            self.releaseHeldControls()
            self.syncThumbButton()
        }
        deviceMonitor.onButtonRelease = { [weak self] number, id, owner in
            guard let trigger = Trigger.mouseButton(number) else { return }
            self?.fireHoldTrigger(trigger, pressed: false, deviceID: id, owner: owner)
        }
        eventTapController.onButton = { [weak self] trigger, pressed, owner in
            guard let self else { return }
            self.fireHoldTrigger(trigger, pressed: pressed, deviceID: self.currentDeviceID(), owner: owner)
        }

        thumbButton.onPress = { [weak self] pressed, deviceID, owner in
            // A release always goes through, so switching the remap off
            // mid-hold cannot leave Handy recording.
            guard let self, self.remappingEnabled || !pressed else {
                return
            }

            self.fireHoldTrigger(.thumbButton, pressed: pressed, deviceID: deviceID, owner: owner)
        }

        deviceMonitor.onConsumerKeyEvent = { [weak self] usage, pressed, deviceID, duringHold in
            // Fires once, when the key goes down, the way a media key does.
            guard let self, self.remappingEnabled, pressed else {
                return
            }

            self.fireMomentaryTrigger(.consumerKey(usage), deviceID: deviceID, duringHold: duringHold)
        }

        eventTapController.shouldHandleConsumerKey = { [weak self] usage in
            guard let self else {
                return false
            }

            let keyboardID = self.deviceRegistry.activeKeyboard?.id ?? self.settingsStore.defaultKeyboardID
            let action = self.settingsStore.resolved(.consumerKey(usage), deviceID: keyboardID)
            return action.isSupported && (!action.isPushToTalk || self.handy.isReady)
        }

        eventTapController.shouldHandleThumbWheel = { [weak self] delta in
            guard let self else { return false }
            let action = self.action(for: self.wheelTrigger(for: delta > 0 ? .right : .left))
            return action.isSupported && (!action.isPushToTalk || self.handy.isReady)
        }

        eventTapController.shouldHandleSideButton = { [weak self] trigger, stillHeld in
            guard let self else {
                return false
            }

            let sideButtonAction = self.action(for: trigger)
            guard sideButtonAction.isSupported else {
                return false
            }
            if sideButtonAction.isPushToTalk {
                // Only takes the click while Handy is open. Otherwise the click
                // goes through as the ordinary back-button click it is printed with.
                return stillHeld && self.handy.isReady
            }
            return true
        }

        handy.onPresenceUpdate = { [weak self] in
            guard let self else { return }
            if !self.handy.isHolding {
                self.holdingOwner = nil
                self.holdingTrigger = nil
                self.holdingDeviceID = nil
            }
            self.syncThumbButton()
            self.handyItem?.title = self.handyMenuTitle()
        }
    }

    private func currentDeviceID() -> String {
        deviceRegistry.activeDevice?.id ?? settingsStore.defaultDeviceID
    }

    private func action(for trigger: Trigger) -> Action {
        settingsStore.resolved(trigger, deviceID: currentDeviceID())
    }

    /// Fires whatever a tap-like control is bound to — a wheel tick or a key
    /// on the function row. Handy PTT toggles here instead of holding, since
    /// a tap has no separate release to end the hold on.
    private func fireMomentaryTrigger(_ trigger: Trigger, deviceID: String, duringHold: Bool) {
        let action = settingsStore.resolved(trigger, deviceID: deviceID)

        if action.isPushToTalk {
            // A wheel tick or media key must not end a button's hold, nor start
            // a new recording after it if the tap was made while it was down.
            guard !duringHold, holdingOwner == nil, handy.isReady else {
                return
            }
            handy.togglePTT()
            holdingTrigger = handy.isHolding ? trigger : nil
            holdingDeviceID = handy.isHolding ? deviceID : nil
            syncThumbButton()
            return
        }

        if let volume = systemActionSender.perform(action) {
            volumeHUDController.show(volume: volume)
        }
    }

    /// One tick of the thumb wheel.
    ///
    /// Dictation is never held back for a moment: waiting for the flick to
    /// finish would mean the microphone opening late. Volume responds on the
    /// first whole step and combines subsequent steps in the same frame.
    private func handleWheelTick(direction: WheelCoalescer.Direction, deviceID: String, duringHold: Bool) {
        let trigger = wheelTrigger(for: direction)

        let action = settingsStore.resolved(trigger, deviceID: deviceID)
        if action.isPushToTalk {
            // Even an ignored reversal ends a partial step. Keep earned steps on their deadline.
            wheelCoalescer.discardRemainder(for: deviceID)
            fireMomentaryTrigger(trigger, deviceID: deviceID, duringHold: duringHold)
            return
        }

        fastVolume = action == .volumeUp || action == .volumeDown
        wheelCoalescer.sensitivity = settingsStore.wheelSensitivity
        wheelCoalescer.add(direction: direction, deviceID: deviceID,
                           immediate: fastVolume && wheelDeadline == nil)
    }

    private func resetWheel() {
        wheelDeadline?.cancel()
        wheelDeadline = nil
        wheelCoalescer.reset()
    }

    private func wheelTrigger(for direction: WheelCoalescer.Direction) -> Trigger {
        let swapped = settingsStore.reverseWheel

        switch direction {
        case .right:
            return swapped ? .thumbWheelLeft : .thumbWheelRight
        case .left:
            return swapped ? .thumbWheelRight : .thumbWheelLeft
        }
    }

    /// A whole flick of the wheel: the action fires once per step, and the
    /// volume window is drawn once, showing where the volume ended up.
    private func fireWheelBatch(_ batch: WheelCoalescer.Batch) {
        let action = settingsStore.resolved(wheelTrigger(for: batch.direction), deviceID: batch.deviceID)

        guard action.isSupported, !action.isPushToTalk else {
            return
        }

        if action == .volumeUp || action == .volumeDown {
            let steps = action == .volumeUp ? batch.steps : -batch.steps
            if let volume = mediaKeySender.changeVolume(steps: steps) {
                volumeHUDController.show(volume: volume)
            }
            return
        }

        // A second Cmd+Tab goes straight back, so a flick switches apps once.
        let steps = action == .previousApp ? 1 : batch.steps
        for _ in 0..<steps { systemActionSender.perform(action) }
    }

    /// The store has already rolled back the edit, even if it could not read
    /// the file. Refresh the menu from the store and show the warning only once.
    private func reportSettingsSaveFailure(_ message: String) {
        if remappingEnabled != settingsStore.isEnabled {
            remappingEnabled = settingsStore.isEnabled
        }
        updateMenu()

        guard !hasReportedSaveFailure else {
            return
        }
        hasReportedSaveFailure = true

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Better Options could not save your settings"
        alert.informativeText = """
        Your change was undone, because it could not be written to \
        \(settingsStore.fileURL.path).

        \(message)
        """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Fires whatever a held button (the side button or the thumb button) is
    /// bound to. Handy PTT holds for exactly as long as the button is down,
    /// same as it always has; any other action fires once, on press.
    private func fireHoldTrigger(_ trigger: Trigger, pressed: Bool, deviceID: String, owner: UUID) {
        // Only the control that began a hold ends it, and it always does, even
        // if Handy just quit or the control was rebound mid-hold: otherwise the
        // recording never ends, or a second dictation button cuts it short.
        guard pressed else {
            if holdingTrigger == trigger, holdingOwner == owner {
                holdingOwner = nil
                holdingTrigger = nil
                holdingDeviceID = nil
                handy.releaseHold()
                syncThumbButton()
            }
            return
        }

        let buttonAction = settingsStore.resolved(trigger, deviceID: deviceID)

        guard buttonAction.isPushToTalk else {
            if let volume = systemActionSender.perform(buttonAction) {
                volumeHUDController.show(volume: volume)
            }
            return
        }

        // A hold already running belongs to whichever control started it.
        guard handy.isReady, !handy.isHolding else {
            return
        }

        handy.startHold()
        if handy.isHolding {
            holdingTrigger = trigger
            holdingOwner = owner
            holdingDeviceID = deviceID
        }
    }

    /// Both symbols are drawn into one image, which is what 0.2 did and why it
    /// reached for the drawing calls at all. The picture is the point — this
    /// app remaps a keyboard and a mouse, and the icon says so at a glance.
    /// Marked as a template so macOS colours it to suit a light or dark menu
    /// bar rather than it being painted one fixed colour.
    private static func menuBarIcon() -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
        guard let keyboard = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration),
              let mouse = NSImage(systemSymbolName: "computermouse", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else {
            return nil
        }

        // The mouse sits to the right and slightly taller than the keyboard,
        // overlapping its edge, so the pair reads as one mark rather than two
        // icons that happen to be next to each other.
        let keyboardSize = NSSize(width: 15, height: 10)
        let mouseSize = NSSize(width: 7, height: 12)
        let overlap: CGFloat = 2
        let size = NSSize(
            width: keyboardSize.width + mouseSize.width - overlap,
            height: mouseSize.height
        )

        let icon = NSImage(size: size)
        icon.lockFocus()
        keyboard.draw(in: NSRect(
            x: 0,
            y: (size.height - keyboardSize.height) / 2,
            width: keyboardSize.width,
            height: keyboardSize.height
        ))
        mouse.draw(in: NSRect(
            x: size.width - mouseSize.width,
            y: 0,
            width: mouseSize.width,
            height: mouseSize.height
        ))
        icon.unlockFocus()
        icon.isTemplate = true

        return icon
    }

    private func buildMenu() {
        // A fixed square slot, the width 0.2 took. Left to size itself the
        // slot grows with the icon and shoves everything else along the bar.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        let menu = NSMenu()
        statusMenu = menu

        let deviceStatusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        deviceStatusItem.isEnabled = false
        menu.addItem(deviceStatusItem)
        self.deviceStatusItem = deviceStatusItem

        let remapToggleItem = NSMenuItem(title: "Remapping Enabled", action: #selector(toggleRemapping), keyEquivalent: "")
        remapToggleItem.target = self
        menu.addItem(remapToggleItem)
        self.remapToggleItem = remapToggleItem

        let resetItem = NSMenuItem(title: "Reset to Defaults", action: #selector(resetToDefaults), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let permissionsItem = NSMenuItem(title: "", action: #selector(requestAccessibilityPermissions), keyEquivalent: "")
        permissionsItem.target = self
        menu.addItem(permissionsItem)
        self.permissionsItem = permissionsItem

        let handyItem = NSMenuItem(title: "", action: #selector(refreshHandyStatus), keyEquivalent: "")
        handyItem.target = self
        menu.addItem(handyItem)
        self.handyItem = handyItem

        let volumePreviewItem = NSMenuItem(title: "Show Volume HUD", action: #selector(showVolumeHUDPreview), keyEquivalent: "")
        volumePreviewItem.target = self
        menu.addItem(volumePreviewItem)

        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let accessibilitySettingsItem = NSMenuItem(title: "Open Accessibility Settings", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        accessibilitySettingsItem.target = self
        menu.addItem(accessibilitySettingsItem)
        self.accessibilitySettingsItem = accessibilitySettingsItem

        let quick = NSMenuItem(title: "", action: #selector(quickSwitch), keyEquivalent: "")
        quick.target = self
        quick.isHidden = true
        quickItem = quick
        menu.addItem(quick)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit Better Options", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func finishMenuSetup(startHardware: Bool) {
        // Allow AppKit to finish laying out its initial status item snapshots
        // before assigning the button or connecting the synchronous HID driver.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.statusItem?.menu = self.statusMenu
            self.statusButton = self.statusItem?.button
            self.statusButton?.imagePosition = .imageOnly
            self.statusButton?.imageScaling = .scaleProportionallyDown
            self.updateBatteryTitle()
            if startHardware { self.thumbButton.start() }
        }
    }

    /// The thumb button is only taken off the mouse while it has a job here;
    /// otherwise it keeps typing Cmd+Tab as it was built to. Dictation counts
    /// as a job only while Handy is open, the same rule the side button uses.
    private func syncThumbButton() {
        let action = self.action(for: .thumbButton)
        // Preserve the release even when the new app has no thumb mapping.
        if holdingTrigger == .thumbButton && handy.isHolding { return }
        thumbButton.isWanted = remappingEnabled
            && action.isSupported
            && (!action.isPushToTalk || handy.isReady || handy.isRestarting)
    }

    /// Gives the thumb button back to the mouse before the app goes away, or it
    /// would do nothing at all until the mouse reconnects.
    func handBackThumbButton() {
        thumbButton.stop()
    }

    @objc private func quickSwitch() {
        guard let target = thumbButton.hardware.quickTarget else { return }
        thumbButton.hardware.switchBoth(target)
        batteryHUD.show(title: "Easy-Switch", message: thumbButton.hardware.switchNotice)
    }

    private func updateBatteryTitle() {
        if let target = thumbButton.hardware.quickTarget {
            quickItem?.title = "Switch mouse to \(target.mouse + 1) and keyboard to \(target.keyboard + 1)"
            quickItem?.isHidden = !thumbButton.hardware.ready(target)
        } else {
            quickItem?.isHidden = true
        }
        let hardware = thumbButton.hardware
        let devices = deviceRegistry.connected.flatMap { device -> [String] in
            let ids = hardware.ids(for: device.id)
            guard !ids.isEmpty else { return [device.name] }
            return ids.map { id in
                guard let state = hardware.states[id], state.battery != nil else { return hardware.name(id) }
                return "\(hardware.name(id)) \(state.batteryLabel)"
            }
        }
        deviceStatusItem?.title = devices.isEmpty ? "No devices detected" : devices.joined(separator: "  ·  ")
        let low = thumbButton.hardware.states.values.contains(where: { $0.low })
        statusButton?.image = low ? NSImage(systemSymbolName: "battery.25", accessibilityDescription: "Low battery") : regularIcon
        statusButton?.toolTip = deviceStatusItem?.title
    }

    private func updateMenu() {
        syncThumbButton()
        let accessibilityGranted = eventTapController.hasAccessibilityPermission
        let inputMonitoringGranted = deviceMonitor.hasInputMonitoring
        let tapReady = eventTapController.isTapInstalled

        updateBatteryTitle()
        deviceStatusItem?.toolTip = deviceMonitor.hasMatchedDevice ? "Device connected" : "No matched device detected"

        // The line says what picking it will do, which is how 0.2 read.
        remapToggleItem?.title = remappingEnabled ? "Disable Remapping" : "Enable Remapping"
        remapToggleItem?.state = remappingEnabled ? .on : .off
        remapToggleItem?.isEnabled = accessibilityGranted && tapReady

        // Both permissions matter and they are granted in different places:
        // without Accessibility nothing can be remapped, without Input
        // Monitoring the mouse and keyboard are invisible and every control
        // silently does nothing. One line names whichever is still missing.
        var missingPermissions: [String] = []
        if !accessibilityGranted {
            missingPermissions.append("Accessibility")
        }
        if !inputMonitoringGranted {
            missingPermissions.append("Input Monitoring")
        }

        if missingPermissions.isEmpty {
            permissionsItem?.title = "Accessibility granted"
            permissionsItem?.isEnabled = false
            accessibilitySettingsItem?.isHidden = true
        } else if accessibilityGranted {
            permissionsItem?.title = "Grant: " + missingPermissions.joined(separator: ", ")
            permissionsItem?.isEnabled = true
            accessibilitySettingsItem?.isHidden = true
        } else {
            permissionsItem?.title = missingPermissions.count > 1
                ? "Grant: " + missingPermissions.joined(separator: ", ")
                : "Accessibility permission required"
            permissionsItem?.isEnabled = true
            accessibilitySettingsItem?.isHidden = false
        }

        handyItem?.title = handyMenuTitle()
    }

    private func handyMenuTitle() -> String {
        if handy.isRestarting { return "Handy: restarting" }
        return handy.isRunning ? "Handy: ready" : "Handy: not running"
    }

    /// Keeps the list the settings window offers in step with what is plugged
    /// in right now — the mouse, the keyboard, or both.
    private func syncDeviceRegistry() {
        let connected = deviceMonitor.connectedKnownDevices
        let connectedIDs = Set(connected.map(\.id))

        for device in deviceRegistry.connected where !connectedIDs.contains(device.id) {
            deviceRegistry.remove(id: device.id)
        }

        for device in connected {
            deviceRegistry.register(name: device.model, type: device.type)
        }
    }

    @objc
    private func openSettings() {
        syncDeviceRegistry()
        thumbButton.hardware.refresh()
        settingsWindowController.show()
    }

    @objc
    private func toggleRemapping() {
        remappingEnabled.toggle()
    }

    @objc
    private func resetToDefaults() {
        settingsStore.resetToDefaults(deviceID: deviceRegistry.activeDevice?.id)
    }

    /// Picking the permissions line asks for whichever one is still missing.
    @objc
    private func requestAccessibilityPermissions() {
        guard eventTapController.hasAccessibilityPermission else {
            evaluateAccessibilityPermissions(promptIfNeeded: true)
            return
        }

        openInputMonitoringSettings()
    }

    private func beginAccessibilityPolling() {
        guard accessibilityPollingTimer == nil else {
            return
        }

        accessibilityPollingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }

                guard self.eventTapController.hasAccessibilityPermission else {
                    self.updateMenu()
                    return
                }

                timer.invalidate()
                self.accessibilityPollingTimer = nil
                self.eventTapController.start()
                self.updateMenu()
            }
        }
    }

    private func evaluateAccessibilityPermissions(promptIfNeeded: Bool) {
        if eventTapController.hasAccessibilityPermission {
            accessibilityPollingTimer?.invalidate()
            accessibilityPollingTimer = nil
            eventTapController.start()
            updateMenu()
            return
        }

        // Without Accessibility nothing can be posted, so a hold has no way to
        // end on its own. Try to let go anyway before the door closes.
        releaseHeldControls()

        guard promptIfNeeded else {
            updateMenu()
            return
        }

        UserDefaults.standard.set(true, forKey: DefaultsKey.hasShownAccessibilityPrompt)
        _ = eventTapController.requestAccessibilityPermission()
        beginAccessibilityPolling()
        updateMenu()
    }

    @objc
    private func refreshHandyStatus() {
        handy.refreshConfiguration()
        updateMenu()
    }

    @objc
    private func showVolumeHUDPreview() {
        volumeHUDController.show(volume: mediaKeySender.currentSystemVolume() ?? 0.5)
    }

    @objc
    private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc
    private func openInputMonitoringSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc
    private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
