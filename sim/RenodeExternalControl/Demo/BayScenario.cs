using RenodeExternalControl;

public static class BayScenario
{
    private const string MachineName = "bay";
    private const uint HatchCommandCanId = 0x110;
    private const byte CommandClose = 0;
    private const byte CommandOpen = 1;
    private const ulong StepNs = 1_000_000;
    private const int BootSteps = 50;
    private const int MaxSteps = 1500;
    private const int MotorRunSteps = 300;

    private static readonly Signal LatchCmd = new("HAT_LOCK_CMD", "gpioPortB", 0, SignalDirection.FirmwareOutput, true);
    private static readonly Signal Motor = new("HAT_SERVO", "gpioPortA", 8, SignalDirection.FirmwareOutput, true);
    private static readonly Signal ReedClosed = new("HAT_CLOSED_IN", "gpioPortB", 5, SignalDirection.FirmwareInput, false);

    public static int Run(string host, int port)
    {
        using var client = RenodeClient.Connect(host, port);
        var machine = client.GetMachine(MachineName);
        var can = machine.GetCanBus("external_client_bus");

        ulong? latchRiseNs = null;
        ulong? latchFallNs = null;
        ulong? motorRiseNs = null;
        ulong? motorFallNs = null;
        var sync = new object();

        machine.GetGpioPort(LatchCmd.Peripheral).OnStateChanged(LatchCmd.Pin, change =>
        {
            lock (sync) { if (change.State) latchRiseNs = change.TimestampNs; else latchFallNs = change.TimestampNs; }
        });
        machine.GetGpioPort(Motor.Peripheral).OnStateChanged(Motor.Pin, change =>
        {
            lock (sync) { if (change.State) motorRiseNs = change.TimestampNs; else motorFallNs = change.TimestampNs; }
        });
        var reedPort = machine.GetGpioPort(ReedClosed.Peripheral);

        reedPort.SetState(ReedClosed.Pin, state: true);
        RunSteps(client, BootSteps, () => false);

        can.SendFrame(id: HatchCommandCanId, data: [CommandOpen]);
        RunSteps(client, MaxSteps, () => { lock (sync) return latchFallNs is not null; });

        can.SendFrame(id: HatchCommandCanId, data: [CommandClose]);
        RunSteps(client, MotorRunSteps, () => false);
        bool motorOnBeforeReed;
        lock (sync) motorOnBeforeReed = motorRiseNs is not null && motorFallNs is null;

        reedPort.SetState(ReedClosed.Pin, state: false);
        RunSteps(client, MaxSteps, () => { lock (sync) return motorFallNs is not null; });

        lock (sync)
        {
            var latchOk = latchRiseNs is { } rise && latchFallNs is { } fall && fall - rise >= 499_000_000;
            var motorOk = motorOnBeforeReed && motorFallNs is not null;
            Console.WriteLine($"latch pulse: {(latchOk ? $"{(latchFallNs!.Value - latchRiseNs!.Value) / 1_000_000.0:F1} ms" : "FAIL")}");
            Console.WriteLine($"close motor: {(motorOk ? $"ran {(motorFallNs!.Value - motorRiseNs!.Value) / 1_000_000.0:F1} ms, stopped by reed" : "FAIL")}");
            return latchOk && motorOk ? 0 : 1;
        }
    }

    private static void RunSteps(RenodeClient client, int steps, Func<bool> done)
    {
        for (var step = 0; step < steps && !done(); step++)
        {
            client.RunFor(StepNs);
        }
    }
}
