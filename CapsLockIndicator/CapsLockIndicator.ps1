# Always-on-top floating overlay that shows whether Caps Lock is on.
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

$form = New-Object NoActivateForm
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.Size            = New-Object System.Drawing.Size(110, 36)
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object System.Drawing.Point(($wa.Right - $form.Width - 20), ($wa.Bottom - $form.Height - 20))

$label = New-Object System.Windows.Forms.Label
$label.Dock      = 'Fill'
$label.TextAlign = 'MiddleCenter'
$label.ForeColor = [System.Drawing.Color]::White
$label.Font      = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($label)

# Right-click menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$exit = $menu.Items.Add('Exit')
$exit.Add_Click({ $form.Close() })
$form.ContextMenuStrip  = $menu
$label.ContextMenuStrip = $menu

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
foreach ($c in @($form, $label)) { $c.Add_MouseDown($down); $c.Add_MouseMove($move); $c.Add_MouseUp($up) }

# Poll state; only repaint on change
$script:last = $null
$update = {
    $on = [NativeKeys]::CapsOn()
    if ($on -ne $script:last) {
        $script:last = $on
        if ($on) { $label.Text = 'CAPS ON';  $form.BackColor = $onColor }
        else     { $label.Text = 'caps off'; $form.BackColor = $offColor }
        $label.BackColor = $form.BackColor
    }
}
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 100
$timer.Add_Tick($update)
$timer.Start()
& $update

[System.Windows.Forms.Application]::Run($form)
