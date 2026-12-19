# Copies Swiftpoint X1 Control Panel settings between the app and this repo.
#   .\Sync-SwiftpointSettings.ps1          # app -> repo (back up current settings)
#   .\Sync-SwiftpointSettings.ps1 -Restore # repo -> app (close the Control Panel first)
param([switch]$Restore)

$app  = Join-Path $env:LOCALAPPDATA 'Swiftpoint X1 Control Panel'
$repo = $PSScriptRoot
$files = 'autosave.spcf', 'settings.ini'

if ($Restore) {
    if (Get-Process -Name '*Swiftpoint*' -ErrorAction SilentlyContinue) {
        Write-Warning 'Close the Swiftpoint X1 Control Panel first, or it will overwrite the restored files.'
        exit 1
    }
    New-Item -ItemType Directory -Force $app | Out-Null
    foreach ($f in $files) { Copy-Item (Join-Path $repo $f) $app -Force }
    Write-Host "Restored settings to $app"
} else {
    foreach ($f in $files) { Copy-Item (Join-Path $app $f) $repo -Force }
    Write-Host "Copied settings from $app"
}
