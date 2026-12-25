import Foundation
@main struct Report {
    static func main() throws {
        let path = CommandLine.arguments[1]
        let library = SongLibrary(url: URL(fileURLWithPath: path))
        let rows = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n").dropFirst()
        let tracks = rows.map { line in
            let parts = line.components(separatedBy: "|")
            return Track(id: "synthetic", uri: "", title: parts[1], artist: parts[0], album: nil, durationSeconds: nil, provider: .youtubeMusic)
        }
        let encoder = JSONEncoder()
        for track in tracks {
            print(String(decoding: try encoder.encode(library.facts(for: track)), as: UTF8.self))
        }
        var times = [Double](), matches = 0
        for _ in 0..<100 {
            for track in tracks {
                let t = DispatchTime.now().uptimeNanoseconds
                if library.facts(for: track) != nil { matches += 1 }
                times.append(Double(DispatchTime.now().uptimeNanoseconds - t)/1_000)
            }
        }
        times.sort()
        FileHandle.standardError.write(Data("n=\(times.count), hits=\(matches), median=\(times[times.count/2]), p95=\(times[times.count*95/100]), p99=\(times[times.count*99/100]) microseconds\n".utf8))
    }
}
