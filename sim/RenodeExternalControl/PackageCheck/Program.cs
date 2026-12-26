using RenodeExternalControl;
using var client = RenodeClient.Connect("127.0.0.1", 3344);
Console.WriteLine($"time {client.GetTime()} ns");
