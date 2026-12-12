import sys
from gen import *

RNET = use_lib('Device', 'R_Network08')


def flagged(net, x, y):
    power(net, x, y, (0, 1) if net == 'GND' else (0, -1))
    wire(x, y, x + 10.16, y)
    pwr_flag(x + 10.16, y)


# Rev B layout. Paper 841 x 430 (user size).
CP = use_lib('Device', 'C_Polarized')
DZ = use_lib('Device', 'D_Zener')
DS = use_lib('Device', 'D_Schottky')
OPTO = use_lib('Isolator', 'PC817')
SWS = use_lib('Switch', 'SW_SPST')
SWR = use_lib('Switch', 'SW_Reed')
NTC = use_lib('Device', 'Thermistor_NTC')
HTR = use_lib('Device', 'Heater')
LIND = use_lib('Device', 'L')
TVS = use_lib('Device', 'D_TVS_Dual_AAC')


def W(*pts):
    for a, b in zip(pts, pts[1:]):
        wire(a[0], a[1], b[0], b[1])


def lowside(QX, QY, qval, ctrl):
    """Low-side N-FET with 100R gate resistor and 100k pull-down (as the headlight)."""
    q = Inst(QN, ref('Q'), qval, QX, QY, ref_at=(QX + 5.08, QY - 1.27), val_at=(QX + 5.08, QY + 1.27), just='left')
    gx, gy = QX - 12.7, QY
    wire(gx, gy, QX - 5.08, gy)
    passive(R, 'R', '100', gx - 3.81, gy, ctrl, '-', horiz=True)
    conn(q, 'S', 'GND')
    wire(gx, gy, gx, gy + 5.08)
    junction(gx, gy)
    passive(R, 'R', '100k', gx, gy + 5.08 + 3.81, '-', 'GND')
    return q


def vpart(lib, prefix, value, x, y, r=0, right=True):
    """Vertical 2-pin part with text on the right (or left)."""
    if right:
        return Inst(lib, ref(prefix), value, x, y, r, ref_at=(x + 2.54, y - 1.27), val_at=(x + 2.54, y + 1.27), just='left')
    return Inst(lib, ref(prefix), value, x, y, r, ref_at=(x - 2.54, y - 1.27), val_at=(x - 2.54, y + 1.27), just='right')


# ============================================================== POWER
frame(15, 15, 200, 152, 'Power: battery, dock input, OR-ing, rails')
module('BAT', 'BT', 'Battery 4S LiFePO4 + BMS', 38, 27.94,
       [], nets(('PACK+', 'P+', 'V_BAT_RAW'), ('CHG+', 'C+', 'V_DOCK'), ('PACK-', 'P-', 'GND')), 22.86,
       sub='12.8 V nom. (10-14.6 V). BMS blocks\ncharging < 0 degC. Pack heater and\nNTC: body node (BDY).')
passive(FUSE, 'F', 'Main fuse TBD', 76.2, 40.64, 'V_BAT_RAW', 'V_BAT_F')
sw1 = Inst(SWS, ref('SW'), 'Service disconnect', 76.2, 58.42, ref_at=(66.04, 55.88), val_at=(76.2, 62.23))
conn(sw1, '1', 'V_BAT_F')
conn(sw1, '2', 'V_BAT')
module('DOCK', 'J', 'Dock contacts', 38, 68.58,
       [], nets(('DOCK+', '1', 'V_DOCK'), ('DOCK-', '2', 'GND')), 22.86,
       sub='Contacts, low on the vehicle.\nCharger in the dock (assumed\nuntil the dock is designed).\nDock supply <= 15 V.')

for (yy, src, gnet) in ((25.4, 'V_BAT', 'B'), (55.88, 'V_DOCK', 'D')):
    u = module('ORING', 'U', 'LM74700-Q1 ideal diode', 120.65, yy,
               nets(('ANODE', 'ANODE', src), ('EN', 'EN', src), ('GND', 'GND', 'GND')),
               nets(('GATE', 'GATE', '-'), ('CATHODE', 'CATHODE', 'V_BUS'), ('VCAP', 'VCAP', '-')), 20.32)
    gy_, vy_ = yy + 2.54, yy + 7.62
    q = Inst(QN, ref('Q'), 'N-FET 40 V (TBD)', 160.02, gy_, ref_at=(165.1, gy_ - 1.27), val_at=(165.1, gy_ + 1.27), just='left')
    W((133.35, gy_), (154.94, gy_))
    conn(q, 'D', 'V_BUS')
    conn(q, 'S', src)
    W((133.35, vy_), (142.24, vy_), (142.24, vy_ + 3.81))
    if src == 'V_BAT':
        passive(C, 'C', '100n', 142.24, vy_ + 7.62, '-', src)
    else:
        passive(C, 'C', '100n', 142.24, vy_ + 7.62, '-', '-')
        W((142.24, vy_ + 11.43), (139.7, vy_ + 11.43))
        label(src, 139.7, vy_ + 11.43, -1, 0)

module('BUCK', 'U', 'Buck V_BUS -> 5 V, >= 5 A', 120.65, 81.28,
       nets(('VIN', 'VIN', 'V_BUS'), ('GND', 'GND', 'GND')), nets(('VOUT', 'VOUT', '+5V')), 20.32,
       sub='CC, LTE, lidar, LEDs, amp, USS')
module('LDO', 'U', 'LDO 3.3 V', 120.65, 99.06,
       nets(('VIN', 'VIN', '+5V'), ('GND', 'GND', 'GND')), nets(('VOUT', 'VOUT', '+3V3')), 20.32,
       sub='Backplane logic, ranger, encoders')
module('PM', 'U', 'Power module PM02-class', 172.72, 76.2,
       nets(('IN', 'IN', 'V_BAT'), ('GND', 'GND', 'GND')),
       nets(('OUT', 'OUT', 'V_DRIVE'), ('5V', '5V', 'AR_PM_5V'), ('CURR', 'I', 'AR_CURR'), ('VOLT', 'V', 'AR_VOLT')), 15.24,
       sub='Supplies AR, senses pack\nV/I, feeds the motor\ncontroller.')
c1 = vpart(CP, 'C', 'Bulk TBD (dock)', 152.4, 99.06)
conn(c1, '1', 'V_BUS')
conn(c1, '2', 'GND')

for i, n in enumerate(['V_BAT', 'V_BUS', 'V_DRIVE', '+5V', '+3V3', 'GND']):
    flagged(n, 147.32 + (i % 2) * 25.4, 116.84 + (i // 2) * 11.43)

text('V_BUS = OR of battery and dock (U1/U2 LM74700-Q1 + N-FETs Q1/Q2): the dock\n'
     'feeds the bay and the body loads (PRECOOL, heaters) without cycling the battery.\n'
     'The dock also charges the pack through the BMS charge port (charger in the dock).\n'
     'V_BUS must stay inside the locker V_PWR window (10-15 V).\n'
     'Drive (V_DRIVE) is fed from the battery only, through the power module.\n'
     'SW1 + F1 cut everything (service). E-stop: Pixhawk safety switch, disarm and\n'
     'failsafe; no separate hardware chain. Lockers lock themselves.\n'
     'TBD: F1 after the power budget; C3 with the dock (cable, inrush); Q1/Q2 by current.', 18, 116)

# ============================================================== CC
frame(205, 15, 345, 152, 'Companion computer CC')
module('CC', 'A', 'BeagleY-AI (TI AM67A)', 276.86, 25.4,
       nets(('5V_IN', 'P1', '+5V'), ('GND', 'P2', 'GND'), None,
            ('MCAN_TX', 'CAN.TX', 'CC_CAN_TX'), ('MCAN_RX', 'CAN.RX', 'CC_CAN_RX'), None,
            ('USB_D+', 'USB.P', 'LTE_DP'), ('USB_D-', 'USB.N', 'LTE_DM'), None,
            ('CSI_3V3', 'CSI.1', 'CAM_3V3'), ('CSI_CLK+', 'CSI.2', 'CSI_CLK_P'), ('CSI_CLK-', 'CSI.3', 'CSI_CLK_N'),
            ('CSI_D0+', 'CSI.4', 'CSI_D0_P'), ('CSI_D0-', 'CSI.5', 'CSI_D0_N'),
            ('CSI_D1+', 'CSI.6', 'CSI_D1_P'), ('CSI_D1-', 'CSI.7', 'CSI_D1_N'),
            ('CAM_SCL', 'CSI.8', 'CAM_SCL'), ('CAM_SDA', 'CSI.9', 'CAM_SDA'), ('CAM_EN', 'CSI.10', 'CAM_EN'), None,
            ('I2S_BCLK', 'I2S.B', 'I2S_BCLK'), ('I2S_LRCK', 'I2S.L', 'I2S_LRCK'), ('I2S_DOUT', 'I2S.D', 'I2S_DOUT')),
       nets(('UART1_TX', 'U1.TX', 'CC_TX1'), ('UART1_RX', 'U1.RX', 'CC_RX1'),
            ('UART1_RTS', 'U1.RTS', 'CC_RTS1'), ('UART1_CTS', 'U1.CTS', 'CC_CTS1'), None,
            ('UART2_TX', 'U2.TX', 'CC_TX2'), ('UART2_RX', 'U2.RX', 'CC_RX2'), None,
            ('I2C_SDA', 'I2C.SDA', 'RNG_SDA'), ('I2C_SCL', 'I2C.SCL', 'RNG_SCL'), None,
            ('GPIO_PG_DATA', 'G1', 'PG_DATA'), ('GPIO_PG_SRCLK', 'G2', 'PG_SRCLK'),
            ('GPIO_PG_RCLK', 'G3', 'PG_RCLK'), ('GPIO_PG_OE', 'G4', 'PG_OE_N')), 33.02)
module('CANX', 'U', 'TCAN332 (3.3 V, TXD timeout)', 307.34, 91.44,
       nets(('VCC', 'VCC', '+3V3'), ('GND', 'GND', 'GND'), ('TXD', 'TXD', 'CC_CAN_TX'), ('RXD', 'RXD', 'CC_CAN_RX')),
       nets(('CANH', 'CANH', 'CAN_H'), ('CANL', 'CANL', 'CAN_L')), 15.24)
text('BeagleY-AI for the prototype; production: i.MX8M Plus SoM (industrial temp).\n'
     'UART1: AR TELEM2, MAVLink 2 with flow control. UART2: lidar.\n'
     'I2C: downward ranger. 4 GPIO: slot power gating (74HC595).\n'
     'CAN: MCAN on the 40-pin header + U6; bay backplane + body node\n'
     '(DroneCAN master, dynamic node ID). CC end of the bus.\n'
     'USB: LTE modem. CSI: front camera, 2 lanes + SCCB I2C + enable (22-pin FFC).\n'
     'I2S: speaker amp (voice vs buzzer still open). All CC I/O 3.3 V.\n'
     'Header pin numbers: assigned with the device tree overlay (TBD).', 208, 113)

# ============================================================== AR
frame(350, 15, 580, 152, 'Autopilot AR (ArduRover)')
module('AR', 'A', 'Pixhawk 6C Mini', 448.31, 22.86,
       nets(('POWER1-1 VCC', 'P1.1', 'AR_PM_5V'), ('POWER1-3 CURR', 'P1.3', 'AR_CURR'), ('POWER1-4 VOLT', 'P1.4', 'AR_VOLT'),
            ('POWER1-6 GND', 'P1.6', 'GND'), None,
            ('TELEM2-2 TX', 'T2.2', 'CC_RX1'), ('TELEM2-3 RX', 'T2.3', 'CC_TX1'), ('TELEM2-4 CTS', 'T2.4', 'CC_RTS1'),
            ('TELEM2-5 RTS', 'T2.5', 'CC_CTS1'), ('TELEM2-6 GND', 'T2.6', 'GND'), None,
            ('GPS1-1 VCC', 'G1.1', 'GPS_5V'), ('GPS1-2 TX', 'G1.2', 'AR_TX_GNSS'), ('GPS1-3 RX', 'G1.3', 'GNSS_TX_AR'),
            ('GPS1-4 SCL', 'G1.4', 'GPS_SCL'), ('GPS1-5 SDA', 'G1.5', 'GPS_SDA'), ('GPS1-6 SAFETY_SW', 'G1.6', 'GPS_SAFETY_SW'),
            ('GPS1-7 SAFETY_LED', 'G1.7', 'GPS_SAFETY_LED'), ('GPS1-8 3V3', 'G1.8', 'GPS_3V3'),
            ('GPS1-9 BUZZER', 'G1.9', 'GPS_BUZZER'), ('GPS1-10 GND', 'G1.10', 'GND'), None,
            ('I2C-1 VCC', 'I.1', 'USS_5V'), ('I2C-2 SCL', 'I.2', 'USS_SCL'), ('I2C-3 SDA', 'I.3', 'USS_SDA'), ('I2C-4 GND', 'I.4', 'GND')),
       nets(('MAIN1', 'M1', 'ESC_L_PWM'), ('MAIN2', 'M2', None), ('MAIN3', 'M3', 'ESC_R_PWM'), ('MAIN4', 'M4', None),
            ('MAIN5', 'M5', 'GMB_PITCH'), ('MAIN6', 'M6', 'GMB_YAW'), ('MAIN7', 'M7', None), ('MAIN8', 'M8', None), None,
            ('AUX1', 'A1', 'WENC1_A'), ('AUX2', 'A2', 'WENC1_B'), ('AUX3', 'A3', 'WENC2_A'), ('AUX4', 'A4', 'WENC2_B'),
            ('AUX5', 'A5', 'LED_STRIP'), ('AUX6', 'A6', 'HEADLIGHT_EN')), 38.1)
text('Pin names: port-pin per the Pixhawk connector standard (verify on the 6C Mini).\n'
     'MAIN1 = ThrottleLeft, MAIN3 = ThrottleRight (skid steer, 6 wheels, one dual-channel controller).\n'
     'MAIN5/6 = gimbal mount. MAIN8 is free (projector moved to the body node).\n'
     'AUX1-4: wheel encoders (middle wheels). AUX5: LED string. AUX6: headlight (relay function).\n'
     'GPS1 carries the safety switch, its LED and the buzzer of the mast unit (e-stop = disarm).\n'
     'I2C port: 4 ultrasonic sensors. Safety lights on AR, so they work without CC.\n'
     'AR is not on the bay CAN bus. CC reset by AR (watchdog): mechanism TBD.\n'
     'Failsafe parameters: ardurover/companion.parm.', 353, 115)

# ============================================================== NAV / LINK
frame(15, 157, 135, 275, 'Navigation and link')
module('GNSS', 'U', 'GNSS mast unit (ZED-F9P class)', 104.14, 170.18,
       nets(('VCC', '1', 'GPS_5V'), ('RX', '3', 'AR_TX_GNSS'), ('TX', '2', 'GNSS_TX_AR'),
            ('SCL', '4', 'GPS_SCL'), ('SDA', '5', 'GPS_SDA'), ('SAFETY_SW', '6', 'GPS_SAFETY_SW'),
            ('SAFETY_LED', '7', 'GPS_SAFETY_LED'), ('3V3', '8', 'GPS_3V3'), ('BUZZER', '9', 'GPS_BUZZER'),
            ('GND', '10', 'GND')), [], 22.86)
text('Multiband RTK, compass,\nsafety switch and buzzer\nin one mast unit on GPS1.\n'
     'Compass on the mast, far\nfrom locks, motors and\nPeltier cabling.\n'
     'RTCM: NTRIP on CC ->\nMAVLink -> AR.', 18, 168)
module('LTE', 'U', 'LTE modem (EC25-class USB)', 104.14, 233.68,
       nets(('VBUS', '1', '+5V'), ('D+', '3', 'LTE_DP'), ('D-', '2', 'LTE_DM'), ('GND', '4', 'GND')), [], 22.86)
text('USB to CC. SIM + 2 antennas.\n4G now, 5G later. Its GNSS is\nnot used for navigation.', 18, 252)

# ============================================================== PERCEPTION
frame(140, 157, 300, 275, 'Perception')
module('CAM', 'U', 'Front camera, CSI-2 (IMX219-class)', 187.96, 170.18,
       nets(('3V3', '1', 'CAM_3V3'), ('CLK+', '2', 'CSI_CLK_P'), ('CLK-', '3', 'CSI_CLK_N'),
            ('D0+', '4', 'CSI_D0_P'), ('D0-', '5', 'CSI_D0_N'), ('D1+', '6', 'CSI_D1_P'), ('D1-', '7', 'CSI_D1_N'),
            ('SCL', '8', 'CAM_SCL'), ('SDA', '9', 'CAM_SDA'), ('EN', '10', 'CAM_EN'), ('GND', '11', 'GND')), [], 15.24,
       sub='Processed at QVGA/VGA: QR, path,\ndock marker. FFC <= ~30 cm; longer\nrun: GMSL/FPD-Link or USB (TBD).')
module('GMB', 'U', 'Gimbal 2-axis', 187.96, 217.17,
       nets(('V+', '3', '+5V'), ('PITCH', '1', 'GMB_PITCH'), ('YAW', '2', 'GMB_YAW'), ('GND', '4', 'GND')), [], 15.24)
for k, x in enumerate((165.1, 200.66, 236.22, 271.78)):
    module('USS', 'U', 'Ultrasonic 0x%02X' % (0x70 + k), x, 238.76,
           nets(('VCC', '1', 'USS_5V'), ('SCL', '2', 'USS_SCL'), ('SDA', '3', 'USS_SDA'), ('GND', '4', 'GND')), [], 15.24)
text('USS: 4 x weatherproof I2C ultrasonic (MB7040-class), front, direct to AR: the stop path\n'
     'works without CC. Addresses 0x70-0x73, set once before fitting. 5 V supply, 3.3 V bus,\n'
     'pull-ups on the AR side only (verify the sensor I/O levels).', 143, 256)
module('LDR', 'U', '2D lidar (RPLIDAR C1-class)', 271.78, 170.18,
       nets(('VCC', '1', '+5V'), ('RX', '3', 'CC_TX2'), ('TX', '2', 'CC_RX2'), ('GND', '4', 'GND')), [], 15.24,
       sub='Spinning, UART to CC.\nCC sends obstacle\ndistances to AR.')
module('RNG', 'U', 'Down ranger VL53L1X-class', 271.78, 204.47,
       nets(('VCC', '1', '+3V3'), ('SDA', '2', 'RNG_SDA'), ('SCL', '3', 'RNG_SCL'), ('GND', '4', 'GND')), [], 15.24,
       sub='Curbs / drop-offs, I2C\nto CC, pull-ups on the\nmodule.')

# ============================================================== DRIVE
frame(305, 157, 580, 275, 'Drive: 6 wheels, skid steer')
module('ESC2', 'U', 'Dual motor controller (Sabertooth 2x32-class)', 345.44, 172.72,
       nets(('B+', 'B+', 'V_DRIVE'), ('B-', 'B-', 'GND'), None, ('S1', 'S1', 'ESC_L_PWM'), ('S2', 'S2', 'ESC_R_PWM'),
            ('0V', '0V', 'GND')),
       nets(('M1A', 'M1A', '-'), ('M1B', 'M1B', '-'), None, ('M2A', 'M2A', '-'), ('M2B', 'M2B', '-')),
       25.4, sub='RC PWM input. Regen goes back into\nV_DRIVE (battery side, no ideal\ndiode in this path).')
for i, (s, side, x) in enumerate((('L', 'left', 447.04), ('R', 'right', 530.86))):
    module('MOT', 'M', 'Wheel %s1 front' % s, x, 172.72,
           nets(('M+', '1', '-'), ('M-', '2', '-')), [], 15.24)
    module('MOTE', 'M', 'Wheel %s2 middle + encoder' % s, x, 190.5,
           nets(('M+', '1', '-'), ('M-', '2', '-'),
                ('ENC_VCC', '3', '+3V3'), ('ENC_A', '4', 'WENC%d_A' % (i + 1)), ('ENC_B', '5', 'WENC%d_B' % (i + 1)),
                ('ENC_GND', '6', 'GND')), [], 15.24)
    module('MOT', 'M', 'Wheel %s3 rear' % s, x, 218.44,
           nets(('M+', '1', '-'), ('M-', '2', '-')), [], 15.24)
# motor wiring: left channel M1 -> left column, right channel M2 -> right column
W((360.68, 175.26), (436.88, 175.26))
W((360.68, 177.8), (436.88, 177.8))
W((416.56, 175.26), (416.56, 220.98), (436.88, 220.98))
W((416.56, 193.04), (436.88, 193.04))
W((419.1, 177.8), (419.1, 223.52), (436.88, 223.52))
W((419.1, 195.58), (436.88, 195.58))
junction(416.56, 175.26); junction(416.56, 193.04); junction(419.1, 177.8); junction(419.1, 195.58)
W((360.68, 182.88), (373.38, 182.88), (373.38, 231.14), (500.38, 231.14), (500.38, 175.26), (520.7, 175.26))
W((500.38, 193.04), (520.7, 193.04))
W((500.38, 220.98), (520.7, 220.98))
W((360.68, 185.42), (375.92, 185.42), (375.92, 233.68), (502.92, 233.68), (502.92, 177.8), (520.7, 177.8))
W((502.92, 195.58), (520.7, 195.58))
W((502.92, 223.52), (520.7, 223.52))
junction(500.38, 193.04); junction(500.38, 220.98); junction(502.92, 195.58); junction(502.92, 223.52)
text('3 motors per side in parallel on one controller channel (skid steer, turns in place).\n'
     '12 V class gearmotors with hall encoders; encoders read on the middle wheels only\n'
     '(AR AUX1-4, 3.3 V). Small curbs: motor torque, gearing and controller current TBD\n'
     'with the chassis and wheel mount (separate discussion).', 308, 240)

# ============================================================== BODY NODE
frame(585, 15, 826, 275, 'Body node BDY (DroneCAN, on the bay bus)')
module('BDY', 'U', 'Body node: STM32F103 + TCAN332', 627.38, 27.94,
       nets(('V_IN', 'V_IN', 'V_BUS'), ('GND', 'GND', 'GND'), None, ('CAN_H', 'CAN_H', 'CAN_H'), ('CAN_L', 'CAN_L', 'CAN_L'),
            None, ('3V3_OUT', '3V3', 'BDY_3V3'), None,
            ('ADC_BAT_NTC', 'ADC1', 'BAT_NTC'), ('ADC_PROJ_NTC', 'ADC2', 'PROJ_NTC'), ('ADC_SERVO_I', 'ADC3', 'HAT_SERVO_I')),
       nets(('PWM_SERVO', 'PWM', 'HAT_SERVO'), None, ('LOCK_CMD', 'IO1', 'HAT_LOCK_CMD'), ('CLOSED_IN', 'IO2', 'HAT_CLOSED_IN'),
            None, ('LOCK_HTR', 'IO3', 'LOCK_HTR_EN'), ('BAT_HTR', 'IO4', 'BAT_HTR_EN'), ('PROJ_EN', 'IO5', 'PROJ_EN')), 30.48,
       sub='Own board, same platform as the locker module (STM32F103,\nTCAN332 with TXD timeout, 3.3 V LDO from V_BUS).\n'
           'No terminator on the node.')
# servo
module('SRVPWR', 'U', 'Servo supply: 6 V BEC + INA180 shunt monitor', 701.04, 27.94,
       nets(('VIN', 'VIN', 'V_BUS'), ('GND', 'GND', 'GND')), nets(('V_OUT', 'VOUT', 'HAT_SERVO_V'), ('I_MON', 'IMON', 'HAT_SERVO_I')),
       25.4, sub='Servo current -> stall detection.')
module('SERVO', 'M', 'Hatch servo (closes)', 782.32, 27.94,
       nets(('SIG', '1', 'HAT_SERVO'), ('V+', '2', 'HAT_SERVO_V'), ('GND', '3', 'GND')), [], 15.24)

# NTC inputs
text('Pack and projector NTC inputs', 590, 72, 1.524, True)
for (x, net, note) in ((604.52, 'BAT_NTC', True), (632.46, 'PROJ_NTC', False)):
    passive(R, 'R', '10k', x, 87.63, '-', '-')
    W((x, 83.82), (x, 81.28), (x - 2.54, 81.28))
    label('BDY_3V3', x - 2.54, 81.28, -1, 0)
    W((x, 91.44), (x, 93.98), (x - 5.08, 93.98))
    label(net, x - 5.08, 93.98, -1, 0)
    if note:
        junction(x, 93.98)
        W((x, 93.98), (x, 97.79))
        n = vpart(NTC, 'TH', 'NTC 10k, on the pack', x, 101.6)
        conn(n, '2', 'GND')
text('NTC 10k on the projector LED,\nvia J (lights block).', 636, 92)

# hatch lock driver
text('Hatch lock driver (same network as the locker module)', 690, 70, 1.524, True)
passive(R, 'R', '680', 706.12, 99.06, 'HAT_LOCK_CMD', '-', horiz=True)
op = Inst(OPTO, ref('U'), 'PC817', 723.9, 101.6, ref_at=(723.9, 95.25), val_at=(723.9, 109.22))
W((709.93, 99.06), (716.28, 99.06))
W((716.28, 104.14), (713.74, 104.14), (713.74, 106.68))
power('GND', 713.74, 106.68, (0, 1))
W((731.52, 99.06), (734.06, 99.06), (734.06, 96.52))
power('V_BUS', 734.06, 96.52, (0, -1))
passive(R, 'R', '100', 739.14, 104.14, '-', '-', horiz=True)
W((731.52, 104.14), (735.33, 104.14))
lq = Inst(QN, ref('Q'), 'IRF3205', 768.35, 104.14, ref_at=(773.43, 102.87), val_at=(773.43, 105.41), just='left')
W((742.95, 104.14), (763.27, 104.14))
junction(745.49, 104.14)
junction(754.38, 104.14)
z = Inst(DZ, ref('D'), '15V', 745.49, 110.49, 270, ref_at=(748.03, 109.22), val_at=(748.03, 111.76), just='left')
W((745.49, 104.14), (745.49, 106.68))
conn(z, 'A', 'GND')
passive(R, 'R', '10k', 754.38, 110.49, '-', 'GND')
W((754.38, 104.14), (754.38, 106.68))
conn(lq, 'S', 'GND')
coil = Inst(LIND, ref('L'), 'Hatch lock coil 12 V (off-board)', 770.89, 85.09,
            ref_at=(768.35, 83.82), val_at=(768.35, 86.36), just='right')
fly = Inst(DS, ref('D'), 'SS34', 778.51, 85.09, 270, ref_at=(781.05, 83.82), val_at=(781.05, 86.36), just='left')
W((770.89, 99.06), (770.89, 88.9))
W((778.51, 88.9), (778.51, 91.44), (770.89, 91.44))
junction(770.89, 91.44)
W((770.89, 81.28), (770.89, 78.74))
W((778.51, 81.28), (778.51, 78.74), (770.89, 78.74))
junction(770.89, 78.74)
power('V_BUS', 770.89, 78.74, (0, -1))

# hatch closed sense
text('Hatch closed sense: reed switch + magnet, pull-up, RC filter (tau 1 ms)', 722, 124)
passive(R, 'R', '10k', 711.2, 132.08, '-', '-')
W((711.2, 128.27), (711.2, 125.73), (708.66, 125.73))
label('BDY_3V3', 708.66, 125.73, -1, 0)
W((711.2, 135.89), (711.2, 142.24))
junction(711.2, 139.7)
reed = Inst(SWR, ref('SW'), 'Reed switch (off-board)', 711.2, 147.32, 270,
            ref_at=(708.66, 146.05), val_at=(708.66, 148.59), just='right')
conn(reed, '2', 'GND')
passive(R, 'R', '10k', 718.82, 139.7, '-', '-', horiz=True)
W((711.2, 139.7), (715.01, 139.7))
W((722.63, 139.7), (731.52, 139.7))
label('HAT_CLOSED_IN', 731.52, 139.7, 1, 0)
junction(726.44, 139.7)
cf = vpart(C, 'C', '100n', 726.44, 144.78)
W((726.44, 139.7), (726.44, 140.97))
conn(cf, '2', 'GND')
text('Closed = locked (latch actuated):\none sensor, one input.', 740, 143)

# heaters
text('Heaters', 590, 165, 1.524, True)
q = lowside(657.86, 218.44, 'AO3400A', 'LOCK_HTR_EN')
h = vpart(HTR, 'HT', 'Lock heater 12 V, 5 W TBD', 660.4, 207.01)
W((660.4, 210.82), (660.4, 213.36))
conn(h, '1', 'V_BUS')
q = lowside(746.76, 218.44, 'IRLB8721', 'BAT_HTR_EN')
tc = Inst(SWS, ref('SW'), 'KSD301 NC, opens 45 degC', 749.3, 205.74, 270, ref_at=(751.84, 204.47), val_at=(751.84, 207.01), just='left')
W((749.3, 210.82), (749.3, 213.36))
h = vpart(HTR, 'HT', 'Battery pad heater 12 V, 20 W TBD', 749.3, 193.04)
W((749.3, 196.85), (749.3, 200.66))
conn(h, '1', 'V_BUS')
text('Lock heater: outer (hatch) lock only, against icing.', 630, 172)
text('Battery heater: on below +5 degC (BAT_NTC), off at +15 degC (firmware);\n'
     'the KSD301 bimetal cuts it independently. Fed from V_BUS, so from the dock when docked.\n'
     'Waste heat and the locker Peltiers are not relied on. Pad power TBD with the pack size.', 590, 245)

# ============================================================== BAY BACKPLANE
frame(15, 280, 400, 405, 'Bay backplane: CAN bus, slot power gating, slot connectors (16 slots, 2 rows x 8)')
passive(R, 'R', '120', 25.4, 302, 'CAN_H', 'CAN_L')
text('CC end', 30, 309)
passive(R, 'R', '120', 25.4, 330, 'CAN_H', 'CAN_L')
text('Far end', 30, 337)
module('SVC', 'J', 'Service CAN (in hatch)', 66, 297,
       nets(('CAN_H', '1', 'CAN_H'), ('CAN_L', '2', 'CAN_L'), ('GND', '3', 'GND')), [], 15.24,
       sub='Module firmware updates\nby service staff, not OTA.')
text('One CAN bus (decision). A module that holds the\nbus dominant is cut by its slot eFuse (an unpowered\n'
     'transceiver releases the bus); module transceivers\nhave a TXD dominant timeout (TCAN33x).', 18, 352)

u1 = Inst(SR, ref('U'), '74HC595', 124.46, 312, ref_at=(129.54, 294.64), val_at=(129.54, 297.18), just='left')
u2 = Inst(SR, ref('U'), '74HC595', 180.34, 312, ref_at=(185.42, 294.64), val_at=(185.42, 297.18), just='left')
for u, ser, outs in ((u1, 'PG_DATA', range(1, 9)), (u2, '-', range(9, 17))):
    conn(u, '14', ser)
    conn(u, '11', 'PG_SRCLK')
    conn(u, '12', 'PG_RCLK')
    conn(u, '13', 'PG_OE_N')
    conn(u, '10', '+3V3')
    conn(u, '16', '+3V3')
    conn(u, '8', 'GND')
    for pin, k in zip(['15', '1', '2', '3', '4', '5', '6', '7'], outs):
        conn(u, pin, 'SLOT_EN%d' % k)
# cascade: U QH' -> next SER, drawn as a wire
x9, y9 = u1.p('9')[:2]
x14, y14 = u2.p('14')[:2]
W((x9, y9), (152.4, y9), (152.4, y14), (x14, y14))
conn(u2, '9', None)
passive(C, 'C', '100n', 104.14, 345, '+3V3', 'GND')
passive(C, 'C', '100n', 160.02, 345, '+3V3', 'GND')
passive(R, 'R', '10k', 83.82, 345, '+3V3', 'PG_OE_N')
text('OE pull-up: outputs Hi-Z\nwhile CC resets.\nSRCLR tied high.', 70, 360)
for k, x in ((0, 218.44), (1, 246.38)):
    rn = Inst(RNET, ref('R'), '8x10k', x, 305, ref_at=(x - 7.62, 297.18), val_at=(x - 1.27, 297.18), just='left')
    conn(rn, '1', '+3V3')
    for j in range(8):
        conn(rn, str(j + 2), 'SLOT_EN%d' % (k * 8 + j + 1), stub=G * 2)
text('SLOT_EN pull-ups:\nHi-Z = slot on, so modules\nstay powered by default.', 205, 345)

# slot detail
text('Slot n (shown for slot 1; slots 2-16 identical with SLOT_ENn, EN_Sn, PRESENT_Sn, V_SLOTn, CAN_x_Sn)', 262, 290)
passive(R, 'R', '1k', 276.86, 307.34, 'SLOT_EN1', 'EN_S1', horiz=True)
q1 = Inst(QN, ref('Q'), '2N7002', 294.64, 332.74, ref_at=(299.72, 331.47), val_at=(299.72, 334.01), just='left')
conn(q1, 'D', 'EN_S1')
conn(q1, 'G', 'PRESENT_S1')
conn(q1, 'S', 'GND')
passive(R, 'R', '10k', 271.78, 337.82, '+3V3', 'PRESENT_S1')
module('EFUSE', 'U', 'eFuse (TPS25982-class)', 335, 302,
       nets(('IN', 'IN', 'V_BUS'), ('EN', 'EN', 'EN_S1'), ('ILIM', 'ILIM', 'ILIM_S1'), ('GND', 'GND', 'GND')),
       nets(('OUT', 'OUT', 'V_SLOT1'), ('PG', 'PG', None)), 12.7)
passive(R, 'R', 'R_ILIM', 314.96, 340.36, 'ILIM_S1', 'GND')
text('Current limit ~8 A\n(Peltier 6 A + lock\n+ motor), per datasheet.', 322, 333)
module('SLOT', 'J', 'Slot 1, hot-swap 7-pin', 381, 340,
       nets(('1 V_PWR', '1', 'V_SLOT1'), ('3 V_LOG', '3', 'V_SLOT1'), ('5 CAN_H', '5', 'CAN_H_S1'), ('6 CAN_L', '6', 'CAN_L_S1'),
            ('7 PRESENT', '7', 'PRESENT_S1'), None, ('2 GND_P', '2', 'GND'), ('4 GND_L', '4', 'GND')), [], 12.7)
text('Mates locker J1. PRESENT (shortest\npin) is strapped to GND on the module.', 345, 368)
passive(R, 'R', '0R', 340.36, 381, 'CAN_H', 'CAN_H_S1', horiz=True)
passive(R, 'R', '0R', 340.36, 391.16, 'CAN_L', 'CAN_L_S1', horiz=True)
tv = Inst(TVS, ref('D'), 'PESD2CAN', 377.19, 383.54, ref_at=(377.19, 379.73), val_at=(384.81, 389.89), just='left')
conn(tv, '1', 'CAN_H_S1')
conn(tv, '2', 'CAN_L_S1')
conn(tv, '3', 'GND')
text('Per slot: 0R links (option, DNP: fault-\nprotected CAN switch) and a CAN TVS.', 262, 374)
text('PRESENT_S1 high (module absent or being pulled): Q pulls EN low, slot off before the power pins separate.\n'
     'Module present: EN follows SLOT_EN1. CC finds a hung module by cutting slots one at a time.', 205, 396)

# ============================================================== LIGHTS & SOUND
frame(405, 280, 580, 405, 'Lights and sound (LGT, SPK)')
QX, QY = 452.12, 302.26
q2 = Inst(QN, ref('Q'), 'AO3400A', QX, QY, ref_at=(QX + 5.08, QY - 1.27), val_at=(QX + 5.08, QY + 1.27), just='left')
gx, gy = QX - 12.7, QY
wire(gx, gy, QX - 5.08, gy)
passive(R, 'R', '100', gx - 3.81, gy, 'HEADLIGHT_EN', '-', horiz=True)
W((454.66, 297.18), (467.36, 297.18), (467.36, 299.72), (477.52, 299.72))
W((477.52, 297.18), (472.44, 297.18), (472.44, 293.37))
power('V_BUS', 472.44, 293.37, (0, -1))
conn(q2, 'S', 'GND')
wire(gx, gy, gx, gy + 5.08)
junction(gx, gy)
passive(R, 'R', '100k', gx, gy + 5.08 + 3.81, '-', 'GND')
module('LAMP', 'J', '12 V LED lamp', 485.14, 294.64, nets(('+', '1', '-'), ('-', '2', '-')), [], 10.16)

module('LVLSH', 'U', '74AHCT1G125', 525.78, 297.18,
       nets(('A', 'A', 'LED_STRIP'), ('VCC', 'VCC', '+5V'), ('~OE', 'OE', 'GND'), ('GND', 'GND', 'GND')),
       nets(('Y', 'Y', '-')), 15.24)
passive(R, 'R', '330', 546.1, 299.72, '-', '-', horiz=True)
W((535.94, 299.72), (542.29, 299.72))
module('STRIP', 'J', 'WS2812B string', 568.96, 297.18,
       nets(('DIN', '2', '-'), ('+5V', '1', '+5V'), ('GND', '3', 'GND')), [], 10.16)
W((549.91, 299.72), (561.34, 299.72))

module('PROJDRV', 'U', 'AL8860 CC LED driver', 439.42, 330.2,
       nets(('VIN', 'VIN', 'V_BUS'), ('CTRL', 'CTRL', 'PROJ_EN'), ('GND', 'GND', 'GND')),
       nets(('LED+', 'LED+', '-'), ('LED-', 'LED-', '-')), 15.24)
module('PROJ', 'J', 'Projector LED', 474.98, 330.2,
       nets(('LED+', '1', '-'), ('LED-', '2', '-'), None, ('NTC', '3', 'PROJ_NTC'), ('NTC_RTN', '4', 'GND')), [], 10.16)
W((449.58, 332.74), (467.36, 332.74))
W((449.58, 335.28), (467.36, 335.28))

module('AMP', 'U', 'MAX98357A I2S amp', 520.7, 330.2,
       nets(('VIN', 'VIN', '+5V'), ('BCLK', 'BCLK', 'I2S_BCLK'), ('LRCLK', 'LRCLK', 'I2S_LRCK'), ('DIN', 'DIN', 'I2S_DOUT'),
            ('GND', 'GND', 'GND')),
       nets(('OUT+', 'OUT+', '-'), ('OUT-', 'OUT-', '-')), 15.24)
ls = Inst(SPKR, ref('LS'), 'Speaker 4 ohm, 3 W', 541.02, 332.74, ref_at=(546.1, 331.47), val_at=(546.1, 334.01), just='left')
W((530.86, 332.74), (535.94, 332.74))
W((530.86, 335.28), (535.94, 335.28))

text('Headlight: 12 V LED lamp with its own driver (<= 1 A), low-side switch on AR AUX6 (relay function).\n'
     'LED string: WS2812B, 5 V; the 74AHCT1G125 shifts the 3.3 V AUX5 data to 5 V. Own 5 V buck if > 2 A (TBD).\n'
     'Hazard, turn (Lua script, to be verified) and status patterns requested by CC over MAVLink.\n'
     'Projector: AL8860 constant-current buck (L, D, R_SET per datasheet, not drawn). CTRL from the body\n'
     'node: on/off, no PWM flicker for the camera. NTC on the LED read by the body node (cutoff).\n'
     'Speaker: MAX98357A on CC I2S, bridged output (neither side to GND). Voice vs buzzer: open.\n'
     'Lighting legal requirements: later.', 408, 357)

# ============================================================== OPEN POINTS
frame(585, 280, 826, 375, 'Open points on this sheet')
text('- Dock: contacts and an off-board charger assumed until the dock is designed; C3 follows the dock.\n'
     '- F1 main fuse, Q1/Q2 OR-ing FETs, ESC current: after the power budget and stand tests.\n'
     '- Chassis, wheel mount, motor torque for curbs: separate discussion.\n'
     '- Heater powers (pack size, lock), battery heater thresholds: to be checked on the stand.\n'
     '- CC reset by AR (watchdog): mechanism TBD.\n'
     '- BeagleY-AI header pin assignment (device tree overlay).\n'
     '- Camera cable length vs CSI FFC limit (else GMSL/FPD-Link or USB camera).\n'
     '- Pixhawk 6C Mini connector pinout and AUX relay/encoder functions: verify on the hardware.\n'
     '- Voice vs buzzer; lighting legal requirements (later).\n'
     '- Optional keypad (KPD) on the bay bus: not drawn.', 590, 294)
# ============================================================== write
hdr = ('(kicad_sch (version 20250114) (generator "eeschema") (generator_version "9.0") (uuid %s) (paper "User" 841 430) '
       '(title_block (title "Rover platform - vehicle electronics (without locker modules)") (date "2026-12-12") (rev "B") '
       '(company "Rover platform") (comment 1 "Rev B: decisions from the 2026-12-12 review. Values marked TBD are not calculated.") '
       '(comment 2 "Source of truth: docs/components.md"))' % ROOT)
out = [hdr, '(lib_symbols ' + ' '.join(lib_symbols.values()) + ')']
out += items
out.append('(sheet_instances (path "/" (page "1")))')
out.append(')')
open(sys.argv[1], 'w', encoding='utf-8').write('\n'.join(out))
single = [k for k, v in used_labels.items() if v < 2]
print('single-use labels:', single)
