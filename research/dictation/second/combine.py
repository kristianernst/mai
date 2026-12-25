"""One replay of Apple's fixed observations. Reuse the service's response, no speculative second lookup in the app."""
from search import *
import subprocess
def replay(inputs,service=False):
    output=subprocess.check_output([str(w/'replay'),str(w/'near.txt')]+(['service'] if service else []),
        input=''.join(json.dumps(x,ensure_ascii=False)+'\n' for x in inputs),text=True)
    lines=output.splitlines()
    assert len(lines)==len(inputs)
    return lines
def save(d,label,ids,values):
    with open(w/f'{d}-{label}.tsv','x')as f:
        for i,v in zip(ids,values):print(i,v,sep='\t',file=f)
def second(d):
    rows=[json.loads(line) for line in open(w/f'{d}-first.log')if line.startswith('[{')]
    ids=list(read(d,'first'))
    assert len(rows)==len(ids)==(144 if d=='dev2' else 456)
    save(d,'second',ids,replay(rows))
def service(d):
    data=read(d,'second')
    first=read(d,'first')
    inputs=[]; times=[]
    for i,text in data.items():
        q=query(text)
        # Disallow a second edit and confine service confirmation to an explicit name frame.
        use=q and text==first[i] and frames.match(text)
        available=tracks(q) if use and file(q).exists() else []
        times.append(json.loads(file(q).read_text())['seconds'] if available else 0)
        inputs.append([[text,q],*available])
    fixed=replay(inputs,True)
    save(d,'service',data,[f'{t:.5f}\t{text}'for t,text in zip(times,fixed)])
def conservative(d,m):
    vocals=read(d,m)
    apple=read(d,'second')
    vocabulary={canon(x):x for x in (w/'vocab.txt').read_text().splitlines()}
    def merge(base,alt):
        a,b=frames.match(base),frames.match(alt)
        if not a or not b or canon(a.group())!=canon(b.group()):return base
        old=query(base)
        new=query(alt)
        if len(new)<5 or len(new)>36 or canon(old) in vocabulary or canon(new) not in vocabulary:return base
        if not old and len(new.split())>=2:return base[:a.end()].rstrip()+' '+vocabulary[canon(new)]
        if len(old)<5 or not set(old.casefold().split()).isdisjoint({'my','it','some','more','something','this','me','please','song','music','that','the','min','musik','noget','mere','den','det','til','igen','med','faster','slower','quieter','louder','højere','langsommere','hurtigere','guitar','piano','klaver'}):return base
        import difflib
        if difflib.SequenceMatcher(None,canon(old),canon(new)).ratio()<.50:return base
        return base[:a.end()]+vocabulary[canon(new)]
    save(d,m+'slot',apple,[merge(text,vocals[i])for i,text in apple.items()])
def canon(text):
    import unicodedata
    return ''.join(x for x in unicodedata.normalize("NFD",text.casefold().replace('&',' and '))if x.isalnum())
if __name__=="__main__":
    d=sys.argv[1]
    for m in sys.argv[2:]:
        if m=='second':second(d)
        elif m=='service':service(d)
        else:conservative(d,m)
