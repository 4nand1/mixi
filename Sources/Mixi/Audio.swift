import AppKit
import CoreAudio

// MARK: - Property helpers

func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector,
                               mScope: kAudioObjectPropertyScopeGlobal,
                               mElement: kAudioObjectPropertyElementMain)
}

func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T {
    var addr = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
    }
    return status == noErr ? value : initial
}

let system = AudioObjectID(kAudioObjectSystemObject)

func processObjects() -> [AudioObjectID] {
    var addr = address(kAudioHardwarePropertyProcessObjectList), size = UInt32(0)
    guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

func defaultOutputUID() -> String? {
    let device = read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
    let uid = read(device, kAudioDevicePropertyDeviceUID, "" as CFString) as String
    return uid.isEmpty ? nil : uid
}

// MARK: - Apps

struct AudioApp: Equatable {
    let name: String
    var path: String? = nil
    var processes: [AudioObjectID]
    var playing: Bool
}

/// WebKit helpers have no .app in their path and call themselves "Safari Graphics and Media".
func displayName(_ name: String) -> String {
    name.replacingOccurrences(of: " Graphics and Media", with: "")
}

/// Helpers (browser renderers etc.) live inside their parent's bundle, so the outermost .app is the app.
func outermostApp(_ path: String) -> String? {
    path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
}

/// "/Applications/Google Chrome.app" for any path inside it, helpers included.
func appBundle(_ path: String) -> String? {
    let parts = path.split(separator: "/", omittingEmptySubsequences: true)
    guard let end = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
    return "/" + parts[...end].joined(separator: "/")
}

func audioApps() -> [AudioApp] {
    var apps: [String: AudioApp] = [:]
    for object in processObjects() {
        let pid = read(object, kAudioProcessPropertyPID, pid_t(0))
        guard pid > 0, pid != getpid() else { continue }
        var buffer = [CChar](repeating: 0, count: 4096)
        let path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
        guard let name = outermostApp(path)
            ?? NSRunningApplication(processIdentifier: pid)?.localizedName.map(displayName)
        else { continue } // ponytail: daemons without an app are hidden
        let playing = read(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
        apps[name, default: AudioApp(name: name, path: appBundle(path), processes: [], playing: false)].processes.append(object)
        if playing { apps[name]?.playing = true }
    }
    return apps.values.sorted { $0.name < $1.name }
}

// MARK: - Mixing

/// Copies interleaved stereo-or-mono input into one output buffer, scaled by `gain`.
/// `firstChannel` is the device channel where this buffer starts; channels past the second stay silent.
func mix(_ input: UnsafeBufferPointer<Float>, inChannels: Int,
         into output: UnsafeMutableBufferPointer<Float>, outChannels: Int,
         firstChannel: Int, gain: Float) {
    guard inChannels > 0, outChannels > 0 else { return }
    let inFrames = input.count / inChannels
    for frame in 0 ..< output.count / outChannels {
        for channel in 0 ..< outChannels {
            let device = firstChannel + channel
            let sample = frame < inFrames && device < 2
                ? input[frame * inChannels + min(device, inChannels - 1)] : 0
            output[frame * outChannels + channel] = sample * gain
        }
    }
}

// MARK: - Tap

struct AudioError: Error { let step: String; let status: OSStatus }

private func check(_ status: OSStatus, _ step: String) throws {
    if status != noErr { throw AudioError(step: step, status: status) }
}

/// Mutes the given processes and replays their audio at `gain`. Releasing it restores normal playback.
final class AppTap {
    let processes: [AudioObjectID]
    // ponytail: unsynchronised Float shared with the audio thread; aligned writes, no smoothing.
    let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    let inputPeak = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?

    init(processes: [AudioObjectID], output: String, gain initial: Float) throws {
        self.processes = processes
        gain.initialize(to: initial)
        inputPeak.initialize(to: 0)

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap), "create tap")

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mixi",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device), "create device")

        let gain = gain, inputPeak = inputPeak
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, inData, _, outData, _ in
            // The tap stream comes after any input streams of the output device (headset mics).
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            guard let source = inputs.last, let data = source.mData else { return }
            let input = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self),
                                            count: Int(source.mDataByteSize) / MemoryLayout<Float>.size)
            for sample in input where abs(sample) > inputPeak.pointee { inputPeak.pointee = abs(sample) }
            var first = 0
            for buffer in UnsafeMutableAudioBufferListPointer(outData) {
                guard let out = buffer.mData else { continue }
                let channels = Int(buffer.mNumberChannels)
                mix(input, inChannels: Int(source.mNumberChannels),
                    into: UnsafeMutableBufferPointer(
                        start: out.assumingMemoryBound(to: Float.self),
                        count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size),
                    outChannels: channels, firstChannel: first, gain: gain.pointee)
                first += channels
            }
        }, "create io proc")
        try check(AudioDeviceStart(device, proc), "start")
    }

    deinit {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        // ponytail: the two Floats leak (8 bytes per tap) so a late audio callback can't touch freed memory.
    }
}
