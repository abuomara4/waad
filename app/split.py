"""Loads less with the first page (speed, owner 2026-12-27: «سرع النظام في جميع الأجهزة»): a source file is cut into its top-level
statements, and what only its own screens use leaves the page for a part (chunks/s_<name>-<hash>.js) that arrives when one of them opens.

Nothing is cut inside a statement and no name changes; the rule is conservative and read from the words of the code itself:
- `VIEWS['#/x'] = …` moves, and the page keeps core.js lazyView('part', '#/x'), unless another place also names VIEWS['#/x'] (a wrapper).
- a declaration used by another file, or by a statement that stays, stays with everything it uses, in its order.
- an `async function` used by another file moves; the page keeps a stand-in of the same name that loads the part and calls the real one
  (the part's own declaration then replaces the stand-in). Not when it opens a window or a file picker (a phone refuses those after a
  wait), nor when some code assigns the name.
- what the files of the first screen name (core, home, shell) and every bell source (…Notifs) stays: they run right after sign-in.
- every other top-level statement stays."""
import re
DECL = re.compile(r'(?:const|let|var|class|(?:async )?function\*?) ([A-Za-z_$][\w$]*)')
VIEW = re.compile(r"VIEWS\['(#/[\w-]+)'\] = ")
WORD = re.compile(r'[A-Za-z_$][\w$]*')

def slim(src):
    """the same code without its comments, blank lines and indentation; texts and templates untouched"""
    cut = []; statements(src, cut); out, at = [], 0
    for a, b, how in cut: out += [src[at:a], how]; at = b
    return ''.join(out) + src[at:]

def statements(src, cut=None, names=None):
    """[text] of the top-level statements: a new one starts at a line whose first column holds code, outside every bracket and template,
    or after a «;» (or a «}» and a declaring word) further along the same line. names, when given, gets (place, name) of everything declared."""
    out, cur, depth, i, n, tpl = [], [], 0, 0, len(src), []
    line_start = True; prev = ''; start = 0
    marks = []; want = False   # want: the next word is a name being declared
    KEY = {'const', 'let', 'var', 'function', 'class', 'async'}; last = ''; kind = ''
    while i < n:
        c = src[i]
        if line_start:
            line_start = False
            if depth == 0 and not tpl and c not in ' \t\n\r})];,.?:+*&|' : marks.append(i)
        if c == '\n':
            line_start = True; j = i + 1
            if cut is not None:   # the line ends stay (no semicolon is assumed); what is only space after them goes
                while j < n and src[j] in ' \t\r\n': j += 1
                if j > i + 1: cut.append((i, j, '\n')); i = j; continue
            i += 1; continue
        if c in ' \t\r': i += 1; continue
        two = src[i:i + 2]
        if two == '//':
            j = src.find('\n', i); j = n if j < 0 else j
            if cut is not None: cut.append((i, j, ''))
            i = j; continue
        if two == '/*':
            j = src.index('*/', i) + 2
            if cut is not None: cut.append((i, j, '\n' if '\n' in src[i:j] else ' '))
            i = j; continue
        if c in '\'"':
            j = i + 1
            while src[j] != c: j += 2 if src[j] == '\\' else 1
            i = j + 1; prev = 'v'; continue
        if c == '`' or (c == '}' and tpl and tpl[-1] == depth):
            if c == '}': tpl.pop(); depth -= 0
            j = i + 1
            while True:
                if src[j] == '\\': j += 2; continue
                if src[j] == '`': i = j + 1; prev = 'v'; break
                if src[j:j + 2] == '${': tpl.append(depth); i = j + 2; prev = '('; break
                j += 1
            continue
        if c == '/' and prev in ('', '(', 'k'):   # a regular expression, not a division
            j, cls = i + 1, False
            while cls or src[j] != '/':
                if src[j] == '\\': j += 1
                elif src[j] == '[': cls = True
                elif src[j] == ']': cls = False
                elif src[j] == '\n': raise SystemExit('split.py: unclosed regular expression near: ' + src[i:i + 60])
                j += 1
            i = j + 1
            while i < n and src[i].isalpha(): i += 1
            prev = 'v'; continue
        m = WORD.match(src, i)
        if m:
            w = m.group(0)
            if depth == 0 and not tpl:
                if w in KEY and last == '}' and (not marks or marks[-1] != i): marks.append(i); kind = ''
                if marks and marks[-1] == i: kind = w if w in KEY else ''
                elif kind == 'async' and w == 'function': kind = 'function'
                elif want or (kind in ('const', 'let', 'var', 'function', 'class') and last in KEY):
                    if names is not None: names.append((i, w))
                    if kind in ('function', 'class'): kind = 'done'
                want = False
            last = w
            prev = 'k' if w in ('return', 'typeof', 'case', 'in', 'of', 'delete', 'void', 'throw', 'new', 'else', 'do', 'await', 'yield') else 'v'; i = m.end(); continue
        if c.isdigit(): prev = 'v'; i += 1; continue
        if depth == 0 and not tpl:
            want = c == ',' and kind in ('const', 'let', 'var')
            if c in '{[' and last in ('const', 'let', 'var') and names is not None: names.append((i, None))   # taken apart: { a, b } = …
            if c == ';':
                j = i + 1
                while j < n and src[j] in ' \t': j += 1
                if j < n and src[j] not in '\r\n' and src[j:j + 2] not in ('//', '/*'): marks.append(j)
        last = c
        if c in '([{': depth += 1; prev = '('
        elif c in ')]}': depth -= 1; prev = 'v'
        else: prev = '('
        if depth < 0: raise SystemExit('split.py: brackets do not match near: ' + src[max(0, i - 60):i + 20])
        i += 1
    if depth or tpl: raise SystemExit('split.py: brackets do not close')
    if not marks: return [src]
    marks[0] = 0
    return [src[a:b] for a, b in zip(marks, marks[1:] + [n])]

def split(files, movable, first=()):
    """files {name: source} of the page and everything loaded with it; movable = the names that may be cut.
    -> {name: (what stays, what moves, [screens], [stand-ins])} for the files worth cutting"""
    st = {f: statements(s) for f, s in files.items() if f in movable}   # from the file as written: its indentation tells where a statement goes on
    files0 = files; files = {f: slim(s) for f, s in files.items()}   # words are read without the comments, and never by a pattern: «image/*» in a text opens no comment
    words = {f: set(WORD.findall(s)) for f, s in files.items()}
    code = '\n'.join(files.values())
    given = set(re.findall(r'(?<![\w$.])([A-Za-z_$][\w$]*)\s*=(?![=>])', code))   # names some code assigns
    from collections import Counter
    seen = Counter(re.findall(r"VIEWS\['(#/[\w-]+)'\]", code)); uses = Counter(w for ws in words.values() for w in ws)
    soon = set().union(*(words[g] for g in first)) if first else set()   # what the first screens ask for right after sign-in stays whole
    out = {}
    for f in movable:
        S = st[f]; B = [slim(x).strip() for x in S]
        got = []; statements(files0[f], None, got); at, ends = 0, []
        for x in S: at += len(x); ends.append(at)
        own = [[] for _ in S]; k = 0
        for pos, nm in got:
            while pos >= ends[k]: k += 1
            own[k].append(nm)
        names = [(o[0] if o else None) for o in own]
        multi = [None in o for o in own]   # { a, b } = … at the top level: stays
        other = {w for w in words[f] if uses[w] > 1}
        keep, stand = set(), {}
        W = [set(WORD.findall(b)) for b in B]
        extra = [set(o[1:]) - {None} for o in own]   # const a = 1, b = 2: every name after the first
        for i, b in enumerate(B):
            v = VIEW.match(b)
            if v:
                if seen[v.group(1)] > 1: keep.add(i)
            elif not b: pass   # a comment alone goes with what follows; harmless in the part
            elif not names[i] or multi[i] or not re.match(r'(?:const|let|var|class|(?:async )?function)', b): keep.add(i)
            elif names[i] in other:
                if re.match(r'async function [A-Za-z_$]', b) and names[i] not in soon and not re.search(r'Notifs$', names[i]) and not re.search(r'window\.open\(|\.click\(\)|type = .file|type="file"|clipboard|requestFullscreen|\.play\(', b) \
                   and names[i] not in given: stand[names[i]] = i
                else: keep.add(i)
            elif extra[i] & other: keep.add(i)
        by = {n: i for i, n in enumerate(names) if n}
        for i, x in enumerate(extra):
            for n in x: by.setdefault(n, i)
        todo = list(keep)
        while todo:   # what stays keeps what it uses
            i = todo.pop()
            for w in W[i] & by.keys():
                j = by[w]
                if j not in keep and j != i:
                    if w in stand and not re.search(r'(?<![\w$.])%s\b(?!\()' % re.escape(w), B[i].replace('function ' + w, '')): continue   # called only: the stand-in serves
                    if w not in stand and names[j] == w and re.match(r'async function ', B[j]) and not re.search(r'window\.open\(|\.click\(\)|type = .file|type="file"|clipboard|requestFullscreen|\.play\(', B[j]) \
                       and w not in given and not re.search(r'(?<![\w$.])%s\b(?!\()' % re.escape(w), B[i]): stand[w] = j; continue
                    keep.add(j); todo.append(j); stand.pop(names[j], None)
        move = [i for i in range(len(S)) if i not in keep and B[i]]
        screens = [VIEW.match(B[i]).group(1) for i in move if VIEW.match(B[i])]
        moved = ''.join(S[i] for i in move)
        if len(moved) < 6000: continue   # not worth a request
        out[f] = (''.join(S[i] for i in range(len(S)) if i in keep), moved, screens, sorted(n for n, i in stand.items() if i in move))   # sorted: the same source always builds the same bytes
    return out
