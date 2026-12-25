"""No app imports. Evaluate only recording identity and the external evidence store."""
from collections import Counter, defaultdict
from functools import lru_cache
from pathlib import Path
import csv
import json
import math
import re
import statistics
from evidence import LAB, normal, artist, title, matched

# A parent may be inferred from its subtype. The reverse is never implied.
CHILDREN = {
    'rock': 'hard-rock southern-rock yacht-rock soft-rock indie-rock grunge alternative-rock classic-rock blues-rock punk pop-rock post-punk shoegaze psychedelic-rock progressive-rock',
    'metal': 'thrash-metal doom-metal death-metal black-metal speed-metal heavy-metal power-metal nu-metal',
    'punk': 'pop-punk hardcore-punk punk-rock',
    'pop': 'synthpop pop-rock dance-pop electropop indie-pop eurodance',
    'electronic': 'house techno uk-garage drum-and-bass ambient synthwave eurodance trance electronica edm dubstep',
    'techno': 'melodic-techno minimal-techno', 'house': 'deep-house progressive-house',
    'jazz': 'bebop hard-bop vocal-jazz cool-jazz jazz-fusion swing',
    'hip-hop': 'rap boom-bap drill lofi-beats chillhop gangsta-rap trap jazz-rap',
    'rap': 'drill gangsta-rap jazz-rap', 'folk': 'folk-rock',
    'classical': 'string-quartet', 'reggae': 'dub',
    'soul': 'neo-soul', 'country': 'country-pop country-rock',
}
STYLES = set(CHILDREN) | set(' '.join(CHILDREN.values()).split()) | set(
    'bluegrass bossa-nova disco blues funk gospel r-b latin afrobeat trip-hop new-wave latin-pop dancehall'.split())
ALIASES = {'heavy-metal-music':'metal', 'hip-hop-music':'hip-hop','rap-music':'rap',
           'lo-fi-hip-hop':'lofi-beats','lofi-hip-hop':'lofi-beats', 'synth-pop':'synthpop',
           'synthesizer-pop':'synthpop', 'rhythm-and-blues':'r-b', 'contemporary-r-b':'r-b',
           'drum-n-bass':'drum-and-bass', 'a-cappella-music':'a-cappella'}
LANG = dict(English='en', Danish='da', Swedish='sv', Spanish='es', Italian='it',
            French='fr', German='de', Japanese='ja', Korean='ko', Portuguese='pt',
            Norwegian='no', Dutch='nl', Russian='ru')
# Families can overlap. An adjacent genre is insufficient to disprove a style.
NEAR = ['rock metal punk blues grunge folk country new-wave',
        'rock pop soul funk disco r-b country folk new-wave latin-pop',
        'jazz bossa-nova soul funk blues gospel latin swing afrobeat',
        'electronic pop disco funk synthpop new-wave trip-hop',
        'hip-hop r-b funk soul electronic trip-hop dancehall reggae',
        'jazz hip-hop trip-hop lofi-beats chillhop', 'reggae dub electronic dancehall',
        'folk country bluegrass blues gospel', 'classical ambient jazz', 'latin latin-pop bossa-nova pop']
ROOTS = {s for s in STYLES if not any(s in v.split() for v in CHILDREN.values())}
GROUPS = [set(line.split()) for line in NEAR]


def expand(tags):
    tags = set(tags)
    for _ in range(3):
        tags.update(s for s, sub in CHILDREN.items() if tags.intersection(sub.split()))
    if tags & {'vocals','lead-vocal','lang-en','lang-da','lang-fr','lang-sv','lang-es','lang-it','harsh-vocal'}:
        tags.add('vocals')
    if '!vocals' in tags:
        tags.update({'!lead-vocal','!harsh-vocal'})
    if 'a-cappella' in tags:
        tags.update({'vocals','!instruments'})
    if 'solo-piano' in tags or 'string-quartet' in tags:
        tags.add('instruments')
    if 'rap' in tags and '!vocals' not in tags:
        tags.update({'lead-vocal','vocals'})
    if 'lofi-beats' in tags or 'chillhop' in tags:
        tags.add('beats')
    return tags


def distant(a, b):
    x, y = a & ROOTS, b & ROOTS
    return bool(x and y and x.isdisjoint(y) and not any(g & a and g & b for g in GROUPS))


def key(track):
    return artist(track) + '|' + normal(title(track))


def dated(tags):
    return {int(t) for t in tags if re.fullmatch(r'(?:19|20)\d\d',t)}


@lru_cache(maxsize=1)
def annotations():
    path = LAB/'consensus.json'
    if not path.is_file():
        return {}
    votes = json.loads(path.read_text())
    return {k: set(v[0]) & set(v[1]) for k,v in votes.items() if len(v) == 2}


@lru_cache(maxsize=1)
def published():
    with Path(__file__).with_name('references.tsv').open() as stream:
        return {r['artist']+'|'+r['title']: (set(r['facts'].split()),r['source'])
                for r in csv.DictReader(stream,delimiter='\t')}


def facts(track):
    """Use only the external reference, never provider genre, date or popularity."""
    wd, lr = matched(track)
    tags = set(annotations().get(key(track), set()))
    sources = []
    if tags:
        sources.append('blind')
    reference = published().get(key(track))
    if reference:
        tags.update(reference[0])
        sources.append(reference[1])
    years = set()
    for r in wd:
        sources.append(r['song'].split('/')[-1])
        g = normal(r.get('genreLabel','')).replace(' ','-')
        g = ALIASES.get(g, g.removesuffix('-music'))
        if g in STYLES or g in {'ballad','christmas','a-cappella'}:
            tags.add(g)
        if r.get('date','')[:4].isdigit():
            years.add(int(r['date'][:4]))
        lang = r.get('languageLabel')
        if lang in LANG:
            tags.add('lang-'+LANG[lang])
        if r['typeLabel'] == 'music track with vocals':
            tags.add('vocals')
        if r['typeLabel'] == 'instrumental':
            tags.add('!vocals')
    if years:
        tags.add(str(min(years)))
    for r in lr:
        sources.append('LR'+str(r['id']))
        if r['instrumental'] and not (r['hasPlainLyrics'] or r['hasSyncedLyrics']):
            tags.add('!vocals')
        if r['instrumental'] is False and r['hasSyncedLyrics']:
            tags.add('vocals')
        elif not r['instrumental'] and r['hasPlainLyrics']:
            tags.add('plain-only')
    tags = expand(tags)
    if 'plain-only' in tags and '!vocals' in tags:
        tags.difference_update(['!vocals','!lead-vocal','!harsh-vocal'])
    for t in list(tags):
        if '!'+t in tags:
            tags.difference_update([t,'!'+t])
            if t == 'vocals':
                tags.difference_update(['lead-vocal','!lead-vocal','harsh-vocal','!harsh-vocal'])
    return tags, sorted(set(sources))


def test(term, tags, track, before):
    if term == 'change':
        if len(before) != 2:
            return None
        return not same(track,before[-1][0])
    if term == 'like-first':
        if len(before) != 2:
            return None
        anchor, first = before[0]
        if same(track,anchor):
            return False
        if artist(anchor) == artist(track):
            return True
        if distant(first,tags):
            return False
        if first & tags & STYLES and first & tags & {'smooth','restrained','upbeat','riff','heavy','danceable','dark','sad','aggressive'}:
            return True
        return None
    if term in {'faster','harder','softer'}:
        if len(before) != 2:
            return None
        scale = {'faster':['slow','midtempo','fast'], 'harder':['restrained','driving','heavy'],
                 'softer':['heavy','driving','restrained']}[term]
        current = [i for i,t in enumerate(scale) if t in tags]
        prior = [i for i,t in enumerate(scale) if t in before[-1][1]]
        return current[0] > prior[0] if len(current) == len(prior) == 1 else None
    if '..' in term:
        start,end = map(int,term.split('..'))
        answers = {start <= y <= end for y in dated(tags)}
        return answers.pop() if len(answers) == 1 else None
    if term in tags:
        return True
    if '!'+term in tags:
        return False
    if term.startswith('lang-') and ('!vocals' in tags or any(t.startswith('lang-') for t in tags)):
        return False
    if term in STYLES and distant(expand([term]),tags):
        return False
    return None


def same(a,b):
    return a['id']==b['id'] or key(a)==key(b)


def grade(case, track, tags, before):
    if case['prior'] and len(before) < 2:
        return '?', False, ['setup']
    missing, wrong, severe = [], [], False
    for field,want in [('must',True), ('exclude',False)]:
        for term in filter(None,case[field].split(',')):
            answer = test(term,tags,track,before)
            if answer is None:
                missing.append(term)
            elif answer != want:
                wrong.append(term)
                severe |= not want or '..' in term or term.startswith('lang-') or (
                    term in STYLES and distant(expand([term]),tags))
    if wrong:
        return 'miss', severe, wrong
    return ('?',False,missing) if missing else ('hit',False,[])


def summarize(trial, case, favorites, cache):
    def lookup(t):
        k = (t['id'],key(t),t.get('durationSeconds'))
        if k not in cache:
            cache[k] = facts(t)
        return cache[k]
    before = [(t,lookup(t)[0]) for t in trial['prior']]
    items = trial['songs']
    names = [artist(t) for t in items]
    tags = [lookup(t)[0] for t in items]
    detail = [grade(case,t,d,before) for t,d in zip(items,tags)]
    marks = [r[0] for r in detail]
    row = Counter(sets=1, silent=int(not items), full8=int(len(items)>=8), full30=int(len(items)>=30),
                  setup_failed=int(trial['failedPrior']), follow=int(bool(case['prior'])))
    for label,sl in [('first',slice(1)), ('opening',slice(8)), ('tail',slice(8,30))]:
        part = marks[sl]
        row[label+'_n'] += len(part)
        row[label+'_hit'] += part.count('hit')
        row[label+'_miss'] += part.count('miss')
        row[label+'_unknown'] += part.count('?')
    row['all8'] = int(marks[:8] == ['hit']*8)
    row['severe'] = sum(int(s) for _,s,_ in detail)
    row['severe_first'] = int(bool(detail) and detail[0][1])
    row['severe_sets'] = int(row['severe']>0)
    row['transition_n'] = max(0,len(items)-1)
    row['jumps'] = sum(distant(x,y) for x,y in zip(tags,tags[1:]))
    row['transition_known'] = sum(bool(x & ROOTS and y & ROOTS) for x,y in zip(tags,tags[1:]))
    row['adjacent'] = sum(a==b for a,b in zip(names,names[1:]))
    row['repeats'] = sum(any(same(t,b) for b in items[:i]) for i,t in enumerate(items))
    row['repeat_sets'] = int(row['repeats']>0)
    row['five_in_eight'] = int(any(max(Counter(names[i:i+8]).values()) >= 5 for i in range(len(names)-7)))
    row['refills'] = len(trial['refills'])
    row['empty_refills'] = trial['added'].count(0)
    if 'vocals' in case['exclude'].split(','):
        row['vocal_n'] = len(tags)
        row['vocal_leaks'] = sum('vocals' in d for d in tags)
        row['vocal_unknown'] = sum(not bool(d & {'vocals','!vocals'}) for d in tags)
        row['vocal_plain_only'] = sum('plain-only' in d and not d & {'vocals','!vocals'} for d in tags)
        row['vocal_opening'] = sum('vocals' in d for d in tags[:8])
        row['vocal_first'] = sum('vocals' in d for d in tags[:1])
    for i,(name,mark) in enumerate(zip(names,marks)):
        own = int(name in favorites[trial['profile']])
        peer = sum(name in pref for p,pref in favorites.items() if p != trial['profile'])
        row['own'] += own
        row['peer_sum'] += peer
        if mark == 'hit':
            row['own_fit'] += own
            row['peer_fit_sum'] += peer
        if i < 8:
            row['opening_own'] += own
            row['opening_peer_sum'] += peer
    traces = [{'track': t['id'], 'mark':m,'severe':s,'why':why,'facts':sorted(d),'refs':lookup(t)[1]}
              for t,d,(m,s,why) in zip(items,tags,detail)]
    return row, traces


def report(folder, live, dest, rows, profiles):
    favorites = {p:{normal(a) for a,_ in pairs} for p,pairs in profiles.items()}
    counters = defaultdict(Counter)
    cache, audit = {}, {}
    for case in rows:
        starts, prefix = [], []
        for p in profiles:
            k = f"{case['id']}-{p}"
            trial = json.loads((folder/(k+'.json')).read_text())
            if (trial['id'], trial['profile']) != (case['id'],p) or len(trial['songs'])>30:
                raise ValueError('Mislabeled trial')
            if trial['started'] != bool(trial['songs']) or len(trial['refills']) != len(trial['added']):
                raise ValueError('Broken queue capture')
            result,audit[k] = summarize(trial,case,favorites,cache)
            names = tuple(map(key,trial['songs'][:8]))
            starts.append(names[:1])
            prefix.append(names)
            split = 'open' if case['id'][0] == 'O' else 'hidden'
            for group in ('all',split,case['lang'],p,case['kind'],split+'/'+case['kind'],case['id']):
                counters[group].update(result)
        for group in ('all',split,case['lang'],case['kind'],case['id']):
            counters[group].update(paired=1, changed_first=int(len(set(starts))>1), changed_eight=int(len(set(prefix))>1))
    if live.is_dir():
        measurements = [json.loads(p.read_text()) for p in live.glob('*.json')]
        if len(measurements) != 24:
            raise ValueError('Incomplete timing panel')
        times = sorted(t['seconds'] for t in measurements if t.get('seconds') is not None)
        counters['live'].update(sets=len(measurements), silent=len(measurements)-len(times))
        lookup = {row['id']:row for row in rows}
        for t in measurements:
            count, audit['live-'+t['id']+'-'+t['profile']] = summarize(t,lookup[t['id']],favorites,cache)
            for name in ('first_n','first_hit','first_miss','first_unknown','severe_first'):
                counters['live'][name] += count[name]
        if all('modelCalls' in t for t in measurements):
            counters['live'].update(model_available=sum(t['modelAvailable'] for t in measurements),
                                    model_calls=sum(t['modelCalls'] for t in measurements),
                                    model_errors=sum(t['modelErrors'] for t in measurements))
        if times:
            counters['live'].update(median_ms=round(statistics.median(times)*1000),p90_ms=round(times[math.ceil(.9*len(times))-1]*1000))
    columns = list(dict.fromkeys(k for row in counters.values() for k in row))
    with dest.open('w') as stream:
        writer=csv.writer(stream,delimiter='\t',lineterminator='\n')
        writer.writerow(['group',*columns])
        for group,row in counters.items():
            writer.writerow([group,*[row[k] if k in row or not (k.endswith('_ms') or group=='live' or k in ('paired','changed_first','changed_eight')) else '' for k in columns]])
    dest.with_suffix('.audit.json').write_text(json.dumps(audit,ensure_ascii=False))
