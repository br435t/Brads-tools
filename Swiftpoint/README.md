# Swiftpoint

Backup of my Swiftpoint X1 Control Panel mouse settings.

- `autosave.spcf` - button mappings and profiles (includes the `NX` profile for `ugraf.exe`)
- `settings.ini` - Control Panel app preferences

The app keeps both in `%LOCALAPPDATA%\Swiftpoint X1 Control Panel`.

## Update the backup

```powershell
.\Sync-SwiftpointSettings.ps1
```

## Restore on a new machine

Install the Swiftpoint X1 Control Panel and close it, then run:

```powershell
.\Sync-SwiftpointSettings.ps1 -Restore
```

Open the Control Panel again. You can also load `autosave.spcf` by hand from the Control Panel's import option.
