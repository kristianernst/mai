#!/usr/bin/env python3
"""Build a lab-only XCTest, replay the fixed panel and write one private score table."""
import argparse
import csv
from datetime import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import urllib.request
import uuid

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
LAB = Path('/tmp/juju-judge')
BASE = Path('/tmp/juju-base-0.6.0')
TIMING = [1,21,3,34,45,53,61,23,2,22,17,7,18,19,57,51,30,20,4,11,62,64,5,49]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def panel():
    for line in (HERE/'frozen.sha256').read_text().splitlines():
        expected, file = line.split()
        if digest(HERE/file) != expected:
            raise RuntimeError(f'Changed benchmark file {file}')
    hidden = LAB/'hidden.tsv'
    if digest(hidden) != (HERE/'hidden.sha256').read_text().strip():
        raise RuntimeError('Holdout mismatch')
    rows = []
    for path in (HERE/'open.tsv', hidden):
        with path.open() as f:
            rows.extend(csv.DictReader(f, delimiter='\t'))
    profiles = json.loads((HERE/'listeners.json').read_text())
    if len(rows) != len({r['id'] for r in rows}) or len(rows) != 160 or len(profiles) != 4:
        raise RuntimeError('Panel changed')
    return rows, profiles


def trials(rows, profiles, mode):
    jobs = [dict(id=r['id'], prior=r['prior'], request=r['request'], profile=p,
                 seed=860+int(r['id'][1:])+100*int(r['id'].startswith('H')), favorites=f)
            for r in rows for p,f in profiles.items()]
    if mode == 'live':
        jobs = [jobs[(n-1)*4+i%4] for i,n in enumerate(TIMING)]
    return jobs


def check_guest(port, *, topic):
    if not 1024 <= port <= 65535 or port == 8765:
        raise ValueError('Expected a local guest bridge port')
    with urllib.request.urlopen(f'http://127.0.0.1:{port}/openapi.json', timeout=10) as response:
        paths = json.load(response)['paths']
    if '/search' not in paths or (topic and '/topic' not in paths):
        raise RuntimeError('Guest bridge is missing catalogue routes for this build')


def prepare(source, *, port=18766, online=False):
    lab = LAB/'lab'
    lab.mkdir(exist_ok=True)
    subprocess.run(['rsync','-a','--delete',str(source/'Mai')+'/',str(lab/'Mai')+'/'], check=True)
    shutil.copyfile(source/'project.yml', lab/'project.yml')
    tests = lab/'MaiTests'
    tests.mkdir(exist_ok=True)
    shutil.copyfile(BASE/'MaiTests/TestHelpers.swift', tests/'TestHelpers.swift')
    shutil.copyfile(HERE/'Probe.swift', tests/'Probe.swift')
    files = sorted(p for p in (lab/'Mai').rglob('*') if p.is_file())
    snapshot = hashlib.sha256()
    for path in [lab/'project.yml', *files]:
        snapshot.update(str(path.relative_to(lab)).encode() + b'\0' + digest(path).encode())
    agent = lab/'Mai/Services/Agent'
    # Run the production routing for a phone without Apple Intelligence. A forced
    # engine would bypass named-style and session-limit logic during refills.
    model = agent/'OnDeviceFoundationAgent.swift'
    body = model.read_text()
    gate = 'SystemLanguageModel.default.isAvailable'
    if 'static var isSystemModelAvailable: Bool {\n        '+gate not in body:
        raise RuntimeError('Review the model availability gate')
    model.write_text(body.replace(gate, 'JudgeRandom.allowModel && '+gate))
    meaning = agent/'SongCredits.swift'
    if meaning.exists():
        meaning.write_text(meaning.read_text().replace('guard let lyrics, case .available',
                                                       'guard JudgeRandom.allowModel, let lyrics, case .available'))
    clock = (HERE/'Clock.swift').read_text()
    ear = lab/'Mai/Core/Songs/SongEar.swift'
    if ear.exists():
        provider = lab/'Mai/Services/Music/YouTubeMusicProvider.swift'
        call = 'CatalogueEar.shared.observe(response.exactCounts, for: styles[0].style)'
        shared = 'static let shared = CatalogueEar()'
        if provider.read_text().count(call) != 1 or ear.read_text().count(shared) != 1:
            raise RuntimeError('Review playlist-count capture')
        provider.write_text(provider.read_text().replace(
            call, 'JudgeVotes.recording?.counts.withLock { $0[styles[0].style.name] = response.exactCounts }'))
        ear.write_text(ear.read_text().replace(shared, 'static var shared: CatalogueEar { JudgeVotes.session }'))
        clock = clock.replace('#if JUDGE_EAR', '#if true')
    topic = 'func fetchTopic(' in (lab/'Mai/Services/Music/YouTubeMusicProvider.swift').read_text()
    if online:
        check_guest(port, topic=topic)
    if port != 18766:
        probe = tests/'Probe.swift'
        probe.write_text(probe.read_text().replace('http://127.0.0.1:18766', f'http://127.0.0.1:{port}'))
    if topic:
        probe = tests/'Probe.swift'
        probe.write_text(probe.read_text().replace('#if JUDGE_TOPIC', '#if true'))
    for name in ('Crate.swift','Topic.swift','MaiOrchestrator.swift'):
        path = agent/name
        if not path.exists() and name != 'MaiOrchestrator.swift':
            continue
        body = path.read_text().replace('.shuffled()', '.judgeShuffled()').replace('.randomElement()', '.judgeRandom()')
        if name == 'MaiOrchestrator.swift':
            marker = 'final class MaiOrchestrator {'
            body = body.replace(marker, marker+'\n    var judgeMarks: [String: [String]] = [:]')
            if topic:
                body = instrument_topics(body)
            body += clock
        path.write_text(body)
    subprocess.run(['/opt/homebrew/bin/xcodegen', 'generate'], cwd=lab, check=True, stdout=subprocess.DEVNULL)
    return snapshot.hexdigest()


def instrument_topics(body):
    """Observe actual handoff paths in the lab. Playlist searches by the DJ still count as DJ starts."""
    hooks = {
        'topicShelf = (topic.words, Array(songs.dropFirst(now)))': 'judgeMarks["list"] = songs.map { $0.id }',
        'let named = wanted.hasNamedStyle': 'judgeMarks["mind"] = []',
        'let found = (try? await activeProvider.fetchTopic(topic.words)) ?? []': 'judgeMarks["topicAttempt"] = []',
        'plan = DJPlan(tracks: songs, spokenIntro: line, mood: .golden, updatedDirection: wanted.text)':
            'judgeMarks["list"] = songs.map { $0.id }',
        'if let dry = self.drySpell, dry.first == firstNew.id {':
            'self.judgeMarks["warning", default: []].append(firstNew.id)',
        'guard let pending = pendingSetTransition, pending.firstTrackID == trackID, let song = currentTrack else { return }':
            'if judgeMarks["warning"]?.contains(trackID) == true { judgeMarks["transition", default: []].append(trackID) }',
        'let near = excludingDuplicates(sanitizeTracks(related, allowTrackID: nil), of: upcomingQueue + recentHistory.prefix(12)).filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) }':
            'judgeMarks["near", default: []] += near.prefix(5).map { $0.id }',
        'let isAnswer = preface != nil':
            'if userRequested, line.contains("couldn’t find") { judgeMarks["openingWarning"] = [first.id] }',
    }
    for anchor, mark in hooks.items():
        if body.count(anchor) != 1:
            raise RuntimeError('Review route hook at '+anchor[:35])
        body = body.replace(anchor, anchor+'\n        '+mark)
    return body.replace('lists.shuffle()', 'lists = lists.judgeShuffled()')


def device():
    runtimes = json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','-j']))['runtimes']
    ios = [r for r in runtimes if r['isAvailable'] and r['name'].startswith('iOS') and r.get('supportedDeviceTypes')]
    runtime = sorted(ios, key=lambda x:x['version'])[-1]
    model = next(t for t in runtime['supportedDeviceTypes'] if t['name'].startswith('iPhone'))
    return subprocess.check_output(['xcrun','simctl','create','Juju Lab Judge',model['identifier'],
                                    runtime['identifier']], text=True).strip()


def run(device_id, jobs, folder, mode, build, tape='tape', warm=None):
    if mode == 'live':
        path = LAB/'live'
        if path.exists():
            path.rename(folder/'previous-live')
        path.mkdir()
    config = dict(mode=mode, results=str(folder.relative_to(LAB)), trials=jobs, tape=tape,
                  depth=1 if mode == 'live' else 30, workers=1 if mode == 'live' else 4)
    if warm:
        if mode != 'capture':
            raise ValueError('Only capture can warm the cache')
        config['warm'] = warm
    (LAB/'config.json').write_text(json.dumps(config))
    print('Running',mode,'for',len(jobs),'trials',flush=True)
    log = folder.parent/(mode+'.log')
    command = ['taskpolicy','-b','nice','-n','20','xcodebuild','-jobs','4',
               'test' if build else 'test-without-building', '-project','Mai.xcodeproj','-scheme','Mai',
               '-destination','id='+device_id,'-derivedDataPath',str(LAB/'DerivedData'),
               '-parallel-testing-enabled','NO','-only-testing:MaiTests/JudgeProbe/testJudge']
    with log.open('w') as stream:
        status = subprocess.run(command, cwd=LAB/'lab', stdout=stream, stderr=subprocess.STDOUT)
    expected = {t['id']+'-'+t['profile'] for t in jobs}
    if status.returncode or expected != {p.stem for p in folder.glob('*.json')}:
        raise RuntimeError(f'Incomplete {mode}. Inspect private log {log}. For uncached queries use --extend.')
    if mode == 'live':
        (LAB/'live').rename(folder.parent/'live-responses')


def check_tape(folder):
    for line in (LAB/'responses.sha256').read_text().splitlines():
        expected, key = line.split()
        if digest(folder/key) != expected:
            raise RuntimeError('Changed search fixture')


def tape_for(run):
    path = run/'bridge.txt'
    name = path.read_text().strip() if path.exists() else 'tape'
    if not re.fullmatch(r'tape(?:-[a-zA-Z0-9_-]+)?', name):
        raise ValueError('Invalid bridge name')
    return LAB/name


def fill_missing(device_id, out, jobs, tape, attempt):
    """A fast playlist may change a refill's seeds. Record only the affected trials."""
    replay = out/'replay'
    log = out/'replay.log'
    if not log.is_file() or 'Missing searches' not in log.read_text(errors='replace'):
        return False
    available = {p.stem for p in tape.glob('*.json')}
    missing = []
    gaps = set()
    for trial in jobs:
        result = replay/(trial['id']+'-'+trial['profile']+'.json')
        if not result.exists():
            return False
        absent = set(json.loads(result.read_bytes())['calls']) - available
        if absent:
            missing.append(trial)
            gaps.update(absent)
    if not missing:
        return False
    warm = []
    keys = replay/'missing-searches'
    if keys.exists():
        for name, parts in json.loads(keys.read_bytes()).items():
            if name in gaps and parts[0] in ('search', 'playlist', 'related', 'topic'):
                if hashlib.sha256(chr(31).join(parts).encode()).hexdigest() != name:
                    raise ValueError('Lookup identity changed')
                warm.append(parts)
    archive = out/f'uncached-{attempt}'
    archive.mkdir()
    replay.rename(archive/'replay')
    log.rename(archive/'replay.log')
    target = archive/'capture'
    target.mkdir()
    run(device_id, missing, target, 'capture', build=False, tape=tape.name, warm=warm)
    return True


def replay_panel(device_id, out, jobs, tape, *, build=False, extend=False):
    # Late playlist responses can change the next seed more than once.
    # Bound retries and never accept a replay with even one missing key.
    max_retries = 10 if extend else 0
    for attempt in range(max_retries + 1):
        target = out/'replay'
        target.mkdir()
        try:
            run(device_id, jobs, target, 'replay', build=build and attempt == 0, tape=tape.name)
            return
        except RuntimeError:
            if attempt == max_retries or not fill_missing(device_id, out, jobs, tape, attempt):
                raise


def list_probes():
    rows, profiles = panel()
    with (HERE/'list-probes.tsv').open() as stream:
        extra = list(csv.DictReader(stream, delimiter='\t'))
    if {r['request'] for r in rows}.intersection(r['request'] for r in extra):
        raise ValueError('List probes must remain separate from the panel')
    return [dict(id=r['id'], request=r['request'], prior='', profile=p, favorites=f,
                 seed=1180+int(r['id'][1:])) for r in extra for p, f in profiles.items()]


def measure_lists(device_id, out, *, extend=False):
    """Keep these public taste probes out of the scored panel and its cache."""
    jobs = list_probes()
    folder = out/'list-probes'
    folder.mkdir()
    tape = tape_for(out).with_name(tape_for(out).name+'-lists')
    if extend:
        tape.mkdir(exist_ok=True)
        (folder/'capture').mkdir()
        run(device_id, jobs, folder/'capture', 'capture', build=False, tape=tape.name)
    if not tape.is_dir():
        raise RuntimeError('Capture the list probes with --extend before replaying')
    replay_panel(device_id, folder, jobs, tape, extend=extend)
    files = sorted((folder/'replay').glob('*.json'))
    keys = sorted({k for f in files for k in json.loads(f.read_bytes())['calls']})
    (folder/'used.sha256').write_text(''.join(f"{digest(tape/(k+'.json'))} {k}.json\n" for k in keys))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--extend', action='store_true', help='Record unseen searches on the guest bridge before offline replay')
    parser.add_argument('--live', action='store_true', help='Also time 24 open requests, with no replay cache')
    parser.add_argument('--list-probes', action='store_true', help='Also check playlist personalization separately')
    parser.add_argument('--device', help='Use an already opened Juju Lab Judge simulator. Caller manages cleanup.')
    parser.add_argument('--bridge-id', help='Separate recording of the supplied version’s guest bridge')
    parser.add_argument('--guest-port', type=int, default=18766, help='Loopback port for a matching guest bridge')
    args = parser.parse_args()
    source = args.source.resolve()
    if not (source/'project.yml').is_file() or not (source/'Mai').is_dir() or source == LAB/'lab':
        parser.error('Expected an app source folder')
    rows, profiles = panel()
    lock = (LAB/'lock').open('w')
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    started = time.monotonic()
    check_tape(LAB/'tape')
    if args.live:
        print('Live mode uses normal routing. Keep all model use serial.', flush=True)
    if not subprocess.run(['pgrep','-x','LeagueofLegends'], stdout=subprocess.DEVNULL).returncode:
        raise RuntimeError('Shared GPU busy')
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S') + '-' + uuid.uuid4().hex[:6]
    out = LAB/'runs'/stamp
    out.mkdir(parents=True)
    if args.bridge_id:
        (out/'bridge.txt').write_text('tape-'+args.bridge_id+'\n')
    tape = tape_for(out)
    if args.extend:
        tape.mkdir(exist_ok=True)
    if not tape.is_dir():
        parser.error('No recordings for this bridge. Capture them first with --extend.')
    source_hash = prepare(source, port=args.guest_port, online=args.live or args.extend)
    (out/'source.sha256').write_text(source_hash+'\n')
    if args.device:
        inventory = json.loads(subprocess.check_output(['xcrun','simctl','list','devices','-j']))['devices']
        if not any(d['name']=='Juju Lab Judge' and d['udid']==args.device and d['state']=='Booted'
                   for devices in inventory.values() for d in devices):
            parser.error('Expected an open Juju Lab Judge simulator')
    identifier = args.device or device()
    try:
        for i, mode in enumerate((['live'] if args.live else []) + (['capture'] if args.extend else [])):
            target = out/mode
            target.mkdir()
            run(identifier, trials(rows, profiles, mode), target, mode, build=i == 0, tape=tape.name)
        replay_panel(identifier, out, trials(rows, profiles, 'replay'), tape,
                     build=not (args.live or args.extend), extend=args.extend)
        if args.list_probes:
            measure_lists(identifier, out, extend=args.extend)
    finally:
        if not args.device:
            subprocess.run(['xcrun','simctl','shutdown',identifier], stderr=subprocess.DEVNULL)
            subprocess.run(['xcrun','simctl','delete',identifier], check=True)
    check_tape(LAB/'tape')
    from rescore import write
    write(out)
    print(f'{out}/scores.tsv ({time.monotonic()-started:.1f}s)')


if __name__ == '__main__':
    os.umask(0o077)
    main()
