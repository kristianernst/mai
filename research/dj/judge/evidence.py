"""Populate a separate metadata cache. No questions or listener records leave the lab."""
from collections import Counter, defaultdict
from pathlib import Path
import argparse
import hashlib
import json
import random
import re
import time
import unicodedata
import urllib.parse
import urllib.request
from urllib.error import HTTPError, URLError

LAB = Path('/tmp/juju-judge')
EVIDENCE = LAB / 'references'
UA = 'JujuMetadataAudit/1.0 (file:///tmp/juju-judge/README.md)'
QUERY = """SELECT ?name ?label ?song ?genreLabel ?languageLabel ?date ?typeLabel WHERE {
 VALUES ?name { %s }
 ?song rdfs:label ?name; wdt:P175 ?artist; wdt:P31 ?type.
 ?artist rdfs:label ?label . FILTER(lang(?label)="en")
 OPTIONAL {?song wdt:P136 ?genre.}
 OPTIONAL {?song wdt:P407 ?language.}
 OPTIONAL {?song wdt:P577 ?date.}
 SERVICE wikibase:label {bd:serviceParam wikibase:language "en".}
}"""


def normal(text):
    return ' '.join(re.findall(r'\w+', unicodedata.normalize('NFKC', text).casefold()))


def title(song):
    # Keep live, acoustic, remix, cover and instrumental versions distinct.
    return re.sub(r'\s*(?:[-–(\[]\s*)?(?:\d{4} )?remaster(?:ed)?(?: \d{4})?[)\]]?$', '', song['title'], flags=re.I).strip()


def artist(song):
    return normal(song['artist'].split(', ')[0])


def get(url, params):
    request = urllib.request.Request(url + '?' + urllib.parse.urlencode(params), headers={
        'User-Agent': UA, 'Accept': 'application/json'})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=40) as r:
                return json.load(r)
        except HTTPError as e:
            if e.code not in (429, 500, 502, 503, 504):
                raise
            time.sleep(max(int(e.headers.get('Retry-After', '0')), 65 if e.code == 429 else 3 ** (1 + attempt)) + random.random())
        except (URLError, TimeoutError, ValueError):
            time.sleep(3 ** (1 + attempt))
    raise RuntimeError('metadata unavailable')


def file(provider, name):
    return EVIDENCE / provider / (hashlib.sha256(name.encode()).hexdigest() + '.json')


def lookup(provider, titles):
    table = defaultdict(list)
    if provider == 'wikidata':
        names = ' '.join(json.dumps(t, ensure_ascii=False) + '@en' for t in titles)
        response = get('https://query.wikidata.org/sparql', {'query': QUERY % names, 'format': 'json'})
        for row in response['results']['bindings']:
            row = {k: v['value'] for k, v in row.items()}
            table[row['name']].append(row)
    else:
        response = get('https://lrclib.net/api/v2/search', {'track_name': titles[0]})
        fields = ['id', 'artistName', 'trackName', 'duration', 'instrumental', 'hasPlainLyrics', 'hasSyncedLyrics']
        table[titles[0]] = [{k: entry.get(k) for k in fields} for entry in response]
    for name in titles:
        path = file(provider, name)
        tmp = path.with_suffix('.part')
        tmp.write_text(json.dumps(table[name], ensure_ascii=False))
        tmp.replace(path)


def songs(folder):
    for path in sorted(folder.glob('*.json')):
        trial = json.loads(path.read_text())
        yield from trial['songs']
        yield from trial['prior']


def collect(folder, provider):
    (EVIDENCE / provider).mkdir(parents=True, exist_ok=True)
    titles = Counter(title(track) for track in songs(folder))
    missing = [s for s, _ in titles.most_common() if s and not file(provider, s).exists()]
    size = 95 if provider == 'wikidata' else 1
    print(provider, 'uncached titles', len(missing), flush=True)
    for i in range(0, len(missing), size):
        lookup(provider, missing[i:i+size])
        time.sleep(65 if provider == 'wikidata' else 1.55)


def records(provider, name):
    path = file(provider, name)
    return json.loads(path.read_text()) if path.exists() else []


def matched(track):
    name = title(track)
    performers = {normal(x) for x in track['artist'].split(', ')}
    wikidata = [r for r in records('wikidata', name)
                if normal(r['name']) == normal(name) and normal(r['label']) in performers
                and r['typeLabel'] in {'song','single','musical work/composition','music track with vocals',
                                      'music track without lyrics','instrumental music','instrumental','song with lyrics'}]
    # Accept a joint billing only if the primary artist is documented too.
    ids = {r['song'] for r in wikidata if normal(r['label']) == artist(track)}
    wikidata = [r for r in wikidata if r['song'] in ids]
    lyrics = [r for r in records('lrclib', name)
              if normal(r['trackName'] or '') == normal(name)
              and normal(r['artistName'] or '') in {artist(track), normal(track['artist'])}
              and r['duration'] and track.get('durationSeconds')
              and abs(r['duration'] - track['durationSeconds']) <= 2]
    return wikidata, lyrics


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('provider', choices=['wikidata', 'lrclib'])
    args = parser.parse_args()
    collect(args.folder, args.provider)
