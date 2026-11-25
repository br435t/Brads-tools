# Always-on-top floating overlay that shows whether Caps Lock and Num Lock are on.
# Drag to move, right-click -> Exit to close.

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class NativeKeys {
    [DllImport("user32.dll")]
    public static extern short GetKeyState(int nVirtKey);
    public static bool CapsOn() { return (GetKeyState(0x14) & 1) != 0; }
    public static bool NumOn()  { return (GetKeyState(0x90) & 1) != 0; }

    [DllImport("user32.dll")]
    static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    // Re-assert HWND_TOPMOST without moving, resizing or activating the window.
    public static void KeepOnTop(IntPtr hWnd) {
        SetWindowPos(hWnd, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010); // NOSIZE | NOMOVE | NOACTIVATE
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

$onColor  = [System.Drawing.Color]::FromArgb(220, 60, 20)
$offColor = [System.Drawing.Color]::FromArgb(70, 70, 70)
$font     = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)

$form = New-Object NoActivateForm
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.BackColor       = [System.Drawing.Color]::Black
$form.Size            = New-Object System.Drawing.Size(224, 36)
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object System.Drawing.Point(($wa.Right - $form.Width - 20), ($wa.Bottom - $form.Height - 20))

function New-StatusLabel([int]$x) {
    $l = New-Object System.Windows.Forms.Label
    $l.Location  = New-Object System.Drawing.Point($x, 0)
    $l.Size      = New-Object System.Drawing.Size(110, 36)
    $l.TextAlign = 'MiddleCenter'
    $l.ForeColor = [System.Drawing.Color]::White
    $l.Font      = $font
    $form.Controls.Add($l)
    return $l
}
$capsLabel = New-StatusLabel 0
$numLabel  = New-StatusLabel 114

# Right-click menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$exit = $menu.Items.Add('Exit')
$exit.Add_Click({ $form.Close() })
$form.ContextMenuStrip = $menu
foreach ($l in @($capsLabel, $numLabel)) { $l.ContextMenuStrip = $menu }

# Drag to move
$script:dragStart = $null
$down = { if ($_.Button -eq 'Left') { $script:dragStart = [System.Windows.Forms.Cursor]::Position; $script:formStart = $form.Location } }
$move = {
    if ($script:dragStart -and $_.Button -eq 'Left') {
        $p = [System.Windows.Forms.Cursor]::Position
        $form.Location = New-Object System.Drawing.Point(($script:formStart.X + $p.X - $script:dragStart.X), ($script:formStart.Y + $p.Y - $script:dragStart.Y))
    }
}
$up = { $script:dragStart = $null }
foreach ($c in @($form, $capsLabel, $numLabel)) { $c.Add_MouseDown($down); $c.Add_MouseMove($move); $c.Add_MouseUp($up) }

# $alertWhen: the state that gets the orange highlight (Caps Lock: on, Num Lock: off).
function Set-Status($label, [bool]$on, [string]$name, [bool]$alertWhen) {
    if ($on) { $label.Text = "$name ON" } else { $label.Text = "$name off" }
    if ($on -eq $alertWhen) { $label.BackColor = $onColor } else { $label.BackColor = $offColor }
}

# Poll state; only repaint on change
$script:lastCaps = $null
$script:lastNum  = $null
$update = {
    $caps = [NativeKeys]::CapsOn()
    if ($caps -ne $script:lastCaps) { $script:lastCaps = $caps; Set-Status $capsLabel $caps 'CAPS' $true }
    $num = [NativeKeys]::NumOn()
    if ($num -ne $script:lastNum)   { $script:lastNum  = $num;  Set-Status $numLabel  $num  'NUM' $false }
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
