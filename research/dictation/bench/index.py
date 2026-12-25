"""Compile the app's local search on macOS, excluding unrelated DJ and UI dependencies."""
from pathlib import Path
import random
import struct
from corpus import ARTISTS, SONGS

out = Path("work")
s = Path("Mai/Core/Memory/LocalCatalog.swift").read_text()
s = s[:s.index("    /// Start a mix from")] + s[s.index("    /// Revalidate a tapped result"):]
(out/"LocalCatalog.swift").write_text(s)
d = Path("Mai/Core/Models/DomainModels.swift").read_text()
d = d[:d.index("// MARK: - Optical")].replace("import SwiftUI", "") + d[d.index("struct Track:"):d.index("    var summaryLine:")] + "}\n"
(out/"Track.swift").write_text(d)

# Target entities are present in the search corpus, never provided per request.
# A matching key means the right artist OR the right title, not a particular recording.
items = [(name.split("|")[0], "Track "+str(i)) for i, name in enumerate(ARTISTS.strip().splitlines())]
items += [("Artist "+str(i), name) for i, name in enumerate(SONGS.strip().splitlines())]
data = Path("Mai/Resources/Songs/SongLibrary.bin").read_bytes()
count, = struct.unpack_from("<I", data, 4)
for i in random.Random(23122026).sample(range(count), 1000):
    a,b = struct.unpack_from("<II", data, 8+4*i)
    items.append(tuple(data[a:b].decode().split("\t")[0].split("|",1)))
(out/"index.tsv").write_text("".join(a+"\t"+b+"\n" for a,b in items))
# The existing recording matcher provides the edit distance.
s = Path("Mai/Services/Agent/SongRequest.swift").read_text()
a=s.index("    static func likeness(")
(out/"Likeness.swift").write_text("import Foundation\nenum SongRequest {\n"+s[a:s.index("\n}",a)]+"\n}\n")
# Keep the app's lookup and data. A standalone executable has no iOS resource bundle or Crate.
s = Path("Mai/Core/Songs/SongFacts.swift").read_text().split("struct CrateKnowledge:")[0]
(out/"SongFacts.swift").write_text(s)
s = Path("Mai/Core/Songs/SongLibrary.swift").read_text()
s = s.replace('Bundle.main.url(forResource: "SongLibrary", withExtension: "bin")',
              'URL(fileURLWithPath: "Mai/Resources/Songs/SongLibrary.bin")')
(out/"SongLibrary.swift").write_text(s)
