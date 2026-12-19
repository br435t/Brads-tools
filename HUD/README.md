# HUD

A small always-on-top overlay in the bottom-right corner of the screen. It never takes keyboard focus. From top to bottom it shows:

1. **Command toast**: the last Talon command, such as `● copy that`, for about 1.5 seconds after you say it. The row appears only while there's a toast, and the HUD grows upward to make room. Talon's [command toast plugin](../TalonTools/README.md#command-toast) sends it over UDP on `127.0.0.1:47311`.
1. **Cheat sheet** of common Talon AI commands. Right-click -> Cheat sheet to hide or show it. The list is `$sheetText` in `HUD.ps1`.
2. **AI pill**, the status of [Talon AI Tools](../TalonTools/docs/Talon%20AI%20Tools%20-%20Local%20Setup.md). It watches for the `llm` and `ollama` processes, so Talon needs no changes.
3. **CAPS | NUM | MIC** badges, then a small **Talon icon** and a **play/pause button**. Click the Talon icon to put Talon to sleep or wake it, the same as saying "go to sleep" / "wake up"; if Talon isn't running, the click starts it (`C:\Program Files\Talon\talon.exe`). Hover for a tooltip. Sleep/wake needs the [command toast plugin](../TalonTools/README.md#command-toast), which reports the state and takes the click back over the same UDP socket. The play/pause button pauses every app that's playing media through Windows' media controls (browser tabs, Spotify, and so on); click it again to resume what it paused. If nothing was paused from the HUD, it plays whatever the keyboard's media keys would.

| Badge | Meaning |
|---|---|
| gray sun icon | Talon is awake and listening for commands |
| orange moon icon | Talon is asleep |
| dim X icon | no word from Talon for 3 seconds: Talon isn't running (click to start it), or the command toast plugin isn't deployed |
| orange X icon | you clicked to start Talon; gives up after 30 s |
| orange pause icon | something is playing; click to pause everything |
| gray play icon | nothing is playing; click to resume |
| gray `AI idle` | nothing running |
| orange `AI working 3s` | an `llm` request is in flight |
| green `AI done 4.2s` | a request just finished (shown for 4 seconds) |
| red `Ollama OFF - click to start` | the Ollama server isn't running, so local models will fail. Click it to start Ollama |
| orange `Starting Ollama...` | you clicked to start it; turns gray once the server is up (gives up after 30 s) |
| `CAPS ON` / `CAPS off` | orange when Caps Lock is on; click to toggle Caps Lock |
| `NUM ON` / `NUM off` | orange when Num Lock is off; click to toggle Num Lock |
| gray `MIC live` | sound is coming through the default recording device |
| orange `MIC MUTED` | muted in Windows, or by the HyperX headset's mute button |
| gray `MIC ?` | the mic is the HyperX headset, and it hasn't reported its mute state yet (see below) |
| orange `MIC SILENT` | another mic that isn't muted in Windows but has sent pure digital silence for over a second, such as one muted by its own hardware switch |
| orange `NO MIC` | no recording device found |

Click CAPS or NUM to toggle that lock. Click MIC to mute or unmute the mic in Windows. A click can't undo the HyperX headset's own mute button: press the button on the headset for that.

**HyperX Cloud Alpha Wireless:** the headset's mute button doesn't change Windows' mute setting, but the USB dongle reports every press. The HUD listens for those reports, so the badge changes the moment you press the button. The dongle only reports *changes*, so after the HUD starts it shows **MIC ?** until you press mute. Press it twice to get back to where you were.

To read the level of other mics, the HUD keeps a recording stream open on the mic, so Windows shows the "microphone in use" icon while it runs.

- Start: double-click `Start-HUD.bat`
- Move: drag it
- Quit: right-click -> Exit
- Autostart: `HUD.lnk` in `shell:startup` (`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup`). It targets `cmd.exe /c "<path to Start-HUD.bat>"`, minimized, so it breaks if this folder moves. Delete the shortcut to turn autostart off.

Requires only Windows PowerShell 5.1 (built in).
