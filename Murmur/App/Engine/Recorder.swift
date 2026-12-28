import AVFoundation
import CoreAudio
import os

/// Records the microphone as 16 kHz mono, which is what the speech model reads.
/// The microphone is open only between start and stop.
final class Recorder: @unchecked Sendable {
    enum Failure: Error { case noMicrophone, format }
    private let queue = DispatchQueue(label: "murmur.recorder", qos: .userInteractive)
    private let samples = OSAllocatedUnfairLock(initialState: [Float]())
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var device = ""
    static let rate = 16_000.0
    /// 0…1 loudness, about 20 times a second, on the main thread.
    var onLevel: (@MainActor (Float) -> Void)?
    var onFailure: (@MainActor (Error) -> Void)?

    func start(device: String) {
        queue.async { [self] in
            samples.withLock { $0.removeAll(keepingCapacity: true) }
            self.device = device
            do { try open() } catch { close(); DispatchQueue.main.async { MainActor.assumeIsolated { self.onFailure?(error) } } }
        }
    }

    /// Queued at once, so a new recording started right after can't be the one stopped.
    func stop(_ done: @escaping @Sendable ([Float]) -> Void = { _ in }) {
        queue.async { [self] in close(); done(samples.withLock { let s = $0; $0 = []; return s }) }
    }
    func stop() async -> [Float] { await withCheckedContinuation { c in stop { c.resume(returning: $0) } } }

    private func open() throws {
        let engine = AVAudioEngine(), input = engine.inputNode
        if !device.isEmpty, var id = Self.deviceID(device), let unit = input.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0 else { throw Failure.noMicrophone }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.rate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: target) else { throw Failure.format }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 20), format: source) { [weak self] buffer, _ in
            self?.append(buffer, converter, target)
        }
        engine.prepare(); try engine.start()
        self.engine = engine
        // Headphones connected or removed mid-sentence: carry on with the new input.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            queue.async {
                guard self.engine === engine, !engine.isRunning else { return }
                self.close()
                do { try self.open() } catch { DispatchQueue.main.async { MainActor.assumeIsolated { self.onFailure?(error) } } }
            }
        }
    }

    private func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
    }

    private func append(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter, _ target: AVAudioFormat) {
        let room = AVAudioFrameCount(Double(buffer.frameLength) * Self.rate / buffer.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: room) else { return }
        var used = false
        converter.convert(to: out, error: nil) { _, status in
            if used { status.pointee = .noDataNow; return nil }
            used = true; status.pointee = .haveData; return buffer
        }
        guard out.frameLength > 0, let data = out.floatChannelData?[0] else { return }
        let chunk = Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
        samples.withLock { $0.append(contentsOf: chunk) }
        let rms = (chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
        // -55 dB (quiet room) to -15 dB (close speech) fills the bars.
        let level = max(0, min(1, (20 * log10(max(rms, 1e-7)) + 55) / 40))
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onLevel?(level) } }
    }

    static func microphones() -> [(id: String, name: String)] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map { ($0.uniqueID, $0.localizedName) }
    }
    private static func deviceID(_ uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size), name = uid as CFString
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr && id != 0 ? id : nil
    }
}
