import re

TOK = re.compile(r'\s*(\(|\)|"(?:[^"\\]|\\.)*"|[^\s()"]+)')


def parse(text):
    pos = 0
    stack = [[]]
    n = len(text)
    while pos < n:
        m = TOK.match(text, pos)
        if not m:
            break
        t = m.group(1)
        pos = m.end()
        if t == '(':
            stack.append([])
        elif t == ')':
            x = stack.pop()
            stack[-1].append(x)
        else:
            stack[-1].append(t)
    return stack[0]


def dump(x, ind=0):
    if isinstance(x, list):
        if all(not isinstance(e, list) for e in x):
            return '(' + ' '.join(x) + ')'
        parts = ['(' + ' '.join(e for e in x if not isinstance(e, list) and x.index(e) == 0) ]
        out = '(' + str(x[0])
        for e in x[1:]:
            if isinstance(e, list):
                out += '\n' + '\t' * (ind + 1) + dump(e, ind + 1)
            else:
                out += ' ' + e
        return out + ')'
    return x


def find(x, key):
    return [e for e in x if isinstance(e, list) and e and e[0] == key]


def load_symbol(libfile, name):
    txt = open(libfile, encoding='utf-8').read()
    i = txt.find('\t(symbol "%s"\n' % name)
    if i < 0:
        raise KeyError(name)
    # extract balanced block
    depth = 0
    j = i + 1
    start = j
    instr = False
    while True:
        c = txt[j]
        if instr:
            if c == '\\':
                j += 1
            elif c == '"':
                instr = False
        else:
            if c == '"':
                instr = True
            elif c == '(':
                depth += 1
            elif c == ')':
                depth -= 1
                if depth == 0:
                    break
        j += 1
    return parse(txt[start:j + 1])[0]
