"""Annotated sample from round one. Manual categories and evidence, no recognition tuning."""
import json,csv
from pathlib import Path
w=Path('work/r2')
out=Path('research/dictation/results/second')
def tsv(f,col=-1):
    return {r[0]:r[col] for r in csv.reader(open(f),delimiter='\t',quoting=csv.QUOTE_NONE)}
wh=tsv(w/'audit-whisper.tsv')
qw=tsv(w/'audit-qwen.tsv')
pa=tsv(w/'audit-para.tsv',-2)
ipa=tsv(w/'phones.tsv')
first=tsv('research/dictation/results/hidden-candidate.tsv')
notes="""near Roixop is consistent across two decoders. The spelling is distinctive.
near Siren Haas and Sir and Huss share the key consonants.
ambiguous Two unstressed articles are present. They carry no signal that this is a band.
near The first A is reduced to a schwa. CDC remains clear.
ambiguous The IPA has two articles, but the decoders lose at least one.
near Qwen retains both alt and J.
near All three agree on Seager Rose, the supplied reading.
lost No transcript preserves both parts of the name above chatter.
near All three give recognizable approximations of the same three words.
lost Dog and dungeon diverge. The second article is missing.
near Tricall Quest retains the distinctive last word.
near Nateravn and Naderaven point to the title with the wrong vowels.
clear Whisper has both title words even with the Danish vowels.
near In excess is exactly the supplied reading. The spelling needs a dictionary.
near Purple rein and purple rhyme are plausible recoveries.
ambiguous Danish synthesis makes Chain sound like Shine or Shane.
ambiguous The rendered name has the Danish ending of Adele instead of the usual English sound.
ambiguous Mar, Maw and No do not identify a two-letter Danish name uniquely.
ambiguous Danish letter readings change all four English words. Even Take ends in a vowel.
near Magic Attack preserves one word and part of the other.
clear All three have the complete title.
near The IPA has the stressed vowels of the name and Qwen retains the ending.
near The IPA retains Led and Zeppelin with Danish consonants. No decoder restores the spelling.
near All three have a plausible spoken expansion of INXS.
clear Qwen has the complete artist, the others hear Oval.
near Parakeet joins the verb to Houtini. Apple English independently hears Houdini.
near The IPA still contains three syllables even though the models segment them differently.
near Soren Hus needs the accent and doubled final consonant.
near The IPA has churches. The chatter defeats the recognizers.
lost No complete distinctive word survives in any reading.
ambiguous Duo and do it are indistinguishable as clues to a short Danish title in English.
clear Two decoders have the complete artist.
lost Neither the title nor a stable sound-alike survives the chatter.
near English synthesis starts with how instead of hoo. The rest of the name is present.
clear Whisper and Parakeet retain both words.
near Click and gersklik point to the last syllable only.
clear Whisper has Volbeat.
near The IPA has both names even though the decoders disagree in chatter.
near Whisper joins Spil and MØ into one token.
lost No decoder retains the distinctive consonants above chatter.
near Badgej is a Danish phonetic approximation of both words.
near The IPA has Smooth Operator with a Danish reading of the second word.
ambiguous Bjørn can be an unrelated Danish name. Other readings lose the final consonant.
near The Danish IPA has Natteravn even though the transcripts drop the ending.
near Papa's clip and Papa slip are stable English readings of Papirsklip.
near All three have the Vinsky ending, and the IPA preserves the initial consonant.
near Miss Lizzy is the expected sound but the spelling is stylized.
near All three give Try Call Quest. The word breaks are wrong.
ambiguous Old J could indicate a different artist or an initial.
near Rosalja preserves the consonants.
near The IPA has Arctic Monkeys and the last word survives in all three readings.
near The IPA and two models retain Mitchell.
clear Qwen gives both articles as requested. Identity still requires intent.
ambiguous Sources is an alternative reading of Danish-synthesized churches.
near Nateradn is close to the title but drops the final sound.
ambiguous The IPA reads Aqua syllable by syllable in Danish and all transcripts are unstable.
near The English rendering has a soft g and a recognizable last syllable.
ambiguous Svade and shakes disagree with the intended spoken alias.
near One model retains Beatles and both preserve a similar cue.
near Two models preserve a rough fest-car sound despite the language switch."""
data=json.load(open(w/'audit.json'))
assert len(notes.splitlines())==len(data)==60
from collections import Counter
with open(out/'misses.tsv','w') as f:
    print('id','requested','name','voice','mix','round one','eSpeak IPA','Whisper','Qwen','Parakeet','class','reason',file=f,sep='\t')
    for r,n in zip(data,notes.splitlines()):
        i=r['id']
        print(i,r['text'],r['name'],r['voice'],r['mix'],first[i],ipa.get(i,''),wh[i],qw[i],pa[i],*n.split(' ',1),file=f,sep='\t')
print(Counter(n.split(' ',1)[0]for n in notes.splitlines()))
