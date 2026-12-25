"""Run from this directory. Pass an existing private scratch dir, never touches the app."""
from pathlib import Path
import hashlib, os, subprocess, sys, tempfile
core = Path(__file__).resolve().parents[3] / 'Mai/Core'
pieces = []
for name, start in [('Models/DomainModels.swift','struct Track: Identifiable'),
                    ('Memory/TasteMemory.swift','    static func recording(_ track: Track)'),
                    ('Memory/LocalCatalog.swift','private enum EditionCategory:')]:
    source = (core/name).read_text()
    source = source[source.index(start):]
    if not name.endswith('LocalCatalog.swift'):
        source = source[:source.index('\n}' if name.startswith('Models') else '\n    }')]+('\n}' if name.startswith('Models') else '\n    }')
    print(name,hashlib.sha256(source.encode()).hexdigest(),flush=True)
    pieces.append(source)
code = """import Foundation
enum MusicProviderKind: String, Codable, Sendable { case files }
""" + '\n'.join(pieces[:1]) + '\nenum Heart {\n' + pieces[1] + '\n}\n' + pieces[2] + """
func track(_ title: String, _ id: String) -> Track {
    Track(id:id,uri:"",title:title,artist:"Band",album:nil,durationSeconds:180,provider:.files)
}
print("variant / queue key equal / heart key equal / catalog title equal")
let a=track("Halo","A")
for name in ["Halo","Halo (Official Audio)","Halo (Live)","Halo (Club Remix)",
             "Halo (Sped Up)","Halo - Live","Hálo","Halo (Part Two)"] {
    let b=track(name,"B")
    print(name,a.normalizedDedupKey==b.normalizedDedupKey,Heart.recording(a)==Heart.recording(b),
          CatalogTextNormalizer.titlesMatchExactly(CatalogTextNormalizer.parseTitle(a.title),
                                                  CatalogTextNormalizer.parseTitle(b.title)))
}
"""
with tempfile.TemporaryDirectory(dir=sys.argv[1]) as d:
    f = Path(d)/'probe.swift'
    f.write_text(code)
    subprocess.run(['swiftc','-swift-version','6','-module-cache-path',d+'/cache',str(f),'-o',d+'/probe'],
                   env=dict(os.environ,TMPDIR=d),check=True,timeout=45)
    subprocess.run([d+'/probe'],check=True,timeout=5)
