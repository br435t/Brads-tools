<#
.SYNOPSIS
  Exports one column of each Talon command sheet (.xlsx) into its .talon file.

.DESCRIPTION
  Reads the cached values of the output column (no Excel or modules needed), one
  row per output line, and writes the result next to the workbook.
  The output column is found automatically: it is the one whose row 1 cell is the
  "#### header" line (column N in NX.xlsx, M in EDGE.xlsx, O in the template).
  The target .talon is the folder's existing .talon file if there is exactly one,
  otherwise <workbook name>.talon. Workbooks without the template layout
  (no "#" header cell in row 1) are skipped.

.EXAMPLE
  .\export_talon.ps1                       # every sheet under this folder
  .\export_talon.ps1 -Sheet General\general.xlsx
  .\export_talon.ps1 -Column N             # force a column instead of auto-detecting
  .\export_talon.ps1 -OutDir C:\temp\out   # write elsewhere (dry run)
#>
param(
    [string]$Root = $PSScriptRoot.TrimEnd('\'),
    [string]$Sheet,
    [string]$Column,
    [string]$OutDir
)

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Read-Entry($zip, $name) {
    $e = $zip.GetEntry($name)
    if (-not $e) { return $null }
    $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8)
    try { $sr.ReadToEnd() } finally { $sr.Dispose() }
}

function Get-ColumnLines($xlsx, $col) {
    $zip = [IO.Compression.ZipFile]::OpenRead($xlsx)
    try {
        $strings = @()
        $sst = Read-Entry $zip 'xl/sharedStrings.xml'
        if ($sst) {
            $strings = ([xml]$sst).sst.si | ForEach-Object { $_.InnerText }
        }
        $sheet = [xml](Read-Entry $zip 'xl/worksheets/sheet1.xml')
        $cells = @{}
        foreach ($row in $sheet.worksheet.sheetData.row) {
            foreach ($c in $row.c) {
                if ($c.r -notmatch '^([A-Z]+)(\d+)$') { continue }
                if (-not $col -and $Matches[2] -eq '1') {
                    $t = if ($c['v']) { $c['v'].InnerText } else { '' }
                    if ($c.t -eq 's' -and $t) { $t = $strings[[int]$t] }
                    if ($t -like '#*header*') { $col = $Matches[1] }
                }
                if ($Matches[1] -ne $col) { continue }
                $v = if ($c['v']) { $c['v'].InnerText } else { $null }
                if ($c.t -eq 's' -and $null -ne $v) { $v = $strings[[int]$v] }
                elseif ($c.t -eq 'inlineStr') { $v = $c.is.InnerText }
                if ($null -ne $v) { $cells[[int]$Matches[2]] = [string]$v }
            }
        }
        if ($cells.Count -eq 0) { return $null }
        $max = ($cells.Keys | Measure-Object -Maximum).Maximum
        1..$max | ForEach-Object { if ($cells.ContainsKey($_)) { $cells[$_] -replace "`r?`n", "`r`n" } else { '' } }
    } finally { $zip.Dispose() }
}

if ($Column) { $Column = $Column.ToUpper() }
$files = if ($Sheet) { Get-Item (Join-Path $Root $Sheet) }
         else { Get-ChildItem $Root -Recurse -Filter *.xlsx |
                Where-Object { $_.FullName -notmatch '\\ARCHIVE\\' -and $_.DirectoryName -ne $Root -and $_.Name -notlike '~$*' } }

foreach ($f in $files) {
    $lines = Get-ColumnLines $f.FullName $Column
    if (-not $lines -or $lines[0] -notlike '#*') {
        Write-Host "skip   $($f.FullName.Substring($Root.Length + 1)) (no "#" header cell in row 1)"
        continue
    }
    $existing = @(Get-ChildItem $f.DirectoryName -Filter *.talon)
    $name = if ($existing.Count -eq 1) { $existing[0].Name } else { "$($f.BaseName).talon" }
    $dir = if ($OutDir) { New-Item -ItemType Directory -Force (Join-Path $OutDir $f.Directory.Name) } else { $f.Directory }
    $out = Join-Path $dir.FullName $name
    $text = (($lines -join "`r`n").TrimEnd()) + "`r`n"
    [IO.File]::WriteAllText($out, $text, (New-Object Text.UTF8Encoding($false)))
    Write-Host "wrote  $out ($($lines.Count) rows)"
}
