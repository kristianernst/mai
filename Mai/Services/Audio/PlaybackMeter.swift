import AVFoundation
import MediaToolbox
import Synchronization

/// One tap per queue item. Its render thread owns the filter state. Only the
/// enable flag and the timestamped, packed readings cross to the UI thread.
final class PlaybackMeter {
    private let enabled = Atomic<Bool>(false)
    var isEnabled: Bool {
        get { enabled.load(ordering: .relaxed) }
        set { enabled.store(newValue, ordering: .relaxed) }
    }

    // Audio can be decoded ahead of playback. Keep 3.2 seconds at 40 Hz.
    // A single atomic word publishes each bin and its three channels together.
    private static let binsPerSecond = 40.0
    private let history = InlineArray<128, Atomic<UInt64>> { _ in Atomic<UInt64>(0) }
    private var framesPerBin = 0.0
    private var partialIndex = -1
    private var partialFrames = 0
    private var partialPower = SIMD3<Float>.zero
    private var low = SIMD2<Float>.zero
    private var lowerMid = SIMD2<Float>.zero
    private var highTail = SIMD2<Float>.zero
    private var bassCoefficient: Float = 0
    private var midCoefficient: Float = 0

    func levels(at seconds: Double) -> SIMD3<Float>? {
        guard isEnabled, let index = bin(at: seconds) else { return nil }
        // Allow one bin of jitter. Never borrow a future transient.
        for offset in 0...1 where index >= offset {
            let i = index - offset
            let word = history[i % history.count].load(ordering: .relaxed)
            if word >> 24 == UInt64(i + 1) {
                return SIMD3(Float(word >> 16 & 255), Float(word >> 8 & 255), Float(word & 255)) / 255
            }
        }
        return nil
    }

    private func bin(at seconds: Double) -> Int? {
        guard seconds >= 0, seconds < Double(UInt32.max) else { return nil }
        return Int(seconds * Self.binsPerSecond)
    }

    func prepare(_ format: AudioStreamBasicDescription) {
        reset()
        bassCoefficient = 0
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & (kAudioFormatFlagIsFloat | kAudioFormatFlagIsBigEndian) == kAudioFormatFlagIsFloat,
              format.mBitsPerChannel == 32, format.mSampleRate > 0, format.mSampleRate.isFinite else { return }
        let rate = Float(format.mSampleRate)
        framesPerBin = format.mSampleRate / Self.binsPerSecond
        bassCoefficient = 1 - exp(-2 * .pi * 180 / rate)
        midCoefficient = 1 - exp(-2 * .pi * 2600 / rate)
    }

    private func reset() {
        for i in history.indices { history[i].store(0, ordering: .relaxed) }
        partialIndex = -1
        low = .zero
        lowerMid = .zero
        highTail = .zero
    }

    func measure(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, at seconds: Double) {
        guard isEnabled, bassCoefficient > 0, frames > 0, var index = bin(at: seconds),
              let first = buffers.first, let data = first.mData else { return }
        let step = Int(first.mNumberChannels)
        guard step > 0, frames <= Int(first.mDataByteSize) / MemoryLayout<Float>.size / step else { return }
        let left = data.assumingMemoryBound(to: Float.self)
        var right = step > 1 ? left + 1 : left
        if step == 1, buffers.count > 1, let other = buffers[1].mData,
           Int(buffers[1].mDataByteSize) >= frames * MemoryLayout<Float>.size {
            right = other.assumingMemoryBound(to: Float.self)
        }

        // A single callback can contain 86 ms of music. Split at song-time
        // boundaries and carry any unfinished 25 ms bin into the next call.
        var low = self.low, lowerMid = self.lowerMid, tail = highTail
        var start = 0
        while start < frames {
            let boundary = (Double(index + 1) - seconds * Self.binsPerSecond) * framesPerBin
            let end = max(start + 1, Int(min(Double(frames), boundary.rounded(.up))))
            var power = partialIndex == index ? partialPower : .zero
            // Sum channel energies so opposite-phase stereo doesn't cancel.
            for i in start..<end {
                let sample = SIMD2(left[i * step], right[i * step])
                low += (sample - low) * bassCoefficient
                lowerMid += (sample - lowerMid) * midCoefficient
                tail += (sample - lowerMid - tail) * midCoefficient
                let mid = lowerMid - low, high = sample - lowerMid - tail
                power += SIMD3((low * low).sum(), (mid * mid).sum(), (high * high).sum())
            }
            partialFrames = (partialIndex == index ? partialFrames : 0) + end - start
            partialPower = power
            partialIndex = index
            publish(power, frames: partialFrames, index: index)
            start = end
            index += 1
        }
        (self.low, self.lowerMid, highTail) = (low, lowerMid, tail)
    }

    private func publish(_ power: SIMD3<Float>, frames: Int, index: Int) {
        // Compress RMS and compensate for the softer high frequencies in music.
        let rms = (power / Float(frames * 2)).squareRoot()
        let levels = rms.squareRoot() * SIMD3<Float>(1.55, 1.4, 2.4)
        func byte(_ value: Float) -> UInt64 { value.isFinite ? UInt64(min(1, value) * 255) : 0 }
        let word = UInt64(index + 1) << 24 | byte(levels.x) << 16 | byte(levels.y) << 8 | byte(levels.z)
        history[index % history.count].store(word, ordering: .relaxed)
    }

    private func makeTap() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(self).toOpaque(),
            init: { _, info, storage in
                guard let info else { return }
                storage.pointee = Unmanaged<PlaybackMeter>.fromOpaque(info).retain().toOpaque()
            },
            finalize: { tap in
                Unmanaged<PlaybackMeter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in PlaybackMeter.meter(tap).prepare(format.pointee) },
            unprepare: nil,
            process: { tap, frames, _, buffers, written, flags in
                // Always forward the source frames and flags, even when disabled
                // or when the actual PCM format isn't suitable for metering.
                var range = CMTimeRange.invalid
                let result = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flags, &range, written)
                guard result == noErr else { written.pointee = 0; return }
                let meter = PlaybackMeter.meter(tap)
                guard meter.isEnabled, range.start.isNumeric else { return }
                if flags.pointee & kMTAudioProcessingTapFlag_StartOfStream != 0 { meter.reset() }
                meter.measure(UnsafeMutableAudioBufferListPointer(buffers), frames: written.pointee, at: range.start.seconds)
            }
        )
        var tap: MTAudioProcessingTap?
        let result = withExtendedLifetime(self) {
            MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        }
        return result == noErr ? tap : nil
    }

    @MainActor func attach(to item: AVPlayerItem, track: AVAssetTrack) -> Bool {
        guard item.audioMix == nil, track.mediaType == .audio, let tap = makeTap() else { return false }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        item.audioMix = mix
        return true
    }

    private static func meter(_ tap: MTAudioProcessingTap) -> PlaybackMeter {
        Unmanaged<PlaybackMeter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }
}
