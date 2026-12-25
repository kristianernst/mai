import AVFoundation
import XCTest
@testable import Mai

final class PlaybackMeterTests: XCTestCase {
    private func tone(_ frequency: Double, interleaved: Bool = false) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                                sampleRate: 48_000, channels: 2, interleaved: interleaved))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2400))
        buffer.frameLength = buffer.frameCapacity
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<Int(buffer.frameLength) {
            let sample = Float(0.25 * sin(2 * .pi * frequency * Double(i) / format.sampleRate))
            channels[0][i * buffer.stride] = sample
            channels[1][i * buffer.stride] = -sample
        }
        return buffer
    }

    func testBandsMatchStereoTonesWithoutModifyingAudio() throws {
        for interleaved in [true, false] {
            for (band, frequency) in [60.0, 900.0, 12_000.0].enumerated() {
                let meter = PlaybackMeter()
                let buffer = try tone(frequency, interleaved: interleaved)
                let samples = try XCTUnwrap(buffer.floatChannelData)
                let left = samples[0][buffer.stride], right = samples[1][buffer.stride]
                meter.prepare(buffer.format.streamDescription.pointee)
                meter.isEnabled = true
                meter.measure(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList),
                              frames: Int(buffer.frameLength), at: 1)
                let levels = try XCTUnwrap(meter.levels(at: 1.02))
                XCTAssertGreaterThan(levels[band], 0.4)
                XCTAssertGreaterThan(levels[band], max(levels[(band + 1) % 3], levels[(band + 2) % 3]) + 0.1)
                XCTAssertLessThanOrEqual(levels.max(), 1)
                XCTAssertGreaterThanOrEqual(levels.min(), 0)
                XCTAssertEqual(samples[0][buffer.stride], left)
                XCTAssertEqual(samples[1][buffer.stride], right)
            }
        }
    }

    func testReadsAtThePlayheadAndFallsBackForMissingOrStaleAudio() throws {
        let meter = PlaybackMeter()
        let bass = try tone(60), high = try tone(12_000)
        meter.prepare(bass.format.streamDescription.pointee)
        let buffers = UnsafeMutableAudioBufferListPointer(bass.mutableAudioBufferList)
        let frames = Int(bass.frameLength)
        meter.measure(buffers, frames: frames, at: 4)
        meter.isEnabled = true
        XCTAssertNil(meter.levels(at: 4))
        meter.measure(buffers, frames: frames, at: 4)
        meter.measure(UnsafeMutableAudioBufferListPointer(high.mutableAudioBufferList), frames: frames, at: 5)
        let current = try XCTUnwrap(meter.levels(at: 4.04))
        let later = try XCTUnwrap(meter.levels(at: 5.01))
        XCTAssertGreaterThan(current.x, current.z)
        XCTAssertGreaterThan(later.z, later.x)
        for time in [-1, 3.9, 3.98, 4.5, 400, Double.nan, Double.infinity] {
            XCTAssertNil(meter.levels(at: time))
        }
        meter.isEnabled = false
        XCTAssertNil(meter.levels(at: 4))
    }

    func testUnsupportedFormatAndShortBuffersDoNotSupplyLevels() throws {
        let meter = PlaybackMeter()
        meter.isEnabled = true
        let buffer = try tone(900)
        let buffers = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let frames = Int(buffer.frameLength)
        meter.prepare(buffer.format.streamDescription.pointee)
        meter.measure(buffers, frames: frames + 1, at: 0)
        XCTAssertNil(meter.levels(at: 0))
        meter.measure(buffers, frames: frames, at: 0)
        XCTAssertNotNil(meter.levels(at: 0))
        meter.prepare(AudioStreamBasicDescription())
        meter.measure(buffers, frames: frames, at: 0)
        XCTAssertNil(meter.levels(at: 0))
    }

    func testResolvesTransientsWithinLongCallbacksAndCarriesPartialBins() throws {
        let meter = PlaybackMeter()
        let rate = 44_100.0
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3779))
        buffer.frameLength = buffer.frameCapacity
        let data = try XCTUnwrap(buffer.floatChannelData)[0]
        let frames = Int(buffer.frameLength)
        // Silence, midrange, silence, then treble interrupted by the callback boundary.
        for i in 0..<frames {
            let frequency = (1103..<2205).contains(i) ? 900.0 : (i >= 3308 ? 12_000.0 : 0)
            data[i] = Float(0.25 * sin(2 * .pi * frequency * Double(i) / rate))
        }
        meter.prepare(format.streamDescription.pointee)
        meter.isEnabled = true
        meter.measure(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: frames, at: 2)
        for i in 0..<frames { data[i] = 0 }
        meter.measure(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList),
                      frames: frames, at: 2 + Double(frames) / rate)
        XCTAssertEqual(meter.levels(at: 2.01), .zero)
        XCTAssertGreaterThan(try XCTUnwrap(meter.levels(at: 2.03)).y, 0.4)
        XCTAssertLessThan(try XCTUnwrap(meter.levels(at: 2.06)).y, 0.2)
        XCTAssertGreaterThan(try XCTUnwrap(meter.levels(at: 2.09)).z, 0.4)
        XCTAssertLessThan(try XCTUnwrap(meter.levels(at: 2.12)).z, 0.05)
    }

    func testAttachesToTheAudioTrackOfAProgressiveItem() async throws {
        try await MainActor.run {
            let asset = AVMutableComposition()
            let track = try XCTUnwrap(asset.addMutableTrack(withMediaType: .audio, preferredTrackID: 7))
            let item = AVPlayerItem(asset: asset)
            XCTAssertTrue(PlaybackMeter().attach(to: item, track: track))
            XCTAssertFalse(PlaybackMeter().attach(to: item, track: track))
            let input = item.audioMix?.inputParameters.first
            XCTAssertEqual(input?.trackID, 7)
            XCTAssertNotNil(input?.audioTapProcessor)
        }
    }
}
