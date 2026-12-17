param([string]$Action, [string]$Arg = '')
# =====================================================================
#  Software Center - các công cụ chạy ẩn (kết quả hiện trong khung log)
#  Gọi: powershell -File tools.ps1 -Action <TÊN> [-Arg <tham số>]
# =====================================================================
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
$OUT = if ($env:OUTDIR) { $env:OUTDIR } else { Join-Path ([Environment]::GetFolderPath('Desktop')) 'SoftwareCenter' }
New-Item -ItemType Directory -Force -Path $OUT | Out-Null

function Head($t) { Write-Host ''; Write-Host "===== $t =====" }
function Ok($t) { Write-Host "[OK] $t" }
function Warn($t) { Write-Host "[!]  $t" }
function Show($obj) { $obj | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host }
function MB($b) { '{0:N1} MB' -f ([double]$b / 1MB) }
function GB($b) { '{0:N1} GB' -f ([double]$b / 1GB) }

# Thư mục hồ sơ của tất cả người dùng thật trên máy
function Get-Profiles {
    @(Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue |
        Where-Object { -not $_.Special -and $_.LocalPath -and (Test-Path -LiteralPath $_.LocalPath) } |
        ForEach-Object { $_.LocalPath })
}
# Hồ sơ của người đang đăng nhập màn hình (app chạy quyền Admin nên $env:USERPROFILE có thể là của tài khoản Admin)
function Get-ConsoleUserProfile {
    try {
        $u = (Get-CimInstance Win32_ComputerSystem).UserName
        if ($u) {
            $sid = ([Security.Principal.NTAccount]$u).Translate([Security.Principal.SecurityIdentifier]).Value
            $p = (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'").LocalPath
            if ($p -and (Test-Path -LiteralPath $p)) { return $p }
        }
    } catch { }
    $env:USERPROFILE
}
function Get-Size($path) {
    (Get-ChildItem -LiteralPath $path -Force -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
}
# Xóa nội dung bên trong thư mục (giữ thư mục), bỏ qua file đang bị khóa. Trả về số byte đã giải phóng
function Clear-Folder($path) {
    if (-not (Test-Path -LiteralPath $path)) { return 0 }
    $before = Get-Size $path
    Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    $after = Get-Size $path
    [math]::Max(0, [double]$before - [double]$after)
}
# Xóa các thư mục khớp mẫu có ký tự đại diện (vd: ...\User Data\*\Cache)
function Clear-Pattern($pattern) {
    $sum = 0
    foreach ($d in @(Get-Item -Path $pattern -Force -ErrorAction SilentlyContinue)) {
        if ($d.PSIsContainer) { $sum += Clear-Folder $d.FullName }
    }
    $sum
}
$officeExe = 'WINWORD', 'EXCEL', 'POWERPNT', 'OUTLOOK', 'MSACCESS', 'ONENOTE', 'MSPUB', 'VISIO', 'WINPROJ'
function Stop-Office {
    $p = Get-Process -Name $officeExe -ErrorAction SilentlyContinue
    if ($p) { Write-Host "Đang đóng Office: $(($p.Name | Sort-Object -Unique) -join ', ')"; $p | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2 }
}
function Get-UninstallEntries {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and -not $_.ParentKeyName }
}
function Get-OfficeRoots {
    @("$env:ProgramFiles\Microsoft Office\root\Office16", "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16",
      "$env:ProgramFiles\Microsoft Office\Office16", "${env:ProgramFiles(x86)}\Microsoft Office\Office16",
      "$env:ProgramFiles\Microsoft Office\Office15", "${env:ProgramFiles(x86)}\Microsoft Office\Office15") |
        Where-Object { Test-Path -LiteralPath $_ }
}

switch ($Action) {

# ============================== MẠNG ==============================
'NET_WIFI' {
    Head 'MẠNG WI-FI ĐÃ LƯU VÀ MẬT KHẨU'
    $tmp = Join-Path $env:TEMP ('wifi_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    netsh wlan export profile key=clear folder="$tmp" | Out-Null
    $rows = foreach ($f in Get-ChildItem $tmp -Filter *.xml -ErrorAction SilentlyContinue) {
        [xml]$x = Get-Content -LiteralPath $f.FullName -Raw
        [PSCustomObject]@{ 'Tên Wi-Fi' = $x.WLANProfile.name; 'Bảo mật' = $x.WLANProfile.MSM.security.authEncryption.authentication; 'Mật khẩu' = $x.WLANProfile.MSM.security.sharedKey.keyMaterial }
    }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    if ($rows) { Show $rows } else { Warn 'Không có mạng Wi-Fi nào được lưu (hoặc máy không có card Wi-Fi).' }
}
'NET_DNS' {
    $ad = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and -not $_.Virtual })
    if (-not $ad) { Warn 'Không tìm thấy card mạng đang kết nối.'; break }
    foreach ($a in $ad) {
        switch ($Arg) {
            'google'     { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses '8.8.8.8', '8.8.4.4' }
            'cloudflare' { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses '1.1.1.1', '1.0.0.1' }
            default      { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses }
        }
        Ok "Đã đặt DNS ($Arg) cho card: $($a.Name)"
    }
    Clear-DnsClientCache
    Show (Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.ServerAddresses } | Select-Object InterfaceAlias, ServerAddresses)
}
'NET_PORT' {
    $parts = $Arg -split '[:\s]+' | Where-Object { $_ }
    if ($parts.Count -lt 2) { Warn 'Hãy nhập theo dạng  máy:cổng  (vd: 192.168.1.10:3389)'; break }
    Head "KIỂM TRA CỔNG $($parts[1]) TRÊN $($parts[0])"
    $r = Test-NetConnection -ComputerName $parts[0] -Port ([int]$parts[1]) -WarningAction SilentlyContinue
    Show ($r | Select-Object ComputerName, RemoteAddress, RemotePort, InterfaceAlias, SourceAddress, PingSucceeded, TcpTestSucceeded)
    if ($r.TcpTestSucceeded) { Ok 'Cổng ĐANG MỞ.' } else { Warn 'Không kết nối được tới cổng này (bị chặn hoặc dịch vụ không chạy).' }
}
'NET_SHARE' {
    Head "KIỂM TRA THƯ MỤC CHUNG: $Arg"
    if ($Arg -match '^\\\\([^\\]+)') {
        $srv = $matches[1]
        $t = Test-NetConnection -ComputerName $srv -Port 445 -WarningAction SilentlyContinue
        Write-Host "Máy chủ $srv - Ping: $($t.PingSucceeded)  - Cổng SMB 445: $($t.TcpTestSucceeded)"
    }
    if (Test-Path -LiteralPath $Arg) {
        Ok 'Truy cập được thư mục.'
        $probe = Join-Path $Arg ('.sc_test_' + $env:COMPUTERNAME + '.tmp')
        try { Set-Content -LiteralPath $probe -Value 'test' -ErrorAction Stop; Remove-Item -LiteralPath $probe -Force; Ok 'Có quyền GHI.' }
        catch { Warn "Chỉ đọc được, KHÔNG có quyền ghi: $($_.Exception.Message)" }
    } else { Warn 'Không truy cập được. Kiểm tra mạng, quyền chia sẻ hoặc tài khoản đăng nhập máy chủ.' }
}
'NET_PROXY_RESET' {
    Head 'ĐẶT LẠI PROXY'
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $old = Get-ItemProperty $k -ErrorAction SilentlyContinue
    Write-Host "Trước khi đặt lại: ProxyEnable=$($old.ProxyEnable)  ProxyServer=$($old.ProxyServer)  AutoConfigURL=$($old.AutoConfigURL)"
    Set-ItemProperty $k -Name ProxyEnable -Value 0
    Remove-ItemProperty $k -Name AutoConfigURL -ErrorAction SilentlyContinue
    netsh winhttp reset proxy
    Ok 'Đã tắt proxy cho người dùng hiện tại và WinHTTP. Giá trị cũ ghi ở trên nếu cần đặt lại.'
}
'NET_ADAPTER_RESTART' {
    Head 'KHỞI ĐỘNG LẠI CARD MẠNG'
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Disabled' })) {
        Write-Host "Đang khởi động lại: $($a.Name) ($($a.InterfaceDescription))"
        Restart-NetAdapter -Name $a.Name -Confirm:$false -ErrorAction SilentlyContinue
    }
    Start-Sleep 5
    Show (Get-NetAdapter -Physical | Select-Object Name, Status, LinkSpeed, MacAddress)
}
'NET_CONN' {
    Head 'KẾT NỐI MẠNG ĐANG MỞ (THEO ỨNG DỤNG)'
    $names = @{}; Get-Process | ForEach-Object { $names[$_.Id] = $_.ProcessName }
    Show (Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
        Where-Object { $_.RemoteAddress -notin '127.0.0.1', '::1' } |
        Select-Object @{n = 'Ứng dụng'; e = { $names[[int]$_.OwningProcess] } }, @{n = 'PID'; e = { $_.OwningProcess } }, LocalPort, RemoteAddress, RemotePort |
        Sort-Object 'Ứng dụng')
}
'NET_PUBLIC' {
    Head 'THÔNG TIN KẾT NỐI'
    Show (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object InterfaceAlias,
        @{n = 'IPv4'; e = { $_.IPv4Address.IPAddress -join ', ' } }, @{n = 'Gateway'; e = { $_.IPv4DefaultGateway.NextHop } },
        @{n = 'DNS'; e = { $_.DNSServer.ServerAddresses -join ', ' } })
    try { [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; Ok ("IP Public: " + (Invoke-RestMethod 'https://api.ipify.org' -TimeoutSec 8)) }
    catch { Warn 'Không lấy được IP public (không có Internet hoặc bị chặn).' }
}
'NET_WLANREPORT' {
    Head 'BÁO CÁO WI-FI'
    netsh wlan show wlanreport | Out-Null
    $f = Join-Path $env:ProgramData 'Microsoft\Windows\WlanReport\wlan-report-latest.html'
    if (Test-Path $f) { $dest = Join-Path $OUT 'wlan-report.html'; Copy-Item $f $dest -Force; Ok "Đã lưu: $dest"; Start-Process $dest }
    else { Warn 'Không tạo được báo cáo (máy không có Wi-Fi?).' }
}

# ============================== DỌN DẸP ==============================
'CL_BROWSER' {
    Head 'DỌN CACHE TRÌNH DUYỆT (không xóa mật khẩu, lịch sử, bookmark)'
    $total = 0
    foreach ($p in Get-Profiles) {
        $l = Join-Path $p 'AppData\Local'
        $sum = 0
        foreach ($b in 'Google\Chrome', 'Microsoft\Edge', 'CocCoc\Browser', 'BraveSoftware\Brave-Browser') {
            foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache') {
                $sum += Clear-Pattern (Join-Path $l "$b\User Data\*\$c")
            }
        }
        $sum += Clear-Pattern (Join-Path $l 'Mozilla\Firefox\Profiles\*\cache2')
        if ($sum -gt 0) { Write-Host "$(Split-Path $p -Leaf): $(MB $sum)" }
        $total += $sum
    }
    Ok "Đã giải phóng $(MB $total). File đang dùng bởi trình duyệt đang mở được bỏ qua."
}
'CL_TEAMS' {
    Head 'DỌN CACHE MICROSOFT TEAMS'
    Get-Process -Name 'ms-teams', 'Teams' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
    $total = 0
    foreach ($p in Get-Profiles) {
        $r = Join-Path $p 'AppData\Roaming\Microsoft\Teams'
        foreach ($c in 'Cache', 'blob_storage', 'databases', 'GPUCache', 'IndexedDB', 'Local Storage', 'tmp', 'Code Cache', 'Service Worker') { $total += Clear-Folder (Join-Path $r $c) }
        $total += Clear-Folder (Join-Path $p 'AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams')
    }
    Ok "Đã giải phóng $(MB $total). Mở lại Teams (có thể phải đăng nhập lại)."
}
'CL_OFFICE' {
    Head 'DỌN CACHE OFFICE'
    Stop-Office
    $total = 0
    foreach ($p in Get-Profiles) {
        $l = Join-Path $p 'AppData\Local\Microsoft'
        foreach ($c in 'Office\16.0\OfficeFileCache', 'Office\16.0\Wef', 'Windows\INetCache\Content.MSO', 'Office\OTele') { $total += Clear-Folder (Join-Path $l $c) }
    }
    Ok "Đã giải phóng $(MB $total)."
}
'CL_DEEP' {
    Head 'DỌN SÂU: LOG, BÁO LỖI, CACHE CẬP NHẬT'
    $total = 0
    $old = (Get-Date).AddDays(-7)
    foreach ($d in "$env:windir\Logs\CBS", "$env:windir\Logs\DISM", "$env:windir\Logs\WindowsUpdate") {
        $f = Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $old }
        $total += ($f | Measure-Object Length -Sum).Sum; $f | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    foreach ($d in "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:windir\LiveKernelReports") { $total += Clear-Folder $d }
    foreach ($p in Get-Profiles) {
        foreach ($d in 'AppData\Local\CrashDumps', 'AppData\Local\Microsoft\Windows\WER\ReportArchive', 'AppData\Local\Microsoft\Windows\WER\ReportQueue', 'AppData\Local\Temp') { $total += Clear-Folder (Join-Path $p $d) }
        $thumb = Join-Path $p 'AppData\Local\Microsoft\Windows\Explorer'
        Get-ChildItem -LiteralPath $thumb -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue | ForEach-Object { $s = $_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue; if (-not (Test-Path -LiteralPath $_.FullName)) { $total += $s } }
    }
    try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; Ok 'Đã xóa cache Delivery Optimization.' } catch { }
    Ok "Đã giải phóng $(MB $total) (chưa tính Delivery Optimization)."
}
'CL_WINSXS' {
    Head 'DỌN WINSXS (bản cập nhật cũ) - có thể mất 5-15 phút'
    Dism.exe /Online /Cleanup-Image /StartComponentCleanup
}
'CL_REPORT' {
    Head 'DUNG LƯỢNG Ổ ĐĨA'
    Show (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID, VolumeName,
        @{n = 'Tổng'; e = { GB $_.Size } }, @{n = 'Còn trống'; e = { GB $_.FreeSpace } }, @{n = '% trống'; e = { [math]::Round($_.FreeSpace * 100 / $_.Size) } })
    Head 'THƯ MỤC LỚN TRONG HỒ SƠ NGƯỜI DÙNG (đang tính, vui lòng đợi)'
    $rows = foreach ($p in Get-Profiles) {
        foreach ($d in Get-ChildItem -LiteralPath $p -Directory -Force -ErrorAction SilentlyContinue | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }) {
            [PSCustomObject]@{ 'Thư mục' = $d.FullName; 'Size' = [double](Get-Size $d.FullName) }
        }
    }
    Show ($rows | Sort-Object Size -Descending | Select-Object -First 20 'Thư mục', @{n = 'Dung lượng'; e = { GB $_.Size } })
    $old = "$env:SystemDrive\Windows.old"
    if (Test-Path $old) { Warn "Có thư mục Windows.old (bản Windows cũ). Xóa bằng Disk Cleanup > Clean up system files." }
}

# ============================== SỬA CHỮA ==============================
'RP_PRINTER' {
    Head 'SỬA MÁY IN: XÓA HÀNG ĐỢI IN BỊ KẸT'
    Stop-Service Spooler -Force -ErrorAction SilentlyContinue
    $n = @(Get-ChildItem "$env:windir\System32\spool\PRINTERS" -File -Force -ErrorAction SilentlyContinue).Count
    Remove-Item "$env:windir\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue
    Set-Service Spooler -StartupType Automatic
    Start-Service Spooler
    Ok "Đã xóa $n lệnh in bị kẹt và khởi động lại Print Spooler."
    Show (Get-Printer -ErrorAction SilentlyContinue | Select-Object Name, PrinterStatus, PortName, Shared)
}
'RP_WU_RESET' {
    Head 'ĐẶT LẠI THÀNH PHẦN WINDOWS UPDATE'
    $svc = 'wuauserv', 'bits', 'cryptsvc', 'msiserver', 'UsoSvc'
    foreach ($s in $svc) { Stop-Service $s -Force -ErrorAction SilentlyContinue }
    foreach ($d in "$env:windir\SoftwareDistribution", "$env:windir\System32\catroot2") {
        if (Test-Path "$d.bak") { Remove-Item "$d.bak" -Recurse -Force -ErrorAction SilentlyContinue }
        try { Rename-Item $d "$(Split-Path $d -Leaf).bak" -ErrorAction Stop; Ok "Đã đổi tên $d -> .bak" } catch { Warn "Không đổi tên được $d : $($_.Exception.Message)" }
    }
    foreach ($s in $svc) { if ((Get-Service $s -ErrorAction SilentlyContinue).StartType -ne 'Disabled') { Start-Service $s -ErrorAction SilentlyContinue } }
    Ok 'Hoàn tất. Mở Settings > Windows Update và bấm Check for updates.'
}
'RP_STORE' {
    Head 'SỬA MICROSOFT STORE'
    Get-AppxPackage -AllUsers -Name Microsoft.WindowsStore | ForEach-Object {
        Add-AppxPackage -DisableDevelopmentMode -Register (Join-Path $_.InstallLocation 'AppXManifest.xml') -ErrorAction SilentlyContinue
    }
    Ok 'Đã đăng ký lại Store. Đang xóa cache Store (Store sẽ tự mở)...'
    Start-Process wsreset.exe
}
'RP_STARTMENU' {
    Head 'SỬA START MENU / Ô TÌM KIẾM / TASKBAR'
    foreach ($n in 'Microsoft.Windows.StartMenuExperienceHost', 'Microsoft.Windows.ShellExperienceHost', 'MicrosoftWindows.Client.CBS', 'Microsoft.Windows.Search') {
        Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            Add-AppxPackage -DisableDevelopmentMode -Register (Join-Path $_.InstallLocation 'AppXManifest.xml') -ErrorAction SilentlyContinue
            Write-Host "Đăng ký lại: $n"
        }
    }
    Get-Process StartMenuExperienceHost, SearchHost, SearchApp, ShellExperienceHost, explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 2
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    Ok 'Hoàn tất. Nếu vẫn lỗi, hãy khởi động lại máy.'
}
'RP_ICONCACHE' {
    Head 'SỬA ICON / THUMBNAIL HIỂN THỊ SAI'
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 2
    foreach ($p in Get-Profiles) {
        Remove-Item (Join-Path $p 'AppData\Local\IconCache.db') -Force -ErrorAction SilentlyContinue
        Get-ChildItem (Join-Path $p 'AppData\Local\Microsoft\Windows\Explorer') -Include 'iconcache_*.db', 'thumbcache_*.db' -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    Ok 'Đã làm mới cache icon. Có thể cần đăng xuất/khởi động lại để thấy hết thay đổi.'
}
'RP_OFFICE_REPAIR' {
    Head "SỬA OFFICE ($Arg)"
    $c2r = "$env:CommonProgramFiles\Microsoft Shared\ClickToRun\OfficeClickToRun.exe"
    $cfg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    if (-not (Test-Path $c2r) -or -not $cfg) { Warn 'Không tìm thấy Office Click-to-Run. Với Office bản MSI hãy dùng Control Panel > Programs > Change > Repair.'; break }
    Stop-Office
    $type = if ($Arg -eq 'online') { 'FullRepair' } else { 'QuickRepair' }
    $a = "scenario=Repair platform=$($cfg.Platform) culture=$($cfg.ClientCulture) RepairType=$type forceappshutdown=True DisplayLevel=False"
    Write-Host "Đang chạy: OfficeClickToRun.exe $a"
    $p = Start-Process $c2r -ArgumentList $a -Wait -PassThru
    Ok "Đã chạy xong (mã $($p.ExitCode)). Online Repair sẽ tiếp tục tải và cài trong nền, hãy đợi biểu tượng Office trở lại."
}
'RP_SCANPST' {
    $exe = Get-OfficeRoots | ForEach-Object { Join-Path $_ 'SCANPST.EXE' } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($exe) { Start-Process $exe; Ok "Đã mở công cụ sửa file Outlook: $exe" } else { Warn 'Không tìm thấy SCANPST.EXE (máy chưa cài Outlook?).' }
}
'RP_DEFENDER' {
    Head 'QUÉT VIRUS BẰNG MICROSOFT DEFENDER'
    try { $st = Get-MpComputerStatus -ErrorAction Stop } catch { $st = $null }
    if (-not $st -or -not $st.AntivirusEnabled) { Warn 'Defender không hoạt động trên máy này (thường do đã cài phần mềm diệt virus khác như Sophos). Hãy quét bằng phần mềm đó.'; break }
    Write-Host 'Đang cập nhật mẫu virus...'
    Update-MpSignature -ErrorAction SilentlyContinue
    if ($Arg -and (Test-Path -LiteralPath $Arg)) { Write-Host "Đang quét: $Arg"; Start-MpScan -ScanType CustomScan -ScanPath $Arg }
    else { Write-Host 'Đang quét nhanh (Quick Scan)...'; Start-MpScan -ScanType QuickScan }
    $t = Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddHours(-2) }
    if ($t) { Warn 'PHÁT HIỆN MỐI ĐE DỌA:'; Show ($t | Select-Object InitialDetectionTime, ActionSuccess, Resources) } else { Ok 'Không phát hiện mối đe dọa.' }
}

# ---------- Macro virus Office ----------
'RP_MACRO' {
    Head 'DỌN MACRO VIRUS OFFICE'
    Stop-Office
    $q = Join-Path $env:ProgramData ('SoftwareCenter\Quarantine\Startup_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $moved = 0
    $targets = New-Object System.Collections.ArrayList
    foreach ($r in Get-OfficeRoots) { foreach ($s in 'XLSTART', 'STARTUP') { [void]$targets.Add((Join-Path $r $s)) } }
    foreach ($p in Get-Profiles) {
        foreach ($s in 'AppData\Roaming\Microsoft\Excel\XLSTART', 'AppData\Roaming\Microsoft\Word\STARTUP') { [void]$targets.Add((Join-Path $p $s)) }
    }
    foreach ($ver in '16.0', '15.0') {
        $alt = (Get-ItemProperty "HKCU:\Software\Microsoft\Office\$ver\Excel\Options" -ErrorAction SilentlyContinue).AltStartup
        if ($alt) { Warn "Excel có thư mục khởi động phụ (AltStartup): $alt  -> sẽ cách ly file trong đó"; [void]$targets.Add($alt) }
    }
    Write-Host '--- Cách ly file trong các thư mục Office tự chạy khi mở ---'
    foreach ($t in $targets) {
        if (-not (Test-Path -LiteralPath $t)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $t -File -Force -Recurse -ErrorAction SilentlyContinue) {
            $dest = Join-Path $q (($f.DirectoryName -replace '[:\\]+', '_').Trim('_'))
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            try { Move-Item -LiteralPath $f.FullName -Destination $dest -Force -ErrorAction Stop; $moved++; Write-Host "  Cách ly: $($f.FullName)" }
            catch { Warn "  Không di chuyển được: $($f.FullName)" }
        }
    }
    Write-Host '--- Đặt lại Normal.dotm của Word (Word sẽ tự tạo lại bản sạch) ---'
    foreach ($p in Get-Profiles) {
        $n = Join-Path $p 'AppData\Roaming\Microsoft\Templates\Normal.dotm'
        if (Test-Path -LiteralPath $n) {
            $dest = Join-Path $q ((Split-Path $p -Leaf) + '_Templates')
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            try { Move-Item -LiteralPath $n -Destination $dest -Force -ErrorAction Stop; $moved++; Write-Host "  Cách ly: $n" } catch { Warn "  Không di chuyển được: $n" }
        }
    }
    Write-Host '--- Gỡ add-in Excel trỏ tới file không còn tồn tại ---'
    foreach ($ver in '16.0', '15.0') {
        $k = "HKCU:\Software\Microsoft\Office\$ver\Excel\Options"
        $props = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if (-not $props) { continue }
        foreach ($pp in $props.PSObject.Properties | Where-Object { $_.Name -match '^OPEN\d*$' }) {
            $path = ($pp.Value -replace '^/[A-Z]\s+', '').Trim([char[]]'" ')
            # Chỉ gỡ add-in có đường dẫn đầy đủ mà file không còn (add-in có sẵn của Office như ANALYS32.XLL không ghi đường dẫn)
            if ([IO.Path]::IsPathRooted($path) -and -not (Test-Path -LiteralPath $path)) { Remove-ItemProperty $k -Name $pp.Name; Write-Host "  Đã gỡ: $($pp.Name) = $($pp.Value)" }
            else { Write-Host "  Giữ lại (hãy tự kiểm tra): $($pp.Name) = $($pp.Value)" }
        }
    }
    Write-Host '--- Chặn macro tự chép sang file khác (tắt "Trust access to VBA project") ---'
    foreach ($ver in '16.0', '15.0') { foreach ($app in 'Excel', 'Word', 'PowerPoint') {
        $k = "HKCU:\Software\Microsoft\Office\$ver\$app\Security"
        if (Test-Path "HKCU:\Software\Microsoft\Office\$ver\$app") { New-Item $k -Force | Out-Null; Set-ItemProperty $k -Name AccessVBOM -Value 0 -Type DWord }
    } }
    Write-Host '--- Thư mục tin cậy (Trusted Locations) của Excel/Word: virus hay tự thêm vào đây ---'
    foreach ($app in 'Excel', 'Word') {
        Get-ChildItem "HKCU:\Software\Microsoft\Office\16.0\$app\Security\Trusted Locations" -ErrorAction SilentlyContinue | ForEach-Object {
            $v = Get-ItemProperty $_.PSPath
            if ($v.Path) { Write-Host "  [$app] $($v.Path)  $(if ($v.Description) { '(' + $v.Description + ')' })" }
        }
    }
    Write-Host ''
    Ok "Đã cách ly $moved file vào: $q"
    Write-Host 'Nếu cần khôi phục (vd: PERSONAL.XLSB chứa macro của bạn), hãy chép file từ thư mục cách ly về chỗ cũ.'
    Write-Host 'Bước tiếp theo: dùng "Quét file có macro" cho thư mục tài liệu, rồi "Tạo bản sạch không macro" cho file bị nhiễm.'
}
'RP_MACRO_POLICY' {
    Head "CHÍNH SÁCH MACRO OFFICE: $Arg"
    foreach ($app in 'Excel', 'Word', 'PowerPoint') {
        $k = "HKCU:\Software\Policies\Microsoft\Office\16.0\$app\Security"
        if ($Arg -eq 'on') {
            New-Item $k -Force | Out-Null
            Set-ItemProperty $k -Name VBAWarnings -Value 2 -Type DWord                       # tắt macro, có thanh thông báo để bật
            Set-ItemProperty $k -Name blockcontentexecutionfrominternet -Value 1 -Type DWord # chặn macro trong file tải từ Internet/email
            Ok "${app}: tắt macro mặc định (hiện thông báo), chặn macro từ Internet"
        } else {
            Remove-ItemProperty $k -Name VBAWarnings, blockcontentexecutionfrominternet -ErrorAction SilentlyContinue
            Ok "${app}: trả về mặc định"
        }
    }
    Write-Host 'Áp dụng cho người dùng hiện tại. Mở lại Office để có hiệu lực.'
}
'RP_MACRO_FILES' {
    $mode, $folder = $Arg -split '\|', 2
    if (-not $folder -or -not (Test-Path -LiteralPath $folder)) { Warn 'Thư mục không hợp lệ.'; break }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zipExt = '.xlsm', '.xlsb', '.xltm', '.xlam', '.docm', '.dotm', '.pptm', '.xlsx', '.docx'
    $oleExt = '.xls', '.xlt', '.xla', '.doc', '.dot', '.ppt'
    $marker = '_VBA_PROJECT'
    function Test-Macro($f) {
        $e = $f.Extension.ToLower()
        try {
            if ($zipExt -contains $e) {
                $z = [IO.Compression.ZipFile]::OpenRead($f.FullName)
                try { return [bool]($z.Entries | Where-Object { $_.Name -eq 'vbaProject.bin' -or $_.FullName -like '*macrosheets/*' } | Select-Object -First 1) } finally { $z.Dispose() }
            }
            if ($f.Length -gt 100MB) { return $false }
            $s = [Text.Encoding]::Unicode.GetString([IO.File]::ReadAllBytes($f.FullName))
            return $s.Contains($marker)
        } catch { return $false }
    }
    Head "QUÉT FILE OFFICE CÓ MACRO: $folder"
    $files = @(Get-ChildItem -LiteralPath $folder -File -Recurse -Force -ErrorAction SilentlyContinue |
        Where-Object { ($zipExt + $oleExt) -contains $_.Extension.ToLower() -and $_.FullName -notmatch '\\_DaLamSach\\' -and $_.Name -notlike '~$*' })
    Write-Host "Tìm thấy $($files.Count) file Office, đang kiểm tra..."
    $hits = @($files | Where-Object { Test-Macro $_ })
    if (-not $hits) { Ok 'Không có file nào chứa macro.'; break }
    Show ($hits | Select-Object @{n = 'File'; e = { $_.FullName.Substring($folder.TrimEnd('\').Length + 1) } }, @{n = 'Sửa lúc'; e = { $_.LastWriteTime } })
    $rep = Join-Path $OUT ('FileCoMacro_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.csv')
    $hits | Select-Object FullName, Length, LastWriteTime | Export-Csv $rep -NoTypeInformation -Encoding UTF8
    Warn "$($hits.Count) file chứa macro. Danh sách: $rep"
    if ($mode -ne 'clean') { Write-Host 'Nếu đây là file bị nhiễm, chạy "Tạo bản sạch không macro" cho thư mục này.'; break }

    Head 'TẠO BẢN SẠCH (MACRO BỊ VÔ HIỆU KHI MỞ, LƯU SANG .xlsx/.docx)'
    Stop-Office
    $outRoot = Join-Path $folder '_DaLamSach'
    $xl = $null; $wd = $null; $okCount = 0
    foreach ($f in $hits) {
        $rel = $f.FullName.Substring($folder.TrimEnd('\').Length + 1)
        $isWord = $f.Extension -match '^\.do'
        $dest = Join-Path $outRoot ([IO.Path]::ChangeExtension($rel, $(if ($isWord) { '.docx' } else { '.xlsx' })))
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        try {
            if ($f.Extension -match '^\.ppt') { Warn "Bỏ qua PowerPoint: $rel"; continue }
            if ($isWord) {
                if (-not $wd) { $wd = New-Object -ComObject Word.Application; $wd.Visible = $false; $wd.DisplayAlerts = 0; $wd.AutomationSecurity = 3 }
                $doc = $wd.Documents.Open($f.FullName, $false, $true, $false)
                $doc.SaveAs2($dest, 16); $doc.Close(0)
            } else {
                if (-not $xl) { $xl = New-Object -ComObject Excel.Application; $xl.Visible = $false; $xl.DisplayAlerts = $false; $xl.AutomationSecurity = 3; $xl.EnableEvents = $false }
                $wb = $xl.Workbooks.Open($f.FullName, 0, $true)
                $wb.SaveAs($dest, 51); $wb.Close($false)
            }
            $okCount++; Ok $rel
        } catch { Warn "Lỗi với $rel : $($_.Exception.Message)" }
    }
    if ($xl) { $xl.Quit(); [void][Runtime.InteropServices.Marshal]::ReleaseComObject($xl) }
    if ($wd) { $wd.Quit(); [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wd) }
    Ok "Đã tạo $okCount bản sạch trong: $outRoot  (file gốc vẫn giữ nguyên)"
    Start-Process explorer.exe "`"$outRoot`""
}

# ============================== THÔNG TIN ==============================
'IF_SUMMARY' {
    $cs = Get-CimInstance Win32_ComputerSystem; $os = Get-CimInstance Win32_OperatingSystem; $bios = Get-CimInstance Win32_BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1; $gpu = (Get-CimInstance Win32_VideoController | ForEach-Object Name) -join ', '
    $win = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $up = (Get-Date) - $os.LastBootUpTime
    $ip = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
    Head 'TỔNG QUAN MÁY'
    $info = [ordered]@{
        'Tên máy'        = "$env:COMPUTERNAME  ($(if ($cs.PartOfDomain) { 'Domain: ' + $cs.Domain } else { 'Workgroup: ' + $cs.Workgroup }))"
        'Người dùng'     = "$env:USERDOMAIN\$env:USERNAME"
        'Hãng / Model'   = "$($cs.Manufacturer) $($cs.Model)"
        'Service Tag'    = $bios.SerialNumber
        'Windows'        = "$($os.Caption) $($win.DisplayVersion) (build $($win.CurrentBuild).$($win.UBR))"
        'Cài đặt ngày'   = $os.InstallDate.ToString('dd/MM/yyyy')
        'Đã chạy'        = '{0} ngày {1} giờ {2} phút' -f $up.Days, $up.Hours, $up.Minutes
        'CPU'            = "$($cpu.Name.Trim()) ($($cpu.NumberOfCores) nhân / $($cpu.NumberOfLogicalProcessors) luồng)"
        'RAM'            = "$(GB $cs.TotalPhysicalMemory) - đang dùng $([math]::Round(100 - $os.FreePhysicalMemory * 100 / $os.TotalVisibleMemorySize))%"
        'Card đồ họa'    = $gpu
        'IP / Gateway'   = "$($ip.IPv4Address.IPAddress -join ', ') / $($ip.IPv4DefaultGateway.NextHop)  ($($ip.InterfaceAlias))"
        'DNS'            = $ip.DNSServer.ServerAddresses -join ', '
    }
    $info.GetEnumerator() | ForEach-Object { Write-Host ('{0,-15}: {1}' -f $_.Key, $_.Value) }
    Head 'Ổ ĐĨA'
    Show (Get-PhysicalDisk -ErrorAction SilentlyContinue | Select-Object FriendlyName, MediaType, HealthStatus, @{n = 'Dung lượng'; e = { GB $_.Size } })
    Show (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID, @{n = 'Tổng'; e = { GB $_.Size } }, @{n = 'Còn trống'; e = { GB $_.FreeSpace } })
}
'IF_DRIVERS' {
    Head 'THIẾT BỊ / DRIVER ĐANG LỖI'
    $bad = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -notin 'OK', 'Unknown' }
    if ($bad) { Show ($bad | Select-Object Class, FriendlyName, Status, InstanceId); Write-Host 'Mở Device Manager để cập nhật/cài lại driver cho các thiết bị trên.' }
    else { Ok 'Tất cả thiết bị hoạt động bình thường.' }
}
'IF_APPS' {
    Head 'DANH SÁCH PHẦN MỀM ĐÃ CÀI'
    $apps = Get-UninstallEntries | Select-Object @{n = 'Tên'; e = { $_.DisplayName } }, @{n = 'Phiên bản'; e = { $_.DisplayVersion } }, @{n = 'Nhà phát hành'; e = { $_.Publisher } }, @{n = 'Ngày cài'; e = { $_.InstallDate } } | Sort-Object 'Tên' -Unique
    $f = Join-Path $OUT "PhanMem_$env:COMPUTERNAME.csv"
    $apps | Export-Csv $f -NoTypeInformation -Encoding UTF8
    Show $apps
    Ok "$(@($apps).Count) phần mềm. Đã xuất: $f"
}
'IF_CRASH' {
    Head 'LỊCH SỬ TẮT MÁY ĐỘT NGỘT / MÀN HÌNH XANH (30 NGÀY)'
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 41, 1001, 6008; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 40 -ErrorAction SilentlyContinue
    if ($ev) { Show ($ev | Select-Object TimeCreated, Id, ProviderName, @{n = 'Nội dung'; e = { ($_.Message -split "`n")[0] } }) }
    else { Ok 'Không có sự kiện tắt máy bất thường.' }
    Write-Host '41 = mất điện/treo cứng, 6008 = tắt không đúng cách, 1001 = màn hình xanh (BugCheck).'
    $dumps = Get-ChildItem "$env:windir\Minidump" -File -ErrorAction SilentlyContinue
    if ($dumps) { Head 'FILE MINIDUMP'; Show ($dumps | Select-Object Name, LastWriteTime, @{n = 'Size'; e = { MB $_.Length } }) }
}
'IF_OFFICE' {
    Head 'THÔNG TIN OFFICE'
    $c = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    if ($c) { Write-Host "Sản phẩm : $($c.ProductReleaseIds)`nPhiên bản: $($c.VersionToReport)`nKiến trúc: $($c.Platform)`nNgôn ngữ : $($c.ClientCulture)`nKênh     : $($c.CDNBaseUrl)" }
    $ospp = Get-OfficeRoots | ForEach-Object { Join-Path $_ 'OSPP.VBS' } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($ospp) { Head 'BẢN QUYỀN (ospp.vbs /dstatus)'; cscript.exe //nologo "$ospp" /dstatus }
    elseif (-not $c) { Warn 'Không tìm thấy Office.' }
}
'IF_BITLOCKER' {
    Head 'TRẠNG THÁI BITLOCKER'
    Show (Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, VolumeStatus, EncryptionPercentage, ProtectionStatus, EncryptionMethod)
}

# ============================== WINDOWS ==============================
'WN_RESTORE' {
    Head 'TẠO ĐIỂM KHÔI PHỤC'
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    Set-ItemProperty $k -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord -ErrorAction SilentlyContinue
    try { Checkpoint-Computer -Description "SoftwareCenter $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Ok 'Đã tạo điểm khôi phục.' }
    catch { Warn "Không tạo được: $($_.Exception.Message)" }
    Show (Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Select-Object -Last 5 SequenceNumber, Description, @{n = 'Thời gian'; e = { $_.ConvertToDateTime($_.CreationTime) } })
}
'WN_RENAME' {
    $n = $Arg.Trim()
    if ($n -notmatch '^[A-Za-z0-9-]{1,15}$') { Warn 'Tên máy chỉ gồm chữ, số, dấu gạch ngang, tối đa 15 ký tự.'; break }
    try { Rename-Computer -NewName $n -Force -ErrorAction Stop; Ok "Đã đổi tên máy thành $n. Khởi động lại máy để có hiệu lực." }
    catch { Warn $_.Exception.Message }
}
'WN_FASTSTARTUP' {
    $v = if ($Arg -eq 'on') { 1 } else { 0 }
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -Value $v -Type DWord
    Ok "Fast Startup: $(if ($v) { 'BẬT' } else { 'TẮT' }). Tắt giúp máy khởi động 'sạch', tránh lỗi driver/USB/mạng sau khi Shut down."
}
'WN_RDP_ON' {
    Head 'BẬT REMOTE DESKTOP'
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1
    Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction SilentlyContinue
    Set-Service TermService -StartupType Automatic; Start-Service TermService -ErrorAction SilentlyContinue
    Ok "Đã bật Remote Desktop (có NLA) và mở firewall. Kết nối tới: $env:COMPUTERNAME"
}
'WN_GPUPDATE' { Head 'CẬP NHẬT GROUP POLICY'; gpupdate /force }

# ============================== GỠ CÀI ĐẶT ==============================
'UN_TEAMS' {
    Head 'GỠ MICROSOFT TEAMS (TẤT CẢ PHIÊN BẢN)'
    Get-Process -Name 'ms-teams', 'Teams' -ErrorAction SilentlyContinue | Stop-Process -Force
    foreach ($n in 'MSTeams', 'MicrosoftTeams') {
        Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue | ForEach-Object { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue; Ok "Đã gỡ app: $n" }
        Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object DisplayName -eq $n | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
    }
    foreach ($p in Get-Profiles) {
        $u = Join-Path $p 'AppData\Local\Microsoft\Teams\Update.exe'
        if (Test-Path $u) { Start-Process $u -ArgumentList '--uninstall -s' -Wait; Ok "Đã gỡ Teams classic của $(Split-Path $p -Leaf)" }
    }
    Get-UninstallEntries | Where-Object { $_.DisplayName -match 'Teams Machine-Wide Installer|Microsoft Teams classic' -and $_.PSChildName -match '^\{' } | ForEach-Object {
        Start-Process msiexec.exe -ArgumentList "/x $($_.PSChildName) /qn /norestart" -Wait; Ok "Đã gỡ: $($_.DisplayName)"
    }
    Ok 'Hoàn tất.'
}
'UN_ONEDRIVE' {
    Head 'GỠ ONEDRIVE'
    Get-Process OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force
    $setups = @("$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") +
        @(Get-Profiles | ForEach-Object { Get-ChildItem (Join-Path $_ 'AppData\Local\Microsoft\OneDrive\*\OneDriveSetup.exe') -ErrorAction SilentlyContinue | ForEach-Object FullName }) +
        @(Get-ChildItem "$env:ProgramFiles\Microsoft OneDrive\*\OneDriveSetup.exe", "${env:ProgramFiles(x86)}\Microsoft OneDrive\*\OneDriveSetup.exe" -ErrorAction SilentlyContinue | ForEach-Object FullName)
    foreach ($s in $setups | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique) {
        Write-Host "Chạy: $s /uninstall"
        Start-Process $s -ArgumentList '/uninstall /allusers' -Wait -ErrorAction SilentlyContinue
        Start-Process $s -ArgumentList '/uninstall' -Wait -ErrorAction SilentlyContinue
    }
    Ok 'Đã gỡ OneDrive. File đã đồng bộ vẫn nằm trong thư mục OneDrive của từng người dùng.'
}

# ============================== KIỂM KÊ ==============================
'INV_MERGE' {
    Head "GỘP FILE KIỂM KÊ TRONG: $Arg"
    if (-not (Test-Path -LiteralPath $Arg)) { Warn 'Không truy cập được thư mục.'; break }
    $files = Get-ChildItem -LiteralPath $Arg -Filter *.csv -File | Where-Object { $_.Name -notlike '_TongHop*' }
    $rows = New-Object System.Collections.ArrayList
    $cols = New-Object System.Collections.ArrayList
    foreach ($f in $files) {
        foreach ($r in @(Import-Csv -LiteralPath $f.FullName -Encoding UTF8)) {
            foreach ($n in $r.PSObject.Properties.Name) { if (-not $cols.Contains($n)) { [void]$cols.Add($n) } }
            [void]$rows.Add($r)
        }
    }
    if (-not $rows.Count) { Warn 'Không có dữ liệu.'; break }
    $out = Join-Path $Arg ('_TongHop_' + (Get-Date -Format 'yyyyMMdd_HHmm') + '.csv')
    $rows | Select-Object -Property @($cols) | Export-Csv $out -NoTypeInformation -Encoding UTF8
    Ok "Đã gộp $($files.Count) file ($($rows.Count) dòng) vào: $out"
    Start-Process $out
}

# ============================== CÀI ĐẶT ==============================
'APP_ARKE' {
    Head 'CÀI ARKE FILE EXPLORER (bản chính thức từ GitHub của tác giả)'
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    $name = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arke-arm64-setup.exe' } else { 'arke-setup.exe' }
    $f = Join-Path $env:TEMP $name
    try {
        Write-Host "Đang tải $name ..."
        Invoke-WebRequest "https://github.com/Koimsurai/Arke/releases/latest/download/$name" -OutFile $f -UseBasicParsing -ErrorAction Stop
        $sig = Get-AuthenticodeSignature $f
        Write-Host "Chữ ký số: $($sig.Status) $($sig.SignerCertificate.Subject)"
        $p = Start-Process $f -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ALLUSERS' -Wait -PassThru
        if ($p.ExitCode -eq 0) { Ok 'Đã cài Arke.' } else { Warn "Trình cài trả về mã $($p.ExitCode)" }
        exit $p.ExitCode
    } catch { Warn "Lỗi: $($_.Exception.Message)"; exit 1 }
    finally { Remove-Item $f -Force -ErrorAction SilentlyContinue }
}

'TOOL_UNIKEY_INSTALL' {
    Head 'CÀI UNIKEY (bản portable, tự chạy khi đăng nhập)'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Get-Process UniKeyNT -ErrorAction SilentlyContinue | Stop-Process -Force
    $dest = Join-Path $env:ProgramFiles 'UniKey'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $PSScriptRoot 'tools\UniKey.zip'))
    try { foreach ($e in $zip.Entries) { if ($e.Name) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dest $e.Name), $true) } } } finally { $zip.Dispose() }
    $exe = Join-Path $dest 'UniKeyNT.exe'
    $ws = New-Object -ComObject WScript.Shell
    foreach ($dir in [Environment]::GetFolderPath('CommonStartup'), [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('CommonPrograms')) {
        $lnk = $ws.CreateShortcut((Join-Path $dir 'UniKey.lnk')); $lnk.TargetPath = $exe; $lnk.WorkingDirectory = $dest; $lnk.Save()
    }
    Ok "Đã cài vào $dest, tạo shortcut Desktop, Start Menu và Startup (mọi người dùng)."
    Start-Process explorer.exe "`"$exe`""   # mở bằng quyền người dùng thường
}

# ============================== MẠNG (BỔ SUNG) ==============================
'NET_SPEED' {
    Head 'KIỂM TRA TỐC ĐỘ MẠNG (máy chủ Cloudflare)'
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    $ping = New-Object System.Net.NetworkInformation.Ping
    $lat = @(1..5 | ForEach-Object { try { $r = $ping.Send('1.1.1.1', 2000); if ($r.Status -eq 'Success') { $r.RoundtripTime } } catch { } })
    if ($lat) { Write-Host ('Độ trễ (ping 1.1.1.1): {0} ms (thấp nhất {1} ms)' -f [math]::Round(($lat | Measure-Object -Average).Average), ($lat | Measure-Object -Minimum).Minimum) } else { Warn 'Không ping được 1.1.1.1' }
    $wc = New-Object System.Net.WebClient
    try {
        Write-Host 'Đang đo tốc độ tải xuống (25 MB)...'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $data = $wc.DownloadData('https://speed.cloudflare.com/__down?bytes=25000000')
        $sw.Stop()
        Ok ('Tải xuống: {0:N1} Mbps' -f ($data.Length * 8 / 1MB / $sw.Elapsed.TotalSeconds))
        Write-Host 'Đang đo tốc độ tải lên (5 MB)...'
        $up = New-Object byte[] 5000000
        $sw = [Diagnostics.Stopwatch]::StartNew()
        [void]$wc.UploadData('https://speed.cloudflare.com/__up', 'POST', $up)
        $sw.Stop()
        Ok ('Tải lên : {0:N1} Mbps' -f ($up.Length * 8 / 1MB / $sw.Elapsed.TotalSeconds))
    } catch { Warn "Không đo được: $($_.Exception.Message)" }
    finally { $wc.Dispose() }
}
'NET_LANSCAN' {
    $net = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
    if (-not $net) { Warn 'Không tìm thấy mạng đang kết nối.'; break }
    $ip = @($net.IPv4Address)[0].IPAddress
    $prefix = ($ip -split '\.')[0..2] -join '.'
    Head "QUÉT THIẾT BỊ TRONG MẠNG $prefix.0/24"
    $tasks = @{}
    foreach ($i in 1..254) { $p = New-Object System.Net.NetworkInformation.Ping; $tasks["$prefix.$i"] = $p.SendPingAsync("$prefix.$i", 800) }
    try { [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($tasks.Values), 5000) | Out-Null } catch { }
    $alive = @($tasks.GetEnumerator() | Where-Object { $_.Value.IsCompleted -and -not $_.Value.IsFaulted -and $_.Value.Result.Status -eq 'Success' } | ForEach-Object { $_.Key })
    $arp = @{}; Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -and $_.LinkLayerAddress -ne '00-00-00-00-00-00' } | ForEach-Object { $arp[$_.IPAddress] = $_.LinkLayerAddress }
    $all = @($alive + @($arp.Keys | Where-Object { $_ -like "$prefix.*" })) | Select-Object -Unique
    $dns = @{}; foreach ($a in $all) { $dns[$a] = [System.Net.Dns]::GetHostEntryAsync($a) }
    try { [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($dns.Values), 4000) | Out-Null } catch { }
    $rows = foreach ($a in $all) {
        $t = $dns[$a]; $name = if ($t.IsCompleted -and -not $t.IsFaulted) { $t.Result.HostName } else { '' }
        [PSCustomObject]@{ IP = $a; MAC = $arp[$a]; 'Tên máy' = $name; Ping = $(if ($alive -contains $a) { 'Có' } else { '-' }); Ghi_chú = $(if ($a -eq $ip) { 'MÁY NÀY' } elseif ($a -eq $net.IPv4DefaultGateway.NextHop) { 'Gateway' } else { '' }) }
    }
    Show ($rows | Sort-Object { [version]$_.IP })
    Ok "$(@($rows).Count) thiết bị. (Thiết bị chặn ping vẫn có thể có mặt nếu nằm trong bảng ARP.)"
}
'NET_SHARES' {
    Head 'THƯ MỤC ĐANG CHIA SẺ TRÊN MÁY'
    Show (Get-SmbShare -ErrorAction SilentlyContinue | Select-Object Name, Path, Description)
    Head 'Ổ MẠNG ĐÃ KẾT NỐI'
    Show (Get-SmbMapping -ErrorAction SilentlyContinue | Select-Object LocalPath, RemotePath, Status)
}
'NET_HOSTS' { Start-Process notepad.exe "$env:windir\System32\drivers\etc\hosts"; Ok 'Đã mở file hosts bằng Notepad (đang chạy quyền Admin nên lưu được).' }

# ============================== BẢO MẬT ==============================
'SEC_STATUS' {
    Head 'TỔNG QUAN BẢO MẬT'
    $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
    $rows = New-Object System.Collections.ArrayList
    function R($n, $v, $good) { [void]$rows.Add([PSCustomObject]@{ 'Hạng mục' = $n; 'Trạng thái' = $v; 'Đánh giá' = $(if ($good) { 'OK' } else { '(!) Cần xem' }) }) }
    if ($mp) {
        R 'Defender - bảo vệ thời gian thực' $mp.RealTimeProtectionEnabled $mp.RealTimeProtectionEnabled
        R 'Defender - tuổi mẫu virus (ngày)' $mp.AntivirusSignatureAge ($mp.AntivirusSignatureAge -le 3)
        R 'Defender - lần quét nhanh gần nhất' $mp.QuickScanEndTime ($mp.QuickScanAge -le 7)
    } else { R 'Microsoft Defender' 'Không đọc được (có thể đang dùng antivirus khác)' $true }
    $av = Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue
    if ($av) { R 'Antivirus đã đăng ký' (($av.displayName | Select-Object -Unique) -join ', ') $true }
    foreach ($p in Get-NetFirewallProfile -ErrorAction SilentlyContinue) { R "Tường lửa - $($p.Name)" $p.Enabled $p.Enabled }
    $uac = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue).EnableLUA
    R 'UAC (User Account Control)' $(if ($uac -eq 1) { 'Bật' } else { 'TẮT' }) ($uac -eq 1)
    $smb1 = (Get-SmbServerConfiguration -ErrorAction SilentlyContinue).EnableSMB1Protocol
    R 'SMBv1 (giao thức cũ, dễ bị tấn công)' $(if ($smb1) { 'Bật' } else { 'Tắt' }) (-not $smb1)
    $sb = $(try { Confirm-SecureBootUEFI -ErrorAction Stop } catch { $null })
    R 'Secure Boot' $(if ($null -eq $sb) { 'Không hỗ trợ / BIOS cũ' } elseif ($sb) { 'Bật' } else { 'Tắt' }) ([bool]$sb)
    $tpm = Get-CimInstance -Namespace root/cimv2/Security/MicrosoftTpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue
    R 'TPM' $(if ($tpm) { "Có (bật: $($tpm.IsEnabled_InitialValue), phiên bản $(($tpm.SpecVersion -split ',')[0])" + ')' } else { 'Không tìm thấy' }) ([bool]$tpm)
    $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
    R "BitLocker ổ $env:SystemDrive" $(if ($bl) { "$($bl.ProtectionStatus) ($($bl.VolumeStatus))" } else { 'Không có' }) ($bl.ProtectionStatus -eq 'On')
    $rdp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -ErrorAction SilentlyContinue).fDenyTSConnections
    R 'Remote Desktop' $(if ($rdp -eq 0) { 'Đang BẬT' } else { 'Tắt' }) $true
    $usb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR' -ErrorAction SilentlyContinue).Start
    R 'USB lưu trữ' $(if ($usb -eq 4) { 'Đang CHẶN' } else { 'Cho phép' }) $true
    $last = Get-HotFix -ErrorAction SilentlyContinue | Where-Object InstalledOn | Sort-Object InstalledOn -Descending | Select-Object -First 1
    R 'Bản cập nhật Windows gần nhất' $(if ($last) { "$($last.HotFixID) - $($last.InstalledOn.ToString('dd/MM/yyyy'))" } else { 'Không rõ' }) ($last -and $last.InstalledOn -gt (Get-Date).AddDays(-45))
    Show $rows
    $adm = ([Security.Principal.SecurityIdentifier]'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
    Head "THÀNH VIÊN NHÓM QUẢN TRỊ ($adm)"
    try { Show (Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | Select-Object Name, ObjectClass, PrincipalSource) } catch { net localgroup "$adm" }
}
'SEC_DEF_UPDATE' { Head 'CẬP NHẬT MẪU VIRUS DEFENDER'; Update-MpSignature -ErrorAction SilentlyContinue; Show (Get-MpComputerStatus | Select-Object AntivirusSignatureVersion, AntivirusSignatureLastUpdated); Ok 'Xong.' }
'SEC_FULLSCAN' { Head 'QUÉT VIRUS TOÀN BỘ MÁY (Defender, có thể mất 1-3 giờ)'; Start-MpScan -ScanType FullScan; Show (Get-MpThreatDetection -ErrorAction SilentlyContinue | Select-Object -Last 20 InitialDetectionTime, ThreatID, Resources); Ok 'Đã quét xong.' }
'SEC_THREATS' {
    Head 'MỐI ĐE DỌA DEFENDER ĐÃ PHÁT HIỆN'
    $t = Get-MpThreat -ErrorAction SilentlyContinue
    if ($t) { Show ($t | Select-Object ThreatName, SeverityID, IsActive, @{n = 'Vị trí'; e = { $_.Resources -join '; ' } }) } else { Ok 'Không có mối đe dọa nào được ghi nhận.' }
}
'SEC_FW_ON' { Head 'BẬT TƯỜNG LỬA'; Set-NetFirewallProfile -Profile Domain, Private, Public -Enabled True; Show (Get-NetFirewallProfile | Select-Object Name, Enabled); Ok 'Đã bật tường lửa cho mọi profile.' }
'SEC_USB' {
    $v = if ($Arg -eq 'block') { 4 } else { 3 }
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR' -Name Start -Value $v -Type DWord
    Ok $(if ($v -eq 4) { 'Đã CHẶN USB lưu trữ (USB đang cắm cần rút ra cắm lại). Chuột/bàn phím USB không bị ảnh hưởng.' } else { 'Đã cho phép USB lưu trữ.' })
}
'SEC_SMB1_OFF' {
    Head 'TẮT SMBv1'
    Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force -ErrorAction SilentlyContinue
    Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart -ErrorAction SilentlyContinue | Out-Null
    Ok 'Đã tắt SMBv1. Máy in/NAS rất cũ chỉ hỗ trợ SMBv1 sẽ không truy cập được nữa.'
}
'SEC_LOGON_FAIL' {
    Head 'ĐĂNG NHẬP THẤT BẠI (7 NGÀY QUA)'
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 300 -ErrorAction SilentlyContinue
    if (-not $ev) { Ok 'Không có lần đăng nhập thất bại nào.'; break }
    $rows = foreach ($e in $ev) { $x = [xml]$e.ToXml(); $d = @{}; foreach ($n in $x.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }; [PSCustomObject]@{ Time = $e.TimeCreated; User = "$($d.TargetDomainName)\$($d.TargetUserName)"; From = "$($d.WorkstationName) $($d.IpAddress)"; Type = $d.LogonType } }
    Show ($rows | Group-Object User | Sort-Object Count -Descending | Select-Object Count, Name -First 15)
    Show ($rows | Select-Object -First 30)
}
'SEC_AUTORUNS' {
    Head 'CHƯƠNG TRÌNH TỰ CHẠY KHI KHỞI ĐỘNG'
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'
    $rows = foreach ($k in $keys) { $p = Get-ItemProperty $k -ErrorAction SilentlyContinue; if ($p) { foreach ($v in $p.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }) { [PSCustomObject]@{ Nguồn = ($k -replace 'HKEY_LOCAL_MACHINE', 'HKLM' -replace 'Microsoft.PowerShell.Core\\Registry::', ''); Tên = $v.Name; Lệnh = $v.Value } } } }
    foreach ($d in [Environment]::GetFolderPath('CommonStartup'), [Environment]::GetFolderPath('Startup')) { Get-ChildItem $d -File -ErrorAction SilentlyContinue | ForEach-Object { $rows += [PSCustomObject]@{ Nguồn = 'Startup folder'; Tên = $_.Name; Lệnh = $_.FullName } } }
    Show $rows
    Head 'SCHEDULED TASK KHÔNG PHẢI CỦA MICROSOFT'
    Show (Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' } | Select-Object TaskName, State, @{n = 'Lệnh'; e = { ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join '; ' } })
}
'SEC_USB_HISTORY' {
    Head 'THIẾT BỊ USB LƯU TRỮ ĐÃ TỪNG CẮM VÀO MÁY'
    $rows = Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Enum\USBSTOR\*\*' -ErrorAction SilentlyContinue | ForEach-Object { $p = Get-ItemProperty $_.PSPath; [PSCustomObject]@{ 'Thiết bị' = $p.FriendlyName; Serial = $_.PSChildName } }
    if ($rows) { Show $rows } else { Ok 'Không có dữ liệu.' }
}

# ============================== SAO LƯU, CHUYỂN MÁY ==============================
'BK_USER' {
    if (-not $Arg) { Warn 'Chưa chọn thư mục đích.'; break }
    $prof = Get-ConsoleUserProfile
    $dest = Join-Path $Arg ("Backup_{0}_{1}_{2}" -f $env:COMPUTERNAME, (Split-Path $prof -Leaf), (Get-Date -Format 'yyyyMMdd_HHmm'))
    Head "SAO LƯU DỮ LIỆU NGƯỜI DÙNG: $prof -> $dest"
    $items = 'Desktop', 'Documents', 'Pictures', 'Downloads', 'Favorites', 'Videos', 'Music',
        'AppData\Local\Google\Chrome\User Data\Default\Bookmarks', 'AppData\Local\Microsoft\Edge\User Data\Default\Bookmarks',
        'AppData\Local\CocCoc\Browser\User Data\Default\Bookmarks', 'AppData\Roaming\Microsoft\Signatures', 'AppData\Roaming\Microsoft\Templates',
        'AppData\Local\Packages\Microsoft.MicrosoftStickyNotes_8wekyb3d8bbwe\LocalState'
    foreach ($i in $items) {
        $src = Join-Path $prof $i
        if (-not (Test-Path -LiteralPath $src)) { continue }
        if ((Get-Item -LiteralPath $src -Force).PSIsContainer) {
            Write-Host "-> $i"
            robocopy "$src" "$(Join-Path $dest $i)" /E /R:1 /W:1 /XJ /NFL /NDL /NP /XF desktop.ini ~$* *.tmp | Select-String -Pattern 'Files :|Bytes :|Tệp|Byte' | ForEach-Object { Write-Host "   $_" }
        } else {
            New-Item -ItemType Directory -Force -Path (Split-Path (Join-Path $dest $i)) | Out-Null
            Copy-Item -LiteralPath $src (Join-Path $dest $i) -Force; Write-Host "-> $i"
        }
    }
    Get-ChildItem $prof -Recurse -Include *.pst -File -ErrorAction SilentlyContinue | Select-Object -First 20 | ForEach-Object { Warn "File Outlook .pst (không tự chép, hãy đóng Outlook rồi chép tay nếu cần): $($_.FullName)" }
    Ok "Đã sao lưu vào: $dest"
}
'BK_RESTORE' {
    if (-not $Arg -or -not (Test-Path -LiteralPath $Arg)) { Warn 'Thư mục sao lưu không hợp lệ.'; break }
    $prof = Get-ConsoleUserProfile
    Head "KHÔI PHỤC DỮ LIỆU: $Arg -> $prof"
    robocopy "$Arg" "$prof" /E /R:1 /W:1 /XJ /NFL /NDL /NP | Select-String -Pattern 'Files :|Bytes :|Tệp|Byte' | ForEach-Object { Write-Host "   $_" }
    Ok 'Đã khôi phục (file trùng tên được ghi đè bằng bản sao lưu nếu mới hơn).'
}
'BK_WIFI_EXPORT' { $d = Join-Path $OUT "WiFi_$env:COMPUTERNAME"; New-Item -ItemType Directory -Force -Path $d | Out-Null; netsh wlan export profile key=clear folder="$d"; Ok "Đã xuất vào: $d (chứa mật khẩu, hãy giữ cẩn thận)" }
'BK_WIFI_IMPORT' {
    if (-not (Test-Path -LiteralPath $Arg)) { Warn 'Thư mục không hợp lệ.'; break }
    foreach ($f in Get-ChildItem -LiteralPath $Arg -Filter *.xml) { netsh wlan add profile filename="$($f.FullName)" user=all }
    Ok 'Đã nhập các Wi-Fi.'
}
'BK_DRIVERS' {
    $d = Join-Path $OUT "Drivers_$env:COMPUTERNAME"
    Head "SAO LƯU DRIVER -> $d"
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $r = Export-WindowsDriver -Online -Destination $d -ErrorAction SilentlyContinue
    Ok "Đã sao lưu $(@($r).Count) driver. Cài lại: chuột phải file .inf > Install, hoặc pnputil /add-driver `"$d\*.inf`" /subdirs /install"
}
'BK_APPS_EXPORT' {
    $f = Join-Path $OUT "Apps_$env:COMPUTERNAME.json"
    Head 'XUẤT DANH SÁCH PHẦN MỀM (winget export)'
    winget export -o "$f" --accept-source-agreements
    Ok "Đã xuất: $f  (dùng 'Nhập danh sách phần mềm' trên máy mới để cài lại)"
}
'BK_APPS_IMPORT' {
    if (-not (Test-Path -LiteralPath $Arg)) { Warn 'Không thấy file .json'; break }
    Head 'CÀI LẠI PHẦN MỀM TỪ DANH SÁCH (winget import)'
    winget import -i "$Arg" --accept-source-agreements --accept-package-agreements --ignore-unavailable
}
'BK_PRINTERS' {
    $f = Join-Path $OUT "Printers_$env:COMPUTERNAME.printerExport"
    Head 'SAO LƯU MÁY IN (driver, cổng, hàng đợi)'
    & "$env:windir\System32\spool\tools\PrintBrm.exe" -b -f "$f"
    Ok "File: $f  (khôi phục: PrintBrm.exe -r -f <file>, hoặc mở printmanagement.msc)"
}

# ============================== PHẦN CỨNG ==============================
'HW_RAM' {
    Head 'CHI TIẾT RAM'
    $m = Get-CimInstance Win32_PhysicalMemory
    Show ($m | Select-Object BankLabel, DeviceLocator, @{n = 'Dung lượng'; e = { GB $_.Capacity } }, @{n = 'Tốc độ'; e = { "$($_.ConfiguredClockSpeed) MHz" } }, Manufacturer, PartNumber)
    $arr = Get-CimInstance Win32_PhysicalMemoryArray
    Write-Host "Số khe: $($arr.MemoryDevices)  -  Đang dùng: $(@($m).Count)  -  Hỗ trợ tối đa: $(GB ($arr.MaxCapacityEx * 1KB))"
}
'HW_MONITOR' {
    Head 'MÀN HÌNH ĐANG KẾT NỐI'
    $dec = { param($a) if ($a) { ([string]::new([char[]]($a | Where-Object { $_ -ne 0 }))).Trim() } }
    Show (Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction SilentlyContinue | Select-Object @{n = 'Hãng'; e = { & $dec $_.ManufacturerName } }, @{n = 'Model'; e = { & $dec $_.UserFriendlyName } }, @{n = 'Serial'; e = { & $dec $_.SerialNumberID } }, @{n = 'Năm SX'; e = { $_.YearOfManufacture } })
    Show (Get-CimInstance Win32_VideoController | Select-Object Name, @{n = 'Độ phân giải'; e = { "$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution) @$($_.CurrentRefreshRate)Hz" } }, DriverVersion)
}
'HW_ENERGY' { $f = Join-Path $OUT 'energy-report.html'; Head 'PHÂN TÍCH ĐIỆN NĂNG (60 giây)'; powercfg /energy /output "$f" /duration 60; if (Test-Path $f) { Start-Process $f } }
'HW_DISKSPEED' { Head "ĐO TỐC ĐỘ Ổ $Arg (winsat)"; winsat disk -drive ($Arg.TrimEnd(':', '\')) }
'HW_BATTERY_HEALTH' {
    Head 'ĐỘ CHAI PIN'
    $s = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
    $f = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $s -or -not $f) { Warn 'Không có pin hoặc không đọc được.'; break }
    $pct = [math]::Round($f.FullChargedCapacity * 100 / $s.DesignedCapacity, 1)
    Write-Host "Dung lượng thiết kế : $($s.DesignedCapacity) mWh"
    Write-Host "Sạc đầy hiện tại    : $($f.FullChargedCapacity) mWh"
    if ($pct -ge 80) { Ok "Pin còn $pct% so với ban đầu (tốt)" } elseif ($pct -ge 60) { Warn "Pin còn $pct% (đã chai)" } else { Warn "Pin còn $pct% (chai nhiều, nên thay)" }
}

# ============================== WINDOWS (BỔ SUNG) ==============================
'WN_PENDING' {
    Head 'MÁY CÓ ĐANG CHỜ KHỞI ĐỘNG LẠI?'
    $r = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $r += 'Windows Update / CBS' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $r += 'Windows Update' }
    if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue).PendingFileRenameOperations) { $r += 'Đổi tên/xóa file khi khởi động' }
    $cn = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName; $an = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName').ComputerName
    if ($cn -ne $an) { $r += "Đổi tên máy ($an -> $cn)" }
    if ($r) { Warn "CẦN khởi động lại: $($r -join ', ')" } else { Ok 'Không có thay đổi nào đang chờ khởi động lại.' }
    $os = Get-CimInstance Win32_OperatingSystem; Write-Host "Khởi động lần cuối: $($os.LastBootUpTime)"
}
'WN_UPDATE_INSTALL' {
    Head 'TÌM VÀ CÀI BẢN CẬP NHẬT WINDOWS'
    $s = New-Object -ComObject Microsoft.Update.Session
    Write-Host 'Đang tìm bản cập nhật (vài phút)...'
    $res = $s.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
    if ($res.Updates.Count -eq 0) { Ok 'Máy đã được cập nhật đầy đủ.'; break }
    $col = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $res.Updates) { if (-not $u.EulaAccepted) { $u.AcceptEula() }; [void]$col.Add($u); Write-Host "  + $($u.Title)" }
    Write-Host "Đang tải $($col.Count) bản cập nhật..."
    $d = $s.CreateUpdateDownloader(); $d.Updates = $col; [void]$d.Download()
    Write-Host 'Đang cài...'
    $i = $s.CreateUpdateInstaller(); $i.Updates = $col; $r = $i.Install()
    for ($k = 0; $k -lt $col.Count; $k++) { $c = $r.GetUpdateResult($k).ResultCode; Write-Host ("  [{0}] {1}" -f $(switch ($c) { 2 { 'OK' } 3 { 'OK*' } 4 { 'LỖI' } default { $c } }), $col.Item($k).Title) }
    if ($r.RebootRequired) { Warn 'Cần khởi động lại máy để hoàn tất.' } else { Ok 'Hoàn tất.' }
}
'WN_UPDATE_HISTORY' {
    Head 'LỊCH SỬ CẬP NHẬT (30 bản gần nhất)'
    $s = New-Object -ComObject Microsoft.Update.Session; $se = $s.CreateUpdateSearcher(); $n = $se.GetTotalHistoryCount()
    if ($n) { Show ($se.QueryHistory(0, [math]::Min(30, $n)) | Where-Object Title | Select-Object Date, @{n = 'Kết quả'; e = { switch ($_.ResultCode) { 2 { 'Thành công' } 3 { 'Thành công*' } 4 { 'Lỗi' } 5 { 'Hủy' } default { $_.ResultCode } } } }, Title) }
}
'WN_EVENTS' {
    Head 'LỖI HỆ THỐNG 24 GIỜ QUA (System + Application)'
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System', 'Application'; Level = 1, 2; StartTime = (Get-Date).AddHours(-24) } -MaxEvents 400 -ErrorAction SilentlyContinue
    if (-not $ev) { Ok 'Không có lỗi nào.'; break }
    Show ($ev | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 20 Count, @{n = 'Nguồn, ID'; e = { $_.Name } }, @{n = 'Nội dung'; e = { (($_.Group[0].Message -split "`n")[0]).Trim() } })
}
'WN_RESTART_IN' {
    $m = 0; if (-not [int]::TryParse($Arg, [ref]$m) -or $m -lt 1) { Warn 'Nhập số phút (>= 1).'; break }
    shutdown.exe /r /t ($m * 60) /c "Software Center: máy sẽ khởi động lại sau $m phút. Hãy lưu công việc."
    Ok "Đã hẹn khởi động lại sau $m phút. Hủy bằng mục 'Hủy hẹn giờ tắt/khởi động lại'."
}
'WN_SHUTDOWN_IN' {
    $m = 0; if (-not [int]::TryParse($Arg, [ref]$m) -or $m -lt 1) { Warn 'Nhập số phút (>= 1).'; break }
    shutdown.exe /s /t ($m * 60) /c "Software Center: máy sẽ tắt sau $m phút."
    Ok "Đã hẹn tắt máy sau $m phút."
}
'WN_CANCEL_SHUTDOWN' { shutdown.exe /a; Ok 'Đã hủy hẹn giờ (nếu có).' }
'WN_TIMEZONE_VN' { tzutil /s 'SE Asia Standard Time'; w32tm /resync /force 2>$null; Ok "Múi giờ: $(tzutil /g) (UTC+7 Hà Nội, Bangkok)" }
'WN_LOCALUSERS' {
    Head 'TÀI KHOẢN TRÊN MÁY'
    Show (Get-LocalUser | Select-Object Name, Enabled, LastLogon, PasswordExpires, Description)
}
'WN_USER_ADD' {
    $u, $p = $Arg -split '\|', 2
    if (-not $u -or -not $p) { Warn 'Nhập theo dạng  tên|mật khẩu'; break }
    try {
        New-LocalUser -Name $u.Trim() -Password (ConvertTo-SecureString $p -AsPlainText -Force) -PasswordNeverExpires -ErrorAction Stop | Out-Null
        Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $u.Trim() -ErrorAction SilentlyContinue
        Ok "Đã tạo tài khoản thường: $($u.Trim())"
    } catch { Warn $_.Exception.Message }
}
'WN_USER_RESETPW' {
    $u, $p = $Arg -split '\|', 2
    if (-not $u -or -not $p) { Warn 'Nhập theo dạng  tên|mật khẩu mới'; break }
    try { Set-LocalUser -Name $u.Trim() -Password (ConvertTo-SecureString $p -AsPlainText -Force) -ErrorAction Stop; Ok "Đã đặt lại mật khẩu cho $($u.Trim())" } catch { Warn $_.Exception.Message }
}
'WN_PRINTERS' {
    Head 'MÁY IN TRÊN MÁY'
    Show (Get-Printer -ErrorAction SilentlyContinue | Select-Object Name, DriverName, PortName, Shared, @{n = 'Mặc định'; e = { if ((Get-CimInstance Win32_Printer -Filter "Name='$($_.Name -replace "'", "''")'").Default) { 'x' } } })
    Head 'LỆNH IN ĐANG CHỜ'
    $j = Get-Printer -ErrorAction SilentlyContinue | ForEach-Object { Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue }
    if ($j) { Show ($j | Select-Object PrinterName, DocumentName, UserName, JobStatus, SubmittedTime) } else { Ok 'Không có lệnh in nào đang chờ.' }
}

# ============================== OFFICE, OUTLOOK ==============================
'OF_UPDATE' {
    $c2r = "$env:CommonProgramFiles\Microsoft Shared\ClickToRun\OfficeC2RClient.exe"
    if (-not (Test-Path $c2r)) { Warn 'Không phải Office Click-to-Run (Microsoft 365/2019/2021/2024).'; break }
    & $c2r /update user displaylevel=false forceappshutdown=false; Ok 'Đã yêu cầu Office cập nhật (chạy nền, xem trong File > Account).'
}
'OF_SIGNOUT' {
    Head 'ĐĂNG XUẤT TÀI KHOẢN OFFICE (dùng khi đổi license/tài khoản)'
    Stop-Office
    $prof = Get-ConsoleUserProfile
    foreach ($k in 'HKCU:\Software\Microsoft\Office\16.0\Common\Identity\Identities', 'HKCU:\Software\Microsoft\Office\16.0\Common\Identity\Profiles') { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($d in 'AppData\Local\Microsoft\Office\16.0\Licensing', 'AppData\Local\Microsoft\Office\Licenses') { Clear-Folder (Join-Path $prof $d) | Out-Null }
    cmdkey /list | Select-String 'MicrosoftOffice' | ForEach-Object { $t = ($_ -split 'target=')[-1].Trim(); cmdkey /delete:"$t" | Out-Null; Write-Host "  Đã xóa thông tin đăng nhập: $t" }
    Ok 'Đã xóa tài khoản và license đang lưu. Mở lại Word/Excel để đăng nhập tài khoản mới.'
}
'OF_ADDINS' {
    Head 'ADD-IN COM CỦA OFFICE'
    $rows = foreach ($app in 'Excel', 'Word', 'Outlook', 'PowerPoint') {
        foreach ($root in "HKCU:\Software\Microsoft\Office\$app\Addins", "HKLM:\Software\Microsoft\Office\$app\Addins", "HKLM:\Software\WOW6432Node\Microsoft\Office\$app\Addins") {
            Get-ChildItem $root -ErrorAction SilentlyContinue | ForEach-Object { $p = Get-ItemProperty $_.PSPath; [PSCustomObject]@{ App = $app; 'Add-in' = $(if ($p.FriendlyName) { $p.FriendlyName } else { $_.PSChildName }); LoadBehavior = $p.LoadBehavior; 'Trạng thái' = $(if ($p.LoadBehavior -band 1) { 'Đang bật' } else { 'Tắt' }) } }
        }
    }
    if ($rows) { Show $rows } else { Ok 'Không có add-in COM.' }
    Write-Host 'Gợi ý: Office chậm/treo khi mở -> chạy Office ở chế độ an toàn để thử tắt add-in.'
}
'OF_SAFE' { $exe = @{ excel = 'EXCEL.EXE'; word = 'WINWORD.EXE'; outlook = 'OUTLOOK.EXE' }[$Arg]; $p = Get-OfficeRoots | ForEach-Object { Join-Path $_ $exe } | Where-Object { Test-Path $_ } | Select-Object -First 1; if ($p) { Start-Process $p '/safe'; Ok "Đã mở $exe ở chế độ an toàn (/safe)." } else { Warn "Không tìm thấy $exe" } }
'OF_OUTLOOK_RESETNAV' { Get-Process OUTLOOK -ErrorAction SilentlyContinue | Stop-Process -Force; $p = Get-OfficeRoots | ForEach-Object { Join-Path $_ 'OUTLOOK.EXE' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if ($p) { Start-Process $p '/resetnavpane'; Ok 'Đã mở Outlook với khung điều hướng được đặt lại.' } else { Warn 'Không tìm thấy Outlook.' } }
'OF_OUTLOOK_PROFILE' { $c = Get-OfficeRoots | ForEach-Object { Join-Path $_ 'MLCFG32.CPL' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if ($c) { Start-Process control.exe "`"$c`""; Ok 'Đã mở Mail (Microsoft Outlook) - quản lý profile.' } else { Warn 'Không tìm thấy MLCFG32.CPL' } }

# ============================== CẤU HÌNH CHIA SẺ CỦA ADMIN ==============================
'SHARE_SETUP' {
    # Tạo thư mục chia sẻ trên máy Admin: Config (mọi người đọc), KetQua (mọi người ghi)
    $root = 'C:\SoftwareCenterShare'
    $share = 'SoftwareCenter$'
    Head "TẠO THƯ MỤC CHIA SẺ \\$Arg\$share"
    foreach ($d in $root, "$root\Config", "$root\KetQua") { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    $every = ([Security.Principal.SecurityIdentifier]'S-1-1-0').Translate([Security.Principal.NTAccount]).Value
    icacls.exe "$root" /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-1-0:(OI)(CI)RX' | Out-Null
    icacls.exe "$root\KetQua" /grant '*S-1-1-0:(OI)(CI)M' | Out-Null
    if (-not (Get-SmbShare -Name $share -ErrorAction SilentlyContinue)) {
        New-SmbShare -Name $share -Path $root -FullAccess $every -Description 'Software Center - cấu hình và kết quả kiểm kê' | Out-Null
        Ok "Đã tạo share $share"
    } else { Ok "Share $share đã có sẵn" }
    Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28502' -ErrorAction SilentlyContinue   # File and Printer Sharing
    Ok 'Đã mở tường lửa cho File and Printer Sharing.'
    Write-Host "Cấu hình : \\$Arg\$share\Config\inventory.json"
    Write-Host "Kết quả  : \\$Arg\$share\KetQua"
    Write-Host 'Lưu ý: máy trong Workgroup (không có domain) cần đăng nhập được vào máy này (cùng tài khoản/mật khẩu hoặc bật truy cập khách).'
}

default { Warn "Không có công cụ: $Action" ; exit 1 }
}
