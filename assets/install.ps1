param([string]$List, [string]$Out = '', [switch]$Upgrade)
# =====================================================================
#  Cài phần mềm hàng loạt (chạy nền). -List: file JSON [{Name, Id, Tool, Url}]
#  Tự sửa Winget nếu hỏng, ghi kết quả ra -Out (JSON) để giao diện thông báo.
# =====================================================================
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Test-Winget {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }
    try {
        $p = Start-Process winget -ArgumentList '--version' -WindowStyle Hidden -PassThru -Wait
        if ($p.ExitCode -ne 0) { return $false }
        $p = Start-Process winget -ArgumentList 'search --id 7zip.7zip -e --source winget --accept-source-agreements' -WindowStyle Hidden -PassThru -Wait
        return ($p.ExitCode -eq 0)
    } catch { return $false }
}
$fixes = @(
    @{ Name = 'Đăng ký lại App Installer'; Cmd = { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction SilentlyContinue } }
    @{ Name = 'Đặt lại nguồn Winget'; Cmd = { winget source reset --force | Out-Null; winget source update | Out-Null } }
    @{ Name = 'Sửa Winget bằng module của Microsoft'; Cmd = { Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null; Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Force; Import-Module Microsoft.WinGet.Client; Repair-WinGetPackageManager -AllUsers -Force -Latest } }
    @{ Name = 'Tải và cài App Installer từ Microsoft'; Cmd = { $v = Join-Path $env:TEMP 'VCLibs.appx'; $b = Join-Path $env:TEMP 'AppInstaller.msixbundle'; Invoke-WebRequest 'https://aka.ms/Microsoft.VCLibs.x64.14.00.Desktop.appx' -OutFile $v -UseBasicParsing; Invoke-WebRequest 'https://aka.ms/getwinget' -OutFile $b -UseBasicParsing; Add-AppxPackage $v -ErrorAction Continue; Add-AppxPackage $b } }
)

Write-Host 'Đang kiểm tra Winget...'
$ready = Test-Winget
foreach ($fix in $fixes) {
    if ($ready) { break }
    Write-Host "Winget chưa dùng được. Đang thử: $($fix.Name) (có thể mất vài phút)"
    try { & $fix.Cmd } catch { Write-Host "  $($_.Exception.Message)" }
    $alias = "$env:LOCALAPPDATA\Microsoft\WindowsApps"
    if (($env:Path -split ';') -notcontains $alias) { $env:Path += ";$alias" }
    $ready = Test-Winget
}

$res = [ordered]@{ Total = 0; Ok = @(); Failed = @(); Manual = @(); WingetOk = $ready }
if ($Upgrade) {
    if (-not $ready) { Write-Host '[!] Winget không dùng được.'; $res.Failed = @('winget') }
    else {
        Write-Host 'Đang cập nhật tất cả phần mềm (winget upgrade --all)...'
        winget upgrade --all --silent --accept-source-agreements --accept-package-agreements --include-unknown
        $res.Ok = @('upgrade'); $res.Total = 1
    }
} else {
    $queue = @(Get-Content -LiteralPath $List -Raw -Encoding UTF8 | ConvertFrom-Json)
    if (-not $ready) {
        Write-Host '[!] Không sửa được Winget. Chỉ cài được các mục không dùng Winget.'
        foreach ($a in $queue | Where-Object { $_.Id }) { $res.Failed += $a.Name }
        $queue = @($queue | Where-Object { -not $_.Id })
    }
    $res.Total = $queue.Count
    $i = 0
    foreach ($app in $queue) {
        $i++
        Write-Host ("[{0}/{1}] Đang cài: {2}" -f $i, $queue.Count, $app.Name)
        try {
            if ($app.Url) { Start-Process $app.Url; $res.Manual += $app.Name; Write-Host '   -> đã mở trang tải, hãy cài thủ công.'; continue }
            if ($app.Tool) { $p = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\tools.ps1`" -Action $($app.Tool)" -WindowStyle Hidden -PassThru -Wait }
            else { $p = Start-Process winget -ArgumentList "install --id $($app.Id) -e --accept-source-agreements --accept-package-agreements --silent --disable-interactivity" -WindowStyle Hidden -PassThru -Wait }
            # -1978335189 = đã cài, không có bản mới hơn
            if ($p.ExitCode -eq 0 -or $p.ExitCode -eq -1978335189) { $res.Ok += $app.Name; Write-Host '   -> OK' }
            else { $res.Failed += $app.Name; Write-Host "   -> LỖI (mã $($p.ExitCode))" }
        } catch { $res.Failed += $app.Name; Write-Host "   -> LỖI: $($_.Exception.Message)" }
    }
}
if ($Out) { [IO.File]::WriteAllText($Out, ([PSCustomObject]$res | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false)) }
Write-Host ("Hoàn tất: {0} thành công, {1} lỗi." -f @($res.Ok).Count, @($res.Failed).Count)
if (@($res.Failed).Count) { exit 1 }
