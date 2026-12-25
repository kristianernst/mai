#!/bin/zsh
# Compiles every shader for the iPhone, and writes SpaceWorlds.swift from the first lines of the worlds. Nothing is written if one doesn't compile.
set -uo pipefail
from=${0:a:h:h}; space=$from:h:h/Mai/UI/Space; files=($space/Shaders/*.metal)
work=$(mktemp -d /tmp/ship.XXXXXX); trap 'rm -rf $work' EXIT

check() { xcrun -sdk iphoneos metal -c -target air64-apple-ios26.0 $1 -o $work/${1:t:r}.air > $work/${1:t:r}.log 2>&1 }
n=0; for f in $files; do check $f & (( ++n % 6 )) || wait; done; wait

bad=0
for f in $files; do
  name=${f:t:r}; [[ -e $work/$name.air ]] || { bad=1; print -u2 "doesn't compile: ${f:t}"; grep -m3 'error:' $work/$name.log | sed "s|$space/Shaders/||" >&2; }
done
(( bad )) && exit 1
# Two worlds with a function of the same name would only show up here.
xcrun -sdk iphoneos metal -target air64-apple-ios26.0 $work/*.air -o $work/all.metallib || { print -u2 "they don't link together"; exit 1; }

python3 - $from/WORLDS.md $space/SpaceWorlds.swift $files <<'P'
import re, sys, pathlib
table, out, *files = sys.argv[1:]
order = re.findall(r'^\| `(\w+)`', open(table).read(), re.M)
def linear(c):
    c = int(c, 16) / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
worlds = []
for f in files:
    text = open(f).read()
    name = re.search(r'^SPACE_WORLD\((\w+)\)', text, re.M)
    if not name: continue
    def line(key): m = re.search(r'^// %s: *(.+)$' % key, text, re.M); return m and m[1].strip()
    title, music, colours, ground = line('name'), line('for'), re.findall(r'#([0-9A-Fa-f]{6})', line('colours') or ''), line('ground') or 'glass'
    if not title or len(colours) != 5 or ground not in ('none', 'glass', 'water', 'dust', 'grid'): sys.exit(f'{f}: its first lines are incomplete')
    echoes = float(line('echoes') or 1)
    list = ', '.join('SIMD3(%s)' % ', '.join('%.4f' % linear(c[i:i+2]) for i in (0, 2, 4)) for c in colours)
    worlds.append((order.index(name[1]) if name[1] in order else 99, name[1], f'        SpaceWorld(id: "{name[1]}", name: "{title}", music: "{music}", ground: "{ground}", echoes: {echoes:g},\n                   colours: [{list}])'))
new = '// Made by research/space/bench/ship.sh from the first lines of every world. Change those instead.\n\nextension SpaceWorld {\n    static let all: [SpaceWorld] = [\n' + ',\n'.join(w[2] for w in sorted(worlds)) + '\n    ]\n}\n'
p = pathlib.Path(out)
if not p.exists() or p.read_text() != new: p.write_text(new); print(f'{len(worlds)} worlds in {p.name}')
P
