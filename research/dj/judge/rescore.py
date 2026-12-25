"""Reapply one evidence snapshot to prior private runs without rebuilding or searching."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
sys.dont_write_bytecode = True
from judge import HERE, LAB, digest, panel, check_tape, tape_for
from score import report


def snapshot():
    paths = [HERE/name for name in ('score.py','evidence.py','references.tsv','frozen.sha256','hidden.sha256')]
    paths += [LAB/'consensus.json']
    paths += sorted((LAB/'references').glob('*/*.json'))
    sha = hashlib.sha256()
    for path in paths:
        sha.update(path.name.encode() + b'\0' + digest(path).encode())
    return sha.hexdigest()


def write(run):
    run = run.resolve()
    if run.parent != (LAB/'runs').resolve():
        raise ValueError('Expected private run folder')
    log = (run/'replay.log').read_text(errors='replace')
    if ('** TEST EXECUTE SUCCEEDED **' not in log and '** TEST SUCCEEDED **' not in log
            or 'Missing searches' in log or (run/'replay/missing-searches').exists()):
        raise ValueError('Cannot score an incomplete replay')
    rows, profiles = panel()
    check_tape(LAB/'tape')
    keys = set()
    for r in rows:
        for p in profiles:
            value = json.loads((run/'replay'/f"{r['id']}-{p}.json").read_bytes())
            keys.update(value['calls'])
            if value.get('modelCalls',0):
                raise ValueError('Unexpected model call in replay')
    tape = tape_for(run)
    manifest = ''.join(f"{digest(tape/(k+'.json'))} {k}.json\n" for k in sorted(keys))
    used = run/'used.sha256'
    if used.exists() and used.read_text() != manifest:
        raise RuntimeError('Recorded responses changed')
    used.write_text(manifest)
    before = snapshot()
    report(run/'replay', run/'live', run/'scores.tsv', rows, profiles)
    if before != snapshot():
        raise RuntimeError('Evidence changed during scoring. Repeat after collection finishes.')
    (run/'evidence.sha256').write_text(before+'\n')


if __name__ == '__main__':
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('runs', type=Path, nargs='+')
    for folder in parser.parse_args().runs:
        write(folder)
