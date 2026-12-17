@echo off
chcp 65001 >nul
title CSV UTF-8 BOM handler
:: Goi tu Software Center: tham so INSTALL / UNINSTALL / STATUS -> chay 1 lan roi thoat
if not "%~1"=="" (set "MODE=%~1" & goto runonce)

:menu
cls
echo ==============================================
echo   CSV UTF-8 BOM handler (mo CSV dung tieng Nhat)
echo ==============================================
echo.
echo   [1] Cai dat
echo   [2] Go cai dat (tra ve mac dinh cua Windows)
echo   [3] Kiem tra trang thai
echo   [0] Thoat
echo.
choice /c 1230 /n /m "Chon (1/2/3/0): "
if errorlevel 4 exit /b
if errorlevel 3 (set "MODE=STATUS" & goto run)
if errorlevel 2 (set "MODE=UNINSTALL" & goto run)
set "MODE=INSTALL"

:run
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$m='#PS'+'_START'; $c=[IO.File]::ReadAllText('%~f0'); iex $c.Substring($c.IndexOf($m)+$m.Length)"
echo.
pause
goto menu
exit /b

:runonce
powershell -NoProfile -ExecutionPolicy Bypass -Command "$m='#PS'+'_START'; $c=[IO.File]::ReadAllText('%~f0'); iex $c.Substring($c.IndexOf($m)+$m.Length)"
exit /b
#PS_START

$dir      = Join-Path $env:LOCALAPPDATA 'CsvUtf8Bom'
$tmpDir   = Join-Path $env:TEMP 'CsvBom'
$base     = 'HKCU:\Software\Classes\Excel.CSV\shell\Open'
$parents  = @('HKCU:\Software\Classes\Excel.CSV\shell', 'HKCU:\Software\Classes\Excel.CSV')

switch ($env:MODE) {

'INSTALL' {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    # ---- 1) Script them BOM roi mo Excel ----
$ps1 = @'
param([string]$Path)
$log = Join-Path $env:LOCALAPPDATA 'CsvUtf8Bom\log.txt'
$open = $Path
try {
    # Doc file kieu cho phep chia se (tranh bi khoa)
    $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    $ms = New-Object IO.MemoryStream
    $fs.CopyTo($ms); $fs.Dispose()
    $bytes = $ms.ToArray()

    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if (-not $hasBom) {
        # Neu khong phai UTF-8 hop le thi nhay xuong catch ngoai (giu nguyen file)
        $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes)
        $out = [Text.UTF8Encoding]::new($true)
        try {
            # Bo thuoc tinh read-only neu co, roi ghi de tai cho
            $attr = [IO.File]::GetAttributes($Path)
            if ($attr -band [IO.FileAttributes]::ReadOnly) {
                [IO.File]::SetAttributes($Path, $attr -bxor [IO.FileAttributes]::ReadOnly)
            }
            [IO.File]::WriteAllText($Path, $text, $out)
        } catch {
            # Ghi de that bai -> tao ban sao co BOM trong thu muc tam roi mo ban sao
            $tmp = Join-Path $env:TEMP 'CsvUtf8Bom'
            New-Item -ItemType Directory -Force -Path $tmp | Out-Null
            $open = Join-Path $tmp ([IO.Path]::GetFileName($Path))
            [IO.File]::WriteAllText($open, $text, $out)
        }
    }
} catch {
    "$(Get-Date) | $Path | $_" | Add-Content -Path $log
}
Start-Process excel.exe -ArgumentList ('"' + $open + '"')
'@
Set-Content -Path (Join-Path $dir 'open-csv.ps1') -Value $ps1 -Encoding UTF8

    # ---- 2) VBS de chay PowerShell an hoan toan (khong nhay cua so) ----
    $vbs = @'
Set sh = CreateObject("WScript.Shell")
d = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\CsvUtf8Bom\open-csv.ps1"
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & d & """ """ & WScript.Arguments(0) & """", 0, True
'@
    $vbsPath = Join-Path $dir 'open-csv.vbs'
    Set-Content -Path $vbsPath -Value $vbs -Encoding ASCII

    # ---- 3) Registry (HKCU, khong can quyen admin) ----
    New-Item -Path "$base\command" -Force | Out-Null
    Set-ItemProperty -Path "$base\command" -Name '(default)' -Value ('wscript.exe //B "' + $vbsPath + '" "%1"')
    New-Item -Path "$base\ddeexec" -Force | Out-Null
    Set-ItemProperty -Path "$base\ddeexec" -Name '(default)' -Value ''

    Write-Host 'DA CAI DAT. Tu gio double-click file .csv (hoac mo attachment tu mail) se mo dung tieng Nhat.' -ForegroundColor Green
    Write-Host "File cai dat va log nam o: $dir"
}

'UNINSTALL' {
    if (Test-Path $base) { Remove-Item -Path $base -Recurse -Force }
    # Don dep cac key cha neu da rong (khong dong vao key co du lieu khac)
    foreach ($p in $parents) {
        if (Test-Path $p) {
            $item = Get-Item $p
            if ($item.SubKeyCount -eq 0 -and $item.ValueCount -eq 0) { Remove-Item -Path $p -Force }
        }
    }
    if (Test-Path $dir)    { Remove-Item -Path $dir -Recurse -Force }
    if (Test-Path $tmpDir) { Remove-Item -Path $tmpDir -Recurse -Force }
    Write-Host 'DA GO CAI DAT. Double-click file .csv se mo nhu mac dinh cua Windows/Excel.' -ForegroundColor Green
}

'STATUS' {
    $regOk = Test-Path "$base\command"
    $dirOk = Test-Path (Join-Path $dir 'open-csv.ps1')
    if ($regOk -and $dirOk) {
        Write-Host 'Trang thai: DANG CAI DAT (hoat dong).' -ForegroundColor Green
    } elseif ($regOk -or $dirOk) {
        Write-Host 'Trang thai: CAI DAT KHONG DAY DU. Hay chon [1] de cai lai hoac [2] de go.' -ForegroundColor Yellow
    } else {
        Write-Host 'Trang thai: CHUA CAI DAT.' -ForegroundColor Yellow
    }
    Write-Host "  Registry : $regOk"
    Write-Host "  Script   : $dirOk ($dir)"
    $log = Join-Path $dir 'log.txt'
    if (Test-Path $log) {
        Write-Host ''
        Write-Host '5 dong log gan nhat:'
        Get-Content $log -Tail 5
    }
}

default { Write-Host 'Che do khong hop le.' -ForegroundColor Red }

}
