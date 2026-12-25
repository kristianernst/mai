"""Invented monophonic phrases and fictional song facts. No sound output."""
import numpy as np

def tunes(seed):
    rng = np.random.default_rng(seed)
    scale = np.array([0,2,4,5,7,9,11])
    for i in range(192):
        degrees = [7]
        for j in range(15):
            degrees.append(np.clip(degrees[-1]+rng.choice([-3,-2,-1,-1,0,1,1,2,3]),2,13))
        d = np.array(degrees)
        durations = rng.choice([.22,.33,.44,.66],16,p=[.2,.35,.3,.15])
        yield (scale[d%7] + (d//7-1)*12, durations)

def make(seed,i,tune,mode):
    rng = np.random.default_rng([seed,i,ord(mode[0])])
    notes, seconds = tune
    click = mode == 'tap'
    if mode=='fragment':
        notes, seconds = notes[4:14], seconds[4:14]
    bad, whistle = mode=='bad', mode=='whistle'
    ref = mode=='ref'
    bpmFactor = 1 if ref else rng.uniform(.72,1.33)
    root = 55 if ref else (84 if whistle else 55)+rng.uniform(-5,5)
    parts = []
    drift = rng.uniform(-1.6,1.6)
    for j,(n,d) in enumerate(zip(notes,seconds)):
        t = np.arange(round(16000*d*bpmFactor*(1 if ref else rng.uniform(.78,1.22))))/16000
        if click:
            parts.append(np.where(t<.012,rng.normal(0,.15,len(t)),0))
            continue
        p = root + n
        if not ref:
            p += rng.normal(0,1.8 if bad else .34)+drift*j/16
            p += .29*np.sin(t*33) + (notes[j-1]-n if j else 0)*np.exp(-t/.033)
        phase = np.cumsum(440*2**((p-69)/12)*np.ones(len(t)))*(2*np.pi/16000)
        y = np.sin(phase)
        if not whistle:
            y += (.9 if bad else .38)*np.sin(2*phase)+.32*np.sin(3*phase)
        env = np.clip(np.minimum(t,t[-1]-t-.025)*70,0,1)
        if bad:
            y += rng.normal(0,1,len(t))*(t<.045)
        parts.append(.26*y*env)
    y = np.concatenate(parts)
    if not ref and not click:
        y += rng.normal(0,.027 if bad else .008,len(y))
    return np.clip(y,-1,1).astype('<f4')

# Ordered as genre, music feel, sounds, pace, energy, year, language.
facts = [
'soul pop wistful vocals brass medium lively 2016 english',
'soul pop warm vocals piano slow gentle 2002 english',
'jazz warm brass piano medium gentle 1958 instrumental',
'rock dark guitar vocals fast intense 1993 english',
'electronic bright synth fast lively 2012 instrumental',
'folk calm acoustic guitar vocals slow gentle 1972 danish',
'pop playful vocals synth fast lively 2020 danish',
'metal tense guitar fast intense 1987 instrumental',
'classical wistful piano slow gentle 1890 instrumental',
'dance electronic dark synth medium lively 1999 instrumental',
'reggae playful guitar vocals medium gentle 1980 english',
'hiphop tense rap drums medium intense 2005 french',
'rock warm guitar vocals medium gentle 1998 danish',
'pop wistful piano vocals slow gentle 2019 english',
'jazz bright vocals brass fast lively 1964 english',
'soul pop bright brass vocals fast intense 2011 english']
prompts = [
(0,'kinda soul, kinda pop, sad but you can dance to it','lidt soul, lidt pop, trist men man kan danse til den'),
(1,'mellow soul at the keys with a singer','stille soul med klaver og sang'),
(2,'old jazz with horns and no singing','gammel jazz med blæsere uden sang'),
(3,'fast brooding nineties rock','hurtig dyster rock fra halvfemserne'),
(4,'sunny electronic rush with no singer','lys hurtig elektronisk musik uden vokal'),
(5,'quiet Danish folk with acoustic guitar','rolig dansk folkemusik med akustisk guitar'),
(6,'fun bouncy pop sung in Danish','sjov livlig pop sunget på dansk'),
(7,'heavy metal riff without words','tungt metalriff uden ord'),
(8,'slow sad piano alone','langsom trist klaver helt alene'),
(9,'moody dance music with synthesizers','mørk dansemusik med synthesizere'),
(10,'cheeky reggae with a guitar','fræk reggae med guitar'),
(11,'French rapping over hard drums','fransk rap med hårde trommer'),
(12,'soft rock in Danish','blød rock på dansk'),
(13,'sad pop ballad with piano','trist popballade med klaver'),
(14,'upbeat vocal jazz with horns','livlig jazz med sang og blæsere'),
(15,'powerful happy fast soul pop','kraftig glad hurtig soulpop')]
