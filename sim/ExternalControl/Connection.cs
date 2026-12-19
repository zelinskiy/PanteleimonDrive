using System.Net.Sockets;

namespace PanteleimonSim.ExternalControl;

public sealed class RenodeConnection : IDisposable
{
    public RenodeConnection(string host, int port, Func<Payload, Payload> eventHandler)
    {
        this.eventHandler = eventHandler;
        tcp = new TcpClient { NoDelay = true };
        tcp.Connect(host, port);
        stream = tcp.GetStream();

        readerThread = new Thread(ReadLoop) { Name = "RenodeReader", IsBackground = true };
        dispatcherThread = new Thread(DispatchLoop) { Name = "RenodeEvents", IsBackground = true };
        readerThread.Start();
        dispatcherThread.Start();
    }

    public Payload Request(Payload request)
    {
        return Thread.CurrentThread == dispatcherThread ? SendNested(request) : SendRoot(request);
    }

    public void Dispose()
    {
        Fail(new ObjectDisposedException(nameof(RenodeConnection)));
        tcp.Dispose();
        events.CompleteAdding();
    }

    private Payload SendRoot(Payload request)
    {
        lock (rootLock)
        {
            rootCounter = (ushort)((rootCounter + 1) & ~Message.ClientInitiatedMask);
            return Exchange(new Message((ushort)(Message.ClientInitiatedMask | rootCounter), request));
        }
    }

    private Payload SendNested(Payload request)
    {
        ushort id;
        lock (pendingLock)
        {
            nestedCounter = (ushort)((nestedCounter + 1) & ~Message.ClientInitiatedMask);
            id = nestedCounter;
        }
        return Exchange(new Message(id, request));
    }

    private Payload Exchange(Message message)
    {
        var completion = new TaskCompletionSource<Payload>(TaskCreationOptions.RunContinuationsAsynchronously);
        lock (pendingLock)
        {
            if (failure is not null)
            {
                throw new IOException("Connection to Renode is closed", failure);
            }
            pending[message.Id] = completion;
        }

        Send(message);
        return completion.Task.GetAwaiter().GetResult();
    }

    private void Send(Message message)
    {
        var bytes = Wire.Encode(message);
        lock (writeLock)
        {
            stream.Write(bytes);
        }
    }

    private void ReadLoop()
    {
        try
        {
            while (true)
            {
                var message = Wire.Read(stream);
                if (message is null)
                {
                    Fail(new IOException("Renode closed the connection"));
                    return;
                }
                Route(message.Value);
            }
        }
        catch (Exception exception)
        {
            Fail(exception);
        }
    }

    private void Route(Message message)
    {
        if (!message.Payload.IsResponse)
        {
            events.Add(message);
            return;
        }

        TaskCompletionSource<Payload>? completion;
        lock (pendingLock)
        {
            pending.Remove(message.Id, out completion);
        }
        completion?.TrySetResult(message.Payload);
    }

    private void DispatchLoop()
    {
        foreach (var message in events.GetConsumingEnumerable())
        {
            Payload response;
            try
            {
                response = eventHandler(message.Payload);
            }
            catch (Exception exception)
            {
                response = new Payload(message.Payload.Command, MessageType.Error, System.Text.Encoding.UTF8.GetBytes(exception.Message));
            }

            try
            {
                Send(new Message(message.Id, response));
            }
            catch (Exception exception)
            {
                Fail(exception);
                return;
            }
        }
    }

    private void Fail(Exception exception)
    {
        List<TaskCompletionSource<Payload>> waiting;
        lock (pendingLock)
        {
            failure ??= exception;
            waiting = pending.Values.ToList();
            pending.Clear();
        }
        foreach (var completion in waiting)
        {
            completion.TrySetException(new IOException("Connection to Renode failed", exception));
        }
    }

    private readonly TcpClient tcp;
    private readonly NetworkStream stream;
    private readonly Thread readerThread;
    private readonly Thread dispatcherThread;
    private readonly Func<Payload, Payload> eventHandler;
    private readonly System.Collections.Concurrent.BlockingCollection<Message> events = new();
    private readonly Dictionary<ushort, TaskCompletionSource<Payload>> pending = new();
    private readonly object pendingLock = new();
    private readonly object writeLock = new();
    private readonly object rootLock = new();
    private ushort rootCounter;
    private ushort nestedCounter;
    private Exception? failure;
}
