"""Locker module A1 schematic (rover_locker.kicad_sch), rev B. Same generator helpers as the vehicle sheet."""
import sys
import gen
from gen import *

DS = use_lib('Device', 'D_Schottky')
DZ = use_lib('Device', 'D_Zener')
CP = use_lib('Device', 'C_Polarized')
OPTO = use_lib('Isolator', 'PC817')
XTAL = use_lib('Device', 'Crystal')
LEDRGB = use_lib('Device', 'LED_RAGB')
LDO = use_lib('Regulator_Linear', 'AP1117-15', lib_id='Regulator_Linear:AMS1117-3.3', rename_power='AMS1117-3.3')
MCU = use_lib('MCU_ST_STM32F1', 'STM32F103C_8-B_Tx', lib_id='MCU_ST_STM32F1:STM32F103C8Tx', rename_power='STM32F103C8Tx')


def g(v):
    return round(v / 1.27) * 1.27


def place(lib, refdes, value, pin, px, py, r=0, **kw):
    """Place a part so that its pin `pin` lands on (px, py)."""
    for name, num, x, y, a, t in pin_table[lib]:
        if num == pin:
            dx, dy = rot(x, -y, r)
            return Inst(lib, refdes, value, g(px - dx), g(py - dy), r, **kw)
    raise KeyError(pin)


def W(*pts):
    for a, b in zip(pts, pts[1:]):
        wire(a[0], a[1], b[0], b[1])


def vres(refdes, value, x, y_top, n1=None, n2=None, left=False):
    """Vertical resistor/cap, pin 1 on (x, y_top). Text on the right (or left)."""
    lib = C if refdes.startswith('C') else R
    if refdes == 'C3':
        lib = CP
    i = place(lib, refdes, value, '1', x, y_top, 0,
              ref_at=(x + (-2.54 if left else 2.54), y_top + 2.54), val_at=(x + (-2.54 if left else 2.54), y_top + 5.08),
              just='right' if left else 'left')
    if n1:
        conn(i, '1', n1)
    if n2:
        conn(i, '2', n2)
    return i


def hres(refdes, value, x, y, n1=None, n2=None):
    """Horizontal resistor, pin 1 (left) on (x, y)."""
    i = place(R, refdes, value, '1', x, y, 90, ref_at=(x + 3.81, y - 5.0), val_at=(x + 3.81, y - 2.8), just=None)
    # texts centred above/below
    if n1:
        conn(i, '1', n1)
    if n2:
        conn(i, '2', n2)
    return i


def tip(i, pin):
    x, y, dx, dy, _ = i.p(pin)
    return x, y


def flagged(net, x, y):
    x, y = g(x), g(y)
    down = net.startswith('GND')
    power(net, x, y, (0, 1) if down else (0, -1))
    wire(x, y, x + 10.16, y)
    pwr_flag(x + 10.16, y)


# =============================================================== A: connector, supply
frame(15, 15, 138, 115, 'Module connector J1, supply')
j1 = module('J1', 'J', 'Hot-swap 7-pin', 40.64, 29.21, [],
            nets(('1 V_PWR', '1', 'V_PWR'), ('2 GND_P', '2', 'GND_P'), ('3 V_LOG', '3', 'V_LOG'), ('4 GND_L', '4', 'GND_L'),
                 ('5 CAN_H', '5', 'CAN_H'), ('6 CAN_L', '6', 'CAN_L'), ('7 PRESENT', '7', 'GND_L')), 20.32)
text('Mates the slot connector on the backplane. Pins 1 and 3 are both V_BUS\n'
     '(10-15 V), pins 2 and 4 both GND (joined on the backplane only).\n'
     'Pin 7 PRESENT: shortest pin, strapped to GND_L on the module.\n'
     'No CAN terminator here: 120R ends sit on the bay backplane.', 20, 66)

u2 = place(LDO, 'U2', 'AMS1117-3.3', '3', 98.0, 32.0, 0, ref_at=(103, 27), val_at=(103, 29.5), just='left')
conn(u2, '3', 'V_LOG')
conn(u2, '2', '+3V3')
conn(u2, '1', 'GND_L')
vres('C1', '10u', g(90), g(46), 'V_LOG', 'GND_L')
vres('C2', '22u', g(110), g(46), '+3V3', 'GND_L')
vres('C3', '470u 25V (TBD)', g(30), g(88), 'V_PWR', 'GND_P')
vres('C4', '100n', g(52), g(88), 'V_PWR', 'GND_P')
text('Bulk on V_PWR (lock, motor, Peltier). C3 value TBD.\n'
     'U2: AMS1117 Vin abs. max 15 V, no margin\nover the dock (<= 15 V): TBD.', 62, 84)
flagged('V_LOG', 70, 100)
flagged('V_PWR', 96, 100)
flagged('GND_L', 70, 106)
flagged('GND_P', 96, 106)

# =============================================================== B: CAN transceiver
frame(15, 120, 138, 183, 'CAN (DroneCAN) transceiver')
xl = box_lib('rover:TCAN332', [('TXD', '1', 'input'), ('RXD', '4', 'output'), ('NC', '5', 'no_connect'), ('NC', '8', 'no_connect')],
             [('CANH', '7', 'bidirectional'), ('CANL', '6', 'bidirectional')], 25.4,
             top=[None, None, ('VCC', '3', 'power_in')], bottom=[None, None, ('GND', '2', 'power_in')])
u1 = Inst(xl, 'U1', 'TCAN332', g(55), g(140), 0, ref_at=(45, 135), val_at=(45, 137.5), just='left')
conn(u1, '1', 'CAN_TX')
conn(u1, '4', 'CAN_RX')
conn(u1, '5', None)
conn(u1, '8', None)
conn(u1, '7', 'CAN_H')
conn(u1, '6', 'CAN_L')
conn(u1, '3', '+3V3')
conn(u1, '2', 'GND_L')
vres('C5', '100n', g(100), g(138), '+3V3', 'GND_L')
text('TCAN332: 3.3 V, normal mode only (pins 5 and 8 are NC,\n'
     'no mode pins). TXD dominant timeout 1.2-3.8 ms (SLLSEQ7F):\n'
     'a stuck MCU cannot hold the bus dominant.\n'
     'One bus for all slots. CAN TVS is per slot on the backplane,\n'
     'not repeated here (the part has IEC 61000-4-2 ESD built in).', 20, 164)

# =============================================================== C: sensors
frame(15, 187, 138, 250, 'Sensors: NTC x3, latch switch')
rc['J'] = 2
j3 = module('J3', 'J', 'Sensors', 29.21, 205.74,
            [], nets(('1 NTC_AIR', '1', 'NTC_AIR'), ('2 NTC_COLD', '2', 'NTC_COLD'), ('3 NTC_HOT', '3', 'NTC_HOT'),
                     ('4 LATCH', '4', 'LATCH'), ('5 GND_L', '5', 'GND_L'), ('6 GND_L', '6', 'GND_L')), 20.32)
for k, (rr, cc, net) in enumerate((('R11', 'C15', 'NTC_AIR'), ('R12', 'C16', 'NTC_COLD'), ('R13', 'C17', 'NTC_HOT'), ('R14', 'C18', 'LATCH'))):
    x = g(66 + k * 20)
    yt = g(208)
    r_ = vres(rr, '10k', x, yt, '+3V3', None, left=True)
    c_ = place(C, cc, '100n', '1', x, yt + 7.62, 0, ref_at=(x + 2.54, yt + 12.7), val_at=(x + 2.54, yt + 15.24), just='left')
    conn(c_, '2', 'GND_L')
    nx, ny = x, yt + 7.62
    wire(nx, ny, nx + 5.08, ny)
    label(net, nx + 5.08, ny, 1, 0)
    junction(nx, ny)
text('NTC 10k B3950 to GND_L: air (cold-ready gate), cold side, hot side.\n'
     'LATCH: bolt switch to GND_L, closed = locked (verified when locking).', 20, 238)

# =============================================================== D: MCU
frame(140, 15, 285, 140, 'MCU STM32F103C8 (DroneCAN node)')
u3 = Inst(MCU, 'U3', 'STM32F103C8Tx', g(215), g(88), 0, ref_at=(224, 46), val_at=(224, 48.5), just='left')
left_nets = {'7': 'NRST', '44': 'BOOT0', '5': 'OSC_IN', '6': 'OSC_OUT', '18': 'LOCK_EN', '19': 'MOTOR_EN', '21': 'NFC_IRQ',
             '22': 'NFC_RST', '25': 'NFC_NSS', '26': 'NFC_SCK', '27': 'NFC_MISO', '28': 'NFC_MOSI', '41': 'LATCH',
             '42': 'LED_R', '43': 'LED_G', '45': 'LED_B'}
right_nets = {'10': 'NTC_AIR', '11': 'NTC_COLD', '12': 'NTC_HOT', '29': 'PELT_EN', '32': 'CAN_RX', '33': 'CAN_TX',
              '34': 'SWDIO', '37': 'SWCLK'}
for name, num, px, py, a, t in pin_table[MCU]:
    if num in ('1', '24', '36', '48', '9', '8', '23', '35', '47'):
        continue
    conn(u3, num, left_nets.get(num) or right_nets.get(num))  # None -> no-connect
# supply pins: tie VBAT, VDD x3, VDDA to one +3V3 bus
pins_top = ['1', '24', '36', '48', '9']
ys = tip(u3, '36')[1] - 5.08
for k in pins_top:
    x, y = tip(u3, k)
    wire(x, y, x, ys)
xs = [tip(u3, k)[0] for k in pins_top]
wire(min(xs), ys, max(xs), ys)
for k in ('24', '36', '48'):
    junction(tip(u3, k)[0], ys)
power('+3V3', min(xs), ys, (0, -1))
wire(min(xs), ys, min(xs) - 0.0, ys)
# ground pins
yb = tip(u3, '23')[1] + 2.54
x23 = tip(u3, '23')[0]
x8 = tip(u3, '8')[0]
W((x23, tip(u3, '23')[1]), (x23, yb), (x8, yb), (x8, tip(u3, '8')[1]))
junction(x23, yb)
power('GND_L', x23, yb, (0, 1))
text('Decoupling: one 100n per VDD/VBAT pin, 4u7 bulk, 1u on VDDA', 145, 20.5)
for k, (rr, v) in enumerate((('C6', '100n'), ('C7', '100n'), ('C8', '100n'), ('C9', '100n'), ('C10', '4u7'), ('C11', '1u'))):
    vres(rr, v, g(150 + k * 9.5), g(30), '+3V3', 'GND_L')

# boot / reset / crystal (connected by net names)
vres('R1', '10k', g(150), g(62), 'BOOT0', 'GND_L')
vres('C12', '100n', g(166), g(62), 'NRST', 'GND_L')
y1 = place(XTAL, 'Y1', '8MHz', '1', g(156), g(94), 0, ref_at=(163, 89), val_at=(163, 91.5), just='left')
xa, ya = tip(y1, '1')
xb, yb2 = tip(y1, '2')
c13 = place(C, 'C13', '20p', '1', xa, ya, 0, ref_at=(xa - 2.54, ya + 2.54), val_at=(xa - 2.54, ya + 5.08), just='right')
conn(c13, '2', 'GND_L')
c14 = place(C, 'C14', '20p', '1', xb, yb2, 0, ref_at=(xb + 2.54, yb2 + 2.54), val_at=(xb + 2.54, yb2 + 5.08), just='left')
conn(c14, '2', 'GND_L')
wire(xa, ya, xa - 5.08, ya)
label('OSC_IN', xa - 5.08, ya, -1, 0)
wire(xb, yb2, xb + 5.08, yb2)
label('OSC_OUT', xb + 5.08, yb2, 1, 0)
junction(xa, ya)
junction(xb, yb2)

rc['J'] = 1
j2 = module('J2', 'J', 'SWD', 262, 103, nets(('1 +3V3', '1', '+3V3'), ('2 SWDIO', '2', 'SWDIO'), ('3 SWCLK', '3', 'SWCLK'),
                                              ('4 NRST', '4', 'NRST'), ('5 GND_L', '5', 'GND_L')), [], 15.24)
text('Programming / debug', 250, 123)
text('Update over CAN (bootloader);\nSWD for the factory.', 148, 120)

# =============================================================== E: LED, NFC
frame(140, 145, 285, 250, 'Status LED (colour + blink), NFC reader')
d7 = place(LEDRGB, 'D7', 'RGB common anode', '1', g(222), g(166.5) - 5.08, 0, ref_at=(226, 154), val_at=(226, 156.5), just='left')
conn(d7, '2', 'V_LOG')
chan = (('1', 'R15', '470', 'Q4', 'LED_R', 162), ('3', 'R16', '390', 'Q5', 'LED_G', 182), ('4', 'R17', '390', 'Q6', 'LED_B', 202))
for kpin, rr, rv, qq, net, x in chan:
    kx, ky = tip(d7, kpin)
    x = g(x)
    ytop = g(184)
    W((kx, ky), (x, ky), (x, ytop))
    r_ = place(R, rr, rv, '1', x, ytop, 0, ref_at=(x + 2.54, ytop + 2.54), val_at=(x + 2.54, ytop + 5.08), just='left')
    q_ = place(QN, qq, 'AO3400A', 'D', tip(r_, '2')[0], tip(r_, '2')[1], 0, ref_at=(x + 4, ytop + 17.5), val_at=(x + 4, ytop + 20), just='left')
    conn(q_, 'G', net)
    conn(q_, 'S', 'GND_L')
text('R values for V_LOG = 12 V, ~20 mA per colour. TBD: recalculate for 14.6 V.', 145, 236)
rc['J'] = 3
j4 = module('J4', 'J', 'RC522 module', 264, 168,
            nets(('1 NFC_NSS', '1', 'NFC_NSS'), None, ('2 NFC_SCK', '2', 'NFC_SCK'), None, ('3 NFC_MOSI', '3', 'NFC_MOSI'), None,
                 ('4 NFC_MISO', '4', 'NFC_MISO'), None, ('5 NFC_IRQ', '5', 'NFC_IRQ'), None, ('6 GND_L', '6', 'GND_L'), None,
                 ('7 NFC_RST', '7', 'NFC_RST'), None, ('8 +3V3', '8', '+3V3')), [], 22.86)
text('13.56 MHz HF/NFC reader, one per locker.\nChip select NFC_NSS: one reader active at a time.', 226, 222)

# =============================================================== F: load drivers
frame(289, 15, 407, 250, 'Load drivers: logic (GND_L) | power (GND_P), opto-isolated')


def stage(y0, title, en, ropt, rg, rpd, opto, q, dz, dfl, conn_ref, conn_name, loadlabel, q_val='IRF3205'):
    text(title, 292, y0 - 21, 1.5, True)
    ra = hres(ropt, '680', g(299.72), y0, en, None)
    xp, yp = tip(ra, '2')
    u = place(OPTO, opto, 'PC817', '1', xp, yp, 0, ref_at=(xp + 3, y0 - 6), val_at=(xp + 3, y0 + 10), just='left')
    conn(u, '2', 'GND_L')
    cx, cy = tip(u, '4')
    W((cx, cy), (cx, cy - 5.08))
    power('V_PWR', cx, cy - 5.08, (0, -1))
    ex, ey = tip(u, '3')
    r3 = hres(rg, '100', ex + 5.08, ey)
    wire(ex, ey, ex + 5.08, ey)
    gx, gy = tip(r3, '2')
    n1 = gx + 5.08
    n2 = n1 + 7.62
    qx = n2 + 5.08
    W((gx, gy), (qx, gy))
    r4 = place(R, rpd, '10k', '1', n1, gy, 0, ref_at=(n1 + 2.54, gy + 2.54), val_at=(n1 + 2.54, gy + 5.08), just='left')
    conn(r4, '2', 'GND_P')
    junction(n1, gy)
    d4 = place(DZ, dz, '15V', '1', n2, gy, 270, ref_at=(n2 + 2.54, gy + 2.54), val_at=(n2 + 2.54, gy + 5.08), just='left')
    conn(d4, '2', 'GND_P')
    junction(n2, gy)
    qq = place(QN, q, q_val, 'G', qx, gy, 0, ref_at=(qx + 11, gy - 1.27), val_at=(qx + 11, gy + 1.27), just='left')
    conn(qq, 'S', 'GND_P')
    dx_, dy_ = tip(qq, 'D')
    yt = dy_ - 7.62
    d1x = dx_ + 7.62
    W((dx_, dy_), (dx_, yt), (d1x, yt))
    d1 = place(DS, dfl, 'SS34', '2', d1x, yt, 270, ref_at=(d1x - 2.54, yt - 7.5), val_at=(d1x - 2.54, yt - 5.0), just='right')
    conn(d1, '1', 'V_PWR')
    return d1x, yt


def load_conn(refdes, y_t, value, x_from):
    lid = box_lib('rover:CONN2', [('1', '1', 'passive'), ('2', '2', 'passive')], [], 12.7)
    top = y_t - 5.08
    i = Inst(lid, refdes, value, g(392), g(top), 0, ref_at=(386, top - 4.4), val_at=(386, top - 1.9), just='left')
    p2 = i.p('2')
    wire(x_from, y_t, p2[0], p2[1])
    p1 = i.p('1')
    W((p1[0], p1[1]), (p1[0] - 2.54, p1[1]), (p1[0] - 2.54, p1[1] - 5.08))
    power('V_PWR', p1[0] - 2.54, p1[1] - 5.08, (0, -1))
    return i


for y0, title, en, ro, rg, rp, op, q, dz, dfl, jr, jv in (
        (52, 'Magnetic lock (impulse)', 'LOCK_EN', 'R2', 'R3', 'R4', 'U4', 'Q1', 'D4', 'D1', 'J5', 'Lock coil'),
        (112, 'Closing motor (unidirectional)', 'MOTOR_EN', 'R5', 'R6', 'R7', 'U5', 'Q2', 'D5', 'D2', 'J6', 'Motor'),
        (172, 'Peltier TEC (on/off, hysteresis)', 'PELT_EN', 'R8', 'R9', 'R10', 'U6', 'Q3', 'D6', 'D3', 'J7', 'Peltier, A TBD')):
    d1x, yt = stage(y0, title, en, ro, rg, rp, op, q, dz, dfl, jr, jv, 'IRF3205')
    load_conn(jr, yt, jv, d1x)
text('Gate pull-downs keep every load OFF during MCU reset (fail-secure).\n'
     'Q1-Q3 driven from V_PWR via opto: valid for V_PWR 10-15 V (zener clamps G-S).\n'
     'TBD: Q1-Q3 type and Peltier current (power budget), hot-side over-temperature\n'
     'cutoff in hardware (now MCU only).', 292, 226)

# =============================================================== title / write
hdr = ('(kicad_sch (version 20250114) (generator "eeschema") (generator_version "9.0") (uuid %s) (paper "A3") '
       '(title_block (title "Locker module A1 - controller and drivers") (date "2026-12-12") (rev "B") '
       '(company "Rover platform") (comment 1 "Rev B: TCAN332 replaces SN65HVD230; one CAN bus; TVS per slot on backplane") '
       '(comment 2 "TBD = not calculated. Source: docs/components.md"))' % ROOT)
out = [hdr, '(lib_symbols ' + ' '.join(lib_symbols.values()) + ')']
out += items
out.append('(sheet_instances (path "/" (page "1")))')
out.append(')')
open(sys.argv[1], 'w', encoding='utf-8').write('\n'.join(out))
print('single-use labels:', [k for k, v in used_labels.items() if v < 2])
