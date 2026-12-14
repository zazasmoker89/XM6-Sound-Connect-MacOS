using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace XM6Connect;

/// RFCOMM connection to the headphones' control service. Events are raised on the UI thread.
sealed class BluetoothTransport : IDisposable
{
    static readonly Guid ServiceV2 = new("956C7B26-D49A-4BA8-B03F-B17D393CB6E2"); // XM5, XM6, ...
    static readonly Guid ServiceV1 = new("96CC203E-5068-46AD-B32D-E316F5E069BA"); // XM3, XM4

    readonly SynchronizationContext ui = SynchronizationContext.Current ?? new SynchronizationContext();
    readonly SemaphoreSlim writeLock = new(1, 1);
    StreamSocket? socket;
    DataWriter? writer;

    public event Action<byte[]>? Data;
    public event Action<string?>? Closed;

    public record Device(string Id, string Name) { public override string ToString() => Name; }

    /// Paired Sony headphones, WH-1000XM6 first.
    public static async Task<List<Device>> PairedDevicesAsync()
    {
        var infos = await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromPairingState(true));
        string[] prefixes = { "WH-", "WF-", "WI-", "LinkBuds", "ULT WEAR", "INZONE" };
        return infos
            .Where(i => prefixes.Any(p => i.Name.Contains(p, StringComparison.OrdinalIgnoreCase)))
            .OrderByDescending(i => i.Name.Contains("XM6"))
            .Select(i => new Device(i.Id, i.Name))
            .ToList();
    }

    public static async Task<bool> IsConnectedAsync(string id)
    {
        using var device = await BluetoothDevice.FromIdAsync(id);
        return device?.ConnectionStatus == BluetoothConnectionStatus.Connected;
    }

    public async Task OpenAsync(string id)
    {
        using var device = await BluetoothDevice.FromIdAsync(id) ?? throw new InvalidOperationException("Device not found.");
        RfcommDeviceService? service = null;
        foreach (var uuid in new[] { ServiceV2, ServiceV1 })
        {
            var result = await device.GetRfcommServicesForIdAsync(RfcommServiceId.FromUuid(uuid), BluetoothCacheMode.Uncached);
            if (result.Services.Count > 0) { service = result.Services[0]; break; }
        }
        if (service == null) throw new InvalidOperationException("The headphones' control service wasn't found. Are they connected to this PC?");

        socket = new StreamSocket();
        await socket.ConnectAsync(service.ConnectionHostName, service.ConnectionServiceName);
        writer = new DataWriter(socket.OutputStream);
        _ = Task.Run(() => ReadLoop(socket.InputStream));
    }

    async Task ReadLoop(IInputStream input)
    {
        string? error = null;
        try
        {
            using var reader = new DataReader(input) { InputStreamOptions = InputStreamOptions.Partial };
            while (true)
            {
                uint n = await reader.LoadAsync(1024);
                if (n == 0) break;
                var bytes = new byte[n];
                reader.ReadBytes(bytes);
                ui.Post(_ => Data?.Invoke(bytes), null);
            }
        }
        catch (Exception e) { error = e.Message; }
        if (socket != null) ui.Post(_ => Closed?.Invoke(error), null);
    }

    public async void Write(byte[] bytes)
    {
        if (writer == null) return;
        await writeLock.WaitAsync();
        try
        {
            writer.WriteBytes(bytes);
            await writer.StoreAsync();
        }
        catch (Exception e) { ui.Post(_ => Closed?.Invoke(e.Message), null); }
        finally { writeLock.Release(); }
    }

    public void Dispose()
    {
        var s = socket;
        socket = null; // no Closed event for a close we asked for
        writer = null;
        s?.Dispose();
    }
}
