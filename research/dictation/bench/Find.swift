import Foundation

@main struct Find {
    static func main() async throws {
        let catalog = LocalCatalog()
        let rows = try String(contentsOfFile: "work/index.tsv", encoding: .utf8).split(separator: "\n")
        let tracks = rows.enumerated().map { i, row in
            let fields = row.split(separator: "\t")
            return Track(id: String(i), uri: "ytm:track:\(i)", title: String(fields[1]), artist: String(fields[0]),
                         album: nil, durationSeconds: nil, provider: .youtubeMusic)
        }
        await catalog.ingest(tracks)
        let count = await catalog.liveEntryCount
        precondition(count == tracks.count)
        while let query = readLine() {
            if let result = await catalog.search(query, provider: .youtubeMusic, limit: 1).first {
                print(result.artist + "\t" + result.title)
            } else {
                print("\t")
            }
        }
    }
}
