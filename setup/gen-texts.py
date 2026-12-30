# texts.txt -> texts.h. Stops when a language or a line is missing.
import re, sys
blocks, order = {}, []
for line in open('texts.txt', encoding='utf-8-sig').read().split('\n'):
    line = line.rstrip('\r')
    if line.startswith('#') or not line: continue
    m = re.fullmatch(r'\[([A-Za-z-]+)\]', line)
    if m: order.append(m[1]); blocks[m[1]] = []; continue
    if line != line.strip(): sys.exit(f'{order[-1]}: space at the end or start: {line!r}')
    blocks[order[-1]].append(line)
n = len(blocks['en']); same = {'en-US': 'en', 'en-GB': 'en', 'es-MX': 'es-ES', 'fr-CA': 'fr-FR'}
for k in order:
    if len(blocks[k]) != n: sys.exit(f'{k}: {len(blocks[k])} lines instead of {n}')
    for a, b in zip(blocks['en'], blocks[k]):
        if a.count('\\n') != b.count('\\n'): sys.exit(f'{k}: line break missing: {b}')
        for w in ('JTC OS', 'Xbox', 'OneDrive', 'Outlook', 'Copilot', 'Power Automate', 'Paint' if k == 'en' else 'JTC OS'):
            if w in a and w not in b: sys.exit(f'{k}: "{w}" missing: {b}')
tags = re.findall(r'\{ L"([A-Za-z-]+)", L"', open('JTCSetup.cpp', encoding='utf-8').read().split('allLangs[] = {')[1].split('};')[0])
row = []
for t in tags:
    r = t if t in blocks else same.get(t)
    if r is None: sys.exit(f'no texts for {t}')
    row.append((t, order.index(r)))
def esc(s):
    o = ''
    for c in s:
        if c == '"': o += '\\"'
        elif ord(c) < 128: o += c
        else: o += '\\u%04x' % ord(c)
    return o
with open('texts.h', 'w', encoding='ascii', newline='\n') as f:
    f.write(f'// made by gen-texts.py from texts.txt\nstatic const int TextCount = {n};\nstruct TextRow {{ const wchar_t* tag; int row; }};\nstatic const TextRow TextRows[] = {{ ' + ', '.join(f'{{ L"{t}", {r} }}' for t, r in row) + ' };\n')
    f.write('static const wchar_t* const Texts[][TextCount] = {\n' + ',\n'.join('  { ' + ',\n    '.join(f'L"{esc(s)}"' for s in blocks[k]) + ' }' for k in order) + ' };\n')
print(f'{len(order)} languages with {n} texts, used for {len(tags)}')
