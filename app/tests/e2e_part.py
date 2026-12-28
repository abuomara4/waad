#!/usr/bin/env python3
"""The browser test in three parts that run at the same time on three servers (one run had grown past the job's 100 minutes, 2026-12-27).
  python3 app/tests/e2e_part.py 1    from the start to the mark, without the sweep
  python3 app/tests/e2e_part.py 2    from the mark to the end: every block after it opens its own company
  python3 app/tests/e2e_part.py 3    from the start to the end of the sweep (every screen at five widths), then nothing more
All keep the helpers above the browser's launch and the lines after the last block; every line of the test is in one part at least."""
import os, runpy, sys
HERE = os.path.dirname(os.path.abspath(__file__)); MARK = '# ---------- 0363 START:'
def split(src):
    s = src.split('\n')
    one = lambda what, hits: hits[0] if len(hits) == 1 else sys.exit('e2e_part: %d places for %s' % (len(hits), what))
    launch = one('the launch', [n for n, l in enumerate(s) if l.strip().startswith('b = pw.chromium.launch')])
    mark = one('the mark', [n for n, l in enumerate(s) if MARK in l])
    last = max(n for n, l in enumerate(s) if l.startswith('    # ---------- ') and l.rstrip().endswith('END ----------'))
    sw0, sw1 = one('the sweep', [n for n, l in enumerate(s) if '# ---------- SWEEP START:' in l]), one('its end', [n for n, l in enumerate(s) if l.strip() == '# ---------- SWEEP END ----------'])
    assert launch < sw0 < sw1 < mark < last, 'e2e_part: the marks are out of order'
    kept = [set(range(0, sw0)) | set(range(sw1, mark)) | set(range(last, len(s))), set(range(0, launch + 1)) | set(range(mark, len(s))), set(range(0, sw1 + 1)) | set(range(last, len(s)))]
    assert kept[0] | kept[1] | kept[2] == set(range(len(s))), 'e2e_part: a line is in no part'
    return ['\n'.join(s[n] for n in sorted(k)) for k in kept]
if __name__ == '__main__':
    part = split(open(os.path.join(HERE, 'e2e_app.py'), encoding='utf-8').read())[{'1': 0, '2': 1, '3': 2}[sys.argv[1]]]
    out = os.path.join(HERE, '_e2e_part%s.py' % sys.argv[1]); open(out, 'w', encoding='utf-8').write(part)
    print('browser test, part', sys.argv[1], '·', part.count('\n') + 1, 'lines', flush=True)
    try: runpy.run_path(out, run_name='__main__')
    finally: os.remove(out)
