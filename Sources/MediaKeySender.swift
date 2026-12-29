import AudioToolbox
import AppKit

// Test doubles implement every I/O operation. The decision to send a fallback
// key lives here so a missing display value cannot trigger another write.
protocol VolumeOutput {
    func defaultOutputDeviceID() -> AudioObjectID?
    func hasVolume(for id: AudioObjectID, channel: UInt32) -> Bool
    func readVolume(for id: AudioObjectID, channel: UInt32) -> Float?
    func writeVolume(_ value: Float, for id: AudioObjectID, channel: UInt32) -> Bool
    func clearMuteIfNeeded(for id: AudioObjectID)
    func sendMediaKey(_ keyCode: Int)
}

extension VolumeOutput {
    func changeVolume(steps: Int) -> Float? {
        guard let id = defaultOutputDeviceID() else { return fallback(steps: steps, original: nil, channels: []) }

        // Collect the original levels before any write can affect another channel.
        let delta = Float(steps) / 16
        var targets: [(channel: UInt32, level: Float)] = []
        let channels = volumeChannels(for: id)
        for channel in channels {
            guard let level = readVolume(for: id, channel: channel) else {
                return fallback(steps: steps, original: id, channels: channels)
            }
            targets.append((channel, min(max(level + delta, 0), 1)))
        }

        var applied = 0
        for target in targets {
            if writeVolume(target.level, for: id, channel: target.channel) {
                applied += 1
            }
        }
        guard applied > 0 else { return fallback(steps: steps, original: id, channels: channels) }
        guard applied == targets.count else {
            // The refused channel may still be louder. Never repeat a partial adjustment.
            return peakVolume(for: id, channels: channels)
        }
        let volume = targets.reduce(Float(0)) { max($0, $1.level) }
        if volume > 0 { clearMuteIfNeeded(for: id) }
        return volume
    }

    private func fallback(steps: Int, original: AudioObjectID?, channels: [UInt32]) -> Float? {
        // Media keys follow the current default. Stop if the destination changes.
        let soundUp = 0, soundDown = 1
        for _ in 0..<steps.magnitude {
            guard defaultOutputDeviceID() == original else { return nil }
            sendMediaKey(steps > 0 ? soundUp : soundDown)
        }
        guard let original, defaultOutputDeviceID() == original else { return nil }
        return peakVolume(for: original, channels: channels)
    }

    func currentSystemVolume() -> Float? {
        guard let id = defaultOutputDeviceID() else { return nil }
        return peakVolume(for: id, channels: volumeChannels(for: id))
    }

    private func peakVolume(for id: AudioObjectID, channels: [UInt32]) -> Float? {
        let levels = channels.compactMap { readVolume(for: id, channel: $0) }
        guard levels.count == channels.count else { return nil }
        return levels.max()
    }

    private func volumeChannels(for id: AudioObjectID) -> [UInt32] {
        let master = kAudioObjectPropertyElementMain
        if hasVolume(for: id, channel: master) { return [master] }
        return [1, 2].filter { hasVolume(for: id, channel: $0) }
    }
}

final class MediaKeySender: VolumeOutput {
    private func volumeAddress(_ channel: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: channel
        )
    }

    func hasVolume(for id: AudioObjectID, channel: UInt32) -> Bool {
        var address = volumeAddress(channel)
        return AudioObjectHasProperty(id, &address)
    }

    func readVolume(for id: AudioObjectID, channel: UInt32) -> Float? {
        var address = volumeAddress(channel)
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &volume)
        guard status == noErr, size == MemoryLayout<Float32>.size, volume.isFinite else { return nil }
        return volume
    }

    func writeVolume(_ value: Float, for id: AudioObjectID, channel: UInt32) -> Bool {
        var address = volumeAddress(channel)
        var volume = value
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(id, &address, 0, nil, size, &volume) == noErr
    }

    func defaultOutputDeviceID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(0)
        var dataSize = UInt32(MemoryLayout<AudioObjectID>.size)

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &deviceID
        )

        guard status == noErr, deviceID != 0 else {
            return nil
        }

        return deviceID
    }

    func clearMuteIfNeeded(for outputDeviceID: AudioObjectID) {
        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectHasProperty(outputDeviceID, &muteAddress) else {
            return
        }

        var unmuted: UInt32 = 0
        let dataSize = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectSetPropertyData(
            outputDeviceID,
            &muteAddress,
            0,
            nil,
            dataSize,
            &unmuted
        )
    }

    /// Posts a system-defined media key press+release, the same way the real
    /// key does. Not `private`: `SystemActionSender` reuses it for the keys
    /// that have no CoreAudio call to fall back to (mute, brightness,
    /// playback).
    func sendMediaKey(_ keyCode: Int) {
        postSystemDefinedEvent(keyCode: keyCode, isDown: true)
        postSystemDefinedEvent(keyCode: keyCode, isDown: false)
    }

    private func postSystemDefinedEvent(keyCode: Int, isDown: Bool) {
        let keyState = isDown ? 0xA : 0xB
        let data1 = (keyCode << 16) | (keyState << 8)

        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ) else {
            return
        }

        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
