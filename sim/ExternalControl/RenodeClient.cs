using System.Text;

namespace PanteleimonSim.ExternalControl;

public readonly record struct GpioEvent(ulong TimestampNs, bool State);

public readonly record struct CanFrame(uint Id, byte[] Data, ulong TimestampNs);

public sealed class RenodeCommandException(Command command, string message)
    : Exception($"{command} failed: {message}");

public sealed class RenodeClient : IDisposable
{
    public static RenodeClient Connect(string host, int port)
    {
        var client = new RenodeClient(host, port);
        client.CheckVersion();
        return client;
    }

    public Machine GetMachine(string name)
    {
        var response = Call(Command.GetMachine, Wire.String(name));
        return new Machine(this, Wire.ReadInt32(response));
    }

    public void RunFor(ulong nanoseconds)
    {
        Call(Command.RunFor, Wire.UInt64(nanoseconds));
    }

    public void RunFor(TimeSpan duration)
    {
        RunFor((ulong)(duration.Ticks * 100));
    }

    public ulong GetTime()
    {
        return Wire.ReadUInt64(Call(Command.GetTime, []));
    }

    public void StartEmulation() => Call(Command.Emulation, [EmulationStart]);

    public void PauseEmulation() => Call(Command.Emulation, [EmulationPause]);

    public string RunScript(string path) =>
        Encoding.UTF8.GetString(Call(Command.Emulation, Wire.Concat([EmulationRunScript], Encoding.UTF8.GetBytes(path))));

    public void SetQuantum(ulong nanoseconds)
    {
        Call(Command.Emulation, Wire.Concat([EmulationSetQuantum], Wire.UInt64(nanoseconds)));
    }

    public void RegisterTimeElapsed(Action<ulong> callback)
    {
        var descriptor = AddHandler(Command.TimeElapsedCallback, data => callback(Wire.ReadUInt64(data)));
        Call(Command.TimeElapsedCallback, Wire.Int32(descriptor));
    }

    public void Dispose()
    {
        connection.Dispose();
    }

    internal byte[] Call(Command command, byte[] data)
    {
        var response = connection.Request(new Payload(command, MessageType.Request, data));
        return response.Type switch
        {
            MessageType.Success => response.Data,
            MessageType.InvalidCommand => throw new RenodeCommandException(command, "command is not supported by the server"),
            _ => throw new RenodeCommandException(command, Encoding.UTF8.GetString(response.Data)),
        };
    }

    internal int AddHandler(Command command, Action<byte[]> handler)
    {
        lock (handlers)
        {
            var descriptor = nextDescriptor++;
            handlers[(command, descriptor)] = handler;
            return descriptor;
        }
    }

    private RenodeClient(string host, int port)
    {
        connection = new RenodeConnection(host, port, HandleEvent);
    }

    private void CheckVersion()
    {
        Call(Command.CheckVersion, Wire.UInt32(Wire.ProtocolVersion));
    }

    private Payload HandleEvent(Payload request)
    {
        if (request.Type != MessageType.EventRequest || request.Data.Length < sizeof(int))
        {
            return Failure(request.Command, "unsupported request from the server");
        }

        Action<byte[]>? handler;
        var descriptor = Wire.ReadInt32(request.Data);
        lock (handlers)
        {
            handlers.TryGetValue((request.Command, descriptor), out handler);
        }

        if (handler is null)
        {
            return Failure(request.Command, $"no handler for event descriptor {descriptor}");
        }

        handler(request.Data[sizeof(int)..]);
        return new Payload(request.Command, MessageType.Success, []);
    }

    private static Payload Failure(Command command, string message)
    {
        return new Payload(command, MessageType.Error, Encoding.UTF8.GetBytes(message));
    }

    private const byte EmulationStart = 0;
    private const byte EmulationPause = 1;
    private const byte EmulationSetQuantum = 2;
    private const byte EmulationRunScript = 3;

    private readonly RenodeConnection connection;
    private readonly Dictionary<(Command, int), Action<byte[]>> handlers = new();
    private int nextDescriptor;
}

public sealed class Machine
{
    internal Machine(RenodeClient client, int id)
    {
        this.client = client;
        this.id = id;
    }

    public GpioPort GetGpioPort(string name) => new(client, GetInstance(Command.GpioPort, name));

    public Adc GetAdc(string name) => new(client, GetInstance(Command.Adc, name));

    public CanBus GetCanBus(string name) => new(client, GetInstance(Command.CanBus, name));

    public SystemBus GetSystemBus(string name) => new(client, GetInstance(Command.SystemBus, name));

    private int GetInstance(Command command, string name)
    {
        const int registerNewInstance = -1;
        var response = client.Call(command, Wire.Concat(Wire.Int32(registerNewInstance), Wire.Int32(id), Wire.String(name)));
        return Wire.ReadInt32(response);
    }

    private readonly RenodeClient client;
    private readonly int id;
}

public sealed class GpioPort
{
    internal GpioPort(RenodeClient client, int instance)
    {
        this.client = client;
        this.instance = instance;
    }

    public bool GetState(int pin)
    {
        return client.Call(Command.GpioPort, Operation(OpGetState, pin, [])).Single() != 0;
    }

    public void SetState(int pin, bool state)
    {
        client.Call(Command.GpioPort, Operation(OpSetState, pin, [state ? (byte)1 : (byte)0]));
    }

    public void OnStateChanged(int pin, Action<GpioEvent> callback)
    {
        var descriptor = client.AddHandler(Command.GpioPort, data =>
            callback(new GpioEvent(Wire.ReadUInt64(data), data[sizeof(ulong)] != 0)));
        client.Call(Command.GpioPort, Operation(OpRegisterEvent, pin, Wire.Int32(descriptor)));
    }

    private byte[] Operation(byte operation, int pin, byte[] arguments)
    {
        return Wire.Concat(Wire.Int32(instance), [operation], Wire.Int32(pin), arguments);
    }

    private const byte OpGetState = 0;
    private const byte OpSetState = 1;
    private const byte OpRegisterEvent = 2;

    private readonly RenodeClient client;
    private readonly int instance;
}

public sealed class Adc
{
    internal Adc(RenodeClient client, int instance)
    {
        this.client = client;
        this.instance = instance;
    }

    public int GetChannelCount()
    {
        return Wire.ReadInt32(client.Call(Command.Adc, Wire.Concat(Wire.Int32(instance), [OpGetChannelCount])));
    }

    public uint GetMicrovolts(int channel)
    {
        var request = Wire.Concat(Wire.Int32(instance), [OpGetChannelValue], Wire.Int32(channel));
        return Wire.ReadUInt32(client.Call(Command.Adc, request));
    }

    public void SetMicrovolts(int channel, uint microvolts)
    {
        var request = Wire.Concat(Wire.Int32(instance), [OpSetChannelValue], Wire.Int32(channel), Wire.UInt32(microvolts));
        client.Call(Command.Adc, request);
    }

    private const byte OpGetChannelCount = 0;
    private const byte OpGetChannelValue = 1;
    private const byte OpSetChannelValue = 2;

    private readonly RenodeClient client;
    private readonly int instance;
}

public sealed class SystemBus
{
    internal SystemBus(RenodeClient client, int instance)
    {
        this.client = client;
        this.instance = instance;
    }

    public byte[] Read(ulong address, int widthBytes, uint count)
    {
        var request = Wire.Concat(Wire.Int32(instance), [OpRead, (byte)widthBytes], Wire.UInt64(address), Wire.UInt32(count));
        return client.Call(Command.SystemBus, request);
    }

    public ushort[] ReadWords(ulong address, uint count)
    {
        var bytes = Read(address, widthBytes: sizeof(ushort), count);
        return Enumerable.Range(0, (int)count).Select(index => BitConverter.ToUInt16(bytes, index * sizeof(ushort))).ToArray();
    }

    private const byte OpRead = 0;

    private readonly RenodeClient client;
    private readonly int instance;
}

public sealed class CanBus
{
    internal CanBus(RenodeClient client, int instance)
    {
        this.client = client;
        this.instance = instance;
    }

    public void SendFrame(uint id, byte[] data)
    {
        var request = Wire.Concat(Wire.Int32(instance), [OpSendFrame], Wire.UInt32((uint)data.Length), Wire.UInt32(id), data);
        client.Call(Command.CanBus, request);
    }

    public void OnFrameReceived(Action<CanFrame> callback)
    {
        var descriptor = client.AddHandler(Command.CanBus, data =>
        {
            var length = Wire.ReadInt32(data, sizeof(ulong));
            var id = Wire.ReadUInt32(data, sizeof(ulong) + sizeof(int));
            var payload = data[(sizeof(ulong) + sizeof(int) + sizeof(uint))..][..length];
            callback(new CanFrame(id, payload, Wire.ReadUInt64(data)));
        });
        client.Call(Command.CanBus, Wire.Concat(Wire.Int32(instance), [OpRegisterCallbacks], Wire.Int32(descriptor)));
    }

    private const byte OpSendFrame = 0;
    private const byte OpRegisterCallbacks = 2;

    private readonly RenodeClient client;
    private readonly int instance;
}
