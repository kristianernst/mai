#!/bin/zsh
# Brings the kit and every world into the app: Mai/UI/Space/Shaders, and SpaceWorlds.swift from their first lines.
# A file that doesn't compile stays out, with a word about why. The app keeps the last good one.
#   ship.sh [folder of an app, this project if there's none]
set -uo pipefail
here=${0:a:h}; from=$here:h; app=${1:-$from:h:h}; to=$app/Mai/UI/Space/Shaders
work=$(mktemp -d /tmp/ship.XXXXXX); trap 'rm -rf $work' EXIT
mkdir -p $to
cp $from/kit/Space.h $work/
files=($from/kit/*.metal(N) $from/worlds/*.metal(N))
for f in $files; do cp $f $work/; done

check() { xcrun -sdk iphoneos metal -c -target air64-apple-ios26.0 -I $work $1 -o ${1:r}.air > ${1:r}.log 2>&1 || rm -f ${1:r}.air }
n=0; for f in $files; do check $work/${f:t} & (( ++n % 6 )) || wait; done; wait

good=()
for f in $files; do
  name=${f:t:r}
  if [[ -e $work/$name.air ]]; then good+=($name); else print -u2 "left out: ${f:t}"; grep -m3 'error:' $work/$name.log | sed "s|$work/||" >&2; fi
done
# Two worlds with a function of the same name would only show up here.
xcrun -sdk iphoneos metal -target air64-apple-ios26.0 $work/${^good}.air -o $work/all.metallib || { print -u2 "they don't link together, nothing copied"; exit 1; }

cmp -s $work/Space.h $to/Space.h || cp $work/Space.h $to/
for name in $good; do cmp -s $work/$name.metal $to/$name.metal || { cp $work/$name.metal $to/ && print "shipped $name"; }; done

python3 - $from/WORLDS.md $app/Mai/UI/Space/SpaceWorlds.swift $to/*.metal <<'P'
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
