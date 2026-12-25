import Foundation

@main
struct Fold {
    static func main() {
        while let line = readLine() {
            print(SongTitle.fold(line).precomposedStringWithCanonicalMapping)
        }
    }
}
