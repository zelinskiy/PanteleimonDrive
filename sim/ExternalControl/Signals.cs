namespace PanteleimonSim.ExternalControl;

public enum SignalDirection
{
    FirmwareOutput,
    FirmwareInput,
    AnalogInput,
}

public readonly record struct Signal(string Net, string Peripheral, int Pin, SignalDirection Direction, bool ActiveHigh);

public static class Signals
{
    public const string MachineName = "locker";
    public const string AdcName = "adc1";
    public const string SystemBusName = "sysbus";
    public const string CanBusName = "external_client_bus";

    public const uint OpenLockerCanId = 0x100;
    public const byte OpenLockerCommand = 1;

    public static readonly Signal LockEn = new("LOCK_EN", "gpioPortB", 0, SignalDirection.FirmwareOutput, true);
    public static readonly Signal MotorEn = new("MOTOR_EN", "gpioPortB", 1, SignalDirection.FirmwareOutput, true);
    public static readonly Signal PeltEn = new("PELT_EN", "gpioPortA", 8, SignalDirection.FirmwareOutput, true);
    public static readonly Signal LedR = new("LED_R", "gpioPortB", 6, SignalDirection.FirmwareOutput, true);
    public static readonly Signal LedG = new("LED_G", "gpioPortB", 7, SignalDirection.FirmwareOutput, true);
    public static readonly Signal LedB = new("LED_B", "gpioPortB", 8, SignalDirection.FirmwareOutput, true);
    public static readonly Signal Latch = new("LATCH", "gpioPortB", 5, SignalDirection.FirmwareInput, false);

    public static readonly Signal NtcAir = new("NTC_AIR", AdcName, 0, SignalDirection.AnalogInput, true);
    public static readonly Signal NtcCold = new("NTC_COLD", AdcName, 1, SignalDirection.AnalogInput, true);
    public static readonly Signal NtcHot = new("NTC_HOT", AdcName, 2, SignalDirection.AnalogInput, true);

    public static readonly Signal[] Outputs = [LockEn, MotorEn, PeltEn, LedR, LedG, LedB];
    public static readonly Signal[] NtcChannels = [NtcAir, NtcCold, NtcHot];
}
