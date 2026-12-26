#!/usr/bin/env python3
"""Checks for the emulator run of .github/workflows/android.yml (the pure parts are tested by mobile/build_test.py).

  shots.py bars PICTURE dark|light|any     the clock and the battery can be read, one colour from the very top edge, the bottom strip the same
  shots.py find TEXT < ui.xml              «x y» of the middle of the button with this text (adb shell uiautomator dump)
  shots.py has TEXT < ui.xml               the text is on the screen"""
import re, sys
import xml.etree.ElementTree as ET
from collections import Counter

def light(c):
    r, g, b = [(v / 255 / 12.92 if v / 255 <= .03928 else ((v / 255 + .055) / 1.055) ** 2.4) for v in c[:3]]
    return .2126 * r + .7152 * g + .0722 * b
def contrast(a, b): x, y = sorted((light(a), light(b))); return (y + .05) / (x + .05)
def near(a, b): return max(abs(x - y) for x, y in zip(a[:3], b[:3])) <= 6

def bars(at, w, h, want='any'):
    """at(x, y) = (r, g, b). The strip looked at is inside the status bar both ways up. Returns the list of faults."""
    top, bad = int(h * (.05 if h > w else .06)), []
    px = [[at(x, y) for x in range(0, w, 2)] for y in range(top)]
    back = Counter(p for row in px for p in row).most_common(1)[0][0]
    if sum(near(p, back) for p in px[0]) < .98 * len(px[0]): bad.append('another colour at the top edge')
    if sum(near(p, back) for row in px for p in row) < .9 * top * len(px[0]): bad.append('the strip is not one colour')
    for side, part in (('clock', slice(0, len(px[0]) // 5)), ('battery', slice(-(len(px[0]) // 5), None))):
        if sum(contrast(p, back) >= 4.5 for row in px for p in row[part]) < 12: bad.append('the %s cannot be read' % side)
    low = [at(x, h - y) for y in (2, 6, 10) for x in range(0, w, 8)]
    if sum(near(p, back) for p in low) < .9 * len(low): bad.append('another colour at the bottom edge')
    tone = 'dark' if light(back) < .2 else 'light' if light(back) > .7 else 'between'
    if tone == 'between' or want not in ('any', tone): bad.append('the bars are %s, not %s' % (tone, want))
    return bad

def nodes(xml):
    i = xml.find('<?xml'); return ET.fromstring(xml[max(i, 0):xml.rfind('>') + 1]).iter('node')
def says(n, text): return text in n.get('text', '') or text in n.get('content-desc', '')
def find(xml, text):
    for n in nodes(xml):
        m = re.fullmatch(r'\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]', n.get('bounds', ''))
        if m and n.get('clickable') == 'true' and says(n, text): a, b, c, d = map(int, m.groups()); return (a + c) // 2, (b + d) // 2
    return None
def has(xml, text): return any(says(n, text) for n in nodes(xml))

if __name__ == '__main__':
    a = sys.argv[1:]
    if a[:1] == ['bars'] and len(a) == 3 and a[2] in ('dark', 'light', 'any'):
        from PIL import Image
        im = Image.open(a[1]).convert('RGB'); bad = bars(lambda x, y: im.getpixel((x, y)), *im.size, a[2])
        print('%s: %s' % (a[1].split('/')[-1], ', '.join(bad) or 'ok')); sys.exit(bool(bad))
    if a[:1] in (['find'], ['has']) and len(a) == 2:
        try: r = (find if a[0] == 'find' else has)(sys.stdin.read(), a[1])
        except ET.ParseError: r = None   # the screen was still moving: the caller asks again
        if not r: sys.exit(1)
        if a[0] == 'find': print(*r)
    else: sys.exit(__doc__)
