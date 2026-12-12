"""Docking station, rev B (rover_dock.kicad_sch). Same generator helpers as the vehicle and locker sheets.

Rev B (agreed with Nick, 2026-12-12): MCU STM32F103 (no wireless), LTE modem for the link (heartbeat every
10 min), no Wi-Fi; no docked-detection switch (docking confirmed by pad current on INA226, which stays);
fan, fan tach and ambient NTC moved to the rover; fan rail removed from the dock.
"""
import sys
import gen
from gen import *

CP = use_lib('Device', 'C_Polarized')
VAR = use_lib('Device', 'Varistor')
TVS = use_lib('Device', 'D_TVS')
LED = use_lib('Device', 'LED')
SWS = use_lib('Switch', 'SW_SPST')
MCU = use_lib('MCU_ST_STM32F1', 'STM32F103C_8-B_Tx', lib_id='MCU_ST_STM32F1:STM32F103C8Tx', rename_power='STM32F103C8Tx')
POWER_NETS.update({'V_PSU', 'V_LTE'})


def g(v):
    return round(v / 1.27) * 1.27


def place(lib, refdes, value, pin, px, py, r=0, **kw):
    for name, num, x, y, a, t in pin_table[lib]:
        if num == pin:
            dx, dy = rot(x, -y, r)
            return Inst(lib, refdes, value, g(px - dx), g(py - dy), r, **kw)
    raise KeyError(pin)


def W(*pts):
    for a, b in zip(pts, pts[1:]):
        wire(a[0], a[1], b[0], b[1])


def tip(i, pin):
    x, y, dx, dy, _ = i.p(pin)
    return x, y


def vpart(lib, refdes, value, x, y_top, n1=None, n2=None, left=False):
    """Vertical 2-pin part, pin 1 on (x, y_top)."""
    i = place(lib, refdes, value, '1', x, y_top, 0,
              ref_at=(x + (-2.54 if left else 2.54), y_top + 2.54), val_at=(x + (-2.54 if left else 2.54), y_top + 5.08),
              just='right' if left else 'left')
    if n1:
        conn(i, '1', n1)
    if n2:
        conn(i, '2', n2)
    return i


def hpart(lib, refdes, value, x, y, n1=None, n2=None):
    """Horizontal 2-pin part, pin 1 (left) on (x, y)."""
    i = place(lib, refdes, value, '1', x, y, 90, ref_at=(x + 3.81, y - 5.0), val_at=(x + 3.81, y - 2.8), just=None)
    if n1:
        conn(i, '1', n1)
    if n2:
        conn(i, '2', n2)
    return i


def rc_node(x, yt, rr, rv, cc, cv, net, side=1):
    """Pull-up R from +3V3 and C to GND sharing a node; label on the node."""
    x = g(x)
    yt = g(yt)
    vpart(R, rr, rv, x, yt, '+3V3', None, left=side < 0)
    c_ = place(C, cc, cv, '1', x, yt + 7.62, 0, ref_at=(x + 2.54 * side, yt + 12.7), val_at=(x + 2.54 * side, yt + 15.24),
               just='left' if side > 0 else 'right')
    conn(c_, '2', 'GND')
    wire(x, yt + 7.62, x + 5.08 * side, yt + 7.62)
    label(net, x + 5.08 * side, yt + 7.62, side, 0)
    junction(x, yt + 7.62)


def flagged(net, x, y):
    x, y = g(x), g(y)
    down = net.startswith('GND')
    power(net, x, y, (0, 1) if down else (0, -1))
    wire(x, y, x + 10.16, y)
    pwr_flag(x + 10.16, y)


# =============================================================== A: mains and AC/DC (unchanged from rev A)
frame(15, 15, 135, 112, 'Mains input and AC/DC supply (DPW)')
module('J', 'J', 'Mains inlet', 30.48, 29.21, [], nets(('L', '1', 'MAINS_L'), ('N', '2', 'MAINS_N'), ('PE', '3', 'PE')), 15.24)
hpart(FUSE, 'F1', 'T 3.15A TBD', g(68), g(32), 'MAINS_L', 'L_F')
vpart(VAR, 'RV1', '275V MOV', g(72), g(48), 'L_F', 'MAINS_N', left=True)
module('PSU', 'PSU', 'AC/DC 14.6 V CV, TBD W', 105, 29.21,
       nets(('L', '1', 'L_F'), ('N', '2', 'MAINS_N'), ('PE', '3', 'PE')),
       nets(('+VOUT', '4', 'V_PSU'), ('-VOUT', '5', 'GND')), 25.4)
text('PSU: isolated, constant voltage (cell-safe 14.6 V\nfor the 4S LiFePO4 pack) with a current limit,\ni.e. a CC/CV charge stage. Power: TBD (charging\nplus pre-cooling of up to 16 modules).\nBMS on the rover protects the cells and blocks\ncharging below 0 degC. DC output is floating\n(not bonded to PE: TBD).', 20, 60)
flagged('V_PSU', 100, 98)
flagged('GND', 100, 104)

# =============================================================== B: output stage (rev B: no docked switch)
frame(140, 15, 285, 112, 'Output to the pad: protection, current sense, contacts (DCH)')
ef = module('EFUSE', 'U', 'eFuse, TPS25982 class (TBD)', 172.72, 29.21,
            nets(('IN', '1', 'V_PSU'), ('EN', '2', 'EN_OUT'), ('ILIM', '3', 'ILIM'), ('GND', '4', 'GND')),
            nets(('OUT', '5', 'V_OUT_U'), ('PG', '6', 'PG')), 25.4)
vpart(R, 'R1', '100k', g(168), g(54), 'EN_OUT', 'GND')
vpart(R, 'R2', 'R_ILIM TBD', g(190), g(54), 'ILIM', 'GND')
hpart(R, 'R3', '5m TBD', g(230), g(32), 'V_OUT_U', 'V_OUT')
ina = module('INA', 'U', 'INA226 class (TBD)', 172.72, 80.01,
             nets(('IN+', '1', 'V_OUT_U'), ('IN-', '2', 'V_OUT'), ('VBUS', '3', 'V_OUT'), ('GND', '4', 'GND')),
             nets(('VS', '5', '+3V3'), ('SDA', '6', 'I2C_SDA'), ('SCL', '7', 'I2C_SCL'), ('ALERT', '8', 'INA_ALERT')), 25.4)
tv = place(TVS, 'D1', 'SMBJ15A', '1', g(246), g(84), 270, ref_at=(249, 87), val_at=(249, 89.5), just='left')
conn(tv, '1', 'V_OUT')
conn(tv, '2', 'GND')
vpart(CP, 'C5', 'Bulk TBD', g(268), g(84), 'V_OUT', 'GND')
module('PAD', 'J', 'Charging pad, spring contacts', 262, 60.96, nets(('1 DOCK+', '1', 'V_OUT'), ('2 DOCK+', '2', 'V_OUT'), ('3 DOCK-', '3', 'GND'),
                                                                    ('4 DOCK-', '4', 'GND')), [], 15.24)
text('Contacts off (EN_OUT low) until the rover is detected.\n'
     'Detection: a precharge pulse, then charge current seen on\n'
     'INA226 confirms docking (TBD). eFuse soft start = precharge;\n'
     'no separate contactor drawn (TBD). Off again on departure.\n'
     'eFuse: current limit, reverse blocking, OVP.', 145, 99)
text('Pad: two pins per polarity, rover side is\nDOCK+/DOCK- (V_DOCK). Current: TBD.\nSpring-loaded, wiping contacts, sealed.', 232, 102)

# =============================================================== C: aux rails (rev B: 4 V rail for LTE, no fan rail)
frame(290, 15, 407, 112, 'Auxiliary rails (always on)')
module('BUCK3', 'U', 'Buck 3.3 V (TBD part)', 318, 29.21, nets(('VIN', '1', 'V_PSU'), ('GND', '2', 'GND')),
       nets(('VOUT', '3', '+3V3')), 20.32)
module('BUCK4', 'U', 'Buck 4 V, LTE modem (TBD part)', 318, 62.23, nets(('VIN', '1', 'V_PSU'), ('GND', '2', 'GND')),
       nets(('VOUT', '3', 'V_LTE')), 20.32)
vpart(C, 'C1', '10u', g(372), g(30), '+3V3', 'GND')
vpart(C, 'C2', '22u', g(372), g(62), 'V_LTE', 'GND')
text('Taken before the eFuse: the MCU and the LTE modem\nrun without a rover. Rail parts and currents TBD.\nLTE burst current: check the buck and C2 on the bench.', 295, 96)
flagged('+3V3', 385, 40)
flagged('V_LTE', 385, 56)

# =============================================================== D: controller (STM32F103, LTE modem)
frame(15, 117, 200, 250, 'Dock controller (DLK, state logic, LTE link)')
mcu = place(MCU, 'U6', 'STM32F103C8Tx', '1', 120, 150, 0, ref_at=(100, 136), val_at=(100, 138.5), just='left')
mcu_nets = {'7': 'MCU_NRST', '10': 'EN_OUT', '11': 'PG', '12': 'INA_ALERT', '13': 'LTE_EN',
            '14': 'LED_G', '15': 'LED_R', '30': 'MCU_TX', '31': 'MCU_RX', '42': 'I2C_SCL', '43': 'I2C_SDA'}
power_pins = {'1': '+3V3', '9': '+3V3', '24': '+3V3', '36': '+3V3', '48': '+3V3',
              '8': 'GND', '23': 'GND', '35': 'GND', '47': 'GND', '44': 'GND'}
for name, num, px, py, a, t in pin_table[MCU]:
    if num in power_pins:
        conn(mcu, num, power_pins[num])
    elif num in mcu_nets:
        conn(mcu, num, mcu_nets[num])
    else:
        conn(mcu, num, None)
rc_node(30, 170, 'R4', '10k', 'C3', '100n', 'MCU_NRST', side=-1)
vpart(R, 'R5', '4.7k', g(162), g(140), '+3V3', 'I2C_SDA')
vpart(R, 'R6', '4.7k', g(180), g(140), '+3V3', 'I2C_SCL')
lte = module('LTE', 'U', 'LTE modem, simple 4G (TBD part)', g(172), g(206), [
    ('VCC', '1', 'V_LTE'), ('GND', '2', 'GND'), ('PWR_EN', '3', 'LTE_EN')],
    [('RXD', '4', 'MCU_TX'), ('TXD', '5', 'MCU_RX')], 25.4)
text('Heartbeat to the server every 10 min (station up, dock state).\n'
     'Everything else (charge level, pre-cooling, modules) is sent\n'
     'by the rover drones, not by the dock. No Wi-Fi, no BT.\n'
     'Antenna: external, on the dock roof (TBD). STM32F103 uses HSI.', 20, 222)
text('Reset: R4 + C3 on NRST. BOOT0 to GND.', 20, 242)

# =============================================================== E: LEDs, alignment (rev B: no docked switch)
frame(205, 117, 407, 172, 'Status LEDs, alignment (no docked switch)')
for k, (rn, ln, net, ref_l, col) in enumerate((('R10', 'D2', 'LED_G', 'green', 'LED_G'), ('R11', 'D3', 'LED_R', 'red', 'LED_R'))):
    x = g(230 + k * 28)
    r_ = vpart(R, rn, '1k', x, g(136), net, None)
    d_ = place(LED, ln, ref_l, '2', *tip(r_, '2'), 90, ref_at=(x + 5, g(136) + 12), val_at=(x + 5, g(136) + 14.5), just='left')
    conn(d_, '1', 'GND')
text('Alignment: guide rails / funnel and a QR fiducial for the\nrover front camera (passive, mechanical).\nDocked: no switch on the dock. Detection is by pad current (see\nthe output stage). Hall or limit switch: dropped.', 230, 162)
text('Heat rejection (fan, fan tach, ambient NTC) is on the rover\nin rev B. The dock only supplies V_DOCK for pre-cooling.', 210, 205)

# =============================================================== open points
text('Open points: PSU power and output voltage (14.6 V CV); I_max of pad and eFuse; contacts vs inductive (contacts assumed);\n'
     'charger on board or in the dock (TBD, dock assumed); LTE modem part and antenna; mains protection and RCD rating;\n'
     'outdoor IP; roof / shelter; heater for pack (rover side); precharge and contactor (TBD).', 20, 258)

hdr = ('(kicad_sch (version 20250114) (generator "eeschema") (generator_version "9.0") (uuid %s) (paper "A3") '
       '(title_block (title "Docking station - draft") (date "2026-12-12") (rev "B") '
       '(company "Rover platform") (comment 1 "Draft: dock not designed yet, assumptions marked TBD") '
       '(comment 2 "Interface: V_DOCK contacts to the rover (rover_vehicle.kicad_sch rev B)"))' % ROOT)
out = [hdr, '(lib_symbols ' + ' '.join(lib_symbols.values()) + ')']
out += items
out.append('(sheet_instances (path "/" (page "1")))')
out.append(')')
open(sys.argv[1], 'w', encoding='utf-8').write('\n'.join(out))
print('single-use labels:', [k for k, v in used_labels.items() if v < 2])
