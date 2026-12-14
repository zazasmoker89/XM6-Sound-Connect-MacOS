namespace XM6Connect;

/// The window behind the tray icon. Closing it hides it; quit from the tray menu.
sealed class MainForm : Form
{
    readonly NotifyIcon tray = new() { Icon = SystemIcons.Application, Text = "XM6 Connect", Visible = true };
    readonly ComboBox deviceBox = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 220 };
    readonly Label status = new() { AutoSize = true, Text = "Looking for headphones…" };
    readonly Button connectButton = new() { Text = "Connect", AutoSize = true };
    readonly RadioButton ncButton = new() { Text = "Noise Cancelling", AutoSize = true };
    readonly RadioButton ambientButton = new() { Text = "Ambient", AutoSize = true };
    readonly RadioButton offButton = new() { Text = "Off", AutoSize = true };
    readonly TrackBar ambientLevel = new() { Minimum = 1, Maximum = 20, Width = 300, TickFrequency = 1, AccessibleName = "Ambient level" };
    readonly CheckBox focusOnVoice = new() { Text = "Focus on Voice", AutoSize = true };
    readonly ComboBox presetBox = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 160, AccessibleName = "Equalizer preset" };
    readonly FlowLayoutPanel bandsPanel = new() { AutoSize = true, WrapContents = false };
    readonly Button flatButton = new() { Text = "Reset to Flat", AutoSize = true };
    readonly GroupBox noiseGroup = new() { Text = "Noise Control", AutoSize = true, Dock = DockStyle.Top };
    readonly GroupBox eqGroup = new() { Text = "Equalizer", AutoSize = true, Dock = DockStyle.Top };
    readonly System.Windows.Forms.Timer tickTimer = new() { Interval = 250 };
    readonly System.Windows.Forms.Timer slowTimer = new() { Interval = 15000 };

    BluetoothTransport? transport;
    Session? session;
    bool connecting, rendering, quitting;
    string bandsKey = "";
    readonly List<TrackBar> bandSliders = new();

    public MainForm()
    {
        Text = "XM6 Connect";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        Padding = new Padding(10);

        var top = Row(deviceBox, connectButton);
        var noise = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, Dock = DockStyle.Fill };
        noise.Controls.AddRange(new Control[] { Row(ncButton, ambientButton, offButton), ambientLevel, focusOnVoice });
        noiseGroup.Controls.Add(noise);
        var eq = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, Dock = DockStyle.Fill };
        eq.Controls.AddRange(new Control[] { Row(presetBox, flatButton), bandsPanel });
        eqGroup.Controls.Add(eq);
        var root = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, Dock = DockStyle.Fill };
        root.Controls.AddRange(new Control[] { top, status, noiseGroup, eqGroup });
        Controls.Add(root);

        tray.ContextMenuStrip = new ContextMenuStrip();
        tray.ContextMenuStrip.Items.Add("Open", null, (_, _) => ShowWindow());
        tray.ContextMenuStrip.Items.Add("Quit", null, (_, _) => { quitting = true; Close(); });
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) ShowWindow(); };

        connectButton.Click += (_, _) => _ = ConnectAsync();
        deviceBox.SelectionChangeCommitted += (_, _) => { Disconnect(); _ = ConnectAsync(); };
        ncButton.CheckedChanged += (_, _) => { if (ncButton.Checked) SetMode(NoiseMode.NoiseCancelling); };
        ambientButton.CheckedChanged += (_, _) => { if (ambientButton.Checked) SetMode(NoiseMode.Ambient); };
        offButton.CheckedChanged += (_, _) => { if (offButton.Checked) SetMode(NoiseMode.Off); };
        ambientLevel.ValueChanged += (_, _) => ChangeAmbient(a => a with { Level = ambientLevel.Value });
        focusOnVoice.CheckedChanged += (_, _) => ChangeAmbient(a => a with { FocusOnVoice = focusOnVoice.Checked });
        presetBox.SelectionChangeCommitted += (_, _) =>
        {
            if (presetBox.SelectedItem is PresetItem p) session?.SetPreset(p.Id);
            Render();
        };
        flatButton.Click += (_, _) =>
        {
            if (session?.State.Equalizer is { } e) session.SetBands(e with { ClearBass = 0, Bands = new int[e.Bands.Length] });
            Render();
        };

        tickTimer.Tick += (_, _) => session?.Tick(DateTime.Now);
        slowTimer.Tick += async (_, _) =>
        {
            if (session != null) session.RefreshBattery();
            else await ConnectAsync(onlyIfConnected: true); // connect when the headphones come back
        };
        tickTimer.Start();
        slowTimer.Start();

        Load += async (_, _) => { await LoadDevicesAsync(); await ConnectAsync(); };
        Render();
    }

    static FlowLayoutPanel Row(params Control[] controls)
    {
        var row = new FlowLayoutPanel { AutoSize = true, WrapContents = false };
        row.Controls.AddRange(controls);
        return row;
    }

    void ShowWindow()
    {
        Show();
        WindowState = FormWindowState.Normal;
        Activate();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (!quitting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
        Disconnect();
        tray.Visible = false;
        base.OnFormClosing(e);
    }

    async Task LoadDevicesAsync()
    {
        try
        {
            var devices = await BluetoothTransport.PairedDevicesAsync();
            deviceBox.Items.Clear();
            deviceBox.Items.AddRange(devices.ToArray());
            var saved = Properties.Default.DeviceId;
            deviceBox.SelectedItem = devices.FirstOrDefault(d => d.Id == saved) ?? devices.FirstOrDefault();
            if (devices.Count == 0) status.Text = "No paired Sony headphones. Pair them in Settings › Bluetooth & devices.";
        }
        catch (Exception e) { status.Text = e.Message; }
    }

    async Task ConnectAsync(bool onlyIfConnected = false)
    {
        if (connecting || session != null) return;
        if (deviceBox.SelectedItem is not BluetoothTransport.Device device)
        {
            await LoadDevicesAsync();
            if (deviceBox.SelectedItem is not BluetoothTransport.Device d) return;
            device = d;
        }
        connecting = true;
        try
        {
            if (!await BluetoothTransport.IsConnectedAsync(device.Id))
            {
                status.Text = "Headphones aren't connected to this PC.";
                return;
            }
            if (onlyIfConnected) await Task.Delay(1500); // let the audio profiles settle
            status.Text = "Connecting…";
            Properties.Default.DeviceId = device.Id;
            var t = new BluetoothTransport();
            var s = new Session(t.Write);
            t.Data += bytes => s.Receive(bytes);
            t.Closed += error => { Disconnect(); status.Text = error ?? "Disconnected"; };
            s.Updated += Render;
            await t.OpenAsync(device.Id);
            transport = t;
            session = s;
            s.Start();
        }
        catch (Exception e) { status.Text = e.Message; }
        finally { connecting = false; Render(); }
    }

    void Disconnect()
    {
        transport?.Dispose();
        transport = null;
        session = null;
        Render();
    }

    void SetMode(NoiseMode mode) => ChangeAmbient(a => a with { Mode = mode });

    void ChangeAmbient(Func<AmbientSound, AmbientSound> change)
    {
        if (rendering || session?.State.Ambient is not { } a) return;
        session.SetAmbient(change(a));
        Render();
    }

    record PresetItem(byte Id) { public override string ToString() => Equalizer.PresetName(Id); }

    void Render()
    {
        rendering = true;
        var s = session?.State;
        if (s?.ProtocolVersion != null)
        {
            var battery = s.BatteryLevel is int b ? $"Battery {b}%{(s.BatteryCharging ? " (charging)" : "")}" : "";
            status.Text = string.Join("  ·  ", new[] { battery, s.Codec ?? "", s.Firmware is { } f ? $"Firmware {f}" : "" }.Where(x => x != ""));
            tray.Text = s.BatteryLevel is int lvl ? $"{deviceBox.Text} – {lvl}%" : deviceBox.Text;
        }
        connectButton.Visible = session == null;

        var a = s?.Ambient;
        noiseGroup.Enabled = a != null;
        if (a != null)
        {
            ncButton.Checked = a.Mode == NoiseMode.NoiseCancelling;
            ambientButton.Checked = a.Mode == NoiseMode.Ambient;
            offButton.Checked = a.Mode == NoiseMode.Off;
            ambientLevel.Value = a.Level;
            focusOnVoice.Checked = a.FocusOnVoice;
        }
        ambientLevel.Visible = focusOnVoice.Visible = a?.Mode == NoiseMode.Ambient;

        var eq = s?.Equalizer;
        eqGroup.Enabled = eq != null;
        if (eq != null)
        {
            var presets = eq.Presets.Contains(eq.Preset) ? eq.Presets : eq.Presets.Prepend(eq.Preset).ToArray();
            if (presetBox.Items.Count != presets.Length) { presetBox.Items.Clear(); presetBox.Items.AddRange(presets.Select(p => (object)new PresetItem(p)).ToArray()); }
            presetBox.SelectedItem = new PresetItem(eq.Preset);
            BuildBands(eq);
            var values = eq.TenBand ? eq.Bands : eq.Bands.Prepend(eq.ClearBass).ToArray();
            for (int i = 0; i < bandSliders.Count && i < values.Length; i++)
                bandSliders[i].Value = Math.Clamp(values[i], -eq.Range, eq.Range);
        }
        rendering = false;
    }

    /// Creates one vertical slider per band (plus Clear Bass on older models).
    void BuildBands(Equalizer eq)
    {
        var labels = eq.TenBand ? eq.BandLabels : eq.BandLabels.Prepend("Clear Bass").ToArray();
        var key = string.Join(",", labels);
        if (key == bandsKey) return;
        bandsKey = key;
        bandsPanel.Controls.Clear();
        bandSliders.Clear();
        foreach (var label in labels)
        {
            var slider = new TrackBar
            {
                Orientation = Orientation.Vertical, Minimum = -eq.Range, Maximum = eq.Range,
                Height = 120, TickFrequency = 1, AccessibleName = $"{label} Hz",
            };
            slider.ValueChanged += (_, _) => BandChanged();
            bandSliders.Add(slider);
            var column = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false };
            column.Controls.Add(slider);
            column.Controls.Add(new Label { Text = label, AutoSize = true });
            bandsPanel.Controls.Add(column);
        }
    }

    void BandChanged()
    {
        if (rendering || session?.State.Equalizer is not { } eq) return;
        var values = bandSliders.Select(b => b.Value).ToArray();
        session.SetBands(eq.TenBand
            ? eq with { Bands = values }
            : eq with { ClearBass = values[0], Bands = values.Skip(1).ToArray() });
        Render();
    }
}

/// Remembers the chosen device between runs.
static class Properties
{
    public static class Default
    {
        static readonly string file = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "XM6Connect", "device.txt");

        public static string? DeviceId
        {
            get => File.Exists(file) ? File.ReadAllText(file) : null;
            set
            {
                Directory.CreateDirectory(Path.GetDirectoryName(file)!);
                File.WriteAllText(file, value ?? "");
            }
        }
    }
}
