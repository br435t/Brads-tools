# Always-on-top floating pill that shows when Talon AI Tools is waiting on the model.
# Detects the `llm` process that talon-ai-tools launches per request, so no Talon changes are needed.
#   grey   "AI idle"        - nothing running
#   orange "AI working 3s"  - an llm request is in flight
#   green  "AI done 4.2s"   - request just finished (shown for a few seconds)
#   red    "Ollama OFF"     - Ollama server isn't running (local models will fail)
# A cheat sheet of common voice commands sits above the pill (right-click to hide/show it).
# Drag to move, right-click -> Exit to close.

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class TopMostHelper {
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

$idleColor = [System.Drawing.Color]::FromArgb(70, 70, 70)
$busyColor = [System.Drawing.Color]::FromArgb(220, 60, 20)
$doneColor = [System.Drawing.Color]::FromArgb(30, 140, 60)
$downColor = [System.Drawing.Color]::FromArgb(170, 30, 30)
$font      = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)

$form = New-Object NoActivateForm
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.BackColor       = $idleColor
$pillHeight = 36
$sheetText = @'
 COMMON COMMANDS  (select text first)
 model fix grammar        review pop-up
 model fix grammar formally
 model accept / reject    after the pop-up
 model summarize
 model explain
 model make softer / stronger
 model format bullets
 model answer             answer the request
 model <prompt> below     or: above, to clip
 model <prompt> clip      use clipboard as input
 model help               full list
 ----------------------------------------------
 model all caps           uppercase
 model lower case         lowercase
 model sentence case      Like this. And this.
'@.TrimEnd()

# Pill (status) along the bottom
$label = New-Object System.Windows.Forms.Label
$label.Dock      = 'Bottom'
$label.Height    = $pillHeight
$label.TextAlign = 'MiddleCenter'
$label.ForeColor = [System.Drawing.Color]::White
$label.Font      = $font
$form.Controls.Add($label)

# Cheat sheet fills the space above the pill; its colour never changes with status
$sheet = New-Object System.Windows.Forms.Label
$sheet.Font      = New-Object System.Drawing.Font('Consolas', 9)
$sheet.ForeColor = [System.Drawing.Color]::FromArgb(230, 230, 230)
$sheet.BackColor = [System.Drawing.Color]::FromArgb(35, 35, 35)
$sheet.Padding   = New-Object System.Windows.Forms.Padding(4, 6, 6, 6)
$sheet.Text      = $sheetText
$sheet.AutoSize  = $true
$sheetSize       = $sheet.PreferredSize
$sheet.AutoSize  = $false
$sheet.Dock      = 'Fill'
$form.Controls.Add($sheet)
$sheet.BringToFront()   # Fill must be docked after Bottom

$form.Size = New-Object System.Drawing.Size([Math]::Max(150, $sheetSize.Width), ($sheetSize.Height + $pillHeight))
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object System.Drawing.Point(($wa.Right - $form.Width - 20), ($wa.Bottom - $form.Height - 66))

# Show/hide the cheat sheet, keeping the pill where it is
function Set-SheetVisible([bool]$show) {
    $bottom = $form.Bottom
    $sheet.Visible = $show
    $form.Height   = if ($show) { $sheetSize.Height + $pillHeight } else { $pillHeight }
    $form.Top      = $bottom - $form.Height
}

# Right-click menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$toggle = $menu.Items.Add('Cheat sheet')
$toggle.Checked = $true
$toggle.Add_Click({ $toggle.Checked = -not $toggle.Checked; Set-SheetVisible $toggle.Checked })
$exit = $menu.Items.Add('Exit')
$exit.Add_Click({ $form.Close() })
$form.ContextMenuStrip  = $menu
$label.ContextMenuStrip = $menu
$sheet.ContextMenuStrip = $menu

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
foreach ($c in @($form, $label, $sheet)) { $c.Add_MouseDown($down); $c.Add_MouseMove($move); $c.Add_MouseUp($up) }

function Set-Pill([string]$text, $color) {
    if ($label.Text -ne $text) { $label.Text = $text }
    if ($form.BackColor -ne $color) { $form.BackColor = $color }
}

$script:started   = $null   # when the current request began
$script:doneUntil = [DateTime]::MinValue
$script:doneText  = ''
$script:tick      = 0
$script:ollamaUp  = $true

$update = {
    $script:tick++
    # Check Ollama about once every 3 seconds (12 ticks at 250ms)
    if ($script:tick % 12 -eq 1) {
        $script:ollamaUp = [bool][System.Diagnostics.Process]::GetProcessesByName('ollama')
    }

    $busy = [bool][System.Diagnostics.Process]::GetProcessesByName('llm')
    $now  = [DateTime]::Now

    if ($busy) {
        if (-not $script:started) { $script:started = $now }
        $secs = [int]($now - $script:started).TotalSeconds
        Set-Pill "AI working ${secs}s" $busyColor
    }
    else {
        if ($script:started) {
            $script:doneText  = 'AI done {0:N1}s' -f ($now - $script:started).TotalSeconds
            $script:doneUntil = $now.AddSeconds(4)
            $script:started   = $null
        }
        if ($now -lt $script:doneUntil)  { Set-Pill $script:doneText $doneColor }
        elseif (-not $script:ollamaUp)   { Set-Pill 'Ollama OFF' $downColor }
        else                             { Set-Pill 'AI idle' $idleColor }
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 250
$timer.Add_Tick($update)
$timer.Start()
& $update

# Other topmost windows (taskbar, Start menu, other overlays) can cover us; push back on top periodically.
$topTimer = New-Object System.Windows.Forms.Timer
$topTimer.Interval = 500
$topTimer.Add_Tick({ if (-not $menu.Visible) { [TopMostHelper]::KeepOnTop($form.Handle) } })
$topTimer.Start()

[System.Windows.Forms.Application]::Run($form)
