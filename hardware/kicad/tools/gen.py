"""Generate rover_platform.kicad_sch: whole-rover electronics, locker modules excluded."""
import uuid, copy, sys
from sexp import load_symbol, find

LIB = 'C:/Program Files/KiCad/10.0/share/kicad/symbols/'
G = 2.54
ROOT = str(uuid.uuid4())


def U():
    return str(uuid.uuid4())


def q(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def f(v):
    v = round(v, 4)
    return ('%.4f' % v).rstrip('0').rstrip('.')


def sx(x):
    if isinstance(x, list):
        return '(' + ' '.join(sx(e) for e in x) + ')'
    return x


lib_symbols = {}   # lib_id -> sexp text
pin_table = {}     # lib_id -> list of (name, number, x, y, angle, type)


def collect_pins(s, out):
    for e in s:
        if isinstance(e, list):
            if e and e[0] == 'pin':
                name = find(e, 'name')[0][1].strip('"')
                num = find(e, 'number')[0][1].strip('"')
                at = find(e, 'at')[0]
                out.append((name, num, float(at[1]), float(at[2]), float(at[3]), e[1]))
            else:
                collect_pins(e, out)


def use_lib(lib, name, lib_id=None, rename_power=None):
    lib_id = lib_id or '%s:%s' % (lib, name)
    if lib_id in lib_symbols:
        return lib_id
    s = load_symbol(LIB + lib + '.kicad_sym', name)
    s = copy.deepcopy(s)
    s[1] = q(lib_id)
    if rename_power:
        for p in find(s, 'property'):
            if p[1] == '"Value"':
                p[2] = q(rename_power)
        # sub-symbol names must keep the bare symbol name
        bare = lib_id.split(':')[1]
        for sub in find(s, 'symbol'):
            sub[1] = sub[1].replace('"%s_' % name, '"%s_' % bare)
    pins = []
    collect_pins(s, pins)
    pin_table[lib_id] = pins
    lib_symbols[lib_id] = sx(s)
    return lib_id


def box_lib(lib_id, left, right, width=30.48, top=(), bottom=()):
    """left/right: list of (name, number, etype) or None for a spacer."""
    if lib_id in lib_symbols:
        return lib_id
    n = max(len(left), len(right), 1)
    h = (n + 1) * G
    w2 = width / 2
    pins = []
    body = ['(rectangle (start %s %s) (end %s %s) (stroke (width 0.254) (type default)) (fill (type background)))'
            % (f(-w2), f(0), f(w2), f(-h))]
    txt = []
    for i, p in enumerate(left):
        if p is None:
            continue
        y = -(i + 1) * G
        pins.append((p[0], p[1], -w2 - G, y, 0.0, p[2]))
    for i, p in enumerate(right):
        if p is None:
            continue
        y = -(i + 1) * G
        pins.append((p[0], p[1], w2 + G, y, 180.0, p[2]))
    for i, p in enumerate(top):
        if p is None:
            continue
        x = -w2 + (i + 1) * G * 2
        pins.append((p[0], p[1], x, G, 270.0, p[2]))
    for i, p in enumerate(bottom):
        if p is None:
            continue
        x = -w2 + (i + 1) * G * 2
        pins.append((p[0], p[1], x, -h - G, 90.0, p[2]))
    pin_txt = []
    for name, num, x, y, a, t in pins:
        pin_txt.append('(pin %s line (at %s %s %s) (length 2.54) (name %s (effects (font (size 1.27 1.27)))) '
                       '(number %s (effects (font (size 1.27 1.27)))))' % (t, f(x), f(y), f(a), q(name), q(num)))
    bare = lib_id.split(':')[1]
    s = ('(symbol %s (pin_numbers (hide yes)) (pin_names (offset 1.016)) (exclude_from_sim no) (in_bom yes) (on_board yes) '
         '(property "Reference" "U" (at 0 %s 0) (effects (font (size 1.27 1.27)))) '
         '(property "Value" %s (at 0 %s 0) (effects (font (size 1.27 1.27)))) '
         '(property "Footprint" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes))) '
         '(property "Datasheet" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes))) '
         '(symbol %s %s) (symbol %s %s))') % (
        q(lib_id), f(5.08), q(bare), f(2.54), q(bare + '_0_1'), ' '.join(body), q(bare + '_1_1'), ' '.join(pin_txt))
    lib_symbols[lib_id] = s
    pin_table[lib_id] = pins
    return lib_id


items = []
used_labels = {}


def rot(dx, dy, r):
    # dx,dy in screen coords (y down); r = CCW visual rotation in degrees
    r %= 360
    if r == 0:
        return dx, dy
    if r == 90:
        return dy, -dx
    if r == 180:
        return -dx, -dy
    if r == 270:
        return -dy, dx


ANG = {0: (1, 0), 90: (0, -1), 180: (-1, 0), 270: (0, 1)}


class Inst:
    def __init__(self, lib_id, ref, value, x, y, r=0, fields=None, ref_at=None, val_at=None, hide_val=False, just=None, pval=None):
        if not ref.startswith('#'):
            x = round(x / 1.27) * 1.27
            y = round(y / 1.27) * 1.27
        self.lib_id, self.ref, self.value, self.x, self.y, self.r = lib_id, ref, value, x, y, r
        self.pins = {}
        for name, num, px, py, a, t in pin_table[lib_id]:
            dx, dy = rot(px, -py, r)
            # direction the pin points (towards body) in screen coords
            v = ANG[int(a) % 360]
            vx, vy = rot(v[0], v[1], r)
            self.pins[num] = (x + dx, y + dy, -vx, -vy, name)
            if name and name not in self.pins:
                self.pins['@' + name] = self.pins[num]
        is_power = ref.startswith('#')
        lines = ['(symbol (lib_id %s) (at %s %s %s) (unit 1) (exclude_from_sim no) (in_bom %s) (on_board %s) (dnp no) (uuid %s)'
                 % (q(lib_id), f(x), f(y), f(r), 'no' if is_power else 'yes', 'no' if is_power else 'yes', U())]
        rx, ry = ref_at if ref_at else (x, y - 3.81 if not is_power else y + 5)
        vx_, vy_ = val_at if val_at else (x, y - 1.27 if not is_power else y + 5)
        if is_power:
            if pval:
                vx_, vy_, just = pval
            elif 'GND' in lib_id or 'GND' == value:
                vx_, vy_ = x, y + 5.08
            else:
                vx_, vy_ = x, y - 3.81
        js = ' (justify %s)' % just if just else ''
        fa = 90 if (r in (90, 270)) else 0
        lines.append('(property "Reference" %s (at %s %s %s) (effects (font (size 1.27 1.27))%s%s))'
                     % (q(ref), f(rx), f(ry), fa, js, ' (hide yes)' if is_power else ''))
        lines.append('(property "Value" %s (at %s %s %s) (effects (font (size 1.27 1.27))%s%s))'
                     % (q(value), f(vx_), f(vy_), fa, js, ' (hide yes)' if hide_val else ''))
        lines.append('(property "Footprint" "" (at %s %s 0) (effects (font (size 1.27 1.27)) (hide yes)))' % (f(x), f(y)))
        lines.append('(property "Datasheet" "" (at %s %s 0) (effects (font (size 1.27 1.27)) (hide yes)))' % (f(x), f(y)))
        for k, v in (fields or {}).items():
            lines.append('(property %s %s (at %s %s 0) (effects (font (size 1.27 1.27)) (hide yes)))' % (q(k), q(v), f(x), f(y)))
        for name, num, *_ in pin_table[lib_id]:
            lines.append('(pin %s (uuid %s))' % (q(num), U()))
        lines.append('(instances (project "rover_vehicle" (path %s (reference %s) (unit 1))))' % (q('/' + ROOT), q(ref)))
        lines.append(')')
        items.append(' '.join(lines))

    def p(self, key):
        if key in self.pins:
            return self.pins[key]
        return self.pins['@' + key]


def wire(x1, y1, x2, y2):
    items.append('(wire (pts (xy %s %s) (xy %s %s)) (stroke (width 0) (type default)) (uuid %s))'
                 % (f(x1), f(y1), f(x2), f(y2), U()))


def junction(x, y):
    items.append('(junction (at %s %s) (diameter 0) (color 0 0 0 0) (uuid %s))' % (f(x), f(y), U()))


def noconn(x, y):
    items.append('(no_connect (at %s %s) (uuid %s))' % (f(x), f(y), U()))


def label(name, x, y, dx, dy):
    a = {(1, 0): 0, (-1, 0): 180, (0, -1): 90, (0, 1): 270}[(dx, dy)]
    just = {0: 'left bottom', 180: 'right bottom', 90: 'left bottom', 270: 'right bottom'}[a]
    items.append('(label %s (at %s %s %s) (fields_autoplaced yes) (effects (font (size 1.27 1.27)) (justify %s)) (uuid %s))'
                 % (q(name), f(x), f(y), f(a), just, U()))
    used_labels[name] = used_labels.get(name, 0) + 1


POWER = {}
pwr_count = [0]


def power_lib(net):
    if net == 'GND':
        return use_lib('power', 'GND')
    if net.startswith('GND_'):
        return use_lib('power', 'GND', lib_id='power:' + net, rename_power=net)
    if net in ('+5V', '+3V3'):
        return use_lib('power', net)
    lid = 'power:' + net
    return use_lib('power', 'VCC', lib_id=lid, rename_power=net)


def power(net, x, y, out=(0, -1)):
    lid = power_lib(net)
    pwr_count[0] += 1
    gnd = net.startswith('GND')
    dx, dy = out
    if dx == -1:
        r = 270 if gnd else 90
        pval = (x - 5.08, y + 0.635, 'right')
    elif dx == 1:
        r = 90 if gnd else 270
        pval = (x + 5.08, y + 0.635, 'left')
    elif dy == -1:
        r = 180 if gnd else 0
        pval = None if not gnd else (x, y - 5.08, None)
    else:
        r = 0 if gnd else 180
        pval = None if gnd else (x, y + 5.08, None)
    side = dx != 0
    Inst(lid, '#PWR%03d' % pwr_count[0], net, x, y, r, pval=pval, hide_val=side)
    if side:
        tx = x + dx * 4.445
        items.append('(text %s (exclude_from_sim no) (at %s %s 0) (effects (font (size 1.27 1.27)) (justify %s)) (uuid %s))'
                     % (q(net), f(tx), f(y - 0.508), 'right bottom' if dx < 0 else 'left bottom', U()))


flag_count = [0]


def pwr_flag(x, y):
    lid = use_lib('power', 'PWR_FLAG')
    flag_count[0] += 1
    Inst(lid, '#FLG%02d' % flag_count[0], 'PWR_FLAG', x, y)


POWER_NETS = {'GND', '+5V', '+3V3', 'V_BAT', 'V_BUS', 'V_DRIVE', 'GND_L', 'GND_P', 'V_PWR', 'V_LOG'}


def conn(inst, pin, net, stub=G):
    x, y, dx, dy, _ = inst.p(pin)
    if net is None:
        noconn(x, y)
        return
    if net == '-':
        return
    ex, ey = x + dx * stub, y + dy * stub
    if stub:
        wire(x, y, ex, ey)
    if net in POWER_NETS:
        power(net, ex, ey, (int(dx), int(dy)))
    else:
        label(net, ex, ey, int(dx), int(dy))


def text(s, x, y, size=1.27, bold=False):
    s = s.replace('\n', '\\n')
    items.append('(text %s (exclude_from_sim no) (at %s %s 0) (effects (font (size %s %s)%s) (justify left top)) (uuid %s))'
                 % (q(s).replace('\\\\n', '\\n'), f(x), f(y), f(size), f(size), ' (thickness 0.4) (bold yes)' if bold else '', U()))


def frame(x1, y1, x2, y2, title, sub=None):
    items.append('(rectangle (start %s %s) (end %s %s) (stroke (width 0) (type dash)) (fill (type none)) (uuid %s))'
                 % (f(x1), f(y1), f(x2), f(y2), U()))
    text(title, x1 + 2.54, y1 + 2.54, 2.032, True)
    if sub:
        text(sub, x1 + 5.08, y1 + 10.16, 1.27)


# ---------------------------------------------------------------- symbols
R = use_lib('Device', 'R')
C = use_lib('Device', 'C')
FUSE = use_lib('Device', 'Fuse')
QN = use_lib('Device', 'Q_NMOS')
SR = use_lib('74xx', '74HC595')
SPKR = use_lib('Device', 'Speaker')

import collections
rc = collections.Counter()


def ref(p):
    rc[p] += 1
    return '%s%d' % (p, rc[p])


def passive(lib, prefix, value, x, y, n1, n2, horiz=False):
    """vertical by default: pin1 top, pin2 bottom. horiz: pin1 left, pin2 right."""
    r = 90 if horiz else 0
    i = Inst(lib, ref(prefix), value, x, y, r,
             ref_at=(x + 2.54, y - 1.27) if not horiz else (x, y - 2.54),
             val_at=(x + 2.54, y + 1.27) if not horiz else (x, y + 3.81), just=None if horiz else 'left')
    conn(i, '1', n1)
    conn(i, '2', n2)
    return i


def P(name, num=None, t='passive'):
    return (name, num or name, t)


def module(lib_name, prefix, value, x, y, left, right, width=30.48, sub=None):
    """left/right: list of (pin_name, pin_number, net) or None spacer."""
    lid = box_lib('rover:' + lib_name,
                  [None if p is None else (p[0], p[1], 'passive') for p in left],
                  [None if p is None else (p[0], p[1], 'passive') for p in right], width)
    r_ = ref(prefix)
    i = Inst(lid, r_, value, x, y, 0, ref_at=(x - width / 2, y - 4.445), val_at=(x - width / 2, y - 1.905), just='left')
    for side in (left, right):
        for k, p in enumerate(side):
            if p is None:
                continue
            nxt = side[k + 1] if k + 1 < len(side) else None
            if p[2] == 'GND' and nxt is not None and nxt[2] == 'GND':
                px, py, dx, dy, _ = i.p(p[1])
                wire(px, py, px + dx * G, py)
                wire(px + dx * G, py, px + dx * G, py + G)
            else:
                conn(i, p[1], p[2])
    if sub:
        n = max(len(left), len(right))
        text(sub, x - width / 2, y + (n + 1) * G + 1.27, 1.27)
    return i


def nets(*specs):
    return [None if s is None else (s[0], s[1] if len(s) > 2 else s[0], s[-1]) for s in specs]
