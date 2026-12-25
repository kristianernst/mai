from pathlib import Path
src=Path('MaiTests/ListenerProbe.swift')
s=src.read_text().replace(r'UserDefaults(suiteName: "mai.case.\(UUID().uuidString)")!', 'UserDefaults(suiteName: "listeners.probe")!')
s=s.replace('let before = app.currentTrack','''let before = app.currentTrack
        XCTAssertEqual(before?.title, one[1].contains("results shown") || one[1].isEmpty ? nil : one[1].components(separatedBy: " / ")[0])
        let wasPlaying = await shelf.isPlaying
        XCTAssertEqual(wasPlaying, before != nil && !one[1].hasSuffix("(paused)"))
        XCTAssertEqual(settings.musicProvider, .youtubeMusic)''')
s=s.replace('results.append(await Self.run(one, known: known))','''results.append(await Self.run(one, known: known))''')
s=s.replace('let shelf = Shelf(), ear = Ear()', 'let shelf = Shelf(), ear = Ear()')
s=s.replace('id: one[0], playing: name(before), said: one[2]', 'id: one[0], playing: name(before), said: ""')
s=s.replace('asked: asked,','asked: one[0].hasPrefix("A") ? asked : [],')
src.write_text(s)
