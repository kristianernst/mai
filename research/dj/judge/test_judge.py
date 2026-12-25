import unittest
import hashlib
import io
import json
from unittest.mock import patch
from collections import Counter
import judge
import paired
import rescore
import routes
import score
from pathlib import Path
import tempfile


def song(name='one', artist='Some band'):
    return {'id': name,'title':name,'artist':artist,'durationSeconds':180}


def rule(must, exclude='', prior=''):
    return dict(must=must,exclude=exclude,prior=prior)


class JudgeTest(unittest.TestCase):
    def test_guest_route_check(self):
        with patch('judge.urllib.request.urlopen') as get:
            with self.assertRaises(ValueError):
                judge.check_guest(8765, topic=True)
            get.assert_not_called()
            get.return_value = io.BytesIO(b'{"paths":{"/search":{}}}')
            with self.assertRaisesRegex(RuntimeError, 'missing catalogue routes'):
                judge.check_guest(18766, topic=True)
            get.return_value = io.BytesIO(b'{"paths":{"/search":{}, "/topic":{}}}')
            judge.check_guest(51234, topic=True)
            get.assert_called_with('http://127.0.0.1:51234/openapi.json', timeout=10)

    def grade(self, must, tags, exclude='', prior=None, recording=None):
        return score.grade(rule(must,exclude,'prior' if prior is not None else ''),
                           recording or song(),score.expand(tags.split()),prior or [])[0]

    def test_requirements(self):
        self.assertEqual(self.grade('hard-rock','rock'),'?')
        self.assertEqual(self.grade('rock','hard-rock'),'hit')
        self.assertEqual(self.grade('hard-rock','hard-rock','blues'),'?')
        self.assertEqual(self.grade('hard-rock','hard-rock blues','blues'),'miss')
        self.assertEqual(self.grade('jazz','jazz !vocals','vocals'),'hit')
        self.assertEqual(self.grade('jazz','vocals','vocals'),'miss')
        self.assertEqual(self.grade('lofi-beats,beats','lofi-beats vocals','lead-vocal'),'?')
        self.assertEqual(self.grade('lofi-beats,beats','lofi-beats rap','lead-vocal'),'miss')
        self.assertEqual(self.grade('metal','metal !harsh-vocal','harsh-vocal'),'hit')
        self.assertEqual(self.grade('techno,heavy','heavy'),'?' )

    def test_date_language_and_prior(self):
        self.assertEqual(self.grade('rock,1980..1989','rock 1989'),'hit')
        self.assertEqual(self.grade('rock,1980..1989','rock 1979 1981'),'?')
        self.assertEqual(self.grade('rock,1980..1989','rock 1990'),'miss')
        self.assertEqual(self.grade('pop,lang-da','pop lang-sv'),'miss')
        self.assertEqual(self.grade('jazz','jazz',prior=[]),'?')
        prior = [(song('first'),{'jazz','smooth'}),(song('second','Duo'),{'slow'})]
        self.assertEqual(self.grade('jazz,faster','jazz fast',prior=prior),'hit')
        self.assertEqual(self.grade('jazz,like-first','jazz',prior=prior,recording=song('first')),'miss')
        self.assertEqual(self.grade('jazz,change','jazz',prior=prior,recording=song('second','Duo')),'miss')

    def test_provider_hints_never_count(self):
        track = {**song(), 'title':'Hard Rock Live 1987', 'releaseYear':1987,'genre':'rock'}
        with patch('score.matched',return_value=([],[])),patch('score.annotations',return_value={}):
            self.assertEqual(score.facts(track), (set(),[]))

    def test_conflicts(self):
        refs = [dict(id=1,instrumental=False,hasPlainLyrics=True,hasSyncedLyrics=True),
                dict(id=2,instrumental=True,hasPlainLyrics=False,hasSyncedLyrics=False)]
        with patch('score.matched',return_value=([],refs)),patch('score.annotations',return_value={}):
            self.assertFalse(score.facts(song())[0] & {'vocals','!vocals','!lead-vocal'})

    def test_plain_text_alone_is_not_a_voice(self):
        ref = dict(id=9,instrumental=False,hasPlainLyrics=True,hasSyncedLyrics=False)
        with patch('score.matched',return_value=([],[ref])),patch('score.annotations',return_value={}):
            tags,_ = score.facts(song())
            self.assertIn('plain-only',tags)
            self.assertNotIn('vocals',tags)
            self.assertNotIn('!vocals',tags)

    def test_short_sets(self):
        songs = [song(str(i)) for i in range(8)] + [song('1')]
        trial = dict(songs=songs,prior=[],profile='p',failedPrior=False,refills=[7],added=[2])
        with patch('score.facts',return_value=({'jazz'},[])):
            row,_ = score.summarize(trial,rule('jazz'),{'p':set()}, {})
        self.assertEqual((row['first_hit'],row['opening_hit'],row['tail_hit']), (1,8,1))
        self.assertEqual((row['repeats'],row['adjacent'],row['five_in_eight']), (1,8,1))
        self.assertEqual(row['full30'],0)

    def test_panel(self):
        rows,profiles = judge.panel()
        self.assertEqual(len(judge.trials(rows,profiles,'replay')),640)
        self.assertEqual(len(judge.trials(rows,profiles,'live')),24)
        self.assertEqual(len(set(r['request'] for r in rows)),160)
        self.assertEqual(Counter((r['lang'],r['kind']) for r in rows[:80]),
                         Counter((r['lang'],r['kind']) for r in rows[80:]))

    def test_isolated_bridge(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)
            self.assertEqual(judge.tape_for(path), judge.LAB/'tape')
            (path/'bridge.txt').write_text('tape-candidate1\n')
            self.assertEqual(judge.tape_for(path), judge.LAB/'tape-candidate1')
            (path/'bridge.txt').write_text('tape-../tape')
            with self.assertRaises(ValueError):
                judge.tape_for(path)

    def test_gap_is_never_an_unknown_or_a_hit(self):
        old = [{'mark':m} for m in ['hit','miss','?','hit']]
        new = [{'mark':m} for m in ['?','hit']]
        self.assertEqual(paired.changes(old, new, range(5)),
                         Counter({('hit','?'):1, ('miss','hit'):1, ('?','gap'):1,
                                  ('hit','gap'):1, ('gap','gap'):1}))
        trial = dict(songs=[], prior=[], profile='p', failedPrior=False, refills=[], added=[])
        row, _ = score.summarize(trial, rule('rock'), {'p':set()}, {})
        self.assertEqual((row['silent'], row['first_n'], row['first_hit']), (1,0,0))

    def test_only_extend_gaps_and_preserve_incomplete_attempt(self):
        with tempfile.TemporaryDirectory() as d, patch('judge.run') as run:
            path = Path(d)
            replay, tape = path/'replay', path/'tape-2'
            replay.mkdir()
            tape.mkdir()
            jobs = [dict(id='case', profile=p) for p in ['a','b']]
            (tape/'known.json').touch()
            (replay/'case-a.json').write_text('{"calls":["known"]}')
            (replay/'case-b.json').write_text('{"calls":["unknown"]}')
            (path/'replay.log').write_text('build error')
            self.assertFalse(judge.fill_missing('lab', path, jobs, tape, 0))
            (path/'replay.log').write_text('Missing searches')
            self.assertTrue(judge.fill_missing('lab', path, jobs, tape, 0))
            self.assertTrue((path/'uncached-0/replay/case-b.json').exists())
            run.assert_called_once_with('lab', jobs[1:], path/'uncached-0/capture',
                                        'capture', build=False, tape='tape-2', warm=[])

    def test_exact_spare_lookup_only_during_recovery(self):
        with tempfile.TemporaryDirectory() as d, patch('judge.run') as run:
            path = Path(d)
            replay, tape = path/'replay', path/'tape-2'
            replay.mkdir()
            tape.mkdir()
            jobs = [dict(id='case', profile='a')]
            parts = ['search','Fourth artist','15']
            name = hashlib.sha256(chr(31).join(parts).encode()).hexdigest()
            (replay/'case-a.json').write_text(json.dumps({'calls':[name]}))
            (path/'replay.log').write_text('Missing searches')
            keys = replay/'missing-searches'
            keys.write_text(json.dumps({name: ['search','Wrong artist','15']}))
            with self.assertRaises(ValueError):
                judge.fill_missing('lab', path, jobs, tape, 0)
            run.assert_not_called()
            lookups = [parts, ['playlist','classic rock','15'], ['related','catalog-id','16'], ['topic','happy']]
            recorded = {hashlib.sha256(chr(31).join(q).encode()).hexdigest(): q for q in lookups}
            (replay/'case-a.json').write_text(json.dumps({'calls':list(recorded)}))
            keys.write_text(json.dumps({**recorded,'other':['search','Ignore','8']}))
            self.assertTrue(judge.fill_missing('lab', path, jobs, tape, 0))
            run.assert_called_once_with('lab', jobs, path/'uncached-0/capture',
                                        'capture', build=False, tape='tape-2', warm=lookups)

    def test_failed_or_incomplete_replay_cannot_be_rescored(self):
        with tempfile.TemporaryDirectory() as d, patch.object(rescore, 'LAB', Path(d)):
            path = Path(d)/'runs'/'example'
            (path/'replay').mkdir(parents=True)
            log = path/'replay.log'
            log.write_text('** TEST EXECUTE FAILED **')
            with self.assertRaisesRegex(ValueError, 'incomplete replay'):
                rescore.write(path)
            log.write_text('** TEST EXECUTE SUCCEEDED **')
            (path/'replay/missing-searches').touch()
            with self.assertRaisesRegex(ValueError, 'incomplete replay'):
                rescore.write(path)

    def test_paired_coverage_excludes_unfilled_positions(self):
        names = ['case-a','case-b']
        queues = {k:dict(profile=k[-1],songs=[song('one','A'),song('two','B')]) for k in names}
        marks = {k:[dict(facts=['!vocals'],mark='hit'),
                    dict(facts=['vocals'],mark='miss')] for k in names}
        lengths = {'case-a':1,'case-b':1}
        prefs = {'a':[['A','one']], 'b':[['B','two']]}
        voice = paired.voice(marks, names, range(8), lengths)
        self.assertEqual((voice['positions'], voice['leaks'], voice['unknown']),(2,0,0))
        peer = {'case-a':[dict(facts=['vocals'])], 'case-b':[dict(facts=[])]}
        paired_flags = paired.voice(peer, names, range(8), lengths, marks)
        self.assertEqual((paired_flags['both_known'],paired_flags['leak_here_only']),(1,1))
        value = paired.taste(queues, marks, names, lengths, prefs)
        self.assertEqual((value['a_own'],value['b_own'],value['peer_sum'],value['own_fit']),(1,0,1,1))

    def test_paths_and_extra_prompts(self):
        extra = judge.list_probes()
        self.assertEqual(len(extra), 80)
        self.assertEqual(len({r['request'] for r in extra}), 20)
        self.assertEqual(len({r['seed'] for r in extra}), 20)
        queues = {case+'-'+p:dict(id=case, route=route, marks={'topicAttempt':[]})
                  for case, route in [('X','list'),('Y','mind'),('Z','mind')] for p in ['a','b']}
        queues['Z-b']['route'] = 'silent'
        self.assertEqual(routes.by_route(queues, ['a','b']),
                         {'list':['X'], 'mind':['Y'], 'mixed':['Z']})

    def test_route_comparison_equal_depth_and_order(self):
        profiles = {'a':[['A','one']], 'b':[['B','two']]}
        queues = {'X-a':dict(profile='a',songs=[song('one','A'),song('two','B')]),
                  'X-b':dict(profile='b',songs=[song('two','B'),song('one','A')])}
        marks = {n:[dict(mark='hit')]*2 for n in queues}
        summary = routes.summarize([(queues, marks)], ['X'], profiles, 2)[0]
        self.assertEqual((summary['membership'], summary['sequence']), (0,1))
        shorter = dict(queues)
        shorter['X-a'] = dict(profile='a',songs=[song('one','A')])
        rows = routes.summarize([(queues, marks),(shorter, marks)], ['X'], profiles, 2)
        for r in rows:
            self.assertEqual((r.get('filled',0),r['opportunities'],r['own']), (0,2,2))
        self.assertTrue(routes.alternate('CABBABABA'))
        self.assertFalse(routes.alternate('AAAAAAA'))
        self.assertFalse(routes.alternate('ABABA'))


if __name__ == '__main__':
    unittest.main()
