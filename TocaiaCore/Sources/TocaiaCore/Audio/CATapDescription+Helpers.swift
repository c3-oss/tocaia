import Foundation
import CoreAudio
import AudioToolbox

enum CoreAudioTapBridge {
    static func currentProcessObjectID() throws -> AudioObjectID {
        var pid: pid_t = getpid()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var processObjectID: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout.size(ofValue: pid)),
            &pid,
            &size,
            &processObjectID
        )
        guard status == noErr else { throw AudioCaptureError.processTapFailed(status) }
        return processObjectID
    }

    static func createGlobalTap(excluding excludingProcesses: [AudioObjectID]) throws -> AudioObjectID {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excludingProcesses)
        description.name = "Tocaia System Audio Tap"
        description.uuid = UUID()
        description.isPrivate = true
        description.isMixdown = true
        description.muteBehavior = .unmuted

        var tapID: AudioObjectID = kAudioObjectUnknown
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw AudioCaptureError.processTapFailed(status) }
        return tapID
    }

    static func tapUID(of tapID: AudioObjectID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uidCF: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &uidCF)
        guard status == noErr, let uid = uidCF?.takeRetainedValue() else {
            throw AudioCaptureError.processTapFailed(status)
        }
        return uid as String
    }

    static func streamFormat(of tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &asbd)
        guard status == noErr else { throw AudioCaptureError.processTapFailed(status) }
        return asbd
    }

    static func createAggregateDevice(wrappingTapUID tapUID: String) throws -> AudioDeviceID {
        let aggregateUID = "app.tocaia.system-audio.\(UUID().uuidString)"
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "Tocaia System Audio",
            kAudioAggregateDeviceUIDKey as String: aggregateUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceTapAutoStartKey as String: false,
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapUIDKey as String: tapUID,
                    kAudioSubTapDriftCompensationKey as String: false,
                ]
            ],
        ]

        var aggregateDeviceID: AudioDeviceID = kAudioObjectUnknown
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateDeviceID)
        guard status == noErr else { throw AudioCaptureError.aggregateDeviceFailed(status) }
        return aggregateDeviceID
    }

    static func destroyAggregateDevice(_ deviceID: AudioDeviceID) {
        guard deviceID != kAudioObjectUnknown else { return }
        _ = AudioHardwareDestroyAggregateDevice(deviceID)
    }

    static func destroyTap(_ tapID: AudioObjectID) {
        guard tapID != kAudioObjectUnknown else { return }
        _ = AudioHardwareDestroyProcessTap(tapID)
    }
}
