# Renode External Control client (C#)

Client for the Renode External Control protocol. Target version: Renode 1.17.1 (protocol version 0, commands 0-11),
written from its server sources (`src/Renode/Network/ExternalControl`). The console demo plays the world around the locker firmware:
it connects, sets the three NTC voltages (ADC `SetValue`, microvolts), runs the emulation in 1 ms steps, reads the
firmware's ADC results (`ntc_raw`) over the system bus, sends the "open locker" CAN frame and prints the `LOCK_EN` pulse.

## Run

Start Renode first (see `firmware/locker/README.md`), then:

```
dotnet run --project sim/RenodeExternalControl/Demo -- 127.0.0.1 3344 firmware/locker/build/locker.map
```

Arguments: host (default `127.0.0.1`), port (default `3344`), linker map used to find the address of `ntc_raw`
(default `firmware/locker/build/locker.map`, relative to the current directory). Exit code 0 when a `LOCK_EN` pulse was seen.
Expected output (virtual time):

```
Connected to 127.0.0.1:3344, machine 'locker'
NTC_AIR: set 1650000 uV, firmware read 2048 (expected 2048)
NTC_COLD: set 825000 uV, firmware read 1024 (expected 1024)
NTC_HOT: set 2475000 uV, firmware read 3071 (expected 3071)
Sending CAN id 0x100 data [1] (open locker) at 450000000 ns
LOCK_EN high at 450943630 ns
LOCK_EN low at 950881130 ns
locker opened (LOCK_EN pulse 499.9 ms)
```

## Files

| File | Purpose |
|---|---|
| `Client/Protocol.cs` | envelope, payload, command ids, little-endian helpers |
| `Client/Connection.cs` | TCP, reader thread, event dispatcher thread, request/response matching, nested requests |
| `Client/RenodeClient.cs` | API: machine, GPIO port, ADC, CAN bus, `RunFor`, `GetTime`, emulation control, time callback |
| `Demo/Signals.cs` | net table (net, Renode peripheral, pin, direction) and the "open locker" message constants |
| `Demo/Program.cs` | console demo |
| `Client/RenodeExternalControl.Client.csproj` | library project, NuGet package `RenodeExternalControl.Client` 0.1.0 (local feed `nuget-local/`, built with `dotnet pack -c Release -o <feed>`; not published) |
| `PackageCheck/` | smoke test: consumes the package from `nuget-local/` and reads the emulation time |
| `RenodeExternalControl.slnx` | solution: Client, Demo, PackageCheck |
| `Demo/RenodeExternalControl.Demo.csproj` | smallest console project (exception to the "no extra C# project" rule, approved by the project owner) |

## Notes

- Protocol: little-endian, envelope `{uint16 id, int32 size}`, payload `{uint16 command, uint8 type}`, version 0.
  Ids with bit `0x8000` are client-initiated; requests made from inside an event callback use ids without the bit
  (nested requests), as the official C client does.
- Verified against Renode 1.17.1: version check, `GetMachine`, instance registration, `RunFor`, `GetTime`, GPIO
  `RegisterEvent` and `GetState`, CAN `SendFrame` and `RegisterCallbacks`, `Emulation SetQuantum` and `Pause`,
  `TimeElapsedCallback` (one tick per quantum).
- `SetState` (GPIO input) was called but its effect on the firmware is not checked. Nested requests from a callback are
  implemented but untested.
- Not implemented: `SystemBus` writes and callbacks, `SPI`, `CustomCommand` (in 1.17.1 it only registers a callback for Monitor commands sent
  by Renode to the client). The `CPU` and `Machine` commands do not exist in 1.17.1.
- Monitor commands from the client: `RunScript(path)` (Emulation op 3) executes a `.resc` file on the Renode host.
- ADC: `Adc.SetMicrovolts` works only with ADC models that implement `IADC`: the locker platform uses
  `firmware/common/sim/STM32F1_ADC.cs`, not the stock `STM32_ADC`.
- System bus: only `Read` is implemented (`SystemBus.Read`, `ReadWords`), verified on `ntc_raw`.
