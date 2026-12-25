import Foundation

// Compile with the exact normalizer that will read the pack. No second Unicode implementation.
while let line = readLine() {
    let parts = line.components(separatedBy: "\t")
    precondition(parts.count == 2)
    let artist = SongTitle.fold(parts[0])
    let title = SongTitle(parts[1])
    if artist.isEmpty || title.base.isEmpty || !title.editions.isEmpty {
        print("")
    } else {
        print(artist + "|" + title.base)
    }
}
