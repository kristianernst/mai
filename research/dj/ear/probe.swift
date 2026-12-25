import Foundation
import Darwin

@main
struct EarProbe {
    struct Input {
        let track: Track
        let style: MusicStyle
        let alternative: MusicStyle
    }
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let library = SongLibrary(url: root.appendingPathComponent("SongLibrary.bin"))
        let ear = CatalogueEar(url: root.appendingPathComponent("SongEar.bin"), library: library)
        var inputs = [Input]()
        while let line = readLine() {
            let parts = line.components(separatedBy: "\t")
            let track = Track(id: String(inputs.count), uri: "", title: parts[1], artist: parts[0], album: nil, durationSeconds: nil, provider: .youtubeMusic)
            inputs.append(Input(track: track, style: StyleBook.style(named: parts[2])!, alternative: StyleBook.style(named: parts[3])!))
        }
        func result(_ j: Judgement?) -> String {
            j.map { "\($0.value),\($0.certainty)" } ?? "-"
        }
        for r in inputs {
            let masked = Track(id: r.track.id, uri: "", title: "Unknown song 4287072", artist: r.track.artist,
                               album: nil, durationSeconds: nil, provider: .youtubeMusic)
            print(result(ear.fit(of: r.track, to: r.style)), result(ear.fit(of: r.track, to: r.alternative)),
                  result(ear.vocals(in: r.track)), result(ear.pace(in: r.track)?.judgement),
                  result(ear.energy(in: r.track)?.judgement), result(ear.fit(of: masked, to: r.style)),
                  result(ear.fit(of: masked, to: r.alternative)), result(ear.vocals(in: masked)), separator: "\t")
        }
        var times = [Double]()
        var cpu = [Double]()
        var checksum = 0.0
        for pass in 0..<1000 {
            let startCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let start = ContinuousClock.now
            for i in 0..<40 {
                let r = inputs[(pass * 43 + i) % inputs.count]
                checksum += ear.fit(of: r.track, to: r.style)?.value ?? 0
                checksum += ear.vocals(in: r.track)?.value ?? 0
            }
            let elapsed = start.duration(to: .now).components
            cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startCPU) / 1e6)
            times.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
        }
        func percentiles(_ times: [Double]) -> String {
            let sorted = times.sorted()
            return "p50 \(sorted[500]), p95 \(sorted[949]), p99 \(sorted[989])"
        }
        let stats = "40 tracks fit and voice, 1000 warm batches (ms): wall \(percentiles(times)), CPU \(percentiles(cpu)), checksum \(checksum)\n"
        FileHandle.standardError.write(Data(stats.utf8))
    }
}
