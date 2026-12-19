using RenodeExternalControl;

const ulong StepNs = 1_000_000;
const int BootSteps = 50;
const int MaxOpenSteps = 1500;
const int NtcSettleSteps = 400;
const decimal ReferenceMicrovolts = 3_300_000m;
const int AdcFullScale = 4095;

var host = args.Length > 0 ? args[0] : "127.0.0.1";
var port = args.Length > 1 ? int.Parse(args[1]) : 3344;
var mapPath = args.Length > 2 ? args[2] : Path.Combine("firmware", "locker", "build", "locker.map");

if (args.Length > 3 && args[3] == "bay")
{
    return BayScenario.Run(host, port);
}

using var client = RenodeClient.Connect(host, port);
var machine = client.GetMachine(Signals.MachineName);

var gpioPorts = new Dictionary<string, GpioPort>();
GpioPort Port(string name) => gpioPorts.TryGetValue(name, out var port) ? port : gpioPorts[name] = machine.GetGpioPort(name);

ulong? lockRiseNs = null;
ulong? lockFallNs = null;
var consoleLock = new object();

foreach (var signal in Signals.Outputs)
{
    var captured = signal;
    Port(captured.Peripheral).OnStateChanged(captured.Pin, change =>
    {
        lock (consoleLock)
        {
            Console.WriteLine($"{captured.Net} {(change.State ? "high" : "low")} at {change.TimestampNs} ns");
            if (captured.Net == Signals.LockEn.Net)
            {
                if (change.State == captured.ActiveHigh)
                {
                    lockRiseNs = change.TimestampNs;
                }
                else
                {
                    lockFallNs = change.TimestampNs;
                }
            }
        }
    });
}

Port(Signals.Latch.Peripheral).SetState(Signals.Latch.Pin, state: false);

uint[] ntcMicrovolts = [1_650_000, 825_000, 2_475_000];
var adc = machine.GetAdc(Signals.AdcName);
for (var index = 0; index < Signals.NtcChannels.Length; index++)
{
    adc.SetMicrovolts(Signals.NtcChannels[index].Pin, ntcMicrovolts[index]);
}

var can = machine.GetCanBus(Signals.CanBusName);

Console.WriteLine($"Connected to {host}:{port}, machine '{Signals.MachineName}'");

for (var step = 0; step < BootSteps; step++)
{
    client.RunFor(StepNs);
}

client.RunFor(NtcSettleSteps * StepNs);
var ntcRawAddress = FindSymbolAddress(mapPath, "ntc_raw");
var raw = machine.GetSystemBus(Signals.SystemBusName).ReadWords(ntcRawAddress, count: (uint)Signals.NtcChannels.Length);
var ntcReadingsMatch = true;
for (var index = 0; index < Signals.NtcChannels.Length; index++)
{
    var expected = (int)Math.Round(ntcMicrovolts[index] / ReferenceMicrovolts * AdcFullScale, MidpointRounding.AwayFromZero);
    Console.WriteLine($"{Signals.NtcChannels[index].Net}: set {ntcMicrovolts[index]} uV, firmware read {raw[index]} (expected {expected})");
    ntcReadingsMatch &= raw[index] == expected;
}

Console.WriteLine($"Sending CAN id 0x{Signals.OpenLockerCanId:X3} data [{Signals.OpenLockerCommand}] (open locker) at {client.GetTime()} ns");
can.SendFrame(id: Signals.OpenLockerCanId, data: [Signals.OpenLockerCommand]);

for (var step = 0; step < MaxOpenSteps && lockFallNs is null; step++)
{
    client.RunFor(StepNs);
}

lock (consoleLock)
{
    if (!ntcReadingsMatch)
    {
        Console.WriteLine("NTC readings do not match the voltages set");
        return 1;
    }
    if (lockRiseNs is { } rise && lockFallNs is { } fall)
    {
        Console.WriteLine($"locker opened (LOCK_EN pulse {(fall - rise) / 1_000_000.0:F1} ms)");
        return 0;
    }
}

Console.WriteLine("locker did not open: no LOCK_EN pulse observed");
return 1;

static ulong FindSymbolAddress(string mapPath, string symbol)
{
    var pattern = new System.Text.RegularExpressions.Regex($@"^\s+0x([0-9a-fA-F]+)\s+{symbol}\s*$");
    foreach (var line in File.ReadLines(mapPath))
    {
        var match = pattern.Match(line);
        if (match.Success)
        {
            return Convert.ToUInt64(match.Groups[1].Value, 16);
        }
    }
    throw new InvalidOperationException($"Symbol '{symbol}' not found in {mapPath}");
}
