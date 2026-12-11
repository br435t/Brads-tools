<#
Adds the custom functions in excel_lambdas.txt to Excel as named LAMBDAs.

  add_excel_lambdas.ps1             add them to the active workbook in the running Excel
  add_excel_lambdas.ps1 -Template   add them to XLSTART\Book.xltx, so new workbooks (Ctrl+N) start with them

The names live inside each workbook, so files stay .xlsx and keep working for anyone who opens them.
#>
param([switch]$Template)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$defsFile = Join-Path $PSScriptRoot 'excel_lambdas.txt'

function Show-Error([string]$msg) {
    [System.Windows.Forms.MessageBox]::Show($msg, 'Add custom Excel functions', 'OK', 'Warning') | Out-Null
}

function Read-Lambdas {
    Get-Content $defsFile -Encoding UTF8 |
        Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') } |
        ForEach-Object {
            $parts = $_ -split '\s\|\s', 3
            if ($parts.Count -ne 3 -or -not $parts[2].Trim().StartsWith('=')) {
                throw "Bad line in excel_lambdas.txt (want NAME | description | =LAMBDA(...)):`n$_"
            }
            [pscustomobject]@{ Name = $parts[0].Trim(); Comment = $parts[1].Trim(); Formula = $parts[2].Trim() }
        }
}

function Add-Lambdas($wb, $defs) {
    foreach ($d in $defs) {
        $n = $wb.Names.Add($d.Name, $d.Formula)   # redefines the name if it already exists
        $n.Comment = $d.Comment
    }
}

try {
    $defs = @(Read-Lambdas)
    $list = ($defs | ForEach-Object Name) -join ', '

    if ($Template) {
        $xl = New-Object -ComObject Excel.Application   # separate hidden instance; leaves your open Excel alone
        $xl.DisplayAlerts = $false
        $path = Join-Path $xl.StartupPath 'Book.xltx'
        if (Test-Path $path) {
            $wb = $xl.Workbooks.Open($path)
            Add-Lambdas $wb $defs
            $wb.Save()
        } else {
            $wb = $xl.Workbooks.Add()
            Add-Lambdas $wb $defs
            $wb.SaveAs($path, 54)   # 54 = xlOpenXMLTemplate (.xltx)
        }
        $wb.Close($false)
        $xl.Quit()
        Write-Output "Default template $path now has: $list"
        return
    }

    try { $xl = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application') }
    catch { Show-Error 'Excel is not running.'; exit 1 }
    $wb = $xl.ActiveWorkbook
    if (-not $wb) { Show-Error 'No workbook is open in Excel.'; exit 1 }

    Add-Lambdas $wb $defs
    $xl.StatusBar = "Added custom functions: $list"
    Start-Sleep -Seconds 4
    $xl.StatusBar = $false
}
catch {
    $msg = $_.Exception.Message
    if ($msg -match '0x800AC472|rejected') { $msg = 'Excel is busy. Finish editing the cell (Enter or Esc), then try again.' }
    Show-Error $msg
    exit 1
}
