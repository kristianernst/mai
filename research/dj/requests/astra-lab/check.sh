set -eu
sed -e '1,2d' -e 's/: XCTestCase//' -e 's/XCTAssertEqual(ListenerRouter(sample), intent, sample)/precondition(ListenerRouter(sample) == intent, sample)/' -e 's/XCTAssertNil(ListenerRouter(text), text)/precondition(ListenerRouter(text) == nil, text)/' ListenerRouterTests.swift > Check.swift
cat >> Check.swift <<'SWIFT'
@main struct Check {
    static func main() throws {
        let start = ContinuousClock.now
        let first = ListenerRouter("kan du skrue lidt ned for musikken?")
        print(first as Any, start.duration(to:.now))
        let test = ListenerRouterTests()
        test.testFramesAndReferences()
        test.testNoPartialActionOrImplicitConsent()
        let rows = try String(contentsOfFile:CommandLine.arguments[1], encoding:.utf8)
            .split(separator:"\n").map { $0.components(separatedBy:"|") }
        var times = [Int64]()
        var matches = 0
        for pass in 0..<10 {
            for row in rows {
                let t = ContinuousClock.now
                let route = ListenerRouter(row[2])
                let duration = t.duration(to:.now).components
                times.append(duration.seconds * 1_000_000 + duration.attoseconds / 1_000_000_000_000)
                if let route {
                    matches += 1
                    if pass == 0 && row[0].hasPrefix("A") { print(row[0],route) }
                }
            }
        }
        times.sort()
        print("n=\(times.count), matches=\(matches), p50,p90,p99,max=\([50,90,99].map { times[times.count * $0 / 100] }) \(times.last!) μs")
    }
}
SWIFT
taskpolicy -b nice -n 20 swiftc -O -swift-version 6 -parse-as-library ListenerRouter.swift Check.swift -o check
./check dev.txt
