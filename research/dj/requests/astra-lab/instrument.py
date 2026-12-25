"""Run only on a fresh lab COPY of 0.6.0. No user data, cloud model, network or audio."""
from pathlib import Path
import sys
dest=Path.cwd()
assert dest != Path('/tmp/juju-base-0.6.0').resolve() and not (dest/'.git').exists()
probe=dest/'benchmarks/usecases/UseCaseProbe.swift'
src=dest/'Mai/Services/Agent'
p=src/'MaiOrchestrator.swift'
s=p.read_text()
assert 'var listenerTrace' not in s
s=s.replace('    private func submitSteeringUtterance',r'''    var listenerTrace = [String]()
    func listenerSetup(_ hits: [Track], showing: Bool) {
        if showing { found = .found(hits, message: "", reason: "") }
        if currentTrack != nil {
            upcomingQueue = hits
            recentHistory = Array(hits.reversed())
        }
    }

    private func submitSteeringUtterance''')
def mark(anchor,event):
    global s
    assert s.count(anchor)==1, (anchor,s.count(anchor))
    s=s.replace(anchor,anchor+'\n            listenerTrace.append("'+event+'")')
for a,e in [
 ('if Phrase.dance.matches(Direction.plain(trimmed).joined(separator: " ")) {','dance'),
 ('if let timed = TimedRequest(trimmed) {',r'timed:\(timed.music ?? "-")'),
 ('if let song = currentTrack, let question = SongQuestion(trimmed) {',r'facts:\(question)'),
 ('if let past = PastSongs(trimmed) {','past'),
 ('if let intent = RecallIntent.parse(trimmed, showingResults: found?.matches.isEmpty == false) {',r'recall:\(String(describing: intent).prefix(18))'),
 ('if case .request(let complete) = followUp {',r'rewrite:\(complete)'),
 ('} else if let followUp {',r'follow:\(String(describing: followUp).prefix(10))'),
 ('Crate.artists(for: Direction(steer)) != nil {',r'style:\(Direction(steer).text)'),
 ('if let latest = NamedMusic.latest(in: request) {','latest'),
 ('} else if let album = NamedMusic.album(in: request) {','album'),
 ('} else if let artist = NamedMusic.performer(in: request) {','performer'),
 ('let response = try await handleSteering(utterance: request)',r'fallback:\(String(describing: response).prefix(5))'),
 ('if command == .keepGoing, stopsAt == nil, !stopsAfterSong { return false }',r'cmd:\(command)'),
 ('if let heart = HeartCommand(utterance) {',r'heart:\(heart)'),
 ('if let isPrivate = Phrase.privacy(lower) {',r'privacy:\(isPrivate)'),
 ('if Track.isAskedFor(in: utterance) {','identify'),
 ('"next song", "next track", "next one"].contains(lower) {','skip'),
 ('if lower == "restart" || Phrase.previous.matches(Direction.plain(utterance).joined(separator: " ")) {','previous'),
 ('|| lower.hasPrefix("pause the music for ") {','pause'),
 ('if LocalHeuristicAgent.isResumeCommand(utterance) {','resume'),
 ('if let request = SongRequest(utterance) {',r'song:\(request.queue ? "queue" : "play")'),
 ('"fresh music", "discover", "explore", "new releases"].contains(lower) {','explore'),
 ('"similar", "more of this", "radio"].contains(lower) {','radio'),
 ('if let note = LocalHeuristicAgent.extractPreferenceNote(from: utterance) {','preference'),
 ('explicitOnly: true) {','ban'),
]: mark(a,e)
for name,call in [('clue','solve(clue, utterance: trimmed, gen: gen)'),('double','playKnown(name, utterance: trimmed, gen: gen)'),('named','playNamed(name, gen: gen)')]:
    a=', await '+call
    assert s.count(a)==1
    s=s.replace(a,', listenerMark("'+name+'"), await '+call)
s=s.replace('    var listenerTrace', '    func listenerMark(_ v: String) -> Bool { listenerTrace.append(v); return true }\n    var listenerTrace')
p.write_text(s)
p=src/'OnDeviceFoundationAgent.swift'
s=p.read_text().replace('        SystemLanguageModel.default.isAvailable\n','        false // offline control\n')
p.write_text(s)
s=probe.read_text()
s=s.replace('        let real: YouTubeMusicProvider','').replace('        init(_ real: YouTubeMusicProvider) { self.real = real }','        func clear() { asked = [] }')
import re
s=re.sub(r'return try await real\.[^}]*}', 'return [] }',s)
s=s.replace('        var id = ""','        var route: [String] = [], priv = false\n        var id = ""')
s=s[:s.index('    private static func provider')] + r'''    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }
    func testEverythingPeopleSay() async throws {
        var known: [String: Track] = [:]
        for (title, artist, _, _, _) in Self.past + [("Fast Car", "Tracy Chapman", 0, 0, false)] {
            known[title] = Track(id: title, uri: "ytm:track:" + title, title: title, artist: artist,
                album: title == "Fast Car" ? "Tracy Chapman" : "Time Out", durationSeconds: 240,
                provider: .youtubeMusic, releaseYear: title == "Fast Car" ? 1988 : 1959)
        }
        let root = "/tmp/juju-lab-listeners/work/"
        let cases = try String(contentsOfFile: root+"cases.txt", encoding: .utf8).split(separator: "\n").map { $0.components(separatedBy: "|") }
        for one in cases {
            results.append(await Self.run(one, known: known))
            if results.count % 20 == 0 { try JSONEncoder().encode(results).write(to: URL(fileURLWithPath: root+"partial.json"), options: .atomic) }
        }
        XCTAssertEqual(results.count, cases.count)
        try JSONEncoder().encode(results).write(to: URL(fileURLWithPath: root+"out.json"))
    }

''' + s[s.index('    private static func run'):]
s=s.replace('Shelf(provider())','Shelf()').replace('lyricsService: LyricsService()','lyricsService: NoLyrics()').replace('try? await Task.sleep(for: .seconds(1.2))','if one[1].hasSuffix("(paused)") { app.send(.togglePlayPause); await app.waitForCurrentAction() }')
s=s.replace('        let before = app.currentTrack','''        await shelf.clear()
        app.listenerSetup(["Dreams","Yellow","Nightcall"].compactMap { known[$0] }, showing: one[1].contains("results shown"))
        let before = app.currentTrack''')
s=s.replace('try? await Task.sleep(for: .seconds(1))','await Task.yield()').replace('id: one[0], playing:', 'route: app.listenerTrace, priv: memory.isPrivate, id: one[0], playing:')
(dest/'MaiTests/ListenerProbe.swift').write_text(s)
