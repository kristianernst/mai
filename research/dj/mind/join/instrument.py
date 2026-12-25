from pathlib import Path
for name in ['Ranking/RequestedSet','Agent/MoodShelf']:
    src = Path('Mai', 'Core' if name.startswith('Ranking') else 'Services',name+'.swift')
    text = src.read_text()
    start = end = ''
    if name.startswith('Ranking'):
        start, end = 'private func evidence(', 'private static func voice('
    else:
        start, end = 'func candidate(', 'private static func plausible('
    a,b=text.index(start),text.index(end)
    lines = text[a:b].splitlines(True)
    for i,line in enumerate(lines):
        if 'return nil' in line:
            label = str(text.count('\n',0,a)+i+1)
            lines[i]=line.replace('return nil',f'Survey.reject("{src.stem}{label}"); return nil')
    edited = text[:a]+''.join(lines)+text[b:]
    edited = edited.replace("judgement.value <= 0.3 { continue }",
        'judgement.value <= 0.3 { if styles.count == 1 { Survey.reject("contrary"); return nil }; continue }')
    Path('.lab/swift',src.name).write_text(edited)
