using System.Buffers.Binary;
using System.Text;

namespace PanteleimonSim.ExternalControl;

public enum Command : ushort
{
    CheckVersion = 0,
    RunFor = 1,
    GetTime = 2,
    GetMachine = 3,
    Adc = 4,
    GpioPort = 5,
    SystemBus = 6,
    TimeElapsedCallback = 7,
    Spi = 8,
    CanBus = 9,
    CustomCommand = 10,
    Emulation = 11,
}

public enum MessageType : byte
{
    Request = 0,
    EventRequest = 1,
    Success = 2,
    InvalidCommand = 3,
    Error = 4,
}

public readonly record struct Payload(Command Command, MessageType Type, byte[] Data)
{
    public const int HeaderSize = 3;

    public bool IsResponse => Type is MessageType.Success or MessageType.InvalidCommand or MessageType.Error;
}

public readonly record struct Message(ushort Id, Payload Payload)
{
    public const int HeaderSize = 6;
    public const ushort ClientInitiatedMask = 0x8000;

    public bool IsClientInitiated => (Id & ClientInitiatedMask) != 0;
}

public sealed class RenodeProtocolException(string message) : Exception(message);

public static class Wire
{
    public const uint ProtocolVersion = 0;

    public static byte[] Encode(Message message)
    {
        var payload = message.Payload;
        var bytes = new byte[Message.HeaderSize + Payload.HeaderSize + payload.Data.Length];
        BinaryPrimitives.WriteUInt16LittleEndian(bytes.AsSpan(0), message.Id);
        BinaryPrimitives.WriteInt32LittleEndian(bytes.AsSpan(2), Payload.HeaderSize + payload.Data.Length);
        BinaryPrimitives.WriteUInt16LittleEndian(bytes.AsSpan(6), (ushort)payload.Command);
        bytes[8] = (byte)payload.Type;
        payload.Data.CopyTo(bytes, Message.HeaderSize + Payload.HeaderSize);
        return bytes;
    }

    public static Message? Read(Stream stream)
    {
        Span<byte> header = stackalloc byte[Message.HeaderSize];
        if (!ReadExactly(stream, header))
        {
            return null;
        }

        var id = BinaryPrimitives.ReadUInt16LittleEndian(header);
        var size = BinaryPrimitives.ReadInt32LittleEndian(header[2..]);
        if (size < Payload.HeaderSize)
        {
            throw new RenodeProtocolException($"Invalid payload size {size} in message 0x{id:X4}");
        }

        var body = new byte[size];
        if (!ReadExactly(stream, body))
        {
            return null;
        }

        var command = (Command)BinaryPrimitives.ReadUInt16LittleEndian(body);
        var type = (MessageType)body[2];
        return new Message(id, new Payload(command, type, body[Payload.HeaderSize..]));
    }

    public static byte[] Concat(params ReadOnlySpan<byte[]> parts)
    {
        var result = new byte[parts.ToArray().Sum(part => part.Length)];
        var offset = 0;
        foreach (var part in parts)
        {
            part.CopyTo(result, offset);
            offset += part.Length;
        }
        return result;
    }

    public static byte[] Int32(int value)
    {
        var bytes = new byte[sizeof(int)];
        BinaryPrimitives.WriteInt32LittleEndian(bytes, value);
        return bytes;
    }

    public static byte[] UInt32(uint value)
    {
        var bytes = new byte[sizeof(uint)];
        BinaryPrimitives.WriteUInt32LittleEndian(bytes, value);
        return bytes;
    }

    public static byte[] UInt64(ulong value)
    {
        var bytes = new byte[sizeof(ulong)];
        BinaryPrimitives.WriteUInt64LittleEndian(bytes, value);
        return bytes;
    }

    public static byte[] String(string value)
    {
        var text = Encoding.UTF8.GetBytes(value);
        return Concat(Int32(text.Length), text);
    }

    public static int ReadInt32(ReadOnlySpan<byte> data, int offset = 0)
        => BinaryPrimitives.ReadInt32LittleEndian(data[offset..]);

    public static uint ReadUInt32(ReadOnlySpan<byte> data, int offset = 0)
        => BinaryPrimitives.ReadUInt32LittleEndian(data[offset..]);

    public static ulong ReadUInt64(ReadOnlySpan<byte> data, int offset = 0)
        => BinaryPrimitives.ReadUInt64LittleEndian(data[offset..]);

    private static bool ReadExactly(Stream stream, Span<byte> buffer)
    {
        var total = 0;
        while (total < buffer.Length)
        {
            var read = stream.Read(buffer[total..]);
            if (read == 0)
            {
                return false;
            }
            total += read;
        }
        return true;
    }
}
