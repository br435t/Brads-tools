# Always-on-top HUD, bottom-right of the screen:
#   - command toast: the last Talon command (e.g. "copy that"), shown for a moment after each one.
#     Talon's command_toast plugin sends it over UDP to 127.0.0.1:$toastPort.
#   - cheat sheet of Talon AI commands (right-click -> Cheat sheet to hide/show)
#   - AI pill: whether Talon AI Tools is waiting on the model, and whether Ollama is running
#     (when Ollama is off, click the pill to start it)
#   - CAPS / NUM: Caps Lock and Num Lock state; click to toggle
#   - MIC: whether the default microphone is muted (in Windows, or by the HyperX headset's mute button); click to toggle Windows mute
#   - Talon icon (right of MIC): sun = awake, moon = asleep; click to toggle
#     (talks to the same command_toast plugin, on the same UDP socket); when Talon isn't running, click to start it
#   - play/pause button (right of the Talon icon): pauses everything playing media (browser tabs, Spotify, ...),
#     click again to resume what it paused; orange pause icon while something is playing, gray play icon otherwise
# Drag to move, right-click -> Exit to close.

# Only one HUD at a time: close any copy that's already running. Two overlapping always-on-top
# windows keep pushing each other to the front, which looks like flickering.
$self = $PSCommandPath.ToLowerInvariant()
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.ToLowerInvariant().Contains("-file `"$self`"") } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;

public static class NativeKeys {
    [DllImport("user32.dll")]
    public static extern short GetKeyState(int nVirtKey);
    public static bool CapsOn() { return (GetKeyState(0x14) & 1) != 0; }
    public static bool NumOn()  { return (GetKeyState(0x90) & 1) != 0; }

    [DllImport("user32.dll")]
    static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    // Press and release a key (used to flip Caps Lock / Num Lock from the HUD).
    public static void Tap(byte vk) {
        uint ext = vk == 0x90 ? 1u : 0u; // Num Lock is an extended key
        keybd_event(vk, 0x45, ext, UIntPtr.Zero);
        keybd_event(vk, 0x45, ext | 2u, UIntPtr.Zero); // KEYEVENTF_KEYUP
    }

    [DllImport("user32.dll")]
    static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    // Re-assert HWND_TOPMOST without moving, resizing or activating the window.
    public static void KeepOnTop(IntPtr hWnd) {
        SetWindowPos(hWnd, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010); // NOSIZE | NOMOVE | NOACTIVATE
    }
}

// --- Default microphone state via Core Audio (WASAPI) ---
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator { int EnumAudioEndpoints(); int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ep); }
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
    int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    int OpenPropertyStore(int access, out IPropertyStore store);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
}
[Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore { int GetCount(out int n); int GetAt(int i, out PropertyKey key); int GetValue(ref PropertyKey key, out PropVariant value); }
[StructLayout(LayoutKind.Sequential)] struct PropertyKey { public Guid fmtid; public int pid; }
[StructLayout(LayoutKind.Explicit)] struct PropVariant { [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr ptr; }
[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume {
    int v1(); int v2(); int v3(); int v4(); int v5(); int v6(); int v7(); int v8(); int v9(); int v10(); int v11();
    int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, IntPtr eventContext);
    int GetMute(out bool muted);
}
[Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioMeterInformation { int GetPeakValue(out float peak); }
[Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioClient {
    int Initialize(int shareMode, int flags, long bufferDuration, long period, IntPtr format, IntPtr session);
    int c1(); int c2(); int c3(); int c4();
    int GetMixFormat(out IntPtr format);
    int c5();
    int Start();
    int Stop();
}
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator {}

// --- HyperX Cloud Alpha Wireless: mute button state, read from the USB dongle ---
// The dongle's vendor HID interface (usage page 0xFF43) sends 21 BB 23 01 when the headset's
// mute button mutes the mic and 21 BB 23 00 when it unmutes. It only reports changes, so the
// state is unknown until the first press after this starts.
public static class HeadsetMute {
    public const int Unknown = -1, Unmuted = 0, Muted = 1;
    public static volatile int State = Unknown;

    [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid g);
    [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr p);
    [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr p);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, byte[] caps);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr e, IntPtr w, int flags);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
    [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr set, IntPtr d, ref Guid g, int i, ref DeviceInterfaceData did);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr set, ref DeviceInterfaceData did, IntPtr buf, int size, out int req, IntPtr d);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadFile(SafeFileHandle h, byte[] buf, int n, out int read, IntPtr overlapped);
    [StructLayout(LayoutKind.Sequential)] struct DeviceInterfaceData { public int cbSize; public Guid classGuid; public int flags; public IntPtr reserved; }

    public static void Start() {
        var t = new Thread(Run);
        t.IsBackground = true;
        t.Start();
    }

    static void Run() {
        while (true) {
            try {
                int reportLen;
                string path = FindInterface(out reportLen);
                if (path != null) {
                    using (var h = CreateFile(path, 0x80000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) { // GENERIC_READ, share read|write, OPEN_EXISTING
                        if (!h.IsInvalid) {
                            var buf = new byte[reportLen];
                            int n;
                            while (ReadFile(h, buf, buf.Length, out n, IntPtr.Zero)) // blocks until the dongle sends something
                                if (n >= 4 && buf[0] == 0x21 && buf[1] == 0xBB && buf[2] == 0x23)
                                    State = (buf[3] == 1) ? Muted : Unmuted;
                        }
                    }
                }
            } catch {}
            State = Unknown;     // dongle missing or unplugged; look again shortly
            Thread.Sleep(2000);
        }
    }

    // Path of the dongle's vendor HID interface, or null if it isn't plugged in.
    static string FindInterface(out int reportLen) {
        reportLen = 0;
        Guid g; HidD_GetHidGuid(out g);
        IntPtr set = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12); // DIGCF_PRESENT | DIGCF_DEVICEINTERFACE
        try {
            for (int i = 0; ; i++) {
                var did = new DeviceInterfaceData(); did.cbSize = Marshal.SizeOf(did);
                if (!SetupDiEnumDeviceInterfaces(set, IntPtr.Zero, ref g, i, ref did)) return null;
                int req; SetupDiGetDeviceInterfaceDetail(set, ref did, IntPtr.Zero, 0, out req, IntPtr.Zero);
                IntPtr detail = Marshal.AllocHGlobal(req);
                string path = null;
                try {
                    Marshal.WriteInt32(detail, IntPtr.Size == 8 ? 8 : 6);
                    if (SetupDiGetDeviceInterfaceDetail(set, ref did, detail, req, out req, IntPtr.Zero))
                        path = Marshal.PtrToStringUni(new IntPtr(detail.ToInt64() + 4));
                } finally { Marshal.FreeHGlobal(detail); }
                if (path == null || !path.ToLowerInvariant().Contains("vid_03f0&pid_098d")) continue;
                using (var h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) { // no access needed to read caps
                    IntPtr pp;
                    if (h.IsInvalid || !HidD_GetPreparsedData(h, out pp)) continue;
                    var caps = new byte[64]; // HIDP_CAPS
                    HidP_GetCaps(pp, caps);
                    HidD_FreePreparsedData(pp);
                    if (BitConverter.ToUInt16(caps, 2) == 0xFF43) { reportLen = BitConverter.ToUInt16(caps, 4); return path; }
                }
            }
        } finally { SetupDiDestroyDeviceInfoList(set); }
    }
}

public static class MicMonitor {
    public const int Live = 0, MutedInWindows = 1, NoSignal = 2, NoMic = 3, MutedOnHeadset = 4, HeadsetUnknown = 5;
    static IMMDeviceEnumerator enumerator;
    static string deviceId;
    static bool isHyperX;   // default mic is the HyperX headset, whose mute button HeadsetMute reports
    static IAudioClient client;
    static IAudioMeterInformation meter;
    static IAudioEndpointVolume volume;
    static int polls, zeroPolls;

    // Call every 100 ms. A headset's own mute button doesn't set the Windows mute flag. For the
    // HyperX we get the button state from the dongle (HeadsetMute). For any other mic, a peak of
    // exactly 0 for a full second counts as muted: a live mic's noise floor keeps it a little above 0.
    public static int Poll() {
        try {
            if (enumerator == null) enumerator = (IMMDeviceEnumerator)new MMDeviceEnumerator();
            // Follow the default recording device: re-check it about once a second.
            if (polls++ % 10 == 0 || meter == null) {
                IMMDevice dev; string id = null;
                if (enumerator.GetDefaultAudioEndpoint(1, 0, out dev) == 0 && dev != null) dev.GetId(out id);
                if (id != deviceId) { Close(); deviceId = id; if (dev != null) Open(dev); }
            }
            if (meter == null) return NoMic;
            bool muted;
            if (volume != null && volume.GetMute(out muted) == 0 && muted) return MutedInWindows;
            if (isHyperX) {
                int hs = HeadsetMute.State;
                if (hs == HeadsetMute.Muted)   return MutedOnHeadset;
                if (hs == HeadsetMute.Unmuted) return Live;
                return HeadsetUnknown;
            }
            float peak;
            if (meter.GetPeakValue(out peak) != 0) { Close(); deviceId = null; return NoMic; } // unplugged
            zeroPolls = (peak == 0) ? zeroPolls + 1 : 0;
            return zeroPolls >= 10 ? NoSignal : Live;
        } catch {
            Close(); deviceId = null; return NoMic;
        }
    }

    // Flip the Windows mute on the default recording device (not the headset's own mute button).
    public static void ToggleMute() {
        try {
            bool muted;
            if (volume != null && volume.GetMute(out muted) == 0) volume.SetMute(!muted, IntPtr.Zero);
        } catch {}
    }

    static void Open(IMMDevice dev) {
        object o; Guid g;
        isHyperX = FriendlyName(dev).IndexOf("HyperX Cloud Alpha Wireless", StringComparison.OrdinalIgnoreCase) >= 0;
        g = typeof(IAudioEndpointVolume).GUID;
        if (dev.Activate(ref g, 1, IntPtr.Zero, out o) == 0) volume = (IAudioEndpointVolume)o;
        // The level meter only moves while some app is recording, so keep a capture stream of our
        // own open (we never read from it; that's harmless in shared mode).
        g = typeof(IAudioClient).GUID;
        if (dev.Activate(ref g, 1, IntPtr.Zero, out o) == 0) {
            client = (IAudioClient)o;
            IntPtr fmt;
            if (client.GetMixFormat(out fmt) == 0) {
                if (client.Initialize(0, 0, 10000000, 0, fmt, IntPtr.Zero) == 0) client.Start();
                Marshal.FreeCoTaskMem(fmt);
            }
        }
        g = typeof(IAudioMeterInformation).GUID;
        if (dev.Activate(ref g, 1, IntPtr.Zero, out o) == 0) meter = (IAudioMeterInformation)o;
        zeroPolls = 0;
    }

    static string FriendlyName(IMMDevice dev) {
        try {
            IPropertyStore store;
            if (dev.OpenPropertyStore(0, out store) != 0) return "";
            var key = new PropertyKey { fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 }; // PKEY_Device_FriendlyName
            PropVariant v;
            string name = (store.GetValue(ref key, out v) == 0 && v.vt == 31) ? Marshal.PtrToStringUni(v.ptr) : ""; // VT_LPWSTR
            Marshal.ReleaseComObject(store);
            return name ?? "";
        } catch { return ""; }
    }

    static void Close() {
        try { if (client != null) client.Stop(); } catch {}
        foreach (object o in new object[] { client, meter, volume })
            if (o != null) try { Marshal.ReleaseComObject(o); } catch {}
        client = null; meter = null; volume = null;
    }
}

// Never takes focus and stays out of Alt-Tab.
public class NoActivateForm : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x08000000 | 0x80; // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
            return cp;
        }
    }
}
'@

$grayColor   = [System.Drawing.Color]::FromArgb(70, 70, 70)
$orangeColor = [System.Drawing.Color]::FromArgb(220, 60, 20)
$greenColor  = [System.Drawing.Color]::FromArgb(30, 140, 60)
$redColor    = [System.Drawing.Color]::FromArgb(170, 30, 30)
$font        = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)

$sheetText = @'
 COMMON COMMANDS  (select text first)
 model fix grammar      review pop-up
 model fix grammar formally
 model accept / reject  after pop-up
 model summarize
 model explain
 model make softer / stronger
 model format bullets
 model answer           answer request
 model <prompt> below   or: above, clip
 model <prompt> clip    clipboard input
 model help             full list
 --------------------------------------
 model all caps         uppercase
 model lower case       lowercase
 model sentence case    Like this.
'@.TrimEnd()

$form = New-Object NoActivateForm
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.BackColor       = [System.Drawing.Color]::Black   # shows as thin gaps between the badges

function New-Badge {
    $l = New-Object System.Windows.Forms.Label
    $l.TextAlign = 'MiddleCenter'
    $l.ForeColor = [System.Drawing.Color]::White
    $l.Font      = $font
    $form.Controls.Add($l)
    return $l
}

# Cheat sheet of Talon AI commands (top; right-click to hide/show)
$sheet = New-Object System.Windows.Forms.Label
$sheet.Font      = New-Object System.Drawing.Font('Consolas', 9)
$sheet.ForeColor = [System.Drawing.Color]::FromArgb(230, 230, 230)
$sheet.BackColor = [System.Drawing.Color]::FromArgb(35, 35, 35)
$sheet.Padding   = New-Object System.Windows.Forms.Padding(4, 6, 6, 6)
$sheet.Text      = $sheetText
$sheet.AutoSize  = $true
$sheetSize       = $sheet.PreferredSize
$sheet.AutoSize  = $false
$form.Controls.Add($sheet)

# Command toast (top row, only while a toast is showing)
$toastLabel = New-Badge
$toastLabel.TextAlign    = 'MiddleLeft'
$toastLabel.AutoEllipsis = $true
$toastLabel.Padding      = New-Object System.Windows.Forms.Padding(8, 0, 8, 0)
$toastLabel.BackColor    = [System.Drawing.Color]::FromArgb(35, 35, 35)
$toastLabel.Visible      = $false

$aiLabel   = New-Badge   # AI status pill (middle row, full width)
$capsLabel = New-Badge   # bottom row: CAPS | NUM | MIC | Talon icon
$numLabel  = New-Badge
$micLabel  = New-Badge
$talonLabel = New-Badge  # Talon awake/asleep icon (click to toggle)
$talonLabel.Font = New-Object System.Drawing.Font('Segoe Fluent Icons', 14)
$talonTip = New-Object System.Windows.Forms.ToolTip
$pauseLabel = New-Badge  # pause all media / resume it (click)
$pauseLabel.Font = $talonLabel.Font
$pauseLabel.Cursor = [System.Windows.Forms.Cursors]::Hand

# Layout: [toast] / [cheat sheet] / [AI pill] / [CAPS | NUM | MIC | Talon | Pause], 4px gaps.
# As narrow as possible: each badge is as wide as its longest text; MIC takes any extra width.
$badgeH = 36; $gap = 4; $iconW = 30
function Get-TextWidth([string[]]$texts) { ($texts | ForEach-Object { [System.Windows.Forms.TextRenderer]::MeasureText($_, $font).Width } | Measure-Object -Maximum).Maximum + 4 }
$capsW  = Get-TextWidth 'CAPS ON', 'CAPS off'
$numW   = Get-TextWidth 'NUM ON', 'NUM off'
$micW   = Get-TextWidth 'MIC live', 'MIC MUTED', 'MIC SILENT', 'NO MIC', 'MIC ?'
$width  = [Math]::Max([Math]::Max($sheetSize.Width, $capsW + $numW + $micW + 2 * $iconW + 4 * $gap),
                      (Get-TextWidth 'Ollama OFF - click to start'))
$micW   = $width - $capsW - $numW - 2 * $iconW - 4 * $gap
$script:showSheet = $true
$script:showToast = $false
function Set-Layout {
    $y = 0
    $toastLabel.Visible = $script:showToast
    if ($script:showToast) { $toastLabel.SetBounds(0, 0, $width, $badgeH); $y = $badgeH + $gap }
    $sheet.Visible = $script:showSheet
    if ($script:showSheet) { $sheet.SetBounds(0, $y, $width, $sheetSize.Height); $y += $sheetSize.Height + $gap }
    $aiLabel.SetBounds(0, $y, $width, $badgeH); $y += $badgeH + $gap
    $capsLabel.SetBounds(0, $y, $capsW, $badgeH)
    $numLabel.SetBounds($capsW + $gap, $y, $numW, $badgeH)
    $micLabel.SetBounds($capsW + $numW + 2 * $gap, $y, $micW, $badgeH)
    $talonLabel.SetBounds($width - 2 * $iconW - $gap, $y, $iconW, $badgeH)
    $pauseLabel.SetBounds($width - $iconW, $y, $iconW, $badgeH)
    $h = $y + $badgeH
    $form.SetBounds($form.Left, $form.Bottom - $h, $width, $h)   # grow/shrink upward, keeping the badges where they are
}
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Set-Layout
$form.Location = New-Object System.Drawing.Point(($wa.Right - $form.Width - 20), ($wa.Bottom - $form.Height - 20))

# Right-click menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$toggle = $menu.Items.Add('Cheat sheet')
$toggle.Checked = $true
$toggle.Add_Click({ $toggle.Checked = -not $toggle.Checked; $script:showSheet = $toggle.Checked; Set-Layout })
$exit = $menu.Items.Add('Exit')
$exit.Add_Click({ $form.Close() })
$controls = @($form, $toastLabel, $sheet, $talonLabel, $pauseLabel, $aiLabel, $capsLabel, $numLabel, $micLabel)
foreach ($c in $controls) { $c.ContextMenuStrip = $menu }

# Drag to move
$script:dragStart = $null
$down = { if ($_.Button -eq 'Left') { $script:dragStart = [System.Windows.Forms.Cursor]::Position; $script:formStart = $form.Location } }
$move = {
    if ($script:dragStart -and $_.Button -eq 'Left') {
        $p = [System.Windows.Forms.Cursor]::Position
        $form.Location = New-Object System.Drawing.Point(($script:formStart.X + $p.X - $script:dragStart.X), ($script:formStart.Y + $p.Y - $script:dragStart.Y))
    }
}
$up = {
    # A click (not a drag): on the Talon icon toggles sleep (or starts Talon); on play/pause pauses all media or resumes it; on CAPS / NUM toggles that lock; on MIC toggles Windows mute; on the red "Ollama OFF" pill starts Ollama
    if ($script:dragStart -and $_.Button -eq 'Left') {
        $p = [System.Windows.Forms.Cursor]::Position
        if ([Math]::Abs($p.X - $script:dragStart.X) + [Math]::Abs($p.Y - $script:dragStart.Y) -lt 5) {
            if ($this -eq $talonLabel) { Switch-TalonSleep }
            elseif ($this -eq $pauseLabel) { Switch-Media; Update-Media }
            elseif ($this -eq $capsLabel) { [NativeKeys]::Tap(0x14); Update-Keys }
            elseif ($this -eq $numLabel)  { [NativeKeys]::Tap(0x90); Update-Keys }
            elseif ($this -eq $micLabel)  { [MicMonitor]::ToggleMute(); Update-Mic }
            elseif ($this -eq $aiLabel -and -not $script:ollamaUp -and -not $script:ollamaStarting) { Start-Ollama }
        }
    }
    $script:dragStart = $null
}
foreach ($c in $controls) { $c.Add_MouseDown($down); $c.Add_MouseMove($move); $c.Add_MouseUp($up) }

function Set-Badge($label, [string]$text, $color) {
    if ($label.Text -ne $text)       { $label.Text = $text }
    if ($label.BackColor -ne $color) { $label.BackColor = $color }
}

# --- CAPS / NUM: orange marks the unusual state (Caps Lock on, Num Lock off) ---
function Update-Keys {
    $caps = [NativeKeys]::CapsOn()
    Set-Badge $capsLabel $(if ($caps) { 'CAPS ON' } else { 'CAPS off' }) $(if ($caps) { $orangeColor } else { $grayColor })
    $num = [NativeKeys]::NumOn()
    Set-Badge $numLabel $(if ($num) { 'NUM ON' } else { 'NUM off' }) $(if ($num) { $grayColor } else { $orangeColor })
}

# --- MIC ---
$micStates = @{
    ([MicMonitor]::Live)           = @('MIC live', $grayColor)
    ([MicMonitor]::MutedInWindows) = @('MIC MUTED', $orangeColor)
    ([MicMonitor]::NoSignal)       = @('MIC SILENT', $orangeColor)  # other mics: hardware switch, boom unplugged, etc.
    ([MicMonitor]::NoMic)          = @('NO MIC', $orangeColor)
    ([MicMonitor]::MutedOnHeadset) = @('MIC MUTED', $orangeColor)   # HyperX mute button
    ([MicMonitor]::HeadsetUnknown) = @('MIC ?', $grayColor)         # HyperX state not reported yet: press mute twice
}
[HeadsetMute]::Start()
function Update-Mic {
    $s = $micStates[[MicMonitor]::Poll()]
    Set-Badge $micLabel $s[0] $s[1]
}

# --- AI: Talon AI Tools runs an `llm` process per request; local models need `ollama` running ---
#   gray "AI idle", orange "AI working 3s", green "AI done 4.2s" (for 4 s), red "Ollama OFF" (click to start)
$script:aiStarted  = $null
$script:ollamaStarting = $null   # when the pill was clicked to start Ollama
$script:doneUntil  = [DateTime]::MinValue
$script:doneText   = ''
$script:ollamaUp   = $true

# Start Ollama: the tray app (which runs the server), or failing that `ollama serve` in a hidden window
function Start-Ollama {
    try {
        $app = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama app.exe'
        if (Test-Path $app) { Start-Process $app }
        else {
            $cmd = Get-Command ollama -ErrorAction Stop
            Start-Process $cmd.Source 'serve' -WindowStyle Hidden
        }
        $script:ollamaStarting = [DateTime]::Now
    } catch {
        Set-Badge $aiLabel 'Ollama not found' $redColor
    }
}

function Update-AI([bool]$checkOllama) {
    # While starting, check every call so the pill turns gray as soon as the server is up
    if ($script:ollamaStarting) {
        $checkOllama = $true
        if (([DateTime]::Now - $script:ollamaStarting).TotalSeconds -gt 30) { $script:ollamaStarting = $null }
    }
    if ($checkOllama) { $script:ollamaUp = [bool][System.Diagnostics.Process]::GetProcessesByName('ollama') }
    $busy = [bool][System.Diagnostics.Process]::GetProcessesByName('llm')
    $now  = [DateTime]::Now
    if ($busy) {
        if (-not $script:aiStarted) { $script:aiStarted = $now }
        Set-Badge $aiLabel ('AI working {0}s' -f [int]($now - $script:aiStarted).TotalSeconds) $orangeColor
        return
    }
    if ($script:aiStarted) {
        $script:doneText  = 'AI done {0:N1}s' -f ($now - $script:aiStarted).TotalSeconds
        $script:doneUntil = $now.AddSeconds(4)
        $script:aiStarted = $null
    }
    if ($now -lt $script:doneUntil)  { Set-Badge $aiLabel $script:doneText $greenColor }
    elseif ($script:ollamaUp)        { Set-Badge $aiLabel 'AI idle' $grayColor; $script:ollamaStarting = $null }
    elseif ($script:ollamaStarting)  { Set-Badge $aiLabel 'Starting Ollama...' $orangeColor }
    else                             { Set-Badge $aiLabel 'Ollama OFF - click to start' $redColor }
    $cursor = if (-not $script:ollamaUp -and -not $script:ollamaStarting) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
    if ($aiLabel.Cursor -ne $cursor) { $aiLabel.Cursor = $cursor }
}

# --- Command toast: Talon sends "<ms>\t<text>" to this port after each command (ms 0 = clear) ---
$toastPort = 47311   # must match HUD_ADDR in TalonTools\talon_command_toast\command_toast.py
$script:toastUntil = [DateTime]::MinValue
try {
    $toastSock = New-Object System.Net.Sockets.UdpClient(
        (New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Loopback, $toastPort)))
    # SIO_UDP_CONNRESET off: a reply to a Talon that has since closed shouldn't make Receive throw
    [void]$toastSock.Client.IOControl(-1744830452, [byte[]](0, 0, 0, 0), $null)
} catch { $toastSock = $null }   # port taken: run without toasts
# The same plugin also sends "talon\tawake\t<port>" / "talon\tasleep\t<port>" about once a second;
# we reply "sleep" / "wake" to 127.0.0.1:<port>.
$script:talonEP    = $null
$script:talonState = $null
$script:talonSeen  = [DateTime]::MinValue
function Update-Toast {
    $msg = $null
    while ($toastSock -and $toastSock.Available -gt 0) {
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        try { $m = [System.Text.Encoding]::UTF8.GetString($toastSock.Receive([ref]$ep)) } catch { continue }
        if ($m -like "talon`t*") {
            $null, $script:talonState, $port = $m -split "`t"
            if ($port -as [int]) { $script:talonEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Loopback, [int]$port) }
            $script:talonSeen  = [DateTime]::Now
        } else { $msg = $m }   # keep only the newest toast
    }
    Update-TalonBadge
    if ($msg) {
        $ms, $text = $msg -split "`t", 2
        if (($ms -as [int]) -gt 0 -and $text) {
            $toastLabel.Text = [char]0x25CF + ' ' + $text   # dot + "copy that"
            $script:toastUntil = [DateTime]::Now.AddMilliseconds([int]$ms)
        } else { $script:toastUntil = [DateTime]::MinValue }
    }
    $show = [DateTime]::Now -lt $script:toastUntil
    if ($show -ne $script:showToast) { $script:showToast = $show; Set-Layout }
}

# --- Talon icon (Segoe Fluent Icons): gray sun = awake, orange moon = asleep; click to toggle.
#     Dim X when no heartbeat for 3 s (Talon not running, or the command_toast plugin not deployed).
$sunGlyph  = [string][char]0xE706
$moonGlyph = [string][char]0xE708
$offGlyph  = [string][char]0xE711
$dimText   = [System.Drawing.Color]::FromArgb(150, 150, 150)
$talonExe  = Join-Path $env:ProgramFiles 'Talon\talon.exe'
$script:talonStarting = $null   # when the icon was clicked to start Talon
$script:talonRunning  = $false  # talon.exe process seen (checked every 3 s while disconnected)
function Update-TalonBadge {
    $connected = ([DateTime]::Now - $script:talonSeen).TotalSeconds -lt 3
    if ($connected -or ($script:talonStarting -and ([DateTime]::Now - $script:talonStarting).TotalSeconds -gt 30)) { $script:talonStarting = $null }
    if (-not $connected -and $script:talonStarting) { $g = $offGlyph; $c = $orangeColor; $fg = [System.Drawing.Color]::White; $tip = 'Starting Talon...' }
    elseif (-not $connected -and -not $script:talonRunning) { $g = $offGlyph; $c = $grayColor; $fg = $dimText; $tip = 'Talon not running - click to start' }
    elseif (-not $connected)                 { $g = $offGlyph;  $c = $grayColor;   $fg = $dimText; $tip = 'Talon running, but the command toast plugin is not connected' }
    elseif ($script:talonState -eq 'asleep') { $g = $moonGlyph; $c = $orangeColor; $fg = [System.Drawing.Color]::White; $tip = 'Talon asleep - click to wake' }
    else                                     { $g = $sunGlyph;  $c = $grayColor;   $fg = [System.Drawing.Color]::White; $tip = 'Talon awake - click to sleep' }
    Set-Badge $talonLabel $g $c
    if ($talonLabel.ForeColor -ne $fg) { $talonLabel.ForeColor = $fg }
    if ($talonTip.GetToolTip($talonLabel) -ne $tip) { $talonTip.SetToolTip($talonLabel, $tip) }
    $cursor = if ($connected -or (-not $script:talonRunning -and -not $script:talonStarting)) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
    if ($talonLabel.Cursor -ne $cursor) { $talonLabel.Cursor = $cursor }
}
function Switch-TalonSleep {
    if (-not $script:talonEP -or ([DateTime]::Now - $script:talonSeen).TotalSeconds -ge 3) {
        # Not connected: start Talon if it isn't running at all
        $script:talonRunning = [bool][System.Diagnostics.Process]::GetProcessesByName('talon')
        if (-not $script:talonRunning -and -not $script:talonStarting -and (Test-Path $talonExe)) {
            try { Start-Process $talonExe; $script:talonStarting = [DateTime]::Now } catch {}
        }
        return
    }
    $cmd = if ($script:talonState -eq 'asleep') { 'wake' } else { 'sleep' }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($cmd)
    try { [void]$toastSock.Send($bytes, $bytes.Length, $script:talonEP) } catch {}
}

# --- Play/pause all media: every app with a Windows media session (browser tabs, Spotify, ...) ---
$pauseGlyph = [string][char]0xE769
$playGlyph  = [string][char]0xE768
$script:pausedApps = @()   # apps the last click paused, so the next click resumes just those
$script:mediaMgr = $null
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
    $mgrType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
    $task = $asTask.MakeGenericMethod($mgrType).Invoke($null, @($mgrType::RequestAsync()))
    if ($task.Wait(3000)) { $script:mediaMgr = $task.Result }
} catch {}
function Get-MediaSessions { if ($script:mediaMgr) { try { $script:mediaMgr.GetSessions() } catch {} } }
function Test-Playing($s) { try { $s.GetPlaybackInfo().PlaybackStatus -eq 'Playing' } catch { $false } }
# Something playing: pause it all and remember what. Nothing playing: resume what we paused,
# or if that's gone, the session Windows considers current (the one the media keys would hit).
function Switch-Media {
    $sessions = @(Get-MediaSessions)
    $playing  = @($sessions | Where-Object { Test-Playing $_ })
    if ($playing) {
        $script:pausedApps = @($playing | ForEach-Object { $_.SourceAppUserModelId })
        foreach ($s in $playing) { try { [void]$s.TryPauseAsync() } catch {} }
        return
    }
    $resume = @($sessions | Where-Object { $script:pausedApps -contains $_.SourceAppUserModelId })
    if (-not $resume) { try { $cur = $script:mediaMgr.GetCurrentSession(); if ($cur) { $resume = @($cur) } } catch {} }
    foreach ($s in $resume) { try { [void]$s.TryPlayAsync() } catch {} }
    $script:pausedApps = @()
}
function Update-Media {
    $playing = $false
    foreach ($s in Get-MediaSessions) { if (Test-Playing $s) { $playing = $true } }
    Set-Badge $pauseLabel $(if ($playing) { $pauseGlyph } else { $playGlyph }) $(if ($playing) { $orangeColor } else { $grayColor })
    $tip = if (-not $script:mediaMgr) { 'Media controls unavailable' } elseif ($playing) { 'Pause all media' } else { 'Play' }
    if ($talonTip.GetToolTip($pauseLabel) -ne $tip) { $talonTip.SetToolTip($pauseLabel, $tip) }
}

# One 100 ms timer: toast, keys and mic every tick, AI processes and media every 300 ms, Ollama and Talon process every 3 s
$script:tick = 0
$update = {
    Update-Toast
    Update-Keys
    Update-Mic
    if ($script:tick % 3 -eq 0) { Update-AI ($script:tick % 30 -eq 0); Update-Media }
    if ($script:tick % 30 -eq 0) { $script:talonRunning = [bool][System.Diagnostics.Process]::GetProcessesByName('talon') }
    $script:tick++
}
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 100
$timer.Add_Tick($update)
$timer.Start()
& $update

# Other topmost windows (taskbar, Start menu, other overlays) can cover us; push back on top periodically.
$topTimer = New-Object System.Windows.Forms.Timer
$topTimer.Interval = 500
$topTimer.Add_Tick({ if (-not $menu.Visible) { [NativeKeys]::KeepOnTop($form.Handle) } })
$topTimer.Start()

[System.Windows.Forms.Application]::Run($form)
[Environment]::Exit(0)   # don't wait on the headset reader thread
