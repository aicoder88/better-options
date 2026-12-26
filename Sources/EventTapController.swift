import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

final class EventTapController {
    typealias Callback = () -> Void

    private let deviceMonitor: HIDDeviceMonitor

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Whether each side button's press was taken rather than passed on. Its
    /// release has to go the same way, whatever has changed in between.
    private var sideButtonPairing = SideButtonPairing()
    private var mediaPairing = MediaKeyPairing()

    var onStateChange: Callback?
    var isEnabled = true

    /// Asked before swallowing a side-button press: true means "something is
    /// bound to it and ready to run, take the event instead of letting it
    /// through as a browser-back click." The caller decides what "ready"
    /// means per action (Handy only says yes while it's actually running).
    var shouldHandleSideButton: ((Trigger, Bool) -> Bool)?
    var onButton: ((Trigger, Bool, UUID) -> Void)?
    private var owners: [Int64: UUID] = [:]

    /// Asked before swallowing a function-row key on the keyboard: true means
    /// that key has been pointed at something other than what it is printed
    /// with, so the Mac's own copy of the press must not fire on top of it.
    var shouldHandleConsumerKey: ((UInt32) -> Bool)?

    /// Asked before swallowing a sideways wheel tick: true means the wheel has
    /// been pointed at something this build can carry out. With the wheel left
    /// on Default (Pass Through) it must not be swallowed, or the wheel does
    /// nothing at all instead of scrolling sideways.
    ///
    /// Use the mouse's direction. macOS can invert the Quartz scroll delta.
    var shouldHandleThumbWheel: ((Int) -> Bool)?

    init(deviceMonitor: HIDDeviceMonitor) {
        self.deviceMonitor = deviceMonitor
    }

    var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    var isTapInstalled: Bool {
        eventTap != nil
    }

    @discardableResult
    func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        guard hasAccessibilityPermission else {
            onStateChange?()
            return
        }

        installTapIfNeeded()
        onStateChange?()
    }

    private func installTapIfNeeded() {
        guard eventTap == nil else {
            return
        }

        let mask =
            CGEventMask(1 << CGEventType.scrollWheel.rawValue) |
            CGEventMask(1 << CGEventType.otherMouseDown.rawValue) |
            CGEventMask(1 << CGEventType.otherMouseUp.rawValue) |
            CGEventMask(1 << Self.systemDefinedEventType) |
            CGEventMask(1 << CGEventType.tapDisabledByTimeout.rawValue) |
            CGEventMask(1 << CGEventType.tapDisabledByUserInput.rawValue)

        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: context
        ) else {
            onStateChange?()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    // Quartz owns the incoming event. Only a new replacement would need a retain.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Stop the hold now. A later Quartz up must still match its down.
            for button in sideButtonPairing.swallowedButtons {
                if let trigger = Trigger.mouseButton(button), let owner = owners.removeValue(forKey: button) {
                    onButton?(trigger, false, owner)
                }
            }
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        case .scrollWheel:
            return handleScroll(event)
        case .otherMouseDown:
            return handlePotentialPTTMouseEvent(event, pressed: true)
        case .otherMouseUp:
            return handlePotentialPTTMouseEvent(event, pressed: false)
        default:
            guard type.rawValue == Self.systemDefinedEventType else {
                return Unmanaged.passUnretained(event)
            }
            return handlePotentialConsumerKeyEvent(event)
        }
    }

    /// The media keys arrive as this kind of event, which `CGEventType` has no
    /// name for.
    private static let systemDefinedEventType: UInt32 = 14
    /// Within a system-defined event, the one flavour that means a media key.
    private static let mediaKeySubtype = 8

    /// Swallows a function-row key only when it has been pointed somewhere
    /// else and the keyboard itself just sent it. Anything else — another
    /// keyboard, an unbound key, the remap switched off — goes through
    /// untouched, so the keys keep doing what they are printed with.
    private func handlePotentialConsumerKeyEvent(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()),
              let nsEvent = NSEvent(cgEvent: event),
              nsEvent.subtype.rawValue == Self.mediaKeySubtype else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = Int((data1 & 0xFFFF_0000) >> 16)
        guard let usage = ConsumerKey.usage(forSystemKeyCode: keyCode) else {
            return Unmanaged.passUnretained(event)
        }
        let swallowed = mediaPairing.swallow(usage, flags: data1) {
            deviceMonitor.consumeConsumerPress(usage, within: 0.2) && isEnabled
                && (shouldHandleConsumerKey?(usage) ?? false)
        }
        return swallowed ? nil : Unmanaged.passUnretained(event)
    }

    private func handleScroll(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard deviceMonitor.hasMatchedDevice else {
            return Unmanaged.passUnretained(event)
        }

        let horizontalDelta = horizontalScrollDelta(for: event)
        guard horizontalDelta != 0 else {
            return Unmanaged.passUnretained(event)
        }

        guard let delta = deviceMonitor.consumeWheelDelta(), isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        guard shouldHandleThumbWheel?(delta) ?? false else {
            return Unmanaged.passUnretained(event)
        }

        return nil
    }

    private func horizontalScrollDelta(for event: CGEvent) -> Int64 {
        let delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        if delta != 0 {
            return delta
        }

        let pointDelta = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        if pointDelta != 0 {
            return pointDelta
        }

        let fixedPointDelta = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2)
        if fixedPointDelta != 0 {
            return fixedPointDelta
        }

        return 0
    }

    private func handlePotentialPTTMouseEvent(_ event: CGEvent, pressed: Bool) -> Unmanaged<CGEvent>? {
        let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
        guard let trigger = Trigger.mouseButton(buttonNumber) else {
            return Unmanaged.passUnretained(event)
        }

        // A swallowed press has its release swallowed too, even if dictation
        // became unavailable in between: half a click is how a stray
        // browser-back lands at the end of a sentence. A press that went
        // through has its release go through, or the button stays held.
        // An up also discards a late HID down for an already passed click.
        let physical = deviceMonitor.consumeButtonPress(buttonNumber, within: SideButtonPairing.window)
        let swallow = sideButtonPairing.shouldSwallow(
            button: buttonNumber,
            pressed: pressed
        ) {
            guard let physical, isEnabled else { return false }
            return shouldHandleSideButton?(trigger, physical.state == .held) ?? false
        }
        if pressed { owners[buttonNumber] = swallow ? physical?.owner : nil }
        let owner = pressed ? owners[buttonNumber] : owners.removeValue(forKey: buttonNumber)
        if swallow, let owner { onButton?(trigger, pressed, owner) }
        return swallow ? nil : Unmanaged.passUnretained(event)
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }

        let controller = Unmanaged<EventTapController>.fromOpaque(userInfo).takeUnretainedValue()
        return controller.handle(type: type, event: event)
    }
}
