import AppKit
import CoreAudio
import Foundation
import UlmCore

/// Live PCM capture for companion visualization. Never throws into the UI.
final class CompanionAudioTap {
    let analyzer = UlmAnalyzerHandle()
    private(set) var active = false
    private(set) var statusNote: String = "Live visualizer is idle."
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var sampleRate: Double = 48_000
    private var channels: Int = 2
    private var starting = false
    private var failed = false

    var isAvailable: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    func start() {
        guard !active, !starting, !failed else { return }
        guard isAvailable else {
            statusNote = "Live visualizer needs macOS 14.2 or later."
            return
        }
        starting = true
        defer { starting = false }
        if #available(macOS 14.2, *) {
            startTap()
        }
    }

    func resetFailure() {
        failed = false
    }

    func stop() {
        guard active || tapID != kAudioObjectUnknown || aggregateID != kAudioObjectUnknown else {
            return
        }
        if #available(macOS 14.2, *) {
            stopTap()
        }
        active = false
        if statusNote.hasPrefix("Live visualizer is on") {
            statusNote = "Live visualizer is idle."
        }
    }

    @available(macOS 14.2, *)
    private func startTap() {
        stopTap()
        var excluded: [AudioObjectID] = []
        if let selfProcess = translatePID(ProcessInfo.processInfo.processIdentifier) {
            excluded.append(selfProcess)
        }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        description.name = "Ulm Companion Visualizer"
        description.uuid = UUID()
        description.isPrivate = true

        var createdTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &createdTap)
        guard tapStatus == noErr, createdTap != kAudioObjectUnknown else {
            failed = true
            statusNote = permissionNote(for: tapStatus)
            return
        }
        tapID = createdTap

        let tapUID = description.uuid.uuidString
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ulm Companion Tap",
            kAudioAggregateDeviceUIDKey: "design.ulm.companion-tap.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard aggStatus == noErr, device != kAudioObjectUnknown else {
            statusNote = "Could not open a companion audio tap (\(aggStatus))."
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
            return
        }
        aggregateID = device
        readFormat()

        var proc: AudioDeviceIOProcID?
        let procStatus = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateID, nil) {
            [weak self] _, inputData, _, _, _ in
            self?.consume(inputData)
        }
        guard procStatus == noErr, let proc else {
            statusNote = "Could not start companion audio capture (\(procStatus))."
            stopTap()
            return
        }
        ioProcID = proc
        let startStatus = AudioDeviceStart(aggregateID, proc)
        guard startStatus == noErr else {
            failed = true
            statusNote = permissionNote(for: startStatus)
            stopTap()
            return
        }
        active = true
        statusNote = "Live visualizer is on for Spotify and YouTube Music."
    }

    @available(macOS 14.2, *)
    private func stopTap() {
        if aggregateID != kAudioObjectUnknown, let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        }
        ioProcID = nil
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        active = false
    }

    private func consume(_ inputData: UnsafePointer<AudioBufferList>?) {
        guard let inputData else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard let first = buffers.first, let data = first.mData else { return }
        let bytes = Int(first.mDataByteSize)
        let count = bytes / MemoryLayout<Float>.size
        guard count > 0 else { return }
        let pointer = data.bindMemory(to: Float.self, capacity: count)
        let samples = Array(UnsafeBufferPointer(start: pointer, count: count))
        let channelCount = max(Int(first.mNumberChannels), 1)
        analyzer.push(samples: samples, channels: channelCount, sampleRate: Int(sampleRate))
        channels = channelCount
    }

    private func readFormat() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(aggregateID, &address, 0, nil, &size, &format)
        if status == noErr {
            if format.mSampleRate > 0 {
                sampleRate = format.mSampleRate
            }
            if format.mChannelsPerFrame > 0 {
                channels = Int(format.mChannelsPerFrame)
            }
        }
    }

    private func translatePID(_ pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var processID = pid
        var objectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &processID,
            &size,
            &objectID
        )
        guard status == noErr, objectID != kAudioObjectUnknown else { return nil }
        return objectID
    }

    private func permissionNote(for status: OSStatus) -> String {
        if status == OSStatus(kAudioHardwareIllegalOperationError) || status == -1 {
            return "Allow System Audio Recording for Ulm in System Settings › Privacy › Screen & System Audio Recording."
        }
        return "Live visualizer needs System Audio Recording permission. Status \(status)."
    }
}
