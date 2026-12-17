param([string]$ConfigFile, [switch]$Popup, [string]$ResultFile = '')
# =====================================================================
#  Kiểm kê máy: kiểm tra các mục bắt buộc (ứng dụng, app Store, dịch vụ,
#  website, đường dẫn, tiến trình) theo cấu hình của Admin, thu thập
#  thông tin phần cứng/phần mềm rồi xuất CSV về thư mục Admin chọn.
#  -Popup     : chế độ file .exe phát cho người dùng (tự hiện kết quả)
#  -ResultFile: ghi kết quả JSON để giao diện Software Center thông báo
#  Cấu hình có ConfigServer (\\IP-admin\SoftwareCenter$) thì luôn lấy bản mới nhất từ đó.
# =====================================================================
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
$en = ($env:SC_LANG -eq 'en')
# Icon riêng trên taskbar (không hiện icon PowerShell)
try {
    Add-Type -Namespace SC -Name Shell -ErrorAction Stop -MemberDefinition '[System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);'
    [void][SC.Shell]::SetCurrentProcessExplicitAppUserModelID('SoftwareCenter.Inventory')
} catch { }

$cfg = [PSCustomObject]@{
    OutputPath = ''; ConfigServer = ''; RequireAll = $true; Overwrite = $false; LocalFallback = $true; Lang = ''
    Checks = @()
    Apps = @()
}
function Merge-Config($path) {
    $j = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $j.PSObject.Properties) { $cfg | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force }
}
$cfgSource = ''
if ($ConfigFile -and (Test-Path -LiteralPath $ConfigFile)) {
    try { Merge-Config $ConfigFile; $cfgSource = $ConfigFile } catch { Write-Host "[!] Config: $($_.Exception.Message)" }
}
# Lấy cấu hình mới nhất từ máy Admin (nếu có)
if ($cfg.ConfigServer) {
    $remote = Join-Path $cfg.ConfigServer 'Config\inventory.json'
    try { if (Test-Path -LiteralPath $remote) { Merge-Config $remote; $cfgSource = $remote } } catch { }
}
if (-not $env:SC_LANG -and $cfg.Lang) { $en = ($cfg.Lang -eq 'en') }
function T($vi, $enText) { if ($en) { $enText } else { $vi } }

# Danh sách kiểm tra: định dạng mới (Checks) + tương thích định dạng cũ (Apps: Name/Keywords)
$checks = New-Object System.Collections.ArrayList
foreach ($c in @($cfg.Checks)) { if ($c.Name) { [void]$checks.Add([PSCustomObject]@{ Name = "$($c.Name)"; Type = $(if ($c.Type) { "$($c.Type)" } else { 'App' }); Match = $(if ($c.Match) { "$($c.Match)" } else { "$($c.Name)" }) }) } }
foreach ($a in @($cfg.Apps)) { if ($a.Name -and -not ($checks | Where-Object { $_.Name -eq $a.Name })) { [void]$checks.Add([PSCustomObject]@{ Name = "$($a.Name)"; Type = 'App'; Match = $(if ($a.Keywords) { "$($a.Keywords)" } else { "$($a.Name)" }) }) } }

# ---------- Cửa sổ chờ (chế độ .exe) ----------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue
$iconPath = Join-Path $PSScriptRoot 'app.ico'
function Get-AppIcon { if (Test-Path $iconPath) { try { return [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $iconPath)) } catch { } }; $null }
$splash = $null
function Pump { if ($splash) { try { $splash.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [Action] {}) } catch { } } }
if ($Popup) {
    $sx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Width="380" SizeToContent="Height" WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowInTaskbar="True" Title="Software Center">
  <Border Background="White" CornerRadius="14" BorderBrush="#E2E8F0" BorderThickness="1" Padding="22" Margin="12">
    <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="2" Opacity="0.25"/></Border.Effect>
    <StackPanel>
      <TextBlock Text="$(T 'Đang kiểm kê máy' 'Checking this computer')" FontFamily="Segoe UI" FontSize="16" FontWeight="SemiBold" Foreground="#0F172A"/>
      <TextBlock Text="$env:COMPUTERNAME - $(T 'vui lòng đợi vài giây...' 'please wait a few seconds...')" FontFamily="Segoe UI" Foreground="#64748B" Margin="0,4,0,12"/>
      <ProgressBar IsIndeterminate="True" Height="5" Foreground="#4F46E5" Background="#E2E8F0" BorderThickness="0"/>
    </StackPanel>
  </Border>
</Window>
"@
    try { $splash = [Windows.Markup.XamlReader]::Parse($sx); $ic = Get-AppIcon; if ($ic) { $splash.Icon = $ic }; $splash.Show(); Pump } catch { $splash = $null }
}

$items = New-Object System.Collections.ArrayList
$script:lines = New-Object System.Collections.ArrayList
function Say($t) { Write-Host $t; [void]$script:lines.Add($t) }

# ---------- Kết quả: JSON cho giao diện + hộp thông báo đẹp cho chế độ .exe ----------
function Show-Result($code, $title, $msg) {
    if ($splash) { $splash.Close(); $splash = $null }
    $color = switch ($code) { 0 { '#16A34A' } 2 { '#D97706' } default { '#DC2626' } }
    $glyph = switch ($code) { 0 { [char]0xE73E } 2 { [char]0xE7BA } default { [char]0xE711 } }
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="500" SizeToContent="Height" MaxHeight="720" WindowStartupLocation="CenterScreen" ResizeMode="NoResize" Topmost="True"
        FontFamily="Segoe UI" FontSize="13" Background="White" Title="Software Center - $(T 'Kiểm kê máy' 'Computer inventory')">
  <DockPanel Margin="0">
    <Border DockPanel.Dock="Top" Background="$color" Padding="22,18">
      <DockPanel>
        <Border DockPanel.Dock="Left" Width="44" Height="44" CornerRadius="22" Background="#33FFFFFF" Margin="0,0,14,0">
          <TextBlock Text="$glyph" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="22" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock x:Name="H" FontSize="17" FontWeight="Bold" Foreground="White" TextWrapping="Wrap"/>
          <TextBlock Text="$env:COMPUTERNAME  ·  $env:USERNAME" Foreground="White" Opacity="0.9"/>
        </StackPanel>
      </DockPanel>
    </Border>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="20,8,20,18">
      <Button x:Name="Ok" Content="OK" Width="110" Padding="0,7" IsDefault="True" IsCancel="True"/>
    </StackPanel>
    <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="20,14,20,0">
      <StackPanel>
        <StackPanel x:Name="List"/>
        <TextBlock x:Name="M" TextWrapping="Wrap" Foreground="#334155" Margin="0,12,0,0"/>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>
"@
    try {
        $w = [Windows.Markup.XamlReader]::Parse($x)
        $ic = Get-AppIcon; if ($ic) { $w.Icon = $ic }
        $w.FindName('H').Text = $title
        $w.FindName('M').Text = $msg
        $list = $w.FindName('List')
        $bc = New-Object System.Windows.Media.BrushConverter
        foreach ($it in $items) {
            $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,3'
            $g = New-Object System.Windows.Controls.TextBlock
            $g.Text = if ($it.Ok) { [char]0xE73E } else { [char]0xE711 }
            $g.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $g.FontSize = 14; $g.Width = 24; $g.VerticalAlignment = 'Center'
            $g.Foreground = $bc.ConvertFromString($(if ($it.Ok) { '#16A34A' } else { '#DC2626' }))
            [System.Windows.Controls.DockPanel]::SetDock($g, 'Left'); [void]$row.Children.Add($g)
            $t = New-Object System.Windows.Controls.TextBlock
            $t.Text = "$($it.Name)  ($($it.TypeText))"; $t.FontWeight = 'SemiBold'; $t.TextWrapping = 'Wrap'
            $sp = New-Object System.Windows.Controls.StackPanel; [void]$sp.Children.Add($t)
            $d = New-Object System.Windows.Controls.TextBlock; $d.Text = $it.Detail; $d.Foreground = $bc.ConvertFromString('#64748B'); $d.FontSize = 12; $d.TextWrapping = 'Wrap'
            [void]$sp.Children.Add($d); [void]$row.Children.Add($sp)
            [void]$list.Children.Add($row)
        }
        $w.FindName('Ok').Add_Click({ $w.Close() }.GetNewClosure())
        [void]$w.ShowDialog()
    } catch {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.MessageBox]::Show("$title`r`n`r`n$msg", 'Software Center') | Out-Null
    }
}
function Finish($code, $title, $msg) {
    Say $title; if ($msg) { Say $msg }
    $missing = @($items | Where-Object { -not $_.Ok } | ForEach-Object { $_.Name })
    if ($ResultFile) {
        $r = [PSCustomObject]@{ Code = $code; Computer = $env:COMPUTERNAME; Title = $title; Message = $msg; Missing = $missing; Items = @($items); Output = $script:outFile; ConfigSource = $cfgSource }
        [IO.File]::WriteAllText($ResultFile, ($r | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
    }
    if ($Popup) { Show-Result $code $title $msg }
    exit $code
}
function Test-Kw($text, $kws) {
    if (-not $text) { return $false }
    foreach ($k in $kws) { if ($text.IndexOf($k, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true } }
    $false
}

# ---------- 1. Kiểm tra các mục bắt buộc ----------
$services = @(Get-Service -ErrorAction SilentlyContinue)
$installed = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName })
$appx = $null
$typeText = @{ App = (T 'Ứng dụng' 'Application'); Store = (T 'App Store' 'Store app'); Service = (T 'Dịch vụ' 'Service'); Web = 'Website'; Path = (T 'Đường dẫn' 'Path'); Process = (T 'Tiến trình' 'Process') }
$appCols = [ordered]@{}
Say "$(T 'Máy' 'Computer'): $env:COMPUTERNAME  -  $(T 'Người dùng' 'User'): $env:USERNAME"
foreach ($c in $checks) {
    Pump
    $kws = @(("$($c.Match)" -split '[,;]') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $kws) { $kws = @($c.Name) }
    $ok = $false; $detail = ''
    switch ($c.Type) {
        'Store' {
            if ($null -eq $appx) { $appx = @(try { Get-AppxPackage -AllUsers -ErrorAction Stop } catch { Get-AppxPackage -ErrorAction SilentlyContinue }) }
            $hit = @($appx | Where-Object { (Test-Kw $_.Name $kws) -or (Test-Kw $_.PackageFamilyName $kws) })
            $ok = [bool]$hit; $detail = if ($hit) { ($hit | ForEach-Object { "$($_.Name) $($_.Version)" } | Select-Object -Unique) -join ' | ' } else { '' }
        }
        'Service' {
            $hit = @($services | Where-Object { (Test-Kw $_.Name $kws) -or (Test-Kw $_.DisplayName $kws) })
            $ok = [bool]$hit; $detail = ($hit | ForEach-Object { "$($_.Name): $($_.Status)" }) -join ' | '
        }
        'Web' {
            foreach ($u in $kws) {
                $url = if ($u -match '^https?://') { $u } else { "https://$u" }
                try {
                    $req = [Net.HttpWebRequest]::Create($url); $req.Timeout = 10000; $req.Method = 'GET'; $req.AllowAutoRedirect = $true; $req.UseDefaultCredentials = $true
                    $resp = $req.GetResponse(); $code = [int]$resp.StatusCode; $resp.Close()
                } catch [Net.WebException] { $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }; if (-not $code) { $detail = $_.Exception.Message } }
                catch { $code = 0; $detail = $_.Exception.Message }
                if ($code -gt 0 -and $code -lt 500) { $ok = $true; $detail = "$url -> HTTP $code" } elseif (-not $detail) { $detail = "$url -> HTTP $code" }
                if ($ok) { break }
            }
        }
        'Path' {
            $hit = @($kws | Where-Object { Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($_)) })
            $ok = [bool]$hit; $detail = ($hit | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_) }) -join ' | '
        }
        'Process' {
            $hit = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { Test-Kw $_.ProcessName ($kws | ForEach-Object { $_ -replace '\.exe$', '' }) })
            $ok = [bool]$hit; $detail = ($hit.ProcessName | Select-Object -Unique) -join ', '
        }
        default {
            $svc = @($services | Where-Object { (Test-Kw $_.Name $kws) -or (Test-Kw $_.DisplayName $kws) })
            $reg = @($installed | Where-Object { Test-Kw $_.DisplayName $kws })
            $ok = ($svc.Count + $reg.Count) -gt 0
            $detail = (@($reg | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)".Trim() } | Select-Object -Unique) + @($svc | ForEach-Object { "$($_.Name): $($_.Status)" })) -join ' | '
            if ($kws | Where-Object { $_ -match 'zabbix' }) {
                $conf = @('Zabbix Agent\zabbix_agentd.conf', 'Zabbix Agent\conf\zabbix_agentd.conf', 'Zabbix Agent 2\zabbix_agent2.conf', 'Zabbix Agent 2\conf\zabbix_agent2.conf') |
                    ForEach-Object { Join-Path $env:ProgramFiles $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
                $vals = @{ Server = 'Not detected'; ServerActive = 'Not detected'; Hostname = 'Not detected' }
                if ($conf) { foreach ($line in Get-Content $conf -ErrorAction SilentlyContinue) { if ($line -match '^\s*(Server|ServerActive|Hostname)\s*=\s*(.+)$') { $vals[$matches[1]] = $matches[2].Trim() } } }
                $appCols['Zabbix Server'] = $vals.Server; $appCols['Zabbix ServerActive'] = $vals.ServerActive; $appCols['Zabbix Hostname'] = $vals.Hostname
            }
        }
    }
    if (-not $detail) { $detail = if ($ok) { (T 'Có' 'Found') } else { (T 'Không tìm thấy' 'Not found') } }
    [void]$items.Add([PSCustomObject]@{ Name = $c.Name; Type = $c.Type; TypeText = $typeText["$($c.Type)"]; Ok = $ok; Detail = $detail })
    $appCols[$c.Name] = if ($ok) { 'Installed' } else { 'Not Installed' }
    $appCols["$($c.Name) Detail"] = $detail
    Say ('  [{0}] {1} ({2})' -f $(if ($ok) { 'OK' } else { 'X' }), $c.Name, $typeText["$($c.Type)"])
}
$missing = @($items | Where-Object { -not $_.Ok } | ForEach-Object { $_.Name })
$okTitle = if (-not $checks.Count) { (T 'Đã kiểm kê máy' 'Inventory completed') } elseif ($missing) { (T "Máy còn thiếu $($missing.Count)/$($checks.Count) mục bắt buộc" "Missing $($missing.Count) of $($checks.Count) required items") } else { (T "Máy đã cài đủ $($checks.Count)/$($checks.Count) mục bắt buộc" "All $($checks.Count) required items are installed") }
if ($missing -and $cfg.RequireAll) {
    Finish 2 $okTitle (T "Thiếu: $($missing -join ', ').`r`nHãy cài đủ rồi chạy lại Kiểm kê máy. CHƯA xuất file kiểm kê." "Missing: $($missing -join ', ').`r`nInstall them and run the inventory again. The inventory file was NOT exported.")
}

# ---------- 2. Thu thập thông tin máy ----------
Pump
$cs = Get-CimInstance Win32_ComputerSystem; $bios = Get-CimInstance Win32_BIOS
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1; $os = Get-CimInstance Win32_OperatingSystem
$win = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3')
$phys = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
if ($phys) {
    $diskType = ($phys | ForEach-Object { "$($_.FriendlyName): $($_.MediaType)" }) -join ' | '
    $diskCap = ($phys | ForEach-Object { "$($_.FriendlyName): $([math]::Round($_.Size / 1GB, 2)) GB" }) -join ' | '
} else {
    $dd = @(Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue)
    $diskType = ($dd | ForEach-Object { "$($_.Model): $($_.MediaType)" }) -join ' | '
    $diskCap = ($dd | ForEach-Object { "$($_.Model): $([math]::Round($_.Size / 1GB, 2)) GB" }) -join ' | '
}
Pump
$net = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
$ip = if ($net) { $net.IPv4Address.IPAddress | Select-Object -First 1 } else { Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1 -ExpandProperty IPAddress }
$mac = if ($net) { (Get-NetAdapter -InterfaceIndex $net.InterfaceIndex -ErrorAction SilentlyContinue).MacAddress } else { Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1 -ExpandProperty MacAddress }
$c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
$prod = if ($c2r.ProductReleaseIds) { $c2r.ProductReleaseIds } else { 'Not detected' }
$offName = switch -Regex ($prod) { 'O365|Microsoft365|M365' { 'Microsoft 365'; break } '2024' { 'Office 2024'; break } '2021' { 'Office 2021'; break } '2019' { 'Office 2019'; break } '2016' { 'Office 2016'; break } default { $prod } }

$row = [ordered]@{
    'Computer Name' = $env:COMPUTERNAME
    'User'          = $env:USERNAME
    'Domain'        = if ($cs.PartOfDomain) { $cs.Domain } else { "WORKGROUP: $($cs.Workgroup)" }
    'Manufacturer'  = $cs.Manufacturer
    'Model'         = $cs.Model
    'Service Tag'   = $bios.SerialNumber
    'BIOS Version'  = $bios.SMBIOSBIOSVersion
    'Processor'     = $cpu.Name
    'RAM GB'        = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
    'Disk / Memory' = ($disks | ForEach-Object { "$($_.DeviceID) $([math]::Round($_.Size / 1GB, 2)) GB" }) -join ' | '
    'Free Space'    = ($disks | ForEach-Object { "$($_.DeviceID) $([math]::Round($_.FreeSpace / 1GB, 2)) GB free" }) -join ' | '
    'Disk Type'     = $diskType
    'Disk Capacity' = $diskCap
}
foreach ($k in $appCols.Keys) { $row[$k] = $appCols[$k] }
$row['Missing Apps'] = if ($missing) { $missing -join ', ' } else { '' }
$row['Compliant'] = if ($missing) { 'No' } else { 'Yes' }
$row['Windows'] = $os.Caption
$row['Winver'] = $win.DisplayVersion
$row['Windows Build'] = "$($win.CurrentBuild).$($win.UBR)"
$row['Office'] = $offName
$row['Office Version'] = if ($c2r.VersionToReport) { $c2r.VersionToReport } else { 'Not detected' }
$row['Office Product'] = $prod
$row['Office Architecture'] = if ($c2r.Platform) { $c2r.Platform } else { 'Not detected' }
$row['IP Address'] = $ip
$row['MAC Address'] = $mac
$row['Collection Time'] = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

# ---------- 3. Ghi file ----------
$script:outFile = ''
$dir = [Environment]::ExpandEnvironmentVariables("$($cfg.OutputPath)").Trim()
if (-not $dir -and $cfg.ConfigServer) { $dir = Join-Path $cfg.ConfigServer 'KetQua' }
$fallbackNote = ''
$canUse = $false
if ($dir) {
    if (Test-Path -LiteralPath $dir) { $canUse = $true }
    elseif ($dir -notmatch '^\\\\') { try { New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null; $canUse = $true } catch { } }
}
if (-not $canUse) {
    if (-not $cfg.LocalFallback) { Finish 3 (T 'Không lưu được kết quả' 'Could not save the result') (T "Không truy cập được thư mục lưu kết quả:`r`n$dir`r`nKiểm tra kết nối mạng/quyền truy cập rồi chạy lại." "Cannot access the result folder:`r`n$dir`r`nCheck the network/permissions and try again.") }
    $fallbackNote = (T "Không vào được '$dir' nên đã lưu tạm trên máy." "Could not reach '$dir', saved locally instead.")
    $dir = Join-Path ([Environment]::GetFolderPath('Desktop')) 'KiemKe'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
}
$out = Join-Path $dir "$env:COMPUTERNAME.csv"
if (-not $cfg.Overwrite) { $n = 0; while (Test-Path -LiteralPath $out) { $n++; $out = Join-Path $dir "$env:COMPUTERNAME($n).csv" } }
try { [PSCustomObject]$row | Export-Csv -LiteralPath $out -NoTypeInformation -Encoding UTF8 -ErrorAction Stop; $script:outFile = $out }
catch { Finish 4 (T 'Không ghi được file' 'Could not write the file') "$out`r`n$($_.Exception.Message)" }
$msg = (T "Đã xuất file kiểm kê:`r`n$out" "Inventory file saved:`r`n$out")
if ($fallbackNote) { $msg += "`r`n$fallbackNote" }
if ($missing) { $msg = (T "Còn thiếu: $($missing -join ', ')." "Missing: $($missing -join ', ').") + "`r`n" + $msg; Finish 2 $okTitle $msg }
Finish 0 $okTitle $msg
