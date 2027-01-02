#!/usr/bin/env python3
"""Lists every Arabic text run the UI can show (app source + DB messages/seed names) and reports runs missing from i18n/en.tsv."""
import re, os, glob, sys
D = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(D)
L = r'[ء-غـ-ْٰ-ۓ]'
RUN = re.compile(L + r'+(?:[  ]+' + L + r'+)*')
def runs():
    files = glob.glob(os.path.join(ROOT, 'src', '*.js')) + glob.glob(os.path.join(ROOT, '..', 'supabase', 'migrations', '*.sql')) + [os.path.join(ROOT, 'build.py')]
    out = {}
    for f in files:
        if f.endswith('i18n_en.js') or f.endswith('letters.js') or f.endswith('legal.js') or f.endswith('forms_lib.js') or f.endswith('help_lib.js') or f.endswith('assistant_xl.js') or f.endswith('guide_lib.js') or f.endswith('duties_lib.js') or f.endswith('duties_docs.js') or f.endswith('welcome.js') or f.endswith('receipt_text.js') or f.endswith('words.js') or f.endswith('quote_doc.js') or f.endswith('waad_docs.js') or f.endswith('waad_inv.js') or f.endswith('paper_text.js') or f.endswith('whatif.js') or f.endswith('cvmatch.js') or f.endswith('support_lib.js') or f.endswith('export_lib.js') or f.endswith('assistant.js') or f.endswith('assistant_engine.js') or f.endswith('assistant_kb.js') or f.endswith('i18n_xl.js') or f.endswith('rptpure.js') or f.endswith('dpa_text.js') or f.endswith('mkt55pure.js') or f.endswith('aipol.js') or f.endswith('dopure.js'): continue   # letter sheets render in the language chosen for the letter (data-nt)
        for line in open(f, encoding='utf-8'):
            if f.endswith('.sql') and (line.lstrip().startswith('--') or line.startswith('{"code":')): continue   # comments; 0349's official rows carry their own English
            for m in RUN.findall(line): out.setdefault(m, os.path.basename(f))
    return out
def load():
    d = {}
    p = os.path.join(D, 'en.tsv')
    if os.path.exists(p):
        for ln in open(p, encoding='utf-8'):
            ln = ln.rstrip('\n')
            if not ln or ln.startswith('#'): continue
            a, _, b = ln.partition('\t'); d[a] = b
    return d
if __name__ == '__main__':
    r, d = runs(), load()
    # the in-Kingdom texts (KSA_ON branches, config/ksa_i18n.json): joined to the build only when data_in_ksa is on, but checked always
    import json
    KSA = json.load(open(os.path.join(ROOT, '..', 'config', 'ksa_i18n.json'), encoding='utf-8'))
    d.update(KSA['en'])
    miss = [k for k in r if k not in d]
    for k in sorted(miss, key=lambda k: (r[k], k)): print(r[k] + '\t' + k)
    # the workers' languages (src/i18n_xl.js XLD): every text with an English translation needs one in each of them too, or a worker
    # reads it in English (2026-12-14: 74 new texts were found without them); counted in the same «missing» total CI checks
    import json
    xs = open(os.path.join(ROOT, 'src', 'i18n_xl.js'), encoding='utf-8').read(); i = xs.index('const XLD = ') + len('const XLD = ')
    X = json.JSONDecoder().raw_decode(xs[i:])[0]
    for l, m in KSA['xl'].items(): X[l].update(m)
    xmiss = [(l, k) for l in X for k in d if k not in X[l]]
    for l, k in xmiss: print('xl_' + l + '\t' + k)
    print(len(r), 'runs,', len(miss) + len(xmiss), 'missing' + (' (%d in the workers\' languages)' % len(xmiss) if xmiss else ''), file=sys.stderr)
