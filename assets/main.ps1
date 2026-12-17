Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
trap {
    $m = "$($_.Exception.Message)`r`n$($_.InvocationInfo.PositionMessage)"
    try { [System.Windows.Forms.MessageBox]::Show($m, 'Software Center') | Out-Null } catch { [Console]::Error.WriteLine($m) }
    exit 1
}
[System.Windows.Forms.Application]::EnableVisualStyles()
# Giới hạn hoạt ảnh WPF ở 30 khung hình/giây (mặc định 60): máy ảo/không GPU vẽ bằng CPU
try { [System.Windows.Media.Animation.Timeline]::DesiredFrameRateProperty.OverrideMetadata([System.Windows.Media.Animation.Timeline], (New-Object System.Windows.FrameworkPropertyMetadata -ArgumentList ([object]30))) } catch { }
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$root = $PSScriptRoot
# Nhận diện riêng trên taskbar: Windows hiện icon của Software Center thay vì icon PowerShell
try {
    Add-Type -Namespace SC -Name Shell -ErrorAction Stop -MemberDefinition '[System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);'
    [void][SC.Shell]::SetCurrentProcessExplicitAppUserModelID('SoftwareCenter.ITToolkit')
} catch { }
$appVersion = '3.1'
$env:SC_GUI = '1'   # báo cho các script .bat: không pause, không hỏi lại (giao diện đã xác nhận)
$env:OUTDIR = Join-Path ([Environment]::GetFolderPath('Desktop')) 'SoftwareCenter'
New-Item -ItemType Directory -Force -Path $env:OUTDIR | Out-Null

# Dữ liệu cấu hình: chỉ Administrators/SYSTEM được sửa, Users chỉ đọc
$dataDir = Join-Path $env:ProgramData 'SoftwareCenter'
if (-not (Test-Path $dataDir)) {
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    icacls.exe "$dataDir" /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
}
$logDir = Join-Path $dataDir 'Logs'
$tmpDir = Join-Path $dataDir 'Temp'
$qDir = Join-Path $dataDir 'Quarantine'
New-Item -ItemType Directory -Force -Path $logDir, $tmpDir | Out-Null
$invCfgPath = Join-Path $dataDir 'inventory.json'
$serverPath = Join-Path $dataDir 'server.txt'
$adminPath = Join-Path $dataDir 'admin.json'
$settingsPath = Join-Path $dataDir 'settings.json'
$shareRoot = 'C:\SoftwareCenterShare'
$shareName = 'SoftwareCenter$'
$q = [char]34
$iconFont = 'Segoe Fluent Icons, Segoe MDL2 Assets'

# ============================== NGÔN NGỮ ==============================
$script:EN = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
$langFile = Join-Path $root 'lang\en.txt'
if (Test-Path $langFile) {
    foreach ($line in [IO.File]::ReadAllLines($langFile, [Text.Encoding]::UTF8)) {
        $i = $line.IndexOf("`t")
        if ($i -gt 0 -and -not $line.StartsWith('#')) { $script:EN[$line.Substring(0, $i)] = $line.Substring($i + 1).Replace('\n', "`n") }
    }
}
$script:settings = [PSCustomObject]@{ Lang = 'vi' }
try { if (Test-Path $settingsPath) { $script:settings = Get-Content $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { }
$script:lang = if ($script:settings.Lang -eq 'en') { 'en' } else { 'vi' }
$env:SC_LANG = $script:lang
function L([string]$s) { if ($script:lang -eq 'en' -and $s -and $script:EN.ContainsKey($s)) { $script:EN[$s] } else { $s } }
function Save-Settings { [IO.File]::WriteAllText($settingsPath, ($script:settings | ConvertTo-Json), (New-Object Text.UTF8Encoding $false)) }

# ============================== DANH SÁCH PHẦN MỀM ==============================
# Mọi ID đã đối chiếu với kho microsoft/winget-pkgs
$apps = @(
    @{ Name = "Google Chrome"; Id = "Google.Chrome" }
    @{ Name = "Mozilla Firefox"; Id = "Mozilla.Firefox" }
    @{ Name = "7-Zip"; Id = "7zip.7zip" }
    @{ Name = "Notepad++"; Id = "Notepad++.Notepad++" }
    @{ Name = "UniKey"; Id = "UniKey.UniKey" }
    @{ Name = "CPU-Z"; Id = "CPUID.CPU-Z" }
    @{ Name = "Lightshot"; Id = "Skillbrains.Lightshot" }
    @{ Name = "PDF-XChange Viewer"; Id = "TrackerSoftware.PDF-XChangeViewer" }
    @{ Name = "UltraViewer"; Id = "DucFabulous.UltraViewer" }
    @{ Name = "Microsoft 365"; Id = "Microsoft.Office" }
)
$optional = @(
    @{ G = 'Văn phòng'; Name = "Zalo"; Id = "VNGCorp.Zalo" }
    @{ G = 'Văn phòng'; Name = "Microsoft Teams"; Id = "Microsoft.Teams" }
    @{ G = 'Văn phòng'; Name = "Zoom"; Id = "Zoom.Zoom" }
    @{ G = 'Văn phòng'; Name = "Google Drive"; Id = "Google.GoogleDrive" }
    @{ G = 'Văn phòng'; Name = "OneDrive"; Id = "Microsoft.OneDrive" }
    @{ G = 'Văn phòng'; Name = "Dropbox"; Id = "Dropbox.Dropbox" }
    @{ G = 'Văn phòng'; Name = "Foxit PDF Reader"; Id = "Foxit.FoxitReader" }
    @{ G = 'Văn phòng'; Name = "Adobe Acrobat Reader"; Id = "Adobe.Acrobat.Reader.64-bit" }
    @{ G = 'Văn phòng'; Name = "PDF24 Creator"; Id = "geeksoftwareGmbH.PDF24Creator" }
    @{ G = 'Văn phòng'; Name = "PDFsam Basic"; Id = "PDFsam.PDFsam" }
    @{ G = 'Văn phòng'; Name = "SumatraPDF"; Id = "SumatraPDF.SumatraPDF" }
    @{ G = 'Văn phòng'; Name = "LibreOffice"; Id = "TheDocumentFoundation.LibreOffice" }
    @{ G = 'Văn phòng'; Name = "ONLYOFFICE"; Id = "ONLYOFFICE.DesktopEditors" }
    @{ G = 'Văn phòng'; Name = "WPS Office"; Id = "Kingsoft.WPSOffice" }
    @{ G = 'Văn phòng'; Name = "Notion"; Id = "Notion.Notion" }
    @{ G = 'Văn phòng'; Name = "Obsidian"; Id = "Obsidian.Obsidian" }
    @{ G = 'Văn phòng'; Name = "Evernote"; Id = "Evernote.Evernote" }
    @{ G = 'Văn phòng'; Name = "Thunderbird"; Id = "Mozilla.Thunderbird" }
    @{ G = 'Văn phòng'; Name = "NAPS2 (scan tài liệu)"; Id = "Cyanfish.NAPS2" }
    @{ G = 'Văn phòng'; Name = "Power BI Desktop"; Id = "Microsoft.PowerBI" }
    @{ G = 'Văn phòng'; Name = "Power Automate Desktop"; Id = "Microsoft.PowerAutomateDesktop" }
    @{ G = 'Văn phòng'; Name = "Claude"; Id = "Anthropic.Claude" }
    @{ G = 'Văn phòng'; Name = "Google Gemini"; Id = "Google.GeminiDesktop" }
    @{ G = 'Trình duyệt'; Name = "Microsoft Edge"; Id = "Microsoft.Edge" }
    @{ G = 'Trình duyệt'; Name = "Cốc Cốc"; Id = "CocCoc.CocCoc" }
    @{ G = 'Trình duyệt'; Name = "Brave"; Id = "Brave.Brave" }
    @{ G = 'Trình duyệt'; Name = "Opera"; Id = "Opera.Opera" }
    @{ G = 'Trình duyệt'; Name = "Vivaldi"; Id = "Vivaldi.Vivaldi" }
    @{ G = 'Trình duyệt'; Name = "Firefox ESR"; Id = "Mozilla.Firefox.ESR" }
    @{ G = 'Giao tiếp'; Name = "Telegram"; Id = "Telegram.TelegramDesktop" }
    @{ G = 'Giao tiếp'; Name = "Slack"; Id = "SlackTechnologies.Slack" }
    @{ G = 'Giao tiếp'; Name = "Discord"; Id = "Discord.Discord" }
    @{ G = 'Giao tiếp'; Name = "Viber"; Id = "Rakuten.Viber" }
    @{ G = 'Giao tiếp'; Name = "Webex"; Id = "Cisco.Webex" }
    @{ G = 'Giao tiếp'; Name = "Lark"; Id = "ByteDance.Lark" }
    @{ G = 'Giao tiếp'; Name = "KakaoTalk"; Id = "Kakao.KakaoTalk" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "VLC media player"; Id = "VideoLAN.VLC" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "K-Lite Codec Pack"; Id = "CodecGuide.K-LiteCodecPack.Standard" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "PotPlayer"; Id = "Daum.PotPlayer" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "OBS Studio"; Id = "OBSProject.OBSStudio" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "ShareX"; Id = "ShareX.ShareX" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Greenshot"; Id = "Greenshot.Greenshot" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Flameshot"; Id = "Flameshot.Flameshot" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "IrfanView"; Id = "IrfanSkiljan.IrfanView" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "ImageGlass"; Id = "DuongDieuPhap.ImageGlass" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "XnView MP"; Id = "XnSoft.XnViewMP" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "GIMP"; Id = "GIMP.GIMP.3" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Inkscape"; Id = "Inkscape.Inkscape" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Krita"; Id = "KDE.Krita" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Blender"; Id = "BlenderFoundation.Blender" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Audacity"; Id = "Audacity.Audacity" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "HandBrake"; Id = "HandBrake.HandBrake" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Canva"; Id = "Canva.Canva" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Adobe Creative Cloud"; Id = "Adobe.CreativeCloud" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Spotify"; Id = "Spotify.Spotify" }
    @{ G = 'Đồ họa, đa phương tiện'; Name = "Google Earth Pro"; Id = "Google.EarthPro" }
    @{ G = 'Tiện ích'; Name = "WinRAR"; Id = "RARLab.WinRAR" }
    @{ G = 'Tiện ích'; Name = "Bandizip"; Id = "Bandisoft.Bandizip" }
    @{ G = 'Tiện ích'; Name = "Everything"; Id = "voidtools.Everything" }
    @{ G = 'Tiện ích'; Name = "TreeSize Free"; Id = "JAMSoftware.TreeSize.Free" }
    @{ G = 'Tiện ích'; Name = "WinDirStat"; Id = "WinDirStat.WinDirStat" }
    @{ G = 'Tiện ích'; Name = "WizTree"; Id = "AntibodySoftware.WizTree" }
    @{ G = 'Tiện ích'; Name = "BleachBit"; Id = "BleachBit.BleachBit" }
    @{ G = 'Tiện ích'; Name = "Revo Uninstaller"; Id = "RevoUninstaller.RevoUninstaller" }
    @{ G = 'Tiện ích'; Name = "Bulk Crap Uninstaller"; Id = "Klocman.BulkCrapUninstaller" }
    @{ G = 'Tiện ích'; Name = "Microsoft PowerToys"; Id = "Microsoft.PowerToys" }
    @{ G = 'Tiện ích'; Name = "Ditto (lịch sử clipboard)"; Id = "Ditto.Ditto" }
    @{ G = 'Tiện ích'; Name = "AutoHotkey"; Id = "AutoHotkey.AutoHotkey" }
    @{ G = 'Tiện ích'; Name = "LocalSend"; Id = "LocalSend.LocalSend" }
    @{ G = 'Tiện ích'; Name = "Rufus"; Id = "Rufus.Rufus" }
    @{ G = 'Tiện ích'; Name = "Ventoy"; Id = "Ventoy.Ventoy" }
    @{ G = 'Tiện ích'; Name = "balenaEtcher"; Id = "Balena.Etcher" }
    @{ G = 'Tiện ích'; Name = "Speedtest by Ookla"; Id = "Ookla.Speedtest.Desktop" }
    @{ G = 'Tiện ích'; Name = "Calibre (ebook)"; Id = "calibre.calibre" }
    @{ G = 'Thư viện'; Name = "VC++ Redist 2015-2022 x64"; Id = "Microsoft.VCRedist.2015+.x64" }
    @{ G = 'Thư viện'; Name = "VC++ Redist 2015-2022 x86"; Id = "Microsoft.VCRedist.2015+.x86" }
    @{ G = 'Thư viện'; Name = "VC++ Redist 2013 x64"; Id = "Microsoft.VCRedist.2013.x64" }
    @{ G = 'Thư viện'; Name = "VC++ Redist 2010 x64"; Id = "Microsoft.VCRedist.2010.x64" }
    @{ G = 'Thư viện'; Name = ".NET Desktop Runtime 8"; Id = "Microsoft.DotNet.DesktopRuntime.8" }
    @{ G = 'Thư viện'; Name = ".NET Desktop Runtime 6"; Id = "Microsoft.DotNet.DesktopRuntime.6" }
    @{ G = 'Thư viện'; Name = ".NET Runtime 8"; Id = "Microsoft.DotNet.Runtime.8" }
    @{ G = 'Thư viện'; Name = "ASP.NET Core Runtime 8"; Id = "Microsoft.DotNet.AspNetCore.8" }
    @{ G = 'Thư viện'; Name = "DirectX End-User Runtime"; Id = "Microsoft.DirectX" }
    @{ G = 'Thư viện'; Name = "Java 21 (Temurin JRE)"; Id = "EclipseAdoptium.Temurin.21.JRE" }
    @{ G = 'Thư viện'; Name = "Java 8 (Oracle JRE)"; Id = "Oracle.JavaRuntimeEnvironment" }
    @{ G = 'IT'; Name = "Arke File Explorer"; Tool = "APP_ARKE" }
    @{ G = 'IT'; Name = "Visual Studio Code"; Id = "Microsoft.VisualStudioCode" }
    @{ G = 'IT'; Name = "Sublime Text 4"; Id = "SublimeHQ.SublimeText.4" }
    @{ G = 'IT'; Name = "Git"; Id = "Git.Git" }
    @{ G = 'IT'; Name = "GitHub Desktop"; Id = "GitHub.GitHubDesktop" }
    @{ G = 'IT'; Name = "Python 3.13"; Id = "Python.Python.3.13" }
    @{ G = 'IT'; Name = "Node.js LTS"; Id = "OpenJS.NodeJS.LTS" }
    @{ G = 'IT'; Name = ".NET SDK 8"; Id = "Microsoft.DotNet.SDK.8" }
    @{ G = 'IT'; Name = "Windows Terminal"; Id = "Microsoft.WindowsTerminal" }
    @{ G = 'IT'; Name = "PowerShell 7"; Id = "Microsoft.PowerShell" }
    @{ G = 'IT'; Name = "WSL"; Id = "Microsoft.WSL" }
    @{ G = 'IT'; Name = "Docker Desktop"; Id = "Docker.DockerDesktop" }
    @{ G = 'IT'; Name = "VirtualBox"; Id = "Oracle.VirtualBox" }
    @{ G = 'IT'; Name = "Postman"; Id = "Postman.Postman" }
    @{ G = 'IT'; Name = "SQL Server Management Studio"; Id = "Microsoft.SQLServerManagementStudio" }
    @{ G = 'IT'; Name = "XAMPP 8.2"; Id = "ApacheFriends.Xampp.8.2" }
    @{ G = 'IT'; Name = "Sysinternals Suite"; Id = "Microsoft.Sysinternals.Suite" }
    @{ G = 'IT'; Name = "Process Explorer"; Id = "Microsoft.Sysinternals.ProcessExplorer" }
    @{ G = 'IT'; Name = "Autoruns"; Id = "Microsoft.Sysinternals.Autoruns" }
    @{ G = 'IT'; Name = "TCPView"; Id = "Microsoft.Sysinternals.TCPView" }
    @{ G = 'IT'; Name = "BGInfo"; Id = "Microsoft.Sysinternals.BGInfo" }
    @{ G = 'IT'; Name = "HWiNFO"; Id = "REALiX.HWiNFO" }
    @{ G = 'IT'; Name = "HWMonitor"; Id = "CPUID.HWMonitor" }
    @{ G = 'IT'; Name = "GPU-Z"; Id = "TechPowerUp.GPU-Z" }
    @{ G = 'IT'; Name = "Speccy"; Id = "Piriform.Speccy" }
    @{ G = 'IT'; Name = "CrystalDiskInfo"; Id = "CrystalDewWorld.CrystalDiskInfo" }
    @{ G = 'IT'; Name = "CrystalDiskMark"; Id = "CrystalDewWorld.CrystalDiskMark" }
    @{ G = 'IT'; Name = "WinMerge"; Id = "WinMerge.WinMerge" }
    @{ G = 'IT'; Name = "Agent Ransack"; Id = "Mythicsoft.AgentRansack" }
    @{ G = 'IT'; Name = "PC Health Check"; Id = "Microsoft.WindowsPCHealthCheck" }
    @{ G = 'IT'; Name = "Microsoft PC Manager"; Id = "9PM860492SZD" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "PuTTY"; Id = "PuTTY.PuTTY" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "WinSCP"; Id = "WinSCP.WinSCP" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "MobaXterm"; Id = "Mobatek.MobaXterm" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Termius"; Id = "Termius.Termius" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "mRemoteNG"; Id = "mRemoteNG.mRemoteNG" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Remote Desktop Manager"; Id = "Devolutions.RemoteDesktopManager" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Remote Desktop (MSRDC)"; Id = "Microsoft.RemoteDesktopClient" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Windows App"; Id = "Microsoft.WindowsApp" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Microsoft Remote Help"; Id = "Microsoft.RemoteHelp" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "AnyDesk"; Id = "AnyDesk.AnyDesk" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "TeamViewer"; Id = "TeamViewer.TeamViewer" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "UltraVNC"; Id = "uvncbvba.UltraVNC" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Parsec"; Id = "Parsec.Parsec" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Splashtop Business"; Id = "Splashtop.SplashtopBusiness" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Advanced IP Scanner"; Id = "Famatech.AdvancedIPScanner" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Angry IP Scanner"; Id = "angryziber.AngryIPScanner" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "SoftPerfect Network Scanner"; Id = "SoftPerfect.NetworkScanner" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Wireshark"; Id = "WiresharkFoundation.Wireshark" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Nmap"; Id = "Insecure.Nmap" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Tailscale"; Id = "Tailscale.Tailscale" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "ZeroTier One"; Id = "ZeroTier.ZeroTierOne" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "WireGuard"; Id = "WireGuard.WireGuard" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "OpenVPN Connect"; Id = "OpenVPNTechnologies.OpenVPNConnect" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "OpenVPN Community"; Id = "OpenVPNTechnologies.OpenVPN" }
    @{ G = 'Mạng, điều khiển từ xa'; Name = "Packet Tracer (mở trang tải)"; Url = "https://www.netacad.com/resources/lab-downloads" }
    @{ G = 'Bảo mật'; Name = "Bitwarden"; Id = "Bitwarden.Bitwarden" }
    @{ G = 'Bảo mật'; Name = "KeePassXC"; Id = "KeePassXCTeam.KeePassXC" }
    @{ G = 'Bảo mật'; Name = "Malwarebytes"; Id = "Malwarebytes.Malwarebytes" }
    @{ G = 'Bảo mật'; Name = "AdwCleaner"; Id = "Malwarebytes.AdwCleaner" }
    @{ G = 'Bảo mật'; Name = "ESET NOD32"; Id = "ESET.Nod32" }
    @{ G = 'Bảo mật'; Name = "Bitdefender"; Id = "Bitdefender.Bitdefender" }
    @{ G = 'Bảo mật'; Name = "VeraCrypt"; Id = "IDRIX.VeraCrypt" }
    @{ G = 'Bảo mật'; Name = "Cryptomator"; Id = "Cryptomator.Cryptomator" }
    @{ G = 'Bảo mật'; Name = "Proton VPN"; Id = "Proton.ProtonVPN" }
    @{ G = 'Bảo mật'; Name = "Gpg4win"; Id = "GnuPG.Gpg4win" }
    @{ G = 'Bảo mật'; Name = "Burp Suite Community"; Id = "PortSwigger.BurpSuite.Community" }
    @{ G = 'Phần cứng, driver'; Name = "Intel Driver & Support Assistant"; Id = "Intel.IntelDriverAndSupportAssistant" }
    @{ G = 'Phần cứng, driver'; Name = "Dell Command Update"; Id = "Dell.CommandUpdate" }
    @{ G = 'Phần cứng, driver'; Name = "Dell Command Update (Universal)"; Id = "Dell.CommandUpdate.Universal" }
    @{ G = 'Phần cứng, driver'; Name = "Lenovo System Update"; Id = "Lenovo.SystemUpdate" }
    @{ G = 'Phần cứng, driver'; Name = "HP Image Assistant"; Id = "HP.ImageAssistant" }
    @{ G = 'Phần cứng, driver'; Name = "Logitech Options+"; Id = "Logitech.OptionsPlus" }
    @{ G = 'Phần cứng, driver'; Name = "Mouse and Keyboard Center"; Id = "Microsoft.MouseandKeyboardCenter" }
    @{ G = 'Doanh nghiệp'; Name = "Zabbix Agent 2"; Id = "Zabbix.Agent.2" }
    @{ G = 'Doanh nghiệp'; Name = "FastCopy"; Id = "FastCopy.FastCopy" }
    @{ G = 'Doanh nghiệp'; Name = "Nextcloud Desktop"; Id = "Nextcloud.NextcloudDesktop" }
    @{ G = 'Doanh nghiệp'; Name = "Synology Drive Client"; Id = "Synology.DriveClient" }
    @{ G = 'Doanh nghiệp'; Name = "Azure Storage Explorer"; Id = "Microsoft.Azure.StorageExplorer" }
)
$groupIcons = [ordered]@{ 'Mặc định (luôn cài)' = 'E735'; 'Văn phòng' = 'E8A5'; 'Trình duyệt' = 'E774'; 'Giao tiếp' = 'E8BD'; 'Đồ họa, đa phương tiện' = 'E8B9'; 'Tiện ích' = 'E90F'; 'Thư viện' = 'E8F1'; 'IT' = 'E7F4'; 'Mạng, điều khiển từ xa' = 'E968'; 'Bảo mật' = 'E72E'; 'Phần cứng, driver' = 'E950'; 'Doanh nghiệp' = 'E821' }

# ============================== CÁC CÔNG CỤ ==============================
function Kit($label, $ask) { @{ Type = 'kit'; Arg = $label; Ask = $ask } }          # nhãn trong All_in_One_Troubleshooter_Toolkit.bat
function Bat($file, $extra) { @{ Type = 'bat'; Arg = $file; Extra = $extra } }      # file .bat riêng
function Tool($action, $tpl, $ask) { @{ Type = 'ps'; Arg = $action; Tpl = $tpl; Ask = $ask } }  # tools.ps1
function Open($target) { @{ Type = 'open'; Arg = $target } }                        # mở app/trang cài đặt ("exe|tham số")
function OpenDir($target) { @{ Type = 'dir'; Arg = $target } }
function Deb($flags) { @{ Type = 'deb'; Arg = $flags } }
function DebCfg() { @{ Type = 'debcfg'; Arg = '' } }
function DebGui() { @{ Type = 'debgui'; Arg = '' } }
function Inv() { @{ Type = 'inv'; Arg = '' } }
function Ui($name) { @{ Type = 'ui'; Arg = $name } }
function MG($action) { @{ Type = 'mg'; Arg = $action } }
function BuiltIn($name, $exe, [switch]$AsUser) { @{ Type = 'tool'; Arg = $name; Exe = $exe; User = [bool]$AsUser } }
function Q($label, $def = '') { @{ Label = $label; Def = $def } }
function Folder($label) { @{ Label = $label; Def = ''; Folder = $true } }
# T = tiêu đề, D = mô tả, R = việc cần làm, W = cảnh báo, I = icon. V: mở cửa sổ kết quả ngay (công cụ xem thông tin)
function Item($t, $d, $r, $w = '', $i = 'E713') { @{ T = $t; D = $d; R = $r; W = $w; I = $i; V = $false } }
function ItemV($t, $d, $r, $w = '', $i = 'E713') { @{ T = $t; D = $d; R = $r; W = $w; I = $i; V = $true } }

$wRemote = 'Mạng sẽ ngắt tạm thời. Không chạy khi đang điều khiển máy từ xa.'
$wDns = 'Đổi DNS của card mạng đang dùng. Máy công ty/domain dùng DNS nội bộ có thể không vào được tài nguyên nội bộ.'
$wExplorer = 'Taskbar và cửa sổ thư mục sẽ tắt rồi hiện lại.'
$wOffice = 'Word/Excel/Outlook... đang mở sẽ bị đóng. Hãy lưu file trước.'

$pages = [ordered]@{
 'Mạng' = @{ C = '#0EA5E9'; I = 'E774'; S = 'Kiểm tra và sửa lỗi kết nối'; Items = @(
  (Item 'Tự sửa lỗi Internet' 'Xóa DNS, cấp lại IP, reset Winsock' (Kit 'N_AUTOFIX') 'Mạng sẽ ngắt tạm thời. Không chạy khi đang điều khiển máy từ xa. IP tĩnh/cấu hình mạng có thể bị đặt lại.' 'E90F')
  (ItemV 'Ping' 'Kiểm tra kết nối tới IP/website' (Kit 'N_PING' (Q 'IP hoặc website' '8.8.8.8')) '' 'E968')
  (ItemV 'Trace đường truyền' 'tracert' (Kit 'N_TRACERT' (Q 'IP hoặc website' 'google.com')) '' 'E707')
  (ItemV 'Tra cứu DNS' 'nslookup' (Kit 'N_NSLOOKUP' (Q 'Tên miền' 'google.com')) '' 'E721')
  (ItemV 'Kiểm tra cổng' 'Máy:cổng có mở không' (Tool 'NET_PORT' '{0}' (Q 'Máy:cổng' '192.168.1.1:80')) '' 'E7F4')
  (ItemV 'Kiểm tra thư mục chung' 'Truy cập, quyền ghi \\server\share' (Tool 'NET_SHARE' '{0}' (Folder 'Đường dẫn thư mục')) '' 'E8B7')
  (ItemV 'Kiểm tra tốc độ mạng' 'Ping, tải xuống, tải lên (Cloudflare)' (Tool 'NET_SPEED') '' 'EC4A')
  (ItemV 'Quét thiết bị trong mạng LAN' 'IP, MAC, tên máy cùng lớp mạng' (Tool 'NET_LANSCAN') '' 'E8CE')
  (ItemV 'Thông tin mạng' 'ipconfig /all' (Kit 'N_IPCONFIG') '' 'E946')
  (ItemV 'IP, Gateway, IP public' 'Tóm tắt kết nối' (Tool 'NET_PUBLIC') '' 'E774')
  (ItemV 'Kết nối đang mở' 'Ứng dụng nào đang dùng mạng' (Tool 'NET_CONN') '' 'E9D9')
  (ItemV 'Thư mục chia sẻ, ổ mạng' 'Share trên máy và ổ mạng đã kết nối' (Tool 'NET_SHARES') '' 'E8CE')
  (ItemV 'Wi-Fi đã lưu + mật khẩu' 'Xem lại mật khẩu Wi-Fi' (Tool 'NET_WIFI') '' 'E701')
  (Item 'Báo cáo Wi-Fi' 'wlan report (rớt mạng, tín hiệu)' (Tool 'NET_WLANREPORT') '' 'E8A5')
  (Item 'Làm mới IP' 'release / renew' (Kit 'N_RENEW') $wRemote 'E72C')
  (Item 'Xóa cache DNS' 'flushdns' (Kit 'N_FLUSH') '' 'E74D')
  (Item 'DNS Google' '8.8.8.8 / 8.8.4.4' (Tool 'NET_DNS' 'google') $wDns 'E774')
  (Item 'DNS Cloudflare' '1.1.1.1 / 1.0.0.1' (Tool 'NET_DNS' 'cloudflare') $wDns 'E774')
  (Item 'DNS tự động' 'Trả DNS về DHCP' (Tool 'NET_DNS' 'auto') '' 'E72C')
  (Item 'Khởi động lại card mạng' 'Tắt/bật card vật lý' (Tool 'NET_ADAPTER_RESTART') $wRemote 'E7E8')
  (Item 'Tắt proxy' 'Khi trình duyệt báo lỗi proxy' (Tool 'NET_PROXY_RESET') 'Xóa cả cấu hình PAC proxy của công ty (nếu có). Giá trị cũ sẽ được ghi lại trong log.' 'E8BB')
  (Item 'Sửa file hosts' 'Mở hosts bằng Notepad (quyền Admin)' (Tool 'NET_HOSTS') '' 'E70F')
  (Item 'Network Connections' 'ncpa.cpl' (Open 'ncpa.cpl') '' 'E839')
  (Item 'Reset network stack' 'netsh, cần khởi động lại' (Kit 'N_NETSHRESET') 'Cấu hình mạng sẽ bị đặt lại.' 'E777')
 )}
 'Dọn dẹp, tăng tốc' = @{ C = '#22C55E'; I = 'EA99'; S = 'Giải phóng dung lượng, giúp máy nhẹ hơn'; Items = @(
  (Item 'Dọn tất cả' 'Temp, Prefetch, Thùng rác' (Kit 'C_ALL') 'File trong Thùng rác sẽ bị xóa vĩnh viễn.' 'EA99')
  (ItemV 'Báo cáo dung lượng' 'Ổ đĩa và thư mục chiếm nhiều chỗ' (Tool 'CL_REPORT') '' 'EDA2')
  (Item 'Temp hệ thống' 'Windows\Temp' (Kit 'C_SYSTEMP') '' 'E74D')
  (Item 'Temp người dùng' '%temp%' (Kit 'C_USERTEMP') '' 'E77B')
  (Item 'Prefetch' 'Xóa cache Prefetch' (Kit 'C_PREFETCH') '' 'E74D')
  (ItemV 'Kiểm tra Prefetch' 'Số file, dung lượng' (Kit 'P_CHECK') '' 'E721')
  (Item 'Thùng rác' 'Dọn sạch Recycle Bin' (Kit 'C_RECYCLE') 'File trong Thùng rác sẽ bị xóa vĩnh viễn.' 'E74D')
  (Item 'Cache trình duyệt' 'Chrome, Edge, Cốc Cốc, Firefox' (Tool 'CL_BROWSER') 'Không xóa mật khẩu, lịch sử, bookmark. Nên đóng trình duyệt trước.' 'E774')
  (Item 'Cache Teams' 'Teams chậm, không tải tin nhắn' (Tool 'CL_TEAMS') 'Teams sẽ bị đóng và có thể phải đăng nhập lại.' 'E8F2')
  (Item 'Dọn sâu' 'Log cũ, báo lỗi, thumbnail, Delivery Optimization' (Tool 'CL_DEEP') '' 'E81C')
  (Item 'Cache Windows Update' 'SoftwareDistribution\Download' (Kit 'C_WUCACHE') '' 'E895')
  (Item 'Dọn WinSxS' 'Bản cập nhật cũ (5-15 phút)' (Tool 'CL_WINSXS') '' 'E7F8')
  (Item 'Disk Cleanup' 'cleanmgr' (Open 'cleanmgr') '' 'EDA2')
  (Item 'Tăng tốc toàn bộ' 'Hiệu năng cao, dọn dẹp, tối ưu C:' (Kit 'B_ALL') 'Sẽ xóa file tạm, Thùng rác và đổi chế độ nguồn.' 'E945')
  (Item 'High Performance' 'Chế độ nguồn hiệu năng cao' (Kit 'B_HIGHPERF') '' 'EC4A')
  (Item 'Tối ưu ổ đĩa' 'TRIM SSD / chống phân mảnh HDD' (Kit 'B_OPTIMIZE_ASK' (Q 'Ổ đĩa' 'C:')) '' 'EDA2')
  (ItemV 'Trạng thái Hibernate' 'Đang bật hay tắt' (Kit 'HIB_STATUS') '' 'E946')
  (Item 'Bật Hibernate' 'powercfg /hibernate on' (Kit 'HIB_ON') '' 'E708')
  (Item 'Tắt Hibernate' 'Giải phóng hiberfil.sys' (Kit 'HIB_OFF') 'Máy sẽ không ngủ đông được và Fast Startup cũng bị tắt.' 'E7E8')
  (Item 'Ứng dụng khởi động' 'Startup apps' (Open 'ms-settings:startupapps') '' 'E7B5')
  (Item 'Task Manager' 'taskmgr' (Open 'taskmgr') '' 'E9D9')
  (Item 'Services' 'services.msc' (Open 'services.msc') '' 'E713')
  (Item 'Khởi động lại Explorer' 'Khi taskbar bị treo' (Kit 'B_EXPLORER') $wExplorer 'E72C')
 )}
 'Sửa chữa' = @{ C = '#F59E0B'; I = 'E90F'; S = 'Sửa Windows, máy in, âm thanh, camera'; Items = @(
  (Item 'Sửa đầy đủ' 'DISM + SFC + chkdsk scan (20-40 phút)' (Kit 'R_FULL') '' 'E90F')
  (Item 'SFC' 'Sửa file hệ thống' (Kit 'R_SFC') '' 'E8A5')
  (Item 'DISM' 'Sửa image Windows' (Kit 'R_DISM') '' 'E7F4')
  (Item 'chkdsk /f' 'Sửa lỗi ổ đĩa' (Kit 'R_CHKDSK' (Q 'Ổ đĩa' 'C:')) 'Ổ đang dùng (C:) sẽ được sửa ở lần khởi động lại tới.' 'EDA2')
  (Item 'Sửa máy in' 'Xóa lệnh in bị kẹt, khởi động lại Spooler' (Tool 'RP_PRINTER') 'Các lệnh in đang chờ sẽ bị xóa.' 'E749')
  (ItemV 'Máy in và lệnh in' 'Danh sách máy in, driver, lệnh đang chờ' (Tool 'WN_PRINTERS') '' 'E749')
  (Item 'Printers & scanners' 'Trang máy in của Windows' (Open 'ms-settings:printers') '' 'E749')
  (Item 'Sửa Windows Update' 'Đặt lại thành phần Update' (Tool 'RP_WU_RESET') '' 'E895')
  (Item 'Sửa Microsoft Store' 'Đăng ký lại, xóa cache Store' (Tool 'RP_STORE') '' 'E719')
  (Item 'Sửa Start Menu / Search' 'Start không mở, ô tìm kiếm lỗi' (Tool 'RP_STARTMENU') $wExplorer 'E721')
  (Item 'Sửa icon hiển thị sai' 'Làm mới cache icon/thumbnail' (Tool 'RP_ICONCACHE') $wExplorer 'E8B9')
  (Item 'Sửa âm thanh' 'Loa, tai nghe' (Kit 'D_AUDIO') '' 'E767')
  (Item 'Sửa camera' 'Camera laptop' (Kit 'D_CAMERA') 'Ứng dụng Camera sẽ được reset.' 'E722')
  (Item 'Âm thanh + camera' 'Sửa cả hai' (Kit 'D_BOTH') 'Ứng dụng Camera sẽ được reset.' 'E714')
  (Item 'Sửa Remote Desktop' 'Registry, firewall, dịch vụ' (Kit 'D_RDP') 'Ghi đè registry TermService, BẬT Remote Desktop và chạy SFC (lâu).' 'E8AF')
 )}
 'Office, Outlook' = @{ C = '#EA580C'; I = 'E8A5'; S = 'Sửa, cập nhật, đăng nhập lại Office và Outlook'; Items = @(
  (Item 'Sửa Office nhanh' 'Quick Repair, không cần mạng' (Tool 'RP_OFFICE_REPAIR' 'quick') $wOffice 'E90F')
  (Item 'Sửa Office online' 'Online Repair, cài lại sạch (cần mạng)' (Tool 'RP_OFFICE_REPAIR' 'online') 'Word/Excel/Outlook... đang mở sẽ bị đóng. Hãy lưu file trước. Office sẽ được tải lại toàn bộ (10-30 phút).' 'E753')
  (Item 'Cập nhật Office' 'Click-to-Run cập nhật bản mới nhất' (Tool 'OF_UPDATE') '' 'E895')
  (ItemV 'Thông tin Office' 'Phiên bản và bản quyền' (Tool 'IF_OFFICE') '' 'E946')
  (Item 'Đăng xuất tài khoản Office' 'Xóa tài khoản/license đang lưu (đổi tài khoản)' (Tool 'OF_SIGNOUT') 'Word/Excel/Outlook... đang mở sẽ bị đóng. Hãy lưu file trước. Lần mở sau phải đăng nhập lại tài khoản Microsoft 365.' 'E8FA')
  (Item 'Cache Office' 'Office lỗi đồng bộ, add-in' (Tool 'CL_OFFICE') 'Word/Excel/Outlook... đang mở sẽ bị đóng. Hãy lưu file trước. Chờ OneDrive/SharePoint đồng bộ xong.' 'E74D')
  (ItemV 'Add-in Office' 'Add-in COM đang bật (gây chậm/treo)' (Tool 'OF_ADDINS') '' 'EA86')
  (Item 'Excel chế độ an toàn' 'Mở Excel không add-in (/safe)' (Tool 'OF_SAFE' 'excel') '' 'E8A5')
  (Item 'Word chế độ an toàn' 'Mở Word không add-in (/safe)' (Tool 'OF_SAFE' 'word') '' 'E8A5')
  (Item 'Outlook chế độ an toàn' 'Mở Outlook không add-in (/safe)' (Tool 'OF_SAFE' 'outlook') '' 'E715')
  (Item 'Outlook: đặt lại khung thư mục' 'Sửa lỗi thanh điều hướng (/resetnavpane)' (Tool 'OF_OUTLOOK_RESETNAV') 'Outlook đang mở sẽ bị đóng.' 'E715')
  (Item 'Quản lý profile Outlook' 'Mail - Microsoft Outlook (tạo/xóa profile)' (Tool 'OF_OUTLOOK_PROFILE') '' 'E77B')
  (Item 'Sửa file Outlook' 'Mở ScanPST sửa file .pst/.ost' (Tool 'RP_SCANPST') '' 'E715')
  (Item 'Tắt popup Research' 'Excel / Word / PowerPoint' (Kit 'D_RESEARCH') '' 'E8BB')
  (Item 'Gỡ Microsoft Office' 'Gỡ sạch Office' (Kit 'X_OFFICE') 'Xóa Office, cấu hình và profile Outlook. File tài liệu KHÔNG bị xóa.' 'E74D')
 )}
 'Bảo mật' = @{ C = '#DC2626'; I = 'E72E'; S = 'Virus, tường lửa, USB, đăng nhập, chương trình tự chạy'; Items = @(
  (ItemV 'Tổng quan bảo mật' 'Defender, tường lửa, UAC, SMBv1, TPM, BitLocker' (Tool 'SEC_STATUS') '' 'E83D')
  (Item 'Quét virus nhanh' 'Microsoft Defender Quick Scan' (Tool 'RP_DEFENDER') '' 'EA18')
  (Item 'Quét virus toàn bộ' 'Defender Full Scan (1-3 giờ)' (Tool 'SEC_FULLSCAN') 'Máy sẽ chậm hơn trong lúc quét.' 'EA18')
  (Item 'Cập nhật mẫu virus' 'Defender signature update' (Tool 'SEC_DEF_UPDATE') '' 'E895')
  (ItemV 'Mối đe dọa đã phát hiện' 'Lịch sử phát hiện của Defender' (Tool 'SEC_THREATS') '' 'E7BA')
  (Item 'Bật tường lửa' 'Domain, Private, Public' (Tool 'SEC_FW_ON') '' 'E785')
  (Item 'Chặn USB lưu trữ' 'Không nhận USB/ổ cứng di động' (Tool 'SEC_USB' 'block') 'Người dùng sẽ không chép dữ liệu qua USB được. Chuột/bàn phím USB vẫn dùng bình thường.' 'E88E')
  (Item 'Cho phép USB lưu trữ' 'Bỏ chặn USB' (Tool 'SEC_USB' 'allow') '' 'E88E')
  (Item 'Tắt SMBv1' 'Giao thức cũ, bị WannaCry khai thác' (Tool 'SEC_SMB1_OFF') 'Máy in/NAS rất cũ chỉ hỗ trợ SMBv1 sẽ không truy cập được.' 'E72E')
  (ItemV 'Đăng nhập thất bại' 'Ai đang dò mật khẩu (7 ngày)' (Tool 'SEC_LOGON_FAIL') '' 'E8D7')
  (ItemV 'Chương trình tự chạy' 'Run, Startup, Scheduled Task lạ' (Tool 'SEC_AUTORUNS') '' 'E7B5')
  (ItemV 'Lịch sử USB' 'Thiết bị USB lưu trữ đã từng cắm' (Tool 'SEC_USB_HISTORY') '' 'E88E')
  (ItemV 'Trạng thái BitLocker' 'Đang mã hóa / giải mã bao nhiêu %' (Tool 'IF_BITLOCKER') '' 'E72E')
  (Item 'Windows Security' 'Mở trung tâm bảo mật' (Open 'windowsdefender:') '' 'E83D')
 )}
 'Sao lưu, chuyển máy' = @{ C = '#0891B2'; I = 'E8F7'; S = 'Sao lưu dữ liệu, Wi-Fi, driver, phần mềm khi đổi máy/cài lại Win'; Items = @(
  (Item 'Sao lưu dữ liệu người dùng' 'Desktop, Documents, ảnh, bookmark, chữ ký Outlook' (Tool 'BK_USER' '{0}' (Folder 'Thư mục lưu bản sao lưu (ổ ngoài, ổ mạng...)')) '' 'E8F7')
  (Item 'Khôi phục dữ liệu người dùng' 'Chép bản sao lưu về hồ sơ người dùng' (Tool 'BK_RESTORE' '{0}' (Folder 'Thư mục bản sao lưu (Backup_...)')) 'File trùng tên trong hồ sơ người dùng sẽ bị ghi đè.' 'E777')
  (Item 'Xuất Wi-Fi' 'Kèm mật khẩu, để nhập sang máy khác' (Tool 'BK_WIFI_EXPORT') '' 'E701')
  (Item 'Nhập Wi-Fi' 'Từ thư mục đã xuất' (Tool 'BK_WIFI_IMPORT' '{0}' (Folder 'Thư mục chứa file Wi-Fi (.xml)')) '' 'E701')
  (Item 'Sao lưu driver' 'Xuất toàn bộ driver đang dùng' (Tool 'BK_DRIVERS') '' 'E950')
  (Item 'Xuất danh sách phần mềm' 'winget export' (Tool 'BK_APPS_EXPORT') '' 'E8F1')
  (Item 'Nhập danh sách phần mềm' 'Cài lại phần mềm từ file .json' (Tool 'BK_APPS_IMPORT' '{0}' (Q 'Đường dẫn file .json')) '' 'E896')
  (Item 'Sao lưu máy in' 'Driver, cổng, hàng đợi (PrintBrm)' (Tool 'BK_PRINTERS') '' 'E749')
  (Item 'Tạo điểm khôi phục' 'Nên làm trước khi sửa lớn' (Tool 'WN_RESTORE') '' 'E81C')
 )}
 'Phần cứng, thông tin' = @{ C = '#8B5CF6'; I = 'E950'; S = 'Phần cứng, pin, ổ đĩa, bản quyền và kiểm kê'; Items = @(
  (Item 'Kiểm kê máy' 'Kiểm tra ứng dụng bắt buộc, xuất CSV cho Admin' (Inv) '' 'E8F1')
  (Item 'Báo cáo pin' 'battery report' (Kit 'H_BATTERY') '' 'E83F')
  (ItemV 'Độ chai pin' 'Dung lượng còn lại so với thiết kế' (Tool 'HW_BATTERY_HEALTH') '' 'E83F')
  (ItemV 'Sức khỏe ổ đĩa' 'SMART / Health' (Kit 'H_DISK') '' 'EDA2')
  (Item 'Quét lỗi ổ đĩa' 'Chỉ đọc' (Kit 'H_CHKDSKSCAN' (Q 'Ổ đĩa' 'C:')) '' 'E721')
  (ItemV 'Đo tốc độ ổ đĩa' 'Đọc/ghi tuần tự và ngẫu nhiên (winsat)' (Tool 'HW_DISKSPEED' '{0}' (Q 'Ổ đĩa' 'C:')) '' 'EC4A')
  (ItemV 'Chi tiết RAM' 'Từng thanh RAM, khe trống, tối đa hỗ trợ' (Tool 'HW_RAM') '' 'EEA0')
  (ItemV 'Màn hình' 'Hãng, model, serial, độ phân giải' (Tool 'HW_MONITOR') '' 'E7F4')
  (Item 'Phân tích điện năng' 'powercfg /energy (60 giây)' (Tool 'HW_ENERGY') '' 'E945')
  (Item 'Kiểm tra RAM' 'Windows Memory Diagnostic' (Open 'mdsched.exe') 'Công cụ sẽ hỏi khởi động lại máy để kiểm tra RAM.' 'EEA0')
  (Item 'Service Tag' 'Xuất ra Desktop\SoftwareCenter' (Kit 'H_SERVICETAG') '' 'E8EC')
  (ItemV 'Driver lỗi' 'Thiết bị đang báo lỗi' (Tool 'IF_DRIVERS') '' 'E7BA')
  (ItemV 'Phần mềm đã cài' 'Xem và xuất CSV' (Tool 'IF_APPS') '' 'E8F1')
  (ItemV 'Lịch sử treo / màn hình xanh' 'Tắt máy đột ngột 30 ngày qua' (Tool 'IF_CRASH') '' 'E81C')
  (ItemV 'Xem key Windows' 'Key và trạng thái bản quyền' (Bat 'Export_Key_Windown.bat') '' 'E8D7')
  (Item 'System Information' 'msinfo32' (Open 'msinfo32') '' 'E946')
  (Item 'Device Manager' 'devmgmt.msc' (Open 'devmgmt.msc') '' 'E7F8')
 )}
 'Windows, tài khoản' = @{ C = '#6366F1'; I = 'E713'; S = 'Thiết lập hệ thống, cập nhật và tài khoản'; Items = @(
  (Item 'Cấu hình máy mới' 'Setup Windows All In One' (Bat 'Setup_Windows_All_In_One.bat') 'Thay đổi lớn: tắt IPv6, đặt PAC proxy, hạ LmCompatibilityLevel về 0 (giảm bảo mật), gỡ OneDrive và nhiều app, tắt sleep, làm mới IP. Chỉ dùng cho máy công ty cần cấu hình này.' 'E713')
  (Item 'Cài bản cập nhật Windows' 'Tìm, tải và cài Windows Update' (Tool 'WN_UPDATE_INSTALL') 'Có thể mất lâu và cần khởi động lại sau khi cài.' 'E895')
  (ItemV 'Lịch sử cập nhật' '30 bản cập nhật gần nhất' (Tool 'WN_UPDATE_HISTORY') '' 'E81C')
  (ItemV 'Máy có cần khởi động lại?' 'Cập nhật/cài đặt đang chờ' (Tool 'WN_PENDING') '' 'E777')
  (ItemV 'Lỗi hệ thống 24 giờ' 'Event Log: lỗi nghiêm trọng gần đây' (Tool 'WN_EVENTS') '' 'E7BA')
  (Item 'Reliability Monitor' 'Lịch sử ổn định của máy' (Open 'perfmon.exe|/rel') '' 'E9D9')
  (Item 'Tạo điểm khôi phục' 'Nên làm trước khi sửa lớn' (Tool 'WN_RESTORE') '' 'E81C')
  (Item 'Khôi phục hệ thống' 'Mở System Restore' (Open 'rstrui.exe') '' 'E777')
  (Item 'Kích hoạt Windows' 'Nhập key bản quyền' (Kit 'W_ACTIVATE') '' 'E8D7')
  (Item 'Đổi tên máy' 'Cần khởi động lại' (Tool 'WN_RENAME' '{0}' (Q 'Tên máy mới' $env:COMPUTERNAME)) 'Máy trong domain nên đổi tên qua quản trị domain.' 'E7F8')
  (Item 'Bật Remote Desktop' 'Bật RDP + mở firewall' (Tool 'WN_RDP_ON') '' 'E8AF')
  (ItemV 'Tài khoản trên máy' 'Danh sách user, lần đăng nhập cuối' (Tool 'WN_LOCALUSERS') '' 'E716')
  (Item 'Tạo tài khoản' 'Tài khoản thường (không phải Admin)' (Tool 'WN_USER_ADD' '{0}' (Q 'Nhập: tên|mật khẩu' 'nhanvien|')) '' 'E8FA')
  (Item 'Đặt lại mật khẩu tài khoản' 'Tài khoản cục bộ trên máy' (Tool 'WN_USER_RESETPW' '{0}' (Q 'Nhập: tên|mật khẩu mới' '')) '' 'E8D7')
  (Item 'Bật Administrator' 'Tài khoản built-in' (Kit 'W_ENABLEADMIN') 'Tài khoản này mặc định không có mật khẩu. Hãy đặt mật khẩu ngay sau khi bật.' 'E7EF')
  (Item 'Đồng bộ giờ' 'NTP' (Kit 'W_TIMESYNC') 'Máy join domain nên lấy giờ từ Domain Controller.' 'E823')
  (Item 'Múi giờ Việt Nam' 'UTC+7 (Hà Nội, Bangkok)' (Tool 'WN_TIMEZONE_VN') '' 'E823')
  (Item 'Hẹn giờ khởi động lại' 'Sau số phút nhập vào' (Tool 'WN_RESTART_IN' '{0}' (Q 'Số phút' '30')) 'Máy sẽ tự khởi động lại khi hết giờ, việc chưa lưu sẽ mất.' 'E777')
  (Item 'Hẹn giờ tắt máy' 'Sau số phút nhập vào' (Tool 'WN_SHUTDOWN_IN' '{0}' (Q 'Số phút' '60')) 'Máy sẽ tự tắt khi hết giờ, việc chưa lưu sẽ mất.' 'E7E8')
  (Item 'Hủy hẹn giờ tắt/khởi động lại' 'shutdown /a' (Tool 'WN_CANCEL_SHUTDOWN') '' 'E711')
  (Item 'Cập nhật Group Policy' 'gpupdate /force' (Tool 'WN_GPUPDATE') '' 'E895')
  (Item 'Tắt Fast Startup' 'Tránh lỗi driver/USB sau khi Shut down' (Tool 'WN_FASTSTARTUP' 'off') '' 'E7E8')
  (Item 'Bật Fast Startup' 'Khởi động nhanh hơn' (Tool 'WN_FASTSTARTUP' 'on') '' 'E945')
  (Item 'Tắt Windows Update' 'Dừng và vô hiệu dịch vụ' (Kit 'W_WU_OFF') 'Máy sẽ không nhận bản vá bảo mật.' 'E769')
  (Item 'Bật Windows Update' 'Bật lại dịch vụ' (Kit 'W_WU_ON') '' 'E768')
  (Item 'Tắt BitLocker' 'Giải mã tất cả ổ đĩa' (Kit 'W_BITLOCKER') 'TẤT CẢ ổ đĩa sẽ bị giải mã, dữ liệu không còn được bảo vệ.' 'E785')
  (Item 'Tắt Mobile Hotspot' 'Vô hiệu dịch vụ icssvc' (Bat 'Disable_Mobile_Hotspot.bat') 'Máy sẽ không phát được Hotspot.' 'E701')
  (Item 'CSV UTF-8: cài đặt' 'Mở CSV đúng tiếng Nhật' (Bat 'Setup_CSV_UTF-8-Ver02.bat' 'INSTALL') '' 'E8C1')
  (Item 'CSV UTF-8: gỡ' 'Trả về mặc định Windows' (Bat 'Setup_CSV_UTF-8-Ver02.bat' 'UNINSTALL') '' 'E8C1')
  (ItemV 'CSV UTF-8: kiểm tra' 'Đang cài hay chưa' (Bat 'Setup_CSV_UTF-8-Ver02.bat' 'STATUS') '' 'E8C1')
 )}
 'Tối ưu Windows 11' = @{ C = '#14B8A6'; I = 'E7F8'; S = 'Gỡ app rác, tắt quảng cáo và theo dõi (dựa trên Win11Debloat)'; Items = @(
  (Item 'Mở Win11Debloat' 'Giao diện đầy đủ: chọn tweak, gỡ app, khôi phục' (DebGui) '' 'E7F8')
  (Item 'Cấu hình mặc định' 'Gỡ app rác + tweak khuyến nghị' (Deb '-Silent -RunDefaults') 'Sẽ tạo điểm khôi phục, gỡ bộ app mặc định của Win11Debloat và áp dụng nhiều thiết lập riêng tư/giao diện. Nên xem trước bằng "Mở Win11Debloat".' 'E945')
  (Item 'Mặc định nhẹ' 'Chỉ tweak, không gỡ app' (Deb '-Silent -RunDefaultsLite') 'Sẽ áp dụng nhiều thiết lập riêng tư/giao diện (không gỡ app).' 'EC4A')
  (Item 'Cấu hình đã lưu' 'Chạy lại lần dùng trước' (Deb '-Silent -RunSavedSettings') '' 'E74E')
  (Item 'Chạy từ file cấu hình' 'Chọn file .json xuất từ Win11Debloat' (DebCfg) 'Sẽ áp dụng toàn bộ thiết lập trong file bạn chọn.' 'E8E5')
  (Item 'Tắt Telemetry' 'Giảm thu thập dữ liệu' (Deb '-Silent -DisableTelemetry') '' 'E72E')
  (Item 'Tắt Copilot' 'Gỡ Copilot khỏi Windows' (Deb '-Silent -DisableCopilot') '' 'E7BA')
  (Item 'Tắt Recall' 'Và Click to Do' (Deb '-Silent -DisableRecall') '' 'E7B3')
  (Item 'Tắt Widgets' 'Bảng tin trên taskbar' (Deb '-Silent -DisableWidgets') '' 'E8A1')
  (Item 'Tắt gợi ý, quảng cáo' 'Start, Settings, thông báo' (Deb '-Silent -DisableSuggestions') '' 'E7BA')
  (Item 'Tắt Bing trong Search' 'Tìm kiếm chỉ trong máy' (Deb '-Silent -DisableBing') '' 'E721')
  (Item 'Menu chuột phải cũ' 'Kiểu Windows 10' (Deb '-Silent -RevertContextMenu') '' 'E8DE')
  (Item 'Hiện đuôi file' 'Hiện .docx, .exe...' (Deb '-Silent -ShowKnownFileExt') '' 'E8A5')
  (Item 'Hiện file ẩn' 'Hidden files và folders' (Deb '-Silent -ShowHiddenFolders') '' 'E7B3')
  (Item 'Taskbar căn trái' 'Nút Start về bên trái' (Deb '-Silent -TaskbarAlignLeft') '' 'E75B')
  (Item 'Chế độ tối' 'Dark mode cho Windows' (Deb '-Silent -EnableDarkMode') '' 'E708')
  (Item 'Mở nhật ký' 'Log của Win11Debloat' (OpenDir '%LOCALAPPDATA%\Win11Debloat\Logs') '' 'E8A5')
  (Item 'Mở thư mục sao lưu' 'Backup registry trước khi đổi' (OpenDir '%LOCALAPPDATA%\Win11Debloat\Backups') '' 'E8B7')
 )}
 'Gỡ cài đặt' = @{ C = '#EF4444'; I = 'E74D'; S = 'Hãy đọc kỹ cảnh báo trước khi chạy'; Items = @(
  (Item 'Gỡ phần mềm (chọn nhiều)' 'Tìm, tick chọn rồi gỡ một lượt' (Ui 'Uninstall') '' 'E74D')
  (Item 'Gỡ Microsoft Office' 'Gỡ sạch Office' (Kit 'X_OFFICE') 'Xóa Office, cấu hình và profile Outlook. File tài liệu KHÔNG bị xóa.' 'E8A5')
  (Item 'Gỡ Microsoft Edge' 'Chế độ ép buộc' (Kit 'X_EDGE') 'Cưỡng chế xóa Edge, có thể ảnh hưởng ứng dụng dùng WebView/Edge.' 'E774')
  (Item 'Gỡ Microsoft Teams' 'Tất cả phiên bản (mới, classic, machine-wide)' (Tool 'UN_TEAMS') 'Teams sẽ bị đóng và gỡ cho mọi người dùng trên máy.' 'E8F2')
  (Item 'Gỡ OneDrive' 'Dừng đồng bộ và gỡ ứng dụng' (Tool 'UN_ONEDRIVE') 'OneDrive ngừng đồng bộ. File đã tải về máy vẫn giữ nguyên trong thư mục OneDrive.' 'E753')
  (Item 'Gỡ app rác Windows 11' 'Clipchamp, Xbox, Solitaire... (Win11Debloat)' (Deb '-Silent -RemoveApps') 'Sẽ gỡ bộ app mặc định của Win11Debloat.' 'E74D')
  (Item 'Apps & Features' 'Trang gỡ ứng dụng của Windows' (Open 'ms-settings:appsfeatures') '' 'E713')
 )}
}
# Thẻ "Bảo vệ & công cụ" của trang Macro Office
$macroItems = @(
  (Item 'Dọn macro tự chạy' 'Cách ly file trong XLSTART/STARTUP, đặt lại Normal.dotm' (Tool 'RP_MACRO') 'Word/Excel/Outlook... đang mở sẽ bị đóng. Hãy lưu file trước. Mọi file trong XLSTART/STARTUP (kể cả PERSONAL.XLSB) sẽ được chuyển vào thư mục cách ly, khôi phục lại được.' 'EA18')
  (Item 'Siết bảo mật macro' 'Tắt macro mặc định, chặn macro từ Internet' (Tool 'RP_MACRO_POLICY' 'on') 'Macro sẽ không tự chạy, phải bấm Enable Content. Macro trong file tải từ Internet/email bị chặn hẳn.' 'E72E')
  (Item 'Bỏ chính sách macro' 'Trả về mặc định của Office' (Tool 'RP_MACRO_POLICY' 'off') '' 'E785')
  (Item 'Quét virus thư mục' 'Defender quét thư mục tài liệu' (Tool 'RP_DEFENDER' '{0}' (Folder 'Thư mục cần quét')) '' 'EA18')
  (Item 'Khôi phục file đã cách ly' 'Chọn file để trả về chỗ cũ' (Ui 'Restore') '' 'E777')
  (Item 'Mở thư mục cách ly' 'File đã cách ly (đuôi .quarantine)' (OpenDir '%ProgramData%\SoftwareCenter\Quarantine') '' 'E8B7')
  (Item 'Nhật ký Auto Guard' 'Các lần tự động cách ly' (OpenDir '%ProgramData%\SoftwareCenter\MacroGuard') '' 'E8A5')
)
$builtinItems = @(
  (Item 'FastCopy' 'Chép file dung lượng lớn nhanh, kiểm tra lỗi' (BuiltIn 'FastCopy' 'FastCopy.exe') '' 'E8C8')
  (Item 'UniKey (chạy ngay)' 'Bộ gõ tiếng Việt, không cần cài' (BuiltIn 'UniKey' 'UniKeyNT.exe' -AsUser) '' 'E765')
  (Item 'Cài UniKey cho máy' 'Chép vào Program Files, tự chạy khi đăng nhập' (Tool 'TOOL_UNIKEY_INSTALL') '' 'E765')
)

# ============================== TIỆN ÍCH GIAO DIỆN ==============================
$script:appIcon = $null
try { $script:appIcon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $root 'app.ico'))) } catch { }
function Brush($hex) { (New-Object System.Windows.Media.BrushConverter).ConvertFromString($hex) }
function Text($value, $size = 13, $color = '#0F172A') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $value; $t.FontSize = $size; $t.Foreground = Brush $color; $t.TextTrimming = 'CharacterEllipsis'
    $t
}
function Glyph($code, $size, $color) {
    $t = Text ([string][char][Convert]::ToInt32($code, 16)) $size $color
    $t.FontFamily = New-Object System.Windows.Media.FontFamily($iconFont)
    $t.VerticalAlignment = 'Center'; $t.HorizontalAlignment = 'Center'; $t.TextTrimming = 'None'
    $t
}
function Shade($hex, [double]$f) {
    # f < 0: tối hơn, f > 0: sáng hơn
    $c = [System.Windows.Media.ColorConverter]::ConvertFromString($hex)
    $m = { param($v) if ($f -lt 0) { [byte]([double]$v * (1 + $f)) } else { [byte]([double]$v + (255 - [double]$v) * $f) } }
    '#{0:X2}{1:X2}{2:X2}' -f (& $m $c.R), (& $m $c.G), (& $m $c.B)
}
function Grad($a, $b) {
    $g = New-Object System.Windows.Media.LinearGradientBrush
    $g.StartPoint = '0,0'; $g.EndPoint = '1,1'
    $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.ColorConverter]::ConvertFromString($a)), 0))
    $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.ColorConverter]::ConvertFromString($b)), 1))
    $g
}
# Dịch toàn bộ chữ tĩnh trong một cây giao diện
function Translate-Tree($o) {
    if ($script:lang -ne 'en' -or -not $o) { return }
    if ($o -is [System.Windows.Controls.TextBlock]) { if ($o.Text) { $o.Text = L $o.Text } }
    elseif ($o -is [System.Windows.Controls.ContentControl] -and $o.Content -is [string]) { $o.Content = L $o.Content }
    elseif ($o -is [System.Windows.Controls.HeaderedItemsControl] -and $o.Header -is [string]) { $o.Header = L $o.Header }
    if ($o -is [System.Windows.Window] -and $o.Title) { $o.Title = L $o.Title }
    if ($o -is [System.Windows.FrameworkElement] -and $o.ToolTip -is [string]) { $o.ToolTip = L $o.ToolTip }
    if ($o -is [System.Windows.Controls.DataGrid]) { foreach ($c in $o.Columns) { if ($c.Header -is [string]) { $c.Header = L $c.Header } } }
    foreach ($c in @([System.Windows.LogicalTreeHelper]::GetChildren($o))) { if ($c -is [System.Windows.DependencyObject]) { Translate-Tree $c } }
}
function New-Dialog($xaml) {
    $d = [Windows.Markup.XamlReader]::Parse($xaml)
    if ($script:win -and $script:win.IsVisible) { $d.Owner = $script:win }
    if ($script:appIcon) { $d.Icon = $script:appIcon }
    Translate-Tree $d
    $d
}

# Hộp thông báo riêng (thay MessageBox: có icon ứng dụng, cùng phong cách giao diện)
$msgXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="460" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="White" Title="Software Center">
  <StackPanel Margin="24,20,24,18">
    <DockPanel>
      <Border x:Name="Badge" DockPanel.Dock="Left" Width="42" Height="42" CornerRadius="21" Margin="0,0,14,0" VerticalAlignment="Top">
        <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Border>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="H" FontSize="15" FontWeight="SemiBold" TextWrapping="Wrap" Foreground="#0F172A"/>
        <TextBlock x:Name="M" TextWrapping="Wrap" Foreground="#334155" Margin="0,4,0,0"/>
      </StackPanel>
    </DockPanel>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
      <Button x:Name="No" Content="Không" MinWidth="96" Padding="12,6" Margin="0,0,8,0" IsCancel="True"/>
      <Button x:Name="Yes" Content="OK" MinWidth="96" Padding="12,6" IsDefault="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
function Show-Msg([string]$text, [string]$kind = 'info', [string]$title = '', [switch]$YesNo, [string]$YesText = '') {
    $d = New-Dialog $msgXaml
    $map = @{ info = @('#4F46E5', 'E946'); ok = @('#16A34A', 'E73E'); warn = @('#D97706', 'E7BA'); error = @('#DC2626', 'E711'); ask = @('#4F46E5', 'E9CE') }
    $k = $map[$kind]; if (-not $k) { $k = $map.info }
    $d.FindName('Badge').Background = Brush $k[0]
    $d.FindName('Ico').Text = [string][char][Convert]::ToInt32($k[1], 16)
    if (-not $title) { $title = switch ($kind) { 'error' { L 'Có lỗi' } 'warn' { L 'Lưu ý' } 'ok' { L 'Hoàn tất' } 'ask' { L 'Xác nhận' } default { 'Software Center' } } }
    $d.FindName('H').Text = $title
    $d.FindName('M').Text = $text
    $yes = $d.FindName('Yes'); $no = $d.FindName('No')
    if ($YesNo) { $yes.Content = if ($YesText) { $YesText } else { L 'Đồng ý' }; $no.Content = L 'Hủy' } else { $no.Visibility = 'Collapsed'; $yes.IsCancel = $true }
    $yes.Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).DialogResult = $true })
    [bool]$d.ShowDialog()
}
function Say($msg, $icon = 'info') { $k = switch ($icon) { 'Warning' { 'warn' } 'Error' { 'error' } 'Information' { 'info' } default { $icon } }; [void](Show-Msg $msg $k) }

# ============================== THÔNG BÁO GÓC MÀN HÌNH ==============================
$toastXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="392" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" FontFamily="Segoe UI" FontSize="13" Opacity="0">
  <Border Margin="10" CornerRadius="12" Background="White" BorderBrush="#E2E8F0" BorderThickness="1">
    <Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="3" Opacity="0.22"/></Border.Effect>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="5"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <Border x:Name="Accent" CornerRadius="12,0,0,12"/>
      <DockPanel Grid.Column="1" Margin="14,12,10,12">
        <DockPanel DockPanel.Dock="Top">
          <Button x:Name="X" DockPanel.Dock="Right" Content="&#xE711;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Width="24" Height="22" Background="Transparent" BorderThickness="0" Foreground="#64748B" Cursor="Hand"/>
          <Image x:Name="Logo" Width="16" Height="16" Margin="0,0,7,0"/>
          <TextBlock x:Name="Cap" Text="Software Center" Foreground="#64748B" FontSize="11.5" VerticalAlignment="Center"/>
        </DockPanel>
        <DockPanel Margin="0,8,0,0">
          <Border x:Name="Badge" DockPanel.Dock="Left" Width="34" Height="34" CornerRadius="17" Margin="0,0,12,0" VerticalAlignment="Top">
            <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel>
            <TextBlock x:Name="H" FontWeight="SemiBold" FontSize="14" Foreground="#0F172A" TextWrapping="Wrap"/>
            <TextBlock x:Name="M" Foreground="#475569" TextWrapping="Wrap" Margin="0,2,0,0" MaxHeight="80" TextTrimming="CharacterEllipsis"/>
            <WrapPanel x:Name="Acts" Margin="0,8,0,0"/>
          </StackPanel>
        </DockPanel>
      </DockPanel>
    </Grid>
  </Border>
</Window>
'@
$script:toasts = New-Object System.Collections.ArrayList
function Update-ToastLayout {
    $wa = [System.Windows.SystemParameters]::WorkArea
    $y = $wa.Bottom - 4
    foreach ($t in @($script:toasts)) {
        $h = if ($t.ActualHeight -gt 0) { $t.ActualHeight } else { 120 }
        $y -= $h
        $t.Left = $wa.Right - $t.Width - 4; $t.Top = $y
        if ($y -lt $wa.Top + 100) { $t.Visibility = 'Hidden' }
    }
}
function Close-Toast($t) { if ($script:toasts.Contains($t)) { [void]$script:toasts.Remove($t); try { $t.Close() } catch { } ; Update-ToastLayout } }
function Invoke-ToastAction($a) {
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    switch ($a.F) {
        'log' { Show-LogViewer $a.D }
        'open' { try { Start-Process $a.D } catch { } }
        'folder' { Start-Process explorer.exe "$q$($a.D)$q" }
        'select' { Start-Process explorer.exe "/select,$q$($a.D)$q" }
        'inv' { Show-InvResult $a.D }
        'nav' { Activate-Main; Select-Nav $a.D }
    }
}
# Kind: ok | warn | error | info | run. Actions: @(@{ T = 'nhãn'; F = 'log|open|folder|select|inv|nav'; D = dữ liệu })
function Show-Toast([string]$Title, [string]$Text, [string]$Kind = 'ok', $Actions = @(), [int]$Seconds = 9) {
    try {
        $t = [Windows.Markup.XamlReader]::Parse($toastXaml)
        $map = @{ ok = @('#16A34A', 'E73E'); warn = @('#D97706', 'E7BA'); error = @('#DC2626', 'E711'); info = @('#4F46E5', 'E946'); run = @('#4F46E5', 'E768') }
        $k = $map[$Kind]; if (-not $k) { $k = $map.info }
        $t.FindName('Accent').Background = Brush $k[0]; $t.FindName('Badge').Background = Brush $k[0]
        $t.FindName('Ico').Text = [string][char][Convert]::ToInt32($k[1], 16)
        $t.FindName('H').Text = $Title; $t.FindName('M').Text = $Text
        if ($script:appIcon) { $t.FindName('Logo').Source = $script:appIcon; $t.Icon = $script:appIcon }
        $t.FindName('X').Tag = $t
        $t.FindName('X').Add_Click({ param($s, $e) Close-Toast $s.Tag })
        $acts = $t.FindName('Acts')
        foreach ($a in @($Actions)) {
            if (-not $a) { continue }
            $b = New-Object System.Windows.Controls.Button
            $b.Content = $a.T; $b.Tag = @{ A = $a; W = $t }; $b.Margin = '0,0,8,0'; $b.Padding = '10,4'; $b.Cursor = 'Hand'
            $b.Background = Brush '#EEF2FF'; $b.BorderBrush = Brush '#C7D2FE'; $b.Foreground = Brush '#3730A3'
            $b.Add_Click({ param($s, $e) $tg = $s.Tag; Close-Toast $tg.W; Invoke-ToastAction $tg.A })
            [void]$acts.Children.Add($b)
        }
        if (-not $acts.Children.Count) { $acts.Visibility = 'Collapsed' }
        [void]$script:toasts.Insert(0, $t)
        $t.Add_Loaded({ Update-ToastLayout })
        $t.Add_SizeChanged({ Update-ToastLayout })
        $t.Show()
        $t.BeginAnimation([System.Windows.Window]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(220))))))
        $tm = New-Object System.Windows.Threading.DispatcherTimer
        $tm.Interval = [TimeSpan]::FromSeconds($Seconds)
        $tm.Tag = $t
        $tm.Add_Tick({ param($s, $e) if (-not $s.Tag.IsMouseOver) { $s.Stop(); Close-Toast $s.Tag } })
        $tm.Start()
        switch ($Kind) { 'ok' { [System.Media.SystemSounds]::Asterisk.Play() } 'warn' { [System.Media.SystemSounds]::Exclamation.Play() } 'error' { [System.Media.SystemSounds]::Hand.Play() } }
    } catch { }
}
function Activate-Main { if ($script:win) { if ($script:win.WindowState -eq 'Minimized') { $script:win.WindowState = 'Normal' }; [void]$script:win.Activate() } }

# ============================== CHẠY TÁC VỤ NGẦM ==============================
# Mỗi tác vụ chạy trong tiến trình ẩn, output ghi ra file log. Xong thì báo bằng thông báo góc màn hình.
$script:jobs = New-Object System.Collections.ArrayList
$script:jobSeq = 0
function Start-BgTask {
    param([string]$Title, [string]$Cmd, [string]$Icon = 'E713', [string]$Color = '#4F46E5', $OnDone = $null, [string]$Result = '', [string]$Key = '', [switch]$View, $Data = $null)
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    if (-not $Key) { $Key = $Title }
    $dup = $script:jobs | Where-Object { $_.Key -eq $Key -and $_.State -eq 'run' } | Select-Object -First 1
    if ($dup) { Show-Toast (L 'Tác vụ này đang chạy') $Title 'info' @(@{ T = (L 'Xem tiến trình'); F = 'log'; D = $dup }); return $null }
    $safe = ($Title -replace '[^\w\-]+', '_').Trim('_')
    if ($safe.Length -gt 50) { $safe = $safe.Substring(0, 50) }
    $log = Join-Path $logDir ('{0}_{1}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), $safe)
    [IO.File]::WriteAllText($log, '')
    $p = Start-Process cmd.exe -ArgumentList "/d /s /c ${q}chcp 65001 >nul & $Cmd < nul > $q$log$q 2>&1$q" -WindowStyle Hidden -PassThru -WorkingDirectory $env:OUTDIR
    $null = $p.Handle
    $script:jobSeq++
    $j = @{ Id = $script:jobSeq; Title = $Title; P = $p; Log = $log; Start = Get-Date; End = $null; State = 'run'; Code = $null; OnDone = $OnDone; Result = $Result; Key = $Key; Icon = $Icon; Color = $Color; Data = $Data; Tail = '' }
    [void]$script:jobs.Insert(0, $j)
    while ($script:jobs.Count -gt 120) { $script:jobs.RemoveAt($script:jobs.Count - 1) }
    if ($View) { Show-LogViewer $j } else { Show-Toast (L 'Đang chạy ngầm') $Title 'run' @(@{ T = (L 'Xem tiến trình'); F = 'log'; D = $j }) 4 }
    Update-JobUi
    $script:jobTimer.Start()
    $j
}
function Stop-BgTask($j) {
    if (-not $j -or $j.State -ne 'run') { return }
    $j.Killed = $true
    Start-Process taskkill.exe -ArgumentList "/T /F /PID $($j.P.Id)" -WindowStyle Hidden -Wait
}
function Get-LogTail($path, [int]$bytes = 4096) {
    try {
        $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite, Delete')
        try {
            $n = [Math]::Min($bytes, $fs.Length); $fs.Position = $fs.Length - $n
            $buf = New-Object byte[] $n; [void]$fs.Read($buf, 0, $n)
            [Text.Encoding]::UTF8.GetString($buf)
        } finally { $fs.Dispose() }
    } catch { '' }
}
function Read-LogText($path) {
    $t = Get-LogTail $path 600000
    $t = $t.Replace("`0", '')
    # dòng tiến trình dùng \r: chỉ giữ trạng thái cuối
    ($t -split "`n" | ForEach-Object { $l = $_.TrimEnd("`r"); if ($l.Contains("`r")) { $l.Split("`r")[-1] } else { $l } }) -join "`r`n"
}
function Complete-Job($j) {
    $j.End = Get-Date
    $j.Code = $j.P.ExitCode
    $j.State = if ($j.Killed) { 'stop' } elseif ($j.Code -eq 0) { 'ok' } else { 'warn' }
    $handled = $false
    if ($j.OnDone) { try { $r = @(& $j.OnDone $j); $handled = ($r.Count -gt 0 -and $r[-1] -eq $true) } catch { } }
    if (-not $handled) {
        $dur = '{0:mm\:ss}' -f ($j.End - $j.Start)
        switch ($j.State) {
            'ok' { Show-Toast (L 'Đã chạy xong') "$($j.Title)  ·  $dur" 'ok' @(@{ T = (L 'Xem kết quả'); F = 'log'; D = $j }, @{ T = (L 'Thư mục kết quả'); F = 'folder'; D = $env:OUTDIR }) }
            'stop' { Show-Toast (L 'Đã dừng') $j.Title 'warn' @(@{ T = (L 'Xem kết quả'); F = 'log'; D = $j }) }
            default { Show-Toast ((L 'Đã chạy xong, có cảnh báo (mã {0})') -f $j.Code) "$($j.Title)  ·  $dur" 'warn' @(@{ T = (L 'Xem kết quả'); F = 'log'; D = $j }) 14 }
        }
    }
    Get-ChildItem $logDir -Filter *.log | Sort-Object LastWriteTime -Descending | Select-Object -Skip 150 | Remove-Item -Force -ErrorAction SilentlyContinue
}
$script:jobTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:jobTimer.Interval = [TimeSpan]::FromMilliseconds(600)
$script:jobTimer.Add_Tick({
    $running = @($script:jobs | Where-Object { $_.State -eq 'run' })
    foreach ($j in $running) { if ($j.P.HasExited) { Complete-Job $j } }
    $running = @($script:jobs | Where-Object { $_.State -eq 'run' })
    if ($running) {
        $j = $running[0]
        $tail = ((Get-LogTail $j.Log 2048).Replace("`0", '') -split "[`r`n]+" | Where-Object { $_.Trim() } | Select-Object -Last 1)
        $j.Tail = "$tail".Trim()
    } else { $script:jobTimer.Stop() }
    Update-JobUi
})

# Cửa sổ xem kết quả (thay khung log cũ): chỉ mở khi người dùng muốn xem
$logXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="900" Height="600" MinWidth="560" MinHeight="360" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13" Background="#F8FAFC" Title="Kết quả">
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="White" BorderBrush="#E2E8F0" BorderThickness="0,0,0,1" Padding="18,14">
      <DockPanel>
        <Border x:Name="Badge" DockPanel.Dock="Left" Width="38" Height="38" CornerRadius="10" Margin="0,0,12,0">
          <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock x:Name="H" FontSize="16" FontWeight="SemiBold" Foreground="#0F172A"/>
          <TextBlock x:Name="S" Foreground="#64748B"/>
        </StackPanel>
      </DockPanel>
    </Border>
    <DockPanel DockPanel.Dock="Bottom" Margin="16,10">
      <Button x:Name="Close" DockPanel.Dock="Right" Content="Đóng" Padding="16,6" IsCancel="True"/>
      <Button x:Name="Stop" DockPanel.Dock="Right" Content="Dừng tác vụ" Padding="14,6" Margin="0,0,8,0"/>
      <StackPanel Orientation="Horizontal">
        <Button x:Name="Copy" Content="Sao chép" Padding="14,6" Margin="0,0,8,0"/>
        <Button x:Name="OpenLog" Content="Mở file log" Padding="14,6" Margin="0,0,8,0"/>
        <Button x:Name="OpenOut" Content="Thư mục kết quả" Padding="14,6"/>
      </StackPanel>
    </DockPanel>
    <Border Margin="16,14,16,0" CornerRadius="10" Background="#0B1220" Padding="2">
      <TextBox x:Name="T" IsReadOnly="True" TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto"
               Background="Transparent" Foreground="#E2E8F0" FontFamily="Cascadia Mono, Consolas" FontSize="12.5" BorderThickness="0" Padding="12,10"/>
    </Border>
  </DockPanel>
</Window>
'@
function Show-LogViewer($j) {
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    if (-not $j) { return }
    if ($j -is [string]) { $j = @{ Title = [IO.Path]::GetFileNameWithoutExtension($j); Log = $j; State = 'ok'; Start = (Get-Item $j).LastWriteTime; Color = '#475569'; Icon = 'E8A5' } }
    $d = New-Dialog $logXaml
    $c = @{}; foreach ($n in 'Badge', 'Ico', 'H', 'S', 'T', 'Close', 'Stop', 'Copy', 'OpenLog', 'OpenOut') { $c[$n] = $d.FindName($n) }
    $c.Badge.Background = Brush $(if ($j.Color) { $j.Color } else { '#4F46E5' })
    $c.Ico.Text = [string][char][Convert]::ToInt32($(if ($j.Icon) { $j.Icon } else { 'E713' }), 16)
    $c.H.Text = $j.Title; $d.Title = $j.Title
    $st = @{ J = $j; C = $c; Len = -1 }
    $refresh = {
        param($st)
        $j = $st.J; $c = $st.C
        $len = $(try { (Get-Item -LiteralPath $j.Log).Length } catch { 0 })
        if ($len -ne $st.Len) {
            $st.Len = $len
            $atEnd = ($c.T.VerticalOffset + $c.T.ViewportHeight + 30 -ge $c.T.ExtentHeight)
            $c.T.Text = Read-LogText $j.Log
            if ($atEnd) { $c.T.ScrollToEnd() }
        }
        $state = switch ($j.State) { 'run' { (L 'Đang chạy') + '  ·  ' + ('{0:mm\:ss}' -f ((Get-Date) - $j.Start)) } 'ok' { L 'Hoàn tất' } 'stop' { L 'Đã dừng' } 'warn' { (L 'Xong (mã {0})') -f $j.Code } default { '' } }
        $c.S.Text = "$state  ·  $($j.Start.ToString('HH:mm:ss dd/MM'))"
        $c.Stop.Visibility = if ($j.State -eq 'run' -and $j.P) { 'Visible' } else { 'Collapsed' }
    }
    & $refresh $st
    $c.T.ScrollToEnd()
    $tm = New-Object System.Windows.Threading.DispatcherTimer
    $tm.Interval = [TimeSpan]::FromMilliseconds(800)
    $tm.Tag = @{ St = $st; R = $refresh }
    $tm.Add_Tick({ param($s, $e) & $s.Tag.R $s.Tag.St; if ($s.Tag.St.J.State -ne 'run') { & $s.Tag.R $s.Tag.St; $s.Stop() } })
    if ($j.State -eq 'run') { $tm.Start() }
    $d.Tag = $tm
    $d.Add_Closed({ param($s, $e) $s.Tag.Stop() })
    $c.Copy.Tag = $c.T; $c.Copy.Add_Click({ param($s, $e) if ($s.Tag.Text) { [System.Windows.Clipboard]::SetText($s.Tag.Text) } })
    $c.OpenLog.Tag = $j.Log; $c.OpenLog.Add_Click({ param($s, $e) Start-Process notepad.exe "$q$($s.Tag)$q" })
    $c.OpenOut.Add_Click({ Start-Process explorer.exe "$q$env:OUTDIR$q" })
    $c.Stop.Tag = $j; $c.Stop.Add_Click({ param($s, $e) if (Show-Msg ((L 'Dừng tác vụ: {0}?') -f $s.Tag.Title + "`r`n" + (L 'Tác vụ đang ghi dở có thể để lại thay đổi chưa hoàn chỉnh.')) 'warn' '' -YesNo) { Stop-BgTask $s.Tag } })
    $c.Close.Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).Close() })
    $d.Show()
}

# ============================== HỘP XÁC NHẬN / NHẬP LIỆU ==============================
$dlgXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="500" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="White" Title="Xác nhận">
  <StackPanel Margin="24,20">
    <DockPanel>
      <Border x:Name="Badge" DockPanel.Dock="Left" Width="44" Height="44" CornerRadius="12" Margin="0,0,14,0" VerticalAlignment="Top">
        <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Border>
      <StackPanel>
        <TextBlock x:Name="T" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap" Foreground="#0F172A"/>
        <TextBlock x:Name="D" Foreground="#64748B" TextWrapping="Wrap" Margin="0,2,0,0"/>
      </StackPanel>
    </DockPanel>
    <Border x:Name="WB" Background="#FEF3C7" BorderBrush="#FCD34D" BorderThickness="1" CornerRadius="8" Padding="12,9" Margin="0,16,0,0">
      <TextBlock x:Name="W" TextWrapping="Wrap" Foreground="#92400E"/>
    </Border>
    <StackPanel x:Name="InRow" Margin="0,16,0,0">
      <TextBlock x:Name="L" Margin="0,0,0,5" Foreground="#334155"/>
      <DockPanel>
        <Button x:Name="Br" DockPanel.Dock="Right" Content="Chọn..." Padding="12,4" Margin="6,0,0,0"/>
        <TextBox x:Name="V" Padding="7,6"/>
      </DockPanel>
    </StackPanel>
    <TextBlock x:Name="Bg" Text="Tác vụ chạy ngầm, bạn có thể tiếp tục dùng ứng dụng. Xong sẽ có thông báo." Foreground="#64748B" FontSize="12" TextWrapping="Wrap" Margin="0,14,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
      <Button x:Name="No" Content="Hủy" Width="100" Padding="0,7" Margin="0,0,8,0" IsCancel="True"/>
      <Button x:Name="Yes" Content="Chạy" Width="100" Padding="0,7" IsDefault="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
# Trả về $null nếu bấm Hủy, ngược lại trả về giá trị nhập ('' nếu không có ô nhập)
function Show-Confirm($it, $color) {
    $d = New-Dialog $dlgXaml
    $c = @{}; foreach ($n in 'Badge', 'Ico', 'T', 'D', 'WB', 'W', 'InRow', 'L', 'Br', 'V', 'No', 'Yes') { $c[$n] = $d.FindName($n) }
    $c.Badge.Background = Brush $color
    $c.Ico.Text = [string][char][Convert]::ToInt32($it.I, 16)
    $c.T.Text = L $it.T; $c.D.Text = L $it.D
    if ($it.W) { $c.W.Text = [string][char]0x26A0 + '  ' + (L $it.W); $c.Yes.Content = L 'Vẫn chạy'; $c.Yes.IsDefault = $false; $c.No.IsDefault = $true } else { $c.WB.Visibility = 'Collapsed' }
    $ask = $it.R.Ask
    if ($ask) {
        $c.L.Text = L $ask.Label; $c.V.Text = $ask.Def
        if (-not $ask.Folder) { $c.Br.Visibility = 'Collapsed' }
        $c.Br.Tag = @{ Box = $c.V; T = (L $it.T) }
        $c.Br.Add_Click({
            param($s, $e)
            $f = New-Object System.Windows.Forms.FolderBrowserDialog
            $f.Description = $s.Tag.T; $f.ShowNewFolderButton = $true
            if ($s.Tag.Box.Text -and (Test-Path -LiteralPath $s.Tag.Box.Text)) { $f.SelectedPath = $s.Tag.Box.Text }
            if ($f.ShowDialog() -eq 'OK') { $s.Tag.Box.Text = $f.SelectedPath }
        })
        $d.Tag = $c.V
        $d.Add_ContentRendered({ param($s, $e) $s.Tag.Focus(); $s.Tag.SelectAll() })
    } else { $c.InRow.Visibility = 'Collapsed' }
    if (-not $it.R.Type) { $d.FindName('Bg').Visibility = 'Collapsed'; $c.Yes.Content = 'OK' }   # hộp nhập thường, không phải tác vụ
    $c.Yes.Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).DialogResult = $true })
    if (-not $d.ShowDialog()) { return $null }
    if (-not $ask) { return '' }
    $v = $c.V.Text.Trim().Replace('"', '')
    if (-not $v) { if ($ask.Empty) { return '' }; Say (L 'Bạn chưa nhập giá trị.') 'warn'; return $null }
    if ($v.EndsWith('\')) { $v += '.' }   # tránh \" làm hỏng tham số dòng lệnh
    $v
}
# Hộp nhập 1 dòng đơn giản
function Ask-Text($title, $label, $def = '') {
    $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $it = @{ T = $title; D = ''; W = ''; I = 'E70F'; R = @{ Ask = @{ Label = $label; Def = $def; Empty = $true } } }
    Show-Confirm $it '#4F46E5'
}

$ps = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File"
# $Preset/-NoConfirm: dùng cho Trợ lý AI (giá trị đã nhập trong khung chat, cảnh báo đã xác nhận chung).
# Trả về tác vụ ngầm (nếu có) để nơi gọi theo dõi trạng thái.
function Invoke-Tool($it, $color, $Preset = $null, [switch]$NoConfirm) {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $r = $it.R
    $title = L $it.T
    switch ($r.Type) {
        'open' {
            try { $exe, $argz = "$($r.Arg)" -split '\|', 2; if ($argz) { Start-Process $exe $argz } else { Start-Process $exe }; Show-Toast (L 'Đã mở') $title 'info' @() 3 } catch { Say $_.Exception.Message 'error' }
            return
        }
        'dir' { $p = [Environment]::ExpandEnvironmentVariables($r.Arg); New-Item -ItemType Directory -Force -Path $p | Out-Null; Start-Process explorer.exe "$q$p$q"; return }
        'debgui' { Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $q$root\Win11Debloat\Win11Debloat.ps1$q" -WindowStyle Hidden; Show-Toast (L 'Đang mở') 'Win11Debloat' 'info' @() 4; return }
        'ui' { & "Show-$($r.Arg)"; return }
        'tool' { Open-BuiltIn $r; return }
        'inv' { Invoke-Inventory; return }
        'ai' { Open-AiChat $r.Arg; return }
    }
    # Chỉ hỏi lại khi có cảnh báo hoặc cần nhập liệu; còn lại chạy ngầm ngay
    $val = ''
    if ($NoConfirm) {
        if ($r.Ask) {
            $val = "$Preset".Trim().Replace('"', ''); if ($val.EndsWith('\')) { $val += '.' }
            if (-not $val -and -not $r.Ask.Empty) { $val = Show-Confirm $it $color; if ($null -eq $val) { return } }
        }
    }
    elseif ($it.W -or $r.Ask) { $val = Show-Confirm $it $color; if ($null -eq $val) { return } }
    switch ($r.Type) {
        'kit' { $cmd = "$q$root\All_in_One_Troubleshooter_Toolkit.bat$q $($r.Arg)"; if ($val) { $cmd += " $q$val$q" } }
        'bat' { $cmd = "$q$(Join-Path $root $r.Arg)$q"; if ($r.Extra) { $cmd += " $($r.Extra)" } }
        'ps' {
            $cmd = "$ps $q$root\tools.ps1$q -Action $($r.Arg)"
            $a = if ($r.Tpl) { $r.Tpl -f $val } else { '' }
            if ($a) { $cmd += " -Arg $q$a$q" }
        }
        'deb' { $cmd = "$ps $q$root\Win11Debloat\Win11Debloat.ps1$q $($r.Arg)" }
        'debcfg' {
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Filter = (L 'File cấu hình') + ' (*.json)|*.json'
            if ($dlg.ShowDialog() -ne 'OK') { return }
            $cmd = "$ps $q$root\Win11Debloat\Win11Debloat.ps1$q -Silent -Config $q$($dlg.FileName)$q"
        }
    }
    Start-BgTask -Title $title -Cmd $cmd -Icon $it.I -Color $color -View:([bool]$it.V) -Key "$($r.Type):$($r.Arg):$val"
}

# ============================== CÔNG CỤ ĐI KÈM ==============================
function Open-BuiltIn($r) {
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $dir = Join-Path $root "tools\$($r.Arg)"
    $exe = Join-Path $dir $r.Exe
    try {
        if (-not (Test-Path -LiteralPath $exe)) {
            if (Test-Path $dir) { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
            [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $root "tools\$($r.Arg).zip"), $dir)
        }
        if ($r.User) { Start-Process explorer.exe "$q$exe$q" } else { Start-Process -FilePath $exe -WorkingDirectory $dir }
        Show-Toast (L 'Đã mở') $r.Arg 'info' @() 3
    } catch { Say ((L 'Không mở được {0}: {1}') -f $r.Arg, $_.Exception.Message) 'error' }
}

# ============================== DANH SÁCH CHỌN (dùng chung) ==============================
$pickXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="820" Height="620" MinWidth="560" MinHeight="400" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13" Background="#F8FAFC">
  <DockPanel Margin="18">
    <TextBlock x:Name="H" DockPanel.Dock="Top" FontSize="16" FontWeight="SemiBold" Foreground="#0F172A" TextWrapping="Wrap"/>
    <TextBlock x:Name="Sub" DockPanel.Dock="Top" Foreground="#64748B" TextWrapping="Wrap" Margin="0,2,0,10"/>
    <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
      <TextBlock x:Name="N" DockPanel.Dock="Right" VerticalAlignment="Center" Foreground="#64748B" Margin="10,0,0,0"/>
      <Border CornerRadius="8" Background="White" BorderBrush="#CBD5E1" BorderThickness="1" Padding="8,2">
        <DockPanel>
          <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Foreground="#94A3B8" VerticalAlignment="Center" Margin="0,0,8,0"/>
          <TextBox x:Name="F" BorderThickness="0" Padding="0,5" ToolTip="Gõ để lọc"/>
        </DockPanel>
      </Border>
    </DockPanel>
    <DockPanel DockPanel.Dock="Bottom" Margin="0,12,0,0">
      <Button x:Name="Go" DockPanel.Dock="Right" Content="OK" Padding="20,7" Foreground="White" BorderThickness="0"/>
      <Button x:Name="Cl" DockPanel.Dock="Right" Content="Đóng" Padding="18,7" Margin="0,0,8,0" IsCancel="True"/>
      <CheckBox x:Name="Opt" VerticalAlignment="Center"/>
    </DockPanel>
    <ListBox x:Name="L" BorderBrush="#E2E8F0" Background="White" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
  </DockPanel>
</Window>
'@
# Rows: @(@{ Main; Sub; Tag; Search }) - trả về các Tag được chọn
function Show-Picker($title, $sub, $rows, $okText, $okColor = '#4F46E5', $optText = '', [ref]$optVal, [string]$filter = '') {
    $d = New-Dialog $pickXaml
    $d.Title = $title
    $c = @{}; foreach ($n in 'H', 'Sub', 'N', 'F', 'Go', 'Cl', 'Opt', 'L') { $c[$n] = $d.FindName($n) }
    $c.H.Text = $title; $c.Sub.Text = $sub
    $c.Go.Content = $okText; $c.Go.Background = Brush $okColor
    if ($optText) { $c.Opt.Content = $optText; $c.Opt.IsChecked = $true } else { $c.Opt.Visibility = 'Collapsed' }
    foreach ($r in $rows) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Margin = '6,4'; $cb.Tag = $r
        $sp = New-Object System.Windows.Controls.StackPanel
        $nt = Text $r.Main 13; $nt.FontWeight = 'SemiBold'
        [void]$sp.Children.Add($nt)
        if ($r.Sub) { [void]$sp.Children.Add((Text $r.Sub 11.5 '#64748B')) }
        $cb.Content = $sp
        [void]$c.L.Items.Add($cb)
    }
    $c.N.Text = (L '{0} mục') -f $c.L.Items.Count
    $c.F.Tag = $c.L
    $c.F.Add_TextChanged({ param($s, $e) $f = $s.Text.Trim(); foreach ($cb in $s.Tag.Items) { $cb.Visibility = if (-not $f -or $cb.Tag.Search.IndexOf($f, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 'Visible' } else { 'Collapsed' } } })
    if ($filter) { $c.F.Text = $filter }
    $c.Go.Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).DialogResult = $true })
    $d.Add_ContentRendered({ param($s, $e) [void]$s.FindName('F').Focus() })
    if (-not $d.ShowDialog()) { return @() }
    if ($optVal) { $optVal.Value = [bool]$c.Opt.IsChecked }
    @($c.L.Items | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag.Tag })
}

# ============================== GỠ PHẦN MỀM (CHỌN NHIỀU) ==============================
function Get-UninstallList {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and -not $_.ParentKeyName } | Sort-Object DisplayName -Unique
}
function Show-Uninstall([string]$Filter = '') {
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    $rows = foreach ($e in Get-UninstallList | Where-Object { $_.UninstallString }) { @{ Main = $e.DisplayName; Sub = "$($e.DisplayVersion)   $($e.Publisher)"; Tag = $e; Search = "$($e.DisplayName) $($e.Publisher)" } }
    $silent = $true
    $sel = @(Show-Picker (L 'Gỡ phần mềm') (L 'Tick chọn các phần mềm cần gỡ rồi bấm Gỡ đã chọn.') $rows (L 'Gỡ đã chọn') '#DC2626' (L 'Gỡ im lặng nếu trình gỡ hỗ trợ (MSI, Inno, NSIS)') ([ref]$silent) $Filter)
    if (-not $sel) { return }
    $names = ($sel | ForEach-Object { '  • ' + $_.DisplayName }) -join "`r`n"
    if (-not (Show-Msg (((L 'Gỡ {0} phần mềm sau?') -f $sel.Count) + "`r`n`r`n$names") 'warn' (L 'Xác nhận gỡ') -YesNo -YesText (L 'Gỡ'))) { return }
    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add('@echo off'); [void]$lines.Add('chcp 65001 >nul')
    $i = 0
    foreach ($e in $sel) {
        $i++
        $s = if ($silent -and $e.QuietUninstallString) { $e.QuietUninstallString } else { "$($e.UninstallString)".Trim() }
        if ($s -match '(?i)msiexec(\.exe)?\s.*?(\{[0-9A-F\-]{36}\})') {
            $s = "msiexec.exe /x $($matches[2]) $(if ($silent) { '/qn' } else { '/passive' }) /norestart"
        } else {
            if ($s -notmatch '^"' -and $s -match '^(.+?\.exe)(.*)$') { $s = "$q$($matches[1])$q$($matches[2])" }
            if ($silent -and -not $e.QuietUninstallString) {
                if ($s -match '(?i)\\unins\d+\.exe') { $s += ' /VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
                elseif ($s -match '(?i)\\(uninst|uninstall|uninstaller)\.exe') { $s += ' /S' }
            }
        }
        $safe = $e.DisplayName -replace '[&|<>^%"()]', ' '
        [void]$lines.Add("echo [$i/$($sel.Count)] Dang go: $safe")
        [void]$lines.Add($s)
        [void]$lines.Add('echo   Ma thoat: %errorlevel%')
    }
    $f = Join-Path $tmpDir 'uninstall.cmd'
    [IO.File]::WriteAllText($f, ($lines -join "`r`n"), (New-Object Text.UTF8Encoding $false))
    [void](Start-BgTask -Title ((L 'Gỡ {0} phần mềm') -f $sel.Count) -Cmd "$q$f$q" -Icon 'E74D' -Color '#EF4444')
}

# ============================== CÀI PHẦN MỀM ==============================
$script:chips = New-Object System.Collections.ArrayList
function Update-Count {
    $n = @($script:chips | Where-Object { $_.IsChecked }).Count
    $script:ui.Count.Text = (L 'Sẽ cài {0} ứng dụng ({1} mặc định + {2} chọn thêm)') -f ($apps.Count + $n), $apps.Count, $n
}
function Build-AppList {
    $script:chips.Clear()
    $ui.AppList.Children.Clear()
    $groups = [ordered]@{ 'Mặc định (luôn cài)' = @($apps) }
    foreach ($o in $optional) { if (-not $groups.Contains($o.G)) { $groups[$o.G] = @() }; $groups[$o.G] += $o }
    foreach ($g in $groups.Keys) {
        $hdr = New-Object System.Windows.Controls.StackPanel
        $hdr.Orientation = 'Horizontal'; $hdr.Margin = '2,14,0,8'
        $ic = Glyph $(if ($groupIcons[$g]) { $groupIcons[$g] } else { 'E8F1' }) 15 '#4F46E5'; $ic.Margin = '0,0,10,0'
        [void]$hdr.Children.Add($ic)
        $h = Text (L $g) 15; $h.FontWeight = 'SemiBold'
        [void]$hdr.Children.Add($h)
        $cnt = Text ('  ·  ' + $groups[$g].Count) 13 '#94A3B8'
        [void]$hdr.Children.Add($cnt)
        [void]$ui.AppList.Children.Add($hdr)
        $wrap = New-Object System.Windows.Controls.WrapPanel
        $wrap.Tag = $hdr
        foreach ($a in $groups[$g]) {
            $c = New-Object System.Windows.Controls.CheckBox
            $c.Style = $win.FindResource('Chip'); $c.Content = L $a.Name; $c.Tag = $a
            $c.ToolTip = if ($a.Id) { "winget: $($a.Id)" } elseif ($a.Url) { $a.Url } else { $a.Name }
            if ($g -eq 'Mặc định (luôn cài)') { $c.IsChecked = $true; $c.IsEnabled = $false }
            else { [void]$script:chips.Add($c); $c.Add_Checked({ Update-Count }); $c.Add_Unchecked({ Update-Count }) }
            [void]$wrap.Children.Add($c)
        }
        [void]$ui.AppList.Children.Add($wrap)
    }
    Update-Count
}
function Filter-AppList {
    $f = $ui.AppFilter.Text.Trim()
    foreach ($w in $ui.AppList.Children) {
        if ($w -isnot [System.Windows.Controls.WrapPanel]) { continue }
        $any = $false
        foreach ($c in $w.Children) {
            $show = (-not $f) -or ("$($c.Content) $($c.Tag.Id)".IndexOf($f, [StringComparison]::OrdinalIgnoreCase) -ge 0)
            $c.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }
            if ($show) { $any = $true }
        }
        $w.Visibility = if ($any) { 'Visible' } else { 'Collapsed' }
        $w.Tag.Visibility = $w.Visibility
    }
}
function Start-Install {
    $queue = @($apps) + @($script:chips | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
    [void](Start-InstallQueue $queue)
}
# Cài một danh sách ứng dụng bất kỳ (dùng chung cho trang Cài phần mềm và Trợ lý AI). Trả về tác vụ ngầm.
function Start-InstallQueue($queue) {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $queue = @($queue)
    $list = Join-Path $tmpDir ('install_{0}.json' -f (Get-Date -Format 'yyyyMMddHHmmss'))
    $res = [IO.Path]::ChangeExtension($list, '.result.json')
    $json = ConvertTo-Json -InputObject @($queue | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; Id = $_.Id; Tool = $_.Tool; Url = $_.Url } }) -Depth 3
    [IO.File]::WriteAllText($list, $json, (New-Object Text.UTF8Encoding $false))
    $done = {
        param($j)
        $r = $null; try { $r = Get-Content $j.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        if (-not $r) { return $false }
        $okN = @($r.Ok).Count; $bad = @($r.Failed)
        if ($bad.Count) { Show-Toast ((L 'Đã cài {0}/{1} ứng dụng') -f $okN, $r.Total) ((L 'Không cài được: {0}') -f ($bad -join ', ')) 'warn' @(@{ T = (L 'Xem chi tiết'); F = 'log'; D = $j }) 20 }
        else { Show-Toast (L 'Cài đặt hoàn tất') ((L 'Đã cài {0}/{1} ứng dụng') -f $okN, $r.Total) 'ok' @(@{ T = (L 'Xem chi tiết'); F = 'log'; D = $j }) 12 }
        $true
    }
    $t = if ($queue.Count -eq 1) { (L 'Cài {0}') -f (L $queue[0].Name) } else { (L 'Cài {0} ứng dụng') -f $queue.Count }
    Start-BgTask -Title $t -Cmd "$ps $q$root\install.ps1$q -List $q$list$q -Out $q$res$q" -Icon 'E896' -Color '#4F46E5' -OnDone $done -Result $res -Key 'install'
}
function Start-UpgradeAll {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $res = Join-Path $tmpDir 'upgrade.result.json'
    Start-BgTask -Title (L 'Cập nhật tất cả phần mềm') -Cmd "$ps $q$root\install.ps1$q -Upgrade -Out $q$res$q" -Icon 'E895' -Color '#4F46E5' -Key 'install'
}

# ============================== KIỂM KÊ MÁY: CẤU HÌNH ==============================
function New-InvConfig {
    [PSCustomObject]@{
        OutputPath = ''
        ConfigServer = ''
        Checks = @([PSCustomObject]@{ Name = 'Zabbix Agent'; Type = 'App'; Match = 'Zabbix' }, [PSCustomObject]@{ Name = 'Sophos'; Type = 'App'; Match = 'Sophos' })
        RequireAll = $true; Overwrite = $false; LocalFallback = $false; Lang = ''; UpdatedAt = ''; UpdatedBy = ''
    }
}
function ConvertTo-InvConfig($j) {
    $c = New-InvConfig
    foreach ($p in $j.PSObject.Properties) { $c | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force }
    # định dạng cũ: Apps = [{Name, Keywords}]
    if ((-not $j.PSObject.Properties['Checks']) -and $j.Apps) { $c.Checks = @($j.Apps | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; Type = 'App'; Match = $_.Keywords } }) }
    $c.Checks = @($c.Checks | Where-Object { $_.Name } | ForEach-Object { [PSCustomObject]@{ Name = "$($_.Name)"; Type = $(if ($_.Type) { "$($_.Type)" } else { 'App' }); Match = $(if ($_.Match) { "$($_.Match)" } else { "$($_.Name)" }) } })
    $c
}
function Read-InvFile($path) { try { if ($path -and (Test-Path -LiteralPath $path)) { return ConvertTo-InvConfig (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) } } catch { }; $null }
function Get-LocalInvConfig { $c = Read-InvFile $invCfgPath; if ($c) { $c } else { New-InvConfig } }
function Get-InvJson($c) {
    [PSCustomObject]@{
        Version = 2; OutputPath = $c.OutputPath; ConfigServer = $c.ConfigServer; Checks = @($c.Checks)
        RequireAll = [bool]$c.RequireAll; Overwrite = [bool]$c.Overwrite; LocalFallback = [bool]$c.LocalFallback; Lang = $script:lang
        UpdatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); UpdatedBy = "$env:COMPUTERNAME\$env:USERNAME"
    } | ConvertTo-Json -Depth 5
}
# Lưu trên máy này; nếu máy này là máy Admin đang chia sẻ cấu hình thì ghi luôn vào thư mục chia sẻ
function Save-InvConfig($c) {
    $json = Get-InvJson $c
    [IO.File]::WriteAllText($invCfgPath, $json, (New-Object Text.UTF8Encoding $false))
    if (Test-Path "$shareRoot\Config") { [IO.File]::WriteAllText("$shareRoot\Config\inventory.json", $json, (New-Object Text.UTF8Encoding $false)) }
    $json
}
function Get-ServerPointer {
    # 1. Gắn trong file exe (xuất từ trang Quản trị)  2. exe chạy từ thư mục chia sẻ  3. đã nhớ trên máy
    if ($env:SC_SERVER) { try { $s = ($env:SC_SERVER | ConvertFrom-Json).Server; if ($s) { return $s } } catch { } }
    if ($env:SC_EXE) { $d = Split-Path $env:SC_EXE; if (Test-Path -LiteralPath (Join-Path $d 'Config\inventory.json')) { return $d } }
    if (Test-Path $serverPath) { $s = (Get-Content $serverPath -Raw).Trim(); if ($s) { return $s } }
    ''
}
# Cấu hình để chạy kiểm kê: ưu tiên bản mới nhất trên máy Admin, lưu lại trên máy làm bản dự phòng
function Resolve-InvConfig([switch]$Ask) {
    $srv = Get-ServerPointer
    if (-not $srv -and -not (Test-Path $invCfgPath) -and $Ask) {
        $ip = Ask-Text (L 'Kết nối máy Admin') (L 'Nhập IP hoặc tên máy của Admin (bỏ trống để dùng cấu hình mặc định)') ''
        if ($null -eq $ip) { return $null }
        if ($ip) { $srv = if ($ip -like '\\*') { $ip.TrimEnd('\', '.') } else { "\\$ip\$shareName" } }
    }
    if ($srv) {
        $c = Read-InvFile (Join-Path $srv 'Config\inventory.json')
        if ($c) {
            if (-not $c.ConfigServer) { $c.ConfigServer = $srv }
            [IO.File]::WriteAllText($serverPath, $srv)
            [IO.File]::WriteAllText($invCfgPath, (Get-InvJson $c), (New-Object Text.UTF8Encoding $false))
            return $c
        }
    }
    Get-LocalInvConfig
}
function Invoke-Inventory {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $c = Resolve-InvConfig -Ask
    if (-not $c) { return }
    $cfgFile = Join-Path $tmpDir 'inventory_run.json'
    [IO.File]::WriteAllText($cfgFile, (Get-InvJson $c), (New-Object Text.UTF8Encoding $false))
    $res = Join-Path $tmpDir ('inventory_{0}.result.json' -f (Get-Date -Format 'yyyyMMddHHmmss'))
    $done = {
        param($j)
        $r = $null; try { $r = Get-Content $j.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        if (-not $r) { return $false }
        $kind = switch ([int]$r.Code) { 0 { 'ok' } 2 { 'warn' } default { 'error' } }
        $acts = @(@{ T = (L 'Xem chi tiết'); F = 'inv'; D = $r })
        if ($r.Output) { $acts += @{ T = (L 'Mở vị trí file'); F = 'select'; D = $r.Output } }
        if ($script:win -and $script:win.IsActive) { Show-InvResult $r }
        else { Show-Toast $r.Title ($(if ($r.Missing) { (L 'Thiếu: {0}') -f (@($r.Missing) -join ', ') } else { $r.Message })) $kind $acts 30 }
        $true
    }
    [void](Start-BgTask -Title (L 'Kiểm kê máy') -Cmd "$ps $q$root\inventory.ps1$q -ConfigFile $q$cfgFile$q -ResultFile $q$res$q" -Icon 'E8F1' -Color '#8B5CF6' -OnDone $done -Result $res -Key 'inventory')
}
$invResXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="540" SizeToContent="Height" MaxHeight="760" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" FontFamily="Segoe UI" FontSize="13" Background="White" Title="Kiểm kê máy">
  <DockPanel>
    <Border x:Name="Head" DockPanel.Dock="Top" Padding="22,18">
      <DockPanel>
        <Border DockPanel.Dock="Left" Width="46" Height="46" CornerRadius="23" Background="#33FFFFFF" Margin="0,0,14,0">
          <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="22" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock x:Name="H" FontSize="17" FontWeight="Bold" Foreground="White" TextWrapping="Wrap"/>
          <TextBlock x:Name="Sub" Foreground="White" Opacity="0.9"/>
        </StackPanel>
      </DockPanel>
    </Border>
    <DockPanel DockPanel.Dock="Bottom" Margin="22,10,22,18">
      <Button x:Name="Ok" DockPanel.Dock="Right" Content="Đóng" MinWidth="100" Padding="12,7" IsDefault="True" IsCancel="True"/>
      <Button x:Name="Open" Content="Mở vị trí file" Padding="12,7" HorizontalAlignment="Left"/>
    </DockPanel>
    <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="22,14,22,0">
      <StackPanel>
        <StackPanel x:Name="List"/>
        <TextBlock x:Name="M" TextWrapping="Wrap" Foreground="#334155" Margin="0,12,0,0"/>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
function Show-InvResult($r) {
    $q = $script:q   # cố định, không bị biến cùng tên của hàm gọi che mất
    $d = New-Dialog $invResXaml
    $color = switch ([int]$r.Code) { 0 { '#16A34A' } 2 { '#D97706' } default { '#DC2626' } }
    $d.FindName('Head').Background = Grad $color (Shade $color -0.25)
    $d.FindName('Ico').Text = [string][char]$(switch ([int]$r.Code) { 0 { 0xE73E } 2 { 0xE7BA } default { 0xE711 } })
    $d.FindName('H').Text = $r.Title
    $d.FindName('Sub').Text = "$($r.Computer)  ·  $(Get-Date -Format 'HH:mm dd/MM/yyyy')"
    $d.FindName('M').Text = $r.Message
    $list = $d.FindName('List')
    foreach ($it in @($r.Items)) {
        $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,4'
        $g = Glyph $(if ($it.Ok) { 'E73E' } else { 'E711' }) 14 $(if ($it.Ok) { '#16A34A' } else { '#DC2626' }); $g.Width = 26; $g.VerticalAlignment = 'Top'; $g.Margin = '0,2,0,0'
        [System.Windows.Controls.DockPanel]::SetDock($g, 'Left'); [void]$row.Children.Add($g)
        $sp = New-Object System.Windows.Controls.StackPanel
        $t = Text "$($it.Name)  ($($it.TypeText))" 13; $t.FontWeight = 'SemiBold'
        [void]$sp.Children.Add($t)
        $dt = Text $it.Detail 12 '#64748B'; $dt.TextWrapping = 'Wrap'
        [void]$sp.Children.Add($dt)
        [void]$row.Children.Add($sp)
        [void]$list.Children.Add($row)
    }
    $o = $d.FindName('Open')
    if ($r.Output) { $o.Tag = $r.Output; $o.Add_Click({ param($s, $e) Start-Process explorer.exe "/select,$q$($s.Tag)$q" }) } else { $o.Visibility = 'Collapsed' }
    [void]$d.ShowDialog()
}

# ============================== MACRO GUARD (giao diện) ==============================
$script:mgData = $null
function Set-MacroGrid($items) {
    $col = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    foreach ($i in @($items)) {
        $lv = switch ($i.Level) { 'Cao' { L 'Cao' } 'Trung bình' { L 'Trung bình' } 'Thấp' { L 'Thấp' } default { L 'Sạch' } }
        $col.Add([PSCustomObject]@{ Level = $i.Level; LevelText = $lv; Score = [int]$i.Score; Name = $i.Name; Folder = $i.Folder; Path = $i.Path; Reasons = (@("$($i.Reasons)" -split '; ' | ForEach-Object { L $_ }) -join '; '); Status = (L "$($i.Status)"); Modified = $i.Modified })
    }
    $ui.MGrid.ItemsSource = $col
    $hi = @($items | Where-Object { $_.Score -ge 50 }).Count; $md = @($items | Where-Object { $_.Score -ge 20 -and $_.Score -lt 50 }).Count; $lo = @($items | Where-Object { $_.Score -lt 20 }).Count
    $ui.MSumHigh.Text = $hi; $ui.MSumMid.Text = $md; $ui.MSumLow.Text = $lo
    $ui.MSumTotal.Text = if ($script:mgData) { "$($script:mgData.Total)" } else { '0' }
    $ui.MEmpty.Visibility = if (@($items).Count) { 'Collapsed' } else { 'Visible' }
}
function Start-MacroScan($target) {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    if (-not $target) { $target = $ui.MPath.Text.Trim() }
    if (-not $target) { Say (L 'Hãy chọn thư mục cần quét.') 'warn'; return }
    $res = Join-Path $tmpDir ('mg_scan_{0}.json' -f (Get-Date -Format 'yyyyMMddHHmmss'))
    $done = {
        param($j)
        try { $script:mgData = Get-Content $j.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $false }
        Set-MacroGrid @($script:mgData.Items)
        $items = @($script:mgData.Items)
        $hi = @($items | Where-Object { $_.Score -ge 50 }).Count; $md = @($items | Where-Object { $_.Score -ge 20 -and $_.Score -lt 50 }).Count
        $kind = if ($hi) { 'error' } elseif ($md) { 'warn' } else { 'ok' }
        $msg = (L 'Đã quét {0} file: {1} có macro, {2} nguy cơ cao, {3} trung bình') -f $script:mgData.Total, $items.Count, $hi, $md
        Show-Toast (L 'SC Macro Guard: quét xong') $msg $kind @(@{ T = (L 'Xem kết quả'); F = 'nav'; D = 'Macro Office' }) 15
        $true
    }
    $ui.MSumTotal.Text = '...'
    [void](Start-BgTask -Title ((L 'Quét macro: {0}') -f $target.Replace('*ALL*', (L 'toàn bộ ổ đĩa')).Replace('*STARTUP*', (L 'thư mục tự chạy Office'))) -Cmd "$ps $q$root\mguard.ps1$q -Action SCAN -Arg $q$target$q -Out $q$res$q" -Icon 'E721' -Color '#DB2777' -OnDone $done -Result $res -Key 'mgscan')
}
function Start-MacroClean($mode) {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $sel = @($ui.MGrid.SelectedItems)
    if (-not $sel) { Say (L 'Hãy chọn (bôi đen) các file trong danh sách. Giữ Ctrl/Shift để chọn nhiều.') 'warn'; return }
    $txt = switch ($mode) {
        'replace' { L 'Tạo bản sạch (không macro) thay cho file gốc. File gốc được chuyển vào thư mục cách ly, khôi phục lại được.' }
        'copy' { L 'Tạo bản sạch (không macro) trong thư mục _DaLamSach bên cạnh file gốc. File gốc giữ nguyên.' }
        default { L 'Chuyển file vào thư mục cách ly (đổi đuôi .quarantine, không mở được nữa). Khôi phục lại được.' }
    }
    $extra = L 'File định dạng mới (xlsm, docm, pptm...) được làm sạch trực tiếp không cần Office. File định dạng cũ (xls, doc, xlsb) cần Excel/Word và sẽ đóng Office đang mở. Macro hợp lệ cũng bị bỏ trong bản sạch.'
    if (-not (Show-Msg ("{0}`r`n`r`n{1}`r`n`r`n{2}" -f ((L '{0} file đã chọn.') -f $sel.Count), $txt, $extra) 'ask' (L 'SC Macro Guard') -YesNo -YesText (L 'Thực hiện'))) { return }
    $list = Join-Path $tmpDir ('mg_clean_{0}.json' -f (Get-Date -Format 'yyyyMMddHHmmss'))
    $res = [IO.Path]::ChangeExtension($list, '.result.json')
    [IO.File]::WriteAllText($list, ([PSCustomObject]@{ Mode = $mode; Files = @($sel | ForEach-Object { $_.Path }) } | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))
    $done = {
        param($j)
        $r = $null; try { $r = Get-Content $j.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        if (-not $r) { return $false }
        $map = @{}; foreach ($x in @($r.Items)) { $map[$x.Path] = $x }
        if ($script:mgData) {
            foreach ($i in @($script:mgData.Items)) { if ($map.ContainsKey($i.Path)) { $i.Status = $map[$i.Path].Status } }
            Set-MacroGrid @($script:mgData.Items)
        }
        $bad = @($r.Items | Where-Object { "$($_.Status)" -like 'Lỗi*' }).Count
        $okN = @($r.Items).Count - $bad
        Show-Toast (L 'SC Macro Guard: đã xử lý') ((L 'Thành công {0}, lỗi {1}') -f $okN, $bad) $(if ($bad) { 'warn' } else { 'ok' }) @(@{ T = (L 'Xem chi tiết'); F = 'log'; D = $j }) 15
        $true
    }
    [void](Start-BgTask -Title ((L 'Làm sạch macro: {0} file') -f $sel.Count) -Cmd "$ps $q$root\mguard.ps1$q -Action CLEAN -Arg $q$list$q -Out $q$res$q" -Icon 'EA18' -Color '#DB2777' -OnDone $done -Result $res -Key 'mgclean')
}
function Update-GuardStatus {
    $t = Get-ScheduledTask -TaskName 'SoftwareCenter Macro Guard' -ErrorAction SilentlyContinue
    if ($t -and $t.State -ne 'Disabled') {
        $ui.MGuardState.Text = L 'Đang BẬT'; $ui.MGuardState.Foreground = Brush '#16A34A'; $ui.MGuardDot.Fill = Brush '#22C55E'
        $ui.MGuardOn.Visibility = 'Collapsed'; $ui.MGuardOff.Visibility = 'Visible'
    } else {
        $ui.MGuardState.Text = L 'Đang tắt'; $ui.MGuardState.Foreground = Brush '#64748B'; $ui.MGuardDot.Fill = Brush '#CBD5E1'
        $ui.MGuardOn.Visibility = 'Visible'; $ui.MGuardOff.Visibility = 'Collapsed'
    }
}
function Show-Restore {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $man = Join-Path $qDir 'manifest.csv'
    $rows = @()
    if (Test-Path $man) { $rows = foreach ($r in @(Import-Csv $man -Encoding UTF8) | Where-Object { Test-Path -LiteralPath $_.Quarantined }) { @{ Main = $r.Original; Sub = "$($r.Time)  ·  $($r.Reason)"; Tag = $r; Search = "$($r.Original) $($r.Reason)" } } }
    if (-not $rows) { Say (L 'Không có file nào trong thư mục cách ly (do SC Macro Guard cách ly).') 'info'; return }
    $sel = @(Show-Picker (L 'Khôi phục file đã cách ly') (L 'File sẽ được trả về đúng vị trí cũ (nếu đã có file cùng tên sẽ thêm hậu tố "khoi phuc"). Chỉ khôi phục khi chắc chắn file an toàn.') $rows (L 'Khôi phục') '#4F46E5')
    if (-not $sel) { return }
    $list = Join-Path $tmpDir 'mg_restore.json'
    [IO.File]::WriteAllText($list, (ConvertTo-Json -InputObject @($sel) -Depth 3), (New-Object Text.UTF8Encoding $false))
    [void](Start-BgTask -Title ((L 'Khôi phục {0} file') -f $sel.Count) -Cmd "$ps $q$root\mguard.ps1$q -Action RESTORE -Arg $q$list$q" -Icon 'E777' -Color '#DB2777')
}

# ============================== THÔNG TIN MÁY (chạy nền) ==============================
$script:sys = [hashtable]::Synchronized(@{ Ready = $false; Stop = $false; Active = $true; Cpu = 0; RamUsed = 0; RamTotal = 1; Sections = @(); Tiles = @{}; Stamp = $null; Refresh = $false })
$sysScript = {
    param($sync)
    $ErrorActionPreference = 'SilentlyContinue'
    function GB($b) { '{0:N1} GB' -f ([double]$b / 1GB) }
    function Collect {
        $secs = New-Object System.Collections.ArrayList
        function Sec($title, $icon, $color) { $s = @{ Title = $title; Icon = $icon; Color = $color; Rows = (New-Object System.Collections.ArrayList); Bars = (New-Object System.Collections.ArrayList) }; [void]$secs.Add($s); $s }
        function R($s, $k, $v) { if ("$v".Trim()) { [void]$s.Rows.Add(@("$k", "$v".Trim())) } }
        $cs = Get-CimInstance Win32_ComputerSystem; $os = Get-CimInstance Win32_OperatingSystem; $bios = Get-CimInstance Win32_BIOS
        $cpu = @(Get-CimInstance Win32_Processor); $bb = Get-CimInstance Win32_BaseBoard
        $win = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $s = Sec 'Hệ thống' 'E7F8' '#4F46E5'
        R $s 'Tên máy' $env:COMPUTERNAME
        R $s 'Người dùng' $(if ($cs.UserName) { $cs.UserName } else { "$env:USERDOMAIN\$env:USERNAME" })
        R $s 'Domain / Workgroup' $(if ($cs.PartOfDomain) { $cs.Domain } else { "WORKGROUP: $($cs.Workgroup)" })
        R $s 'Hệ điều hành' "$($os.Caption) $($win.DisplayVersion)"
        R $s 'Phiên bản (build)' "$($win.CurrentBuild).$($win.UBR)  ·  $($os.OSArchitecture)"
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'" | Select-Object -First 1
        R $s 'Bản quyền Windows' $(if ($lic.LicenseStatus -eq 1) { 'Đã kích hoạt' } elseif ($lic) { 'Chưa kích hoạt' } else { 'Không rõ' })
        R $s 'Ngày cài Windows' $os.InstallDate.ToString('dd/MM/yyyy')
        R $s 'Khởi động lúc' $os.LastBootUpTime.ToString('HH:mm dd/MM/yyyy')
        R $s 'Múi giờ' ([TimeZoneInfo]::Local.DisplayName)
        $s = Sec 'Phần cứng' 'E950' '#8B5CF6'
        R $s 'Hãng / Model' "$($cs.Manufacturer) $($cs.Model)"
        R $s 'Serial / Service Tag' $bios.SerialNumber
        R $s 'Mainboard' "$($bb.Manufacturer) $($bb.Product)"
        R $s 'BIOS' "$($bios.SMBIOSBIOSVersion)  ($($bios.ReleaseDate.ToString('dd/MM/yyyy')))"
        foreach ($c in $cpu) { R $s 'CPU' "$($c.Name.Trim())" ; R $s 'Nhân / luồng' "$($c.NumberOfCores) / $($c.NumberOfLogicalProcessors)  ·  $([math]::Round($c.MaxClockSpeed / 1000, 2)) GHz" }
        $mem = @(Get-CimInstance Win32_PhysicalMemory); $arr = Get-CimInstance Win32_PhysicalMemoryArray
        $type = switch (($mem | Select-Object -First 1).SMBIOSMemoryType) { 20 { 'DDR' } 21 { 'DDR2' } 24 { 'DDR3' } 26 { 'DDR4' } 34 { 'DDR5' } 35 { 'LPDDR5' } 30 { 'LPDDR4' } default { '' } }
        R $s 'RAM' "$(GB $cs.TotalPhysicalMemory)  ·  $(($mem | ForEach-Object { '{0:N0}GB' -f ($_.Capacity / 1GB) }) -join ' + ') $type $((($mem | Select-Object -First 1).ConfiguredClockSpeed)) MHz"
        R $s 'Khe RAM' "$($mem.Count) / $($arr.MemoryDevices)"
        foreach ($g in Get-CimInstance Win32_VideoController) { R $s 'Card đồ họa' "$($g.Name)  ·  $($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution)" }
        $bat = Get-CimInstance Win32_Battery | Select-Object -First 1
        if ($bat) { R $s 'Pin' "$($bat.EstimatedChargeRemaining)%  ·  $(if ($bat.BatteryStatus -eq 2) { 'Đang sạc' } else { 'Dùng pin' })" }
        $s = Sec 'Ổ đĩa' 'EDA2' '#0EA5E9'
        foreach ($d in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
            $used = $d.Size - $d.FreeSpace
            [void]$s.Bars.Add(@{ K = "$($d.DeviceID) $($d.VolumeName)".Trim(); V = ('{0} / {1}  ·  còn trống {2}' -f (GB $used), (GB $d.Size), (GB $d.FreeSpace)); P = $(if ($d.Size) { [math]::Round($used * 100 / $d.Size) } else { 0 }) })
        }
        foreach ($p in Get-PhysicalDisk) { R $s $p.FriendlyName "$(GB $p.Size)  ·  $($p.MediaType) $($p.BusType)  ·  $($p.HealthStatus)" }
        $s = Sec 'Mạng' 'E774' '#10B981'
        foreach ($n in Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' }) {
            $ad = $n.NetAdapter
            R $s $n.InterfaceAlias "$(@($n.IPv4Address.IPAddress) -join ', ')  ·  $($ad.LinkSpeed)"
            R $s '   MAC / Gateway' "$($ad.MacAddress)  ·  $(@($n.IPv4DefaultGateway.NextHop) -join ', ')"
            R $s '   DNS' (@($n.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ', ')
        }
        $ssid = (netsh wlan show interfaces) -match '^\s*SSID\s*:' | Select-Object -First 1
        if ($ssid) { R $s 'Wi-Fi' (($ssid -split ':', 2)[1]) }
        try { $wc = New-Object Net.WebClient; $t = $wc.DownloadStringTaskAsync('https://api.ipify.org'); if ($t.Wait(3000)) { R $s 'IP public' $t.Result } } catch { }
        $s = Sec 'Phần mềm, bảo mật' 'E72E' '#F59E0B'
        $c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
        R $s 'Office' $(if ($c2r) { "$($c2r.ProductReleaseIds)  ·  $($c2r.VersionToReport) $($c2r.Platform)" } else { 'Không thấy Office Click-to-Run' })
        $av = Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct
        R $s 'Antivirus' (($av.displayName | Select-Object -Unique) -join ', ')
        $mp = Get-MpComputerStatus
        if ($mp) { R $s 'Defender' "$(if ($mp.RealTimeProtectionEnabled) { 'Đang bảo vệ' } else { 'Tắt bảo vệ thời gian thực' })  ·  $($mp.AntivirusSignatureLastUpdated.ToString('dd/MM/yyyy'))" }
        R $s 'Tường lửa' ((Get-NetFirewallProfile | ForEach-Object { "$($_.Name): $(if ($_.Enabled) { 'Bật' } else { 'Tắt' })" }) -join '  ·  ')
        $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive
        R $s 'BitLocker' $(if ($bl) { "$($bl.ProtectionStatus)  ·  $($bl.VolumeStatus)" } else { 'Không có' })
        $hf = Get-HotFix | Where-Object InstalledOn | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($hf) { R $s 'Bản cập nhật gần nhất' "$($hf.HotFixID)  ·  $($hf.InstalledOn.ToString('dd/MM/yyyy'))" }
        R $s 'PowerShell / .NET' "$($PSVersionTable.PSVersion)  ·  $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full').Version)"
        $sync.Tiles = @{ Cpu = "$($cpu[0].Name.Trim())"; Boot = $os.LastBootUpTime; Ip = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1 | ForEach-Object { $_.IPv4Address.IPAddress })[0]; Os = "$($os.Caption -replace 'Microsoft ', '') $($win.DisplayVersion)" }
        $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
        $sync.Disk = @{ Used = $c.Size - $c.FreeSpace; Size = $c.Size }
        $sync.Sections = @($secs)
        $sync.Stamp = Get-Date
        $sync.Ready = $true
    }
    Collect
    $n = 0
    while (-not $sync.Stop) {
        # Chỉ đo CPU/RAM khi trang Tổng quan đang hiển thị (WMI tốn CPU nếu chạy liên tục)
        if (-not $sync.Active -and -not $sync.Refresh) { Start-Sleep -Milliseconds 1000; continue }
        try {
            $p = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
            $sync.Cpu = [int]$p.PercentProcessorTime
            $o = Get-CimInstance Win32_OperatingSystem
            $sync.RamTotal = [double]$o.TotalVisibleMemorySize * 1KB; $sync.RamUsed = ([double]$o.TotalVisibleMemorySize - [double]$o.FreePhysicalMemory) * 1KB
        } catch { }
        if ($sync.Refresh) { $sync.Refresh = $false; Collect }
        Start-Sleep -Milliseconds 1800
    }
}
$sysRs = [runspacefactory]::CreateRunspace(); $sysRs.ApartmentState = 'MTA'; $sysRs.Open()
$sysPs = [powershell]::Create(); $sysPs.Runspace = $sysRs
[void]$sysPs.AddScript($sysScript).AddArgument($script:sys)
$sysHandle = $sysPs.BeginInvoke()
function Format-GB($b) { '{0:N1} GB' -f ([double]$b / 1GB) }

# ============================== QUẢN TRỊ: TÀI KHOẢN ==============================
# Mặc định: admin / admin (đổi được sau khi đăng nhập). Lưu dạng PBKDF2-SHA256.
$script:isAdmin = $false
function Get-PwHash($pw, [byte[]]$salt) {
    $k = New-Object Security.Cryptography.Rfc2898DeriveBytes([string]$pw, $salt, 100000, [Security.Cryptography.HashAlgorithmName]::SHA256)
    [Convert]::ToBase64String($k.GetBytes(32))
}
function Get-AdminAccount {
    try { if (Test-Path $adminPath) { $a = Get-Content $adminPath -Raw | ConvertFrom-Json; if ($a.Hash -and $a.Salt) { if (-not $a.User) { $a | Add-Member User 'admin' -Force }; return $a } } } catch { }
    $null
}
function Test-AdminLogin($user, $pw) {
    $a = Get-AdminAccount
    if (-not $a) { return ($user -eq 'admin' -and $pw -eq 'admin') }
    ($user -ieq $a.User) -and ((Get-PwHash $pw ([Convert]::FromBase64String($a.Salt))) -eq $a.Hash)
}
function Set-AdminPassword($pw) {
    $salt = New-Object byte[] 16; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
    [PSCustomObject]@{ User = 'admin'; Salt = [Convert]::ToBase64String($salt); Hash = (Get-PwHash $pw $salt); Updated = (Get-Date -Format 'yyyy-MM-dd HH:mm'); By = "$env:USERDOMAIN\$env:USERNAME" } | ConvertTo-Json | Set-Content $adminPath -Encoding UTF8
}
function Get-LocalIPs {
    @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
        ForEach-Object { [PSCustomObject]@{ IP = $_.IPAddress; Alias = $_.InterfaceAlias } })
}
function Clean-AppName($n) { ($n -replace '\s*\((x64|x86|64-bit|32-bit|64 bit|32 bit|amd64|arm64)[^)]*\)', '' -replace '\s+v?\d+(\.\d+){1,}.*$', '' -replace '\s+-\s*$', '').Trim() }

# ============================================================================================
#                                     GIAO DIỆN CHÍNH
# ============================================================================================
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Software Center" Width="1280" Height="820" MinWidth="860" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#F1F5F9" FontFamily="Segoe UI" FontSize="13"
        TextOptions.TextFormattingMode="Display" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#CBD5E1"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="10,1"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Grid>
            <Border x:Name="b" CornerRadius="10" Background="Transparent" Padding="10,8"><ContentPresenter/></Border>
            <Border x:Name="bar" Width="3" CornerRadius="2" HorizontalAlignment="Left" Margin="0,9" Background="#818CF8" Visibility="Collapsed"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1E293B"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="#26334D"/><Setter TargetName="bar" Property="Visibility" Value="Visible"/><Setter Property="Foreground" Value="White"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Lang" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#CBD5E1"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,6,0"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border x:Name="b" CornerRadius="8" Background="#1E293B" BorderBrush="#334155" BorderThickness="1" Padding="8,5"><ContentPresenter/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#64748B"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="#4F46E5"/><Setter TargetName="b" Property="BorderBrush" Value="#818CF8"/><Setter Property="Foreground" Value="White"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#475569"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border x:Name="b" CornerRadius="9" Background="Transparent" Padding="16,8"><ContentPresenter/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#E2E8F0"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="White"/><Setter Property="Foreground" Value="#DB2777"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Card" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="280"/><Setter Property="Height" Value="86"/><Setter Property="Margin" Value="6"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="14" Background="White" BorderBrush="#E2E8F0" BorderThickness="1" Padding="14,12">
            <Border.Effect><DropShadowEffect x:Name="sh" BlurRadius="10" ShadowDepth="1" Opacity="0.05" Direction="270"/></Border.Effect>
            <ContentPresenter VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#A5B4FC"/><Setter TargetName="b" Property="Background" Value="#FAFBFF"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#EEF2FF"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Chip" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,8,8"/><Setter Property="Foreground" Value="#334155"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="CheckBox">
          <Border x:Name="b" CornerRadius="16" Background="White" BorderBrush="#CBD5E1" BorderThickness="1" Padding="12,6">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="m" Text="+" FontWeight="Bold" Margin="0,0,7,0" Foreground="#94A3B8"/><ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#6366F1"/></Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="b" Property="Background" Value="#4F46E5"/><Setter TargetName="b" Property="BorderBrush" Value="#4F46E5"/>
              <Setter Property="Foreground" Value="White"/><Setter TargetName="m" Property="Text" Value="&#x2713;"/><Setter TargetName="m" Property="Foreground" Value="White"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.75"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="White"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Background" Value="#4F46E5"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="10" Padding="18,9" Background="{TemplateBinding Background}"><ContentPresenter HorizontalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="#334155"/><Setter Property="Margin" Value="6,0,0,0"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" CornerRadius="9" Padding="12,7" Background="White" BorderBrush="#CBD5E1" BorderThickness="1"><ContentPresenter HorizontalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#6366F1"/><Setter TargetName="b" Property="Background" Value="#EEF2FF"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="HeadBtn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="White"/><Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/><Setter Property="FontSize" Value="12"/><Setter Property="Margin" Value="2,0,0,0"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" Width="30" Height="30" CornerRadius="8" Background="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#33FFFFFF"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Panel" TargetType="Border">
      <Setter Property="Background" Value="White"/><Setter Property="CornerRadius" Value="14"/><Setter Property="BorderBrush" Value="#E2E8F0"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="18"/>
      <Setter Property="Effect"><Setter.Value><DropShadowEffect BlurRadius="10" ShadowDepth="1" Opacity="0.05" Direction="270"/></Setter.Value></Setter>
    </Style>
    <Style TargetType="TextBox"><Setter Property="Padding" Value="7,6"/><Setter Property="BorderBrush" Value="#CBD5E1"/><Setter Property="VerticalContentAlignment" Value="Center"/></Style>
    <Style TargetType="PasswordBox"><Setter Property="Padding" Value="7,6"/><Setter Property="BorderBrush" Value="#CBD5E1"/></Style>
    <Style TargetType="ComboBox"><Setter Property="Padding" Value="7,5"/></Style>
    <Style TargetType="ProgressBar"><Setter Property="BorderThickness" Value="0"/><Setter Property="Background" Value="#E2E8F0"/><Setter Property="Height" Value="7"/></Style>
  </Window.Resources>
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition x:Name="SideCol" Width="248"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <!-- ======================= THANH BÊN ======================= -->
    <Border>
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#0F172A" Offset="0"/><GradientStop Color="#1E1B4B" Offset="1"/></LinearGradientBrush>
      </Border.Background>
      <DockPanel>
        <DockPanel DockPanel.Dock="Top" Margin="16,18,12,14">
          <Button x:Name="Burger" DockPanel.Dock="Right" Content="&#xE700;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Width="32" Height="32" Background="Transparent" BorderThickness="0" Foreground="#94A3B8" Cursor="Hand" VerticalAlignment="Top" ToolTip="Thu gọn / mở rộng"/>
          <Image x:Name="Logo" DockPanel.Dock="Left" Width="36" Height="36" Margin="0,0,10,0" VerticalAlignment="Top"/>
          <StackPanel x:Name="Brand" VerticalAlignment="Center">
            <TextBlock Text="Software Center" Foreground="White" FontSize="17" FontWeight="Bold"/>
            <TextBlock x:Name="PcName" Foreground="#94A3B8" FontSize="11.5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
        </DockPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="0,6,0,12">
          <Border Height="1" Background="#26334D" Margin="16,0,16,8"/>
          <StackPanel x:Name="BottomNav"/>
          <DockPanel x:Name="LangRow" Margin="18,10,14,0">
            <TextBlock x:Name="Ver" DockPanel.Dock="Right" Foreground="#475569" FontSize="11" VerticalAlignment="Center"/>
            <StackPanel x:Name="LangStack" Orientation="Horizontal">
              <RadioButton x:Name="LangVi" Style="{StaticResource Lang}" GroupName="lang" ToolTip="Tiếng Việt">
                <StackPanel Orientation="Horizontal">
                  <Border CornerRadius="2" ClipToBounds="True" Width="21" Height="14">
                    <Viewbox Stretch="Fill"><Canvas Width="30" Height="20"><Rectangle Width="30" Height="20" Fill="#DA251D"/><Polygon Fill="#FFFF00" Points="15,4 16.5,8.2 21,8.3 17.4,11 18.7,15.4 15,12.8 11.3,15.4 12.6,11 9,8.3 13.5,8.2"/></Canvas></Viewbox>
                  </Border>
                  <TextBlock x:Name="LangViTxt" Text="VI" Margin="6,0,0,0" FontWeight="SemiBold" FontSize="12" VerticalAlignment="Center"/>
                </StackPanel>
              </RadioButton>
              <RadioButton x:Name="LangEn" Style="{StaticResource Lang}" GroupName="lang" ToolTip="English">
                <StackPanel Orientation="Horizontal">
                  <Border CornerRadius="2" ClipToBounds="True" Width="21" Height="14">
                    <Viewbox Stretch="Fill"><Canvas Width="60" Height="40" ClipToBounds="True">
                      <Rectangle Width="60" Height="40" Fill="#012169"/>
                      <Path Data="M0,0 L60,40 M60,0 L0,40" Stroke="White" StrokeThickness="8"/>
                      <Path Data="M0,0 L60,40 M60,0 L0,40" Stroke="#C8102E" StrokeThickness="3"/>
                      <Path Data="M30,0 V40 M0,20 H60" Stroke="White" StrokeThickness="12"/>
                      <Path Data="M30,0 V40 M0,20 H60" Stroke="#C8102E" StrokeThickness="7"/>
                    </Canvas></Viewbox>
                  </Border>
                  <TextBlock x:Name="LangEnTxt" Text="EN" Margin="6,0,0,0" FontWeight="SemiBold" FontSize="12" VerticalAlignment="Center"/>
                </StackPanel>
              </RadioButton>
            </StackPanel>
          </DockPanel>
        </StackPanel>
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="NavPanel" Margin="0,0,0,6"/></ScrollViewer>
      </DockPanel>
    </Border>
    <!-- ======================= NỘI DUNG ======================= -->
    <Grid Grid.Column="1">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Border x:Name="Banner" CornerRadius="16" Margin="20,16,20,12" Padding="22,16">
        <Border.Effect><DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.12" Direction="270"/></Border.Effect>
        <DockPanel>
          <Border DockPanel.Dock="Right" x:Name="SearchBox" CornerRadius="10" Background="#26FFFFFF" BorderBrush="#40FFFFFF" BorderThickness="1" Padding="10,4" VerticalAlignment="Center">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Foreground="White" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBox x:Name="Search" Width="220" BorderThickness="0" Padding="0,4" Background="Transparent" Foreground="White" CaretBrush="White" ToolTip="Tìm trong TẤT CẢ công cụ (Ctrl+F)"/>
            </StackPanel>
          </Border>
          <Border DockPanel.Dock="Left" Width="52" Height="52" CornerRadius="14" Background="#26FFFFFF" Margin="0,0,16,0">
            <TextBlock x:Name="BigIcon" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="26" Foreground="White" VerticalAlignment="Center" HorizontalAlignment="Center"/>
          </Border>
          <StackPanel VerticalAlignment="Center">
            <TextBlock x:Name="Title" FontSize="21" FontWeight="Bold" Foreground="White"/>
            <TextBlock x:Name="Subtitle" Foreground="White" Opacity="0.9" TextWrapping="Wrap"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <Grid Grid.Row="1" Margin="14,0,14,0">
        <!-- Tổng quan hệ thống -->
        <ScrollViewer x:Name="DashPage" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
          <StackPanel Margin="6,0,6,70">
            <DockPanel Margin="0,0,0,10">
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                <Button x:Name="DashRefresh" Style="{StaticResource Ghost}" Content="Làm mới"/>
                <Button x:Name="DashCopy" Style="{StaticResource Ghost}" Content="Sao chép"/>
                <Button x:Name="DashExport" Style="{StaticResource Ghost}" Content="Xuất báo cáo"/>
              </StackPanel>
              <TextBlock x:Name="DashStamp" Foreground="#64748B" VerticalAlignment="Center"/>
            </DockPanel>
            <UniformGrid x:Name="Tiles" Columns="4" Margin="-6,0,-6,6"/>
            <WrapPanel x:Name="DashSections" Margin="-6,0,-6,0"/>
            <TextBlock x:Name="DashLoading" Text="Đang thu thập thông tin máy..." Foreground="#64748B" Margin="6,16"/>
          </StackPanel>
        </ScrollViewer>

        <!-- Cài phần mềm -->
        <DockPanel x:Name="InstallPage" Margin="6,0" Visibility="Collapsed">
          <Border DockPanel.Dock="Bottom" Style="{StaticResource Panel}" Padding="14,10" Margin="0,8,0,0">
            <DockPanel>
              <Button x:Name="Go" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="CÀI ĐẶT" FontSize="14" Margin="0,0,58,0"/>
              <Button x:Name="Upgrade" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Cập nhật tất cả phần mềm" Margin="0,0,8,0"/>
              <Button x:Name="Clear" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Bỏ chọn" Margin="0,0,8,0"/>
              <TextBlock x:Name="Count" VerticalAlignment="Center" FontSize="13.5" Foreground="#334155" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
          </Border>
          <Border DockPanel.Dock="Top" CornerRadius="10" Background="White" BorderBrush="#E2E8F0" BorderThickness="1" Padding="10,3" Margin="0,0,0,4" HorizontalAlignment="Left" Width="320">
            <DockPanel>
              <TextBlock Text="&#xE71C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Foreground="#94A3B8" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBox x:Name="AppFilter" BorderThickness="0" Padding="0,5" ToolTip="Lọc theo tên hoặc ID winget"/>
            </DockPanel>
          </Border>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="AppList" Margin="0,0,0,8"/></ScrollViewer>
        </DockPanel>

        <ScrollViewer x:Name="RepoPage" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><WrapPanel x:Name="BuiltinCards" Margin="0,0,0,70"/></ScrollViewer>
        <ScrollViewer x:Name="ToolPage" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><WrapPanel x:Name="Cards" Margin="0,0,0,70"/></ScrollViewer>

        <!-- Macro Office: SC Macro Guard -->
        <DockPanel x:Name="MacroPage" Margin="6,0" Visibility="Collapsed">
          <Border DockPanel.Dock="Top" CornerRadius="11" Background="#E2E8F0" Padding="4" HorizontalAlignment="Left" Margin="0,0,0,10">
            <StackPanel Orientation="Horizontal">
              <RadioButton x:Name="MTabScan" Style="{StaticResource Tab}" GroupName="mtab" Content="Quét và làm sạch" IsChecked="True"/>
              <RadioButton x:Name="MTabTools" Style="{StaticResource Tab}" GroupName="mtab" Content="Bảo vệ và công cụ"/>
            </StackPanel>
          </Border>
          <Grid>
            <DockPanel x:Name="MScanPanel">
              <Border DockPanel.Dock="Top" Style="{StaticResource Panel}" Padding="14">
                <StackPanel>
                  <DockPanel>
                    <Button x:Name="MScan" DockPanel.Dock="Right" Style="{StaticResource Primary}" Background="#DB2777" Content="Quét" Margin="8,0,0,0" MinWidth="96"/>
                    <Button x:Name="MBrowse" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Chọn thư mục..."/>
                    <TextBox x:Name="MPath" ToolTip="Thư mục cần quét (gồm cả thư mục con)"/>
                  </DockPanel>
                  <WrapPanel Margin="0,10,0,0">
                    <TextBlock Text="Quét nhanh:" Foreground="#64748B" VerticalAlignment="Center" Margin="0,0,4,0"/>
                    <Button x:Name="MQuickUser" Style="{StaticResource Ghost}" Content="Tài liệu người dùng"/>
                    <Button x:Name="MQuickStart" Style="{StaticResource Ghost}" Content="Thư mục tự chạy Office"/>
                    <Button x:Name="MQuickAll" Style="{StaticResource Ghost}" Content="Toàn bộ ổ đĩa"/>
                  </WrapPanel>
                </StackPanel>
              </Border>
              <UniformGrid DockPanel.Dock="Top" Columns="4" Margin="-5,10,-5,0">
                <Border Style="{StaticResource Panel}" Padding="14,10" Margin="5"><StackPanel><TextBlock Text="File đã quét" Foreground="#64748B"/><TextBlock x:Name="MSumTotal" Text="0" FontSize="22" FontWeight="Bold" Foreground="#0F172A"/></StackPanel></Border>
                <Border Style="{StaticResource Panel}" Padding="14,10" Margin="5" Background="#FEF2F2"><StackPanel><TextBlock Text="Nguy cơ cao" Foreground="#B91C1C"/><TextBlock x:Name="MSumHigh" Text="0" FontSize="22" FontWeight="Bold" Foreground="#DC2626"/></StackPanel></Border>
                <Border Style="{StaticResource Panel}" Padding="14,10" Margin="5" Background="#FFFBEB"><StackPanel><TextBlock Text="Trung bình" Foreground="#B45309"/><TextBlock x:Name="MSumMid" Text="0" FontSize="22" FontWeight="Bold" Foreground="#D97706"/></StackPanel></Border>
                <Border Style="{StaticResource Panel}" Padding="14,10" Margin="5" Background="#F0F9FF"><StackPanel><TextBlock Text="Có macro, ít rủi ro" Foreground="#0369A1"/><TextBlock x:Name="MSumLow" Text="0" FontSize="22" FontWeight="Bold" Foreground="#0284C7"/></StackPanel></Border>
              </UniformGrid>
              <Border DockPanel.Dock="Bottom" Style="{StaticResource Panel}" Padding="12,10" Margin="0,8,0,0">
                <WrapPanel>
                  <Button x:Name="MSelRisk" Style="{StaticResource Ghost}" Content="Chọn mức Cao + Trung bình" Margin="0,0,6,0"/>
                  <Button x:Name="MClean" Style="{StaticResource Primary}" Background="#DB2777" Content="Làm sạch (cách ly bản gốc)" Margin="0,0,6,0"/>
                  <Button x:Name="MCleanCopy" Style="{StaticResource Ghost}" Content="Tạo bản sạch, giữ bản gốc"/>
                  <Button x:Name="MQuar" Style="{StaticResource Ghost}" Content="Cách ly"/>
                  <Button x:Name="MOpenLoc" Style="{StaticResource Ghost}" Content="Mở vị trí"/>
                  <Button x:Name="MReport" Style="{StaticResource Ghost}" Content="Xuất báo cáo HTML/CSV"/>
                </WrapPanel>
              </Border>
              <Border Style="{StaticResource Panel}" Padding="0" Margin="0,8,0,0">
                <Grid>
                  <DataGrid x:Name="MGrid" AutoGenerateColumns="False" IsReadOnly="True" SelectionMode="Extended" HeadersVisibility="Column" GridLinesVisibility="Horizontal"
                            HorizontalGridLinesBrush="#F1F5F9" BorderThickness="0" Background="White" RowHeight="30" CanUserResizeRows="False" Margin="6">
                    <DataGrid.RowStyle>
                      <Style TargetType="DataGridRow">
                        <Style.Triggers>
                          <DataTrigger Binding="{Binding Level}" Value="Cao"><Setter Property="Background" Value="#FEF2F2"/></DataTrigger>
                          <DataTrigger Binding="{Binding Level}" Value="Trung bình"><Setter Property="Background" Value="#FFFBEB"/></DataTrigger>
                        </Style.Triggers>
                      </Style>
                    </DataGrid.RowStyle>
                    <DataGrid.Columns>
                      <DataGridTextColumn Header="Mức độ" Binding="{Binding LevelText}" Width="100"/>
                      <DataGridTextColumn Header="Điểm" Binding="{Binding Score}" Width="60"/>
                      <DataGridTextColumn Header="Tên file" Binding="{Binding Name}" Width="2*"/>
                      <DataGridTextColumn Header="Lý do" Binding="{Binding Reasons}" Width="3*"/>
                      <DataGridTextColumn Header="Trạng thái" Binding="{Binding Status}" Width="1.4*"/>
                      <DataGridTextColumn Header="Thư mục" Binding="{Binding Folder}" Width="2*"/>
                    </DataGrid.Columns>
                  </DataGrid>
                  <StackPanel x:Name="MEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="20">
                    <TextBlock Text="&#xEA18;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="40" Foreground="#F9A8D4" HorizontalAlignment="Center"/>
                    <TextBlock Text="Chưa có kết quả. Chọn thư mục rồi bấm Quét." Foreground="#64748B" Margin="0,10,0,0" HorizontalAlignment="Center"/>
                  </StackPanel>
                </Grid>
              </Border>
            </DockPanel>
            <ScrollViewer x:Name="MToolsPanel" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
              <StackPanel>
                <Border Style="{StaticResource Panel}" Margin="0,0,0,10">
                  <DockPanel>
                    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                      <Button x:Name="MGuardOn" Style="{StaticResource Primary}" Background="#16A34A" Content="Bật Auto Guard"/>
                      <Button x:Name="MGuardOff" Style="{StaticResource Ghost}" Content="Tắt Auto Guard"/>
                    </StackPanel>
                    <Border DockPanel.Dock="Left" Width="48" Height="48" CornerRadius="14" Background="#FCE7F3" Margin="0,0,14,0">
                      <TextBlock Text="&#xEA18;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" Foreground="#DB2777" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <StackPanel>
                      <StackPanel Orientation="Horizontal">
                        <TextBlock Text="Auto Guard" FontSize="15" FontWeight="SemiBold"/>
                        <Ellipse x:Name="MGuardDot" Width="9" Height="9" Margin="10,1,6,0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="MGuardState" FontWeight="SemiBold" VerticalAlignment="Center"/>
                      </StackPanel>
                      <TextBlock Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,0" Text="Chạy ngầm mỗi 5 phút và khi đăng nhập (quyền SYSTEM): tự cách ly file macro nguy hiểm trong XLSTART, STARTUP, AddIns, Templates của mọi người dùng và báo cho người đang dùng máy."/>
                    </StackPanel>
                  </DockPanel>
                </Border>
                <WrapPanel x:Name="MacroCards" Margin="0,0,0,70"/>
              </StackPanel>
            </ScrollViewer>
          </Grid>
        </DockPanel>

        <!-- Hoạt động -->
        <DockPanel x:Name="ActivityPage" Margin="6,0" Visibility="Collapsed">
          <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
              <Button x:Name="ActClear" Style="{StaticResource Ghost}" Content="Xóa mục đã xong"/>
              <Button x:Name="ActLogs" Style="{StaticResource Ghost}" Content="Thư mục log"/>
              <Button x:Name="ActOut" Style="{StaticResource Ghost}" Content="Thư mục kết quả"/>
            </StackPanel>
            <TextBlock x:Name="ActSummary" Foreground="#64748B" VerticalAlignment="Center"/>
          </DockPanel>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="ActList" Margin="0,0,0,70"/></ScrollViewer>
        </DockPanel>

        <!-- Quản trị -->
        <Grid x:Name="AdminPage" Visibility="Collapsed">
          <Border x:Name="LoginPanel" Style="{StaticResource Panel}" Padding="30" Width="400" VerticalAlignment="Center" HorizontalAlignment="Center">
            <StackPanel>
              <Border Width="60" Height="60" CornerRadius="30" Background="#EEF2FF" HorizontalAlignment="Center">
                <TextBlock Text="&#xE72E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="26" Foreground="#4F46E5" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <TextBlock Text="Đăng nhập quản trị" FontSize="18" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,12,0,4"/>
              <TextBlock Text="Cấu hình kiểm kê và xuất file cho người dùng" Foreground="#64748B" TextWrapping="Wrap" TextAlignment="Center" Margin="0,0,0,18"/>
              <TextBlock Text="Tên đăng nhập" Foreground="#334155"/>
              <TextBox x:Name="LoginUser" Text="admin" Margin="0,5,0,12"/>
              <TextBlock Text="Mật khẩu" Foreground="#334155"/>
              <PasswordBox x:Name="Pw1" Margin="0,5,0,12"/>
              <TextBlock x:Name="LoginMsg" Foreground="#DC2626" TextWrapping="Wrap" Margin="0,0,0,8"/>
              <Button x:Name="LoginBtn" Style="{StaticResource Primary}" Content="Đăng nhập" IsDefault="True"/>
              <TextBlock x:Name="LoginHint" Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" TextAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
          </Border>
          <ScrollViewer x:Name="SettingsPanel" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
            <StackPanel Margin="6,0,6,70" MaxWidth="1100">
              <Border x:Name="DefaultPwWarn" Background="#FEF3C7" BorderBrush="#FCD34D" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,0,0,10">
                <DockPanel>
                  <Button x:Name="GoChangePw" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Đổi mật khẩu ngay"/>
                  <TextBlock TextWrapping="Wrap" Foreground="#92400E" VerticalAlignment="Center" Text="Bạn đang dùng mật khẩu mặc định admin/admin. Hãy đổi mật khẩu để người khác không vào được trang Quản trị."/>
                </DockPanel>
              </Border>
              <!-- 1. Nơi lưu -->
              <Border Style="{StaticResource Panel}" Margin="0,0,0,10">
                <StackPanel>
                  <TextBlock Text="1. Nơi lưu cấu hình và kết quả" FontSize="15" FontWeight="Bold"/>
                  <TextBlock Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,12" Text="Chọn IP của máy Admin rồi bấm 'Chia sẻ từ máy này': cấu hình được lưu trên máy Admin (\\IP\SoftwareCenter$). Máy khác mở Software Center/Kiểm kê máy sẽ tự lấy cấu hình mới nhất từ đây, không cần đăng nhập Admin."/>
                  <DockPanel Margin="0,0,0,10">
                    <Button x:Name="ShareBtn" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="Chia sẻ từ máy này" Margin="8,0,0,0"/>
                    <TextBlock Text="IP máy Admin:" VerticalAlignment="Center" Margin="0,0,10,0" Foreground="#334155"/>
                    <ComboBox x:Name="IpBox" MinWidth="260" HorizontalAlignment="Left"/>
                  </DockPanel>
                  <TextBlock Text="Máy chủ cấu hình (đường dẫn chia sẻ)" Foreground="#334155"/>
                  <ComboBox x:Name="CfgServer" IsEditable="True" Margin="0,5,0,10" ToolTip="Chọn đường dẫn gợi ý hoặc tự nhập"/>
                  <TextBlock Text="Thư mục lưu kết quả kiểm kê (\\server\share hoặc thư mục trên máy)" Foreground="#334155"/>
                  <DockPanel Margin="0,5,0,0">
                    <Button x:Name="TestOut" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Kiểm tra"/>
                    <Button x:Name="BrowseOut" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Chọn..."/>
                    <ComboBox x:Name="OutPath" IsEditable="True" ToolTip="Chọn đường dẫn gợi ý hoặc tự nhập"/>
                  </DockPanel>
                </StackPanel>
              </Border>
              <!-- 2. Danh sách kiểm tra -->
              <Border Style="{StaticResource Panel}" Margin="0,0,0,10">
                <StackPanel>
                  <DockPanel>
                    <Button x:Name="PickApps" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="Chọn từ ứng dụng trên máy này"/>
                    <StackPanel>
                      <TextBlock Text="2. Ứng dụng, web, app bắt buộc" FontSize="15" FontWeight="Bold"/>
                      <TextBlock Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,0" Text="Máy nào thiếu một trong các mục dưới đây sẽ nhận cảnh báo khi chạy Kiểm kê máy."/>
                    </StackPanel>
                  </DockPanel>
                  <Border Background="#F8FAFC" CornerRadius="10" Padding="10" Margin="0,12,0,8">
                    <DockPanel>
                      <Button x:Name="AddCheck" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="+ Thêm"/>
                      <ComboBox x:Name="AddType" DockPanel.Dock="Left" Width="130" Margin="0,0,6,0"/>
                      <TextBox x:Name="AddName" DockPanel.Dock="Left" Width="200" Margin="0,0,6,0" ToolTip="Tên hiển thị"/>
                      <TextBox x:Name="AddMatch" ToolTip="Từ khóa / URL / đường dẫn / tên tiến trình (nhiều giá trị cách nhau dấu phẩy)"/>
                    </DockPanel>
                  </Border>
                  <TextBlock x:Name="AddHint" Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="2,0,0,8"/>
                  <StackPanel x:Name="ChecksList"/>
                  <TextBlock x:Name="ChecksEmpty" Text="Chưa có mục nào." Foreground="#94A3B8" Margin="4,6"/>
                </StackPanel>
              </Border>
              <!-- 3. Tùy chọn + xuất -->
              <Border Style="{StaticResource Panel}" Margin="0,0,0,10">
                <StackPanel>
                  <TextBlock Text="3. Tùy chọn và phát hành" FontSize="15" FontWeight="Bold" Margin="0,0,0,10"/>
                  <CheckBox x:Name="ChkRequire" Content="Chỉ xuất file khi máy đã cài ĐỦ các mục trên (thiếu thì cảnh báo người dùng)" Margin="0,0,0,6"/>
                  <CheckBox x:Name="ChkOverwrite" Content="Ghi đè file cũ cùng tên máy (bỏ chọn: tạo TENMAY(1).csv, (2)...)" Margin="0,0,0,6"/>
                  <CheckBox x:Name="ChkFallback" Content="Nếu không vào được thư mục chung, lưu tạm ra Desktop\KiemKe của người dùng" Margin="0,0,0,14"/>
                  <WrapPanel>
                    <Button x:Name="SaveCfg" Style="{StaticResource Primary}" Content="Lưu cấu hình" Margin="0,0,8,8"/>
                    <Button x:Name="ExportApp" Style="{StaticResource Primary}" Background="#0D9488" Content="Xuất SoftwareCenter.exe (đã gắn máy Admin)" Margin="0,0,8,8"/>
                    <Button x:Name="ExportExe" Style="{StaticResource Ghost}" Content="Xuất file Kiểm kê riêng (.exe)" Margin="0,0,8,8"/>
                    <Button x:Name="RunInv" Style="{StaticResource Ghost}" Content="Kiểm kê máy này" Margin="0,0,8,8"/>
                    <Button x:Name="MergeCsv" Style="{StaticResource Ghost}" Content="Gộp tất cả CSV" Margin="0,0,8,8"/>
                    <Button x:Name="OpenOut" Style="{StaticResource Ghost}" Content="Mở thư mục kết quả" Margin="0,0,8,8"/>
                  </WrapPanel>
                  <TextBlock x:Name="AdminMsg" Foreground="#059669" TextWrapping="Wrap"/>
                </StackPanel>
              </Border>
              <!-- 4. Tài khoản -->
              <Border x:Name="AccountPanel" Style="{StaticResource Panel}">
                <StackPanel>
                  <DockPanel>
                    <Button x:Name="Logout" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Đăng xuất"/>
                    <StackPanel>
                      <TextBlock Text="4. Tài khoản quản trị" FontSize="15" FontWeight="Bold"/>
                      <TextBlock x:Name="AdminInfo" Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,0"/>
                    </StackPanel>
                  </DockPanel>
                  <UniformGrid Columns="3" Margin="-4,12,-4,0">
                    <StackPanel Margin="4"><TextBlock Text="Mật khẩu hiện tại"/><PasswordBox x:Name="OldPw" Margin="0,5,0,0"/></StackPanel>
                    <StackPanel Margin="4"><TextBlock Text="Mật khẩu mới"/><PasswordBox x:Name="NewPw" Margin="0,5,0,0"/></StackPanel>
                    <StackPanel Margin="4"><TextBlock Text="Nhập lại mật khẩu mới"/><PasswordBox x:Name="NewPw2" Margin="0,5,0,0"/></StackPanel>
                  </UniformGrid>
                  <DockPanel Margin="0,10,0,0">
                    <Button x:Name="ChangePw" DockPanel.Dock="Left" Style="{StaticResource Primary}" Content="Đổi mật khẩu"/>
                    <TextBlock x:Name="PwMsg" Margin="12,0,0,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  </DockPanel>
                </StackPanel>
              </Border>
              <!-- 5. Trợ lý AI -->
              <Border Style="{StaticResource Panel}" Margin="0,10,0,0">
                <StackPanel>
                  <TextBlock Text="5. Trợ lý AI" FontSize="15" FontWeight="Bold"/>
                  <TextBlock Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,12" Text="Mặc định trợ lý dùng bộ hiểu lệnh offline tích hợp (không cần Internet, không gửi dữ liệu ra ngoài). Kết nối AI online để hiểu câu phức tạp hơn và nhờ AI giải thích kết quả. API key được mã hóa (DPAPI) và chỉ Administrators đọc được. Cấu hình lưu riêng trên từng máy."/>
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="140"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <TextBlock Text="Nhà cung cấp" Foreground="#334155" VerticalAlignment="Center"/>
                    <ComboBox x:Name="AiProv" Grid.Column="1" MaxWidth="420" HorizontalAlignment="Left" MinWidth="320" Margin="0,0,0,8"/>
                    <TextBlock Grid.Row="1" Text="Địa chỉ API" Foreground="#334155" VerticalAlignment="Center"/>
                    <TextBox x:Name="AiEndpoint" Grid.Row="1" Grid.Column="1" Margin="0,0,0,8"/>
                    <TextBlock Grid.Row="2" Text="Model" Foreground="#334155" VerticalAlignment="Center"/>
                    <TextBox x:Name="AiModel" Grid.Row="2" Grid.Column="1" MaxWidth="420" HorizontalAlignment="Stretch" Margin="0,0,0,8"/>
                    <TextBlock Grid.Row="3" Text="API key" Foreground="#334155" VerticalAlignment="Center"/>
                    <PasswordBox x:Name="AiKey" Grid.Row="3" Grid.Column="1" MaxWidth="420" HorizontalAlignment="Stretch"/>
                  </Grid>
                  <TextBlock x:Name="AiCfgHint" Foreground="#94A3B8" FontSize="12" TextWrapping="Wrap" Margin="0,8,0,10"/>
                  <WrapPanel>
                    <Button x:Name="AiSaveCfg" Style="{StaticResource Primary}" Content="Lưu cấu hình AI" Margin="0,0,8,0"/>
                    <Button x:Name="AiTestCfg" Style="{StaticResource Ghost}" Content="Kiểm tra kết nối" Margin="0,0,8,0"/>
                  </WrapPanel>
                  <TextBlock x:Name="AiCfgMsg" TextWrapping="Wrap" Margin="0,8,0,0"/>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </Grid>
      </Grid>

      <!-- Thanh trạng thái gọn (không còn khung lệnh) -->
      <Border Grid.Row="2" Background="White" BorderBrush="#E2E8F0" BorderThickness="0,1,0,0" Padding="18,8">
        <DockPanel>
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" Margin="0,0,76,0">
            <Button x:Name="ActBtn" Style="{StaticResource Ghost}" Content="Hoạt động"/>
            <Button x:Name="OutBtn" Style="{StaticResource Ghost}" Content="Thư mục kết quả"/>
          </StackPanel>
          <TextBlock x:Name="Busy" Text="&#xE895;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Foreground="#4F46E5" VerticalAlignment="Center" Margin="0,0,10,0" Visibility="Collapsed" RenderTransformOrigin="0.5,0.5">
            <TextBlock.RenderTransform><RotateTransform/></TextBlock.RenderTransform>
          </TextBlock>
          <TextBlock x:Name="Status" VerticalAlignment="Center" Foreground="#475569" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
      </Border>
    </Grid>

    <!-- ======================= TRỢ LÝ AI: khung chat bật lên ở góc phải dưới ======================= -->
    <Grid x:Name="AiPanel" Grid.ColumnSpan="2" Panel.ZIndex="50" HorizontalAlignment="Right" VerticalAlignment="Bottom"
          Margin="0,0,22,88" Width="430" Height="600" Visibility="Collapsed" RenderTransformOrigin="1,1">
      <Grid.RenderTransform><ScaleTransform ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
      <!-- Bóng đổ vẽ trên tấm nền rỗng, tách khỏi nội dung: chat cập nhật không làm vẽ lại bóng (máy không GPU vẽ Effect bằng CPU) -->
      <Border CornerRadius="18" Background="#F8FAFC"><Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="5" Opacity="0.25" Direction="270" RenderingBias="Performance"/></Border.Effect></Border>
      <Border CornerRadius="18" Background="#F8FAFC" BorderBrush="#CBD5E1" BorderThickness="1">
      <DockPanel>
        <Border DockPanel.Dock="Top" CornerRadius="17,17,0,0" Padding="14,11,10,11">
          <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#0EA5E9" Offset="0"/><GradientStop Color="#4338CA" Offset="1"/></LinearGradientBrush></Border.Background>
          <DockPanel>
            <Button x:Name="AiClose" DockPanel.Dock="Right" Style="{StaticResource HeadBtn}" Content="&#xE921;" ToolTip="Thu nhỏ (Esc)"/>
            <Button x:Name="AiExpand" DockPanel.Dock="Right" Style="{StaticResource HeadBtn}" Content="&#xE740;" ToolTip="Mở rộng / thu hẹp"/>
            <Button x:Name="AiClear" DockPanel.Dock="Right" Style="{StaticResource HeadBtn}" Content="&#xE710;" ToolTip="Cuộc trò chuyện mới"/>
            <Border DockPanel.Dock="Left" Width="42" Height="42" CornerRadius="21" Background="#33FFFFFF" BorderBrush="#66FFFFFF" BorderThickness="1" Margin="0,0,10,0">
              <Image x:Name="AiHeadImg" Margin="3" RenderOptions.BitmapScalingMode="HighQuality"/>
            </Border>
            <StackPanel VerticalAlignment="Center">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="Trợ lý AI" Foreground="White" FontSize="15" FontWeight="Bold"/>
                <Ellipse Width="8" Height="8" Fill="#4ADE80" Margin="8,1,0,0" VerticalAlignment="Center"/>
              </StackPanel>
              <TextBlock x:Name="AiMode" Foreground="#E0F2FE" FontSize="11" TextTrimming="CharacterEllipsis" Margin="0,1,0,0"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <Border DockPanel.Dock="Bottom" Background="White" BorderBrush="#E2E8F0" BorderThickness="0,1,0,0" CornerRadius="0,0,17,17" Padding="12,10,12,8">
          <StackPanel>
            <DockPanel>
              <Button x:Name="AiSend" DockPanel.Dock="Right" Style="{StaticResource Primary}" Margin="8,0,0,0" VerticalAlignment="Bottom" ToolTip="Gửi (Enter). Xuống dòng: Shift+Enter">
                <TextBlock Text="&#xE724;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14"/>
              </Button>
              <Border CornerRadius="10" BorderBrush="#A5B4FC" BorderThickness="1.5" Background="#F8FAFC" Padding="4,2">
                <Grid>
                  <TextBox x:Name="AiInput" BorderThickness="0" Background="Transparent" TextWrapping="Wrap" AcceptsReturn="False" MinHeight="32" MaxHeight="110" VerticalScrollBarVisibility="Auto" Padding="4,6" FontSize="13.5"/>
                  <TextBlock x:Name="AiHint" Text="Nhập yêu cầu, ví dụ: mạng chậm quá, kiểm tra giúp rồi cài Zalo" Foreground="#94A3B8" IsHitTestVisible="False" Margin="8,7,6,6" FontSize="13.5" TextTrimming="CharacterEllipsis"/>
                </Grid>
              </Border>
            </DockPanel>
            <TextBlock Text="Chỉ dùng công cụ có sẵn, luôn để bạn duyệt trước khi chạy." Foreground="#94A3B8" FontSize="10.5" Margin="2,6,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
        </Border>
        <ScrollViewer x:Name="AiScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="AiList" Margin="12,6,12,10"/></ScrollViewer>
      </DockPanel>
      </Border>
    </Grid>

    <!-- Nút robot nổi -->
    <Grid Grid.ColumnSpan="2" Panel.ZIndex="51" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,22,12" Width="66" Height="66">
      <Ellipse x:Name="AiPulse" Fill="#5538BDF8" RenderTransformOrigin="0.5,0.5" IsHitTestVisible="False"><Ellipse.RenderTransform><ScaleTransform/></Ellipse.RenderTransform></Ellipse>
      <Button x:Name="AiFab" Cursor="Hand" ToolTip="Trợ lý AI (Ctrl+K)">
        <Button.Template>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="33" BorderBrush="#BAE6FD" BorderThickness="2">
              <Border.Background><RadialGradientBrush><GradientStop Color="#FFFFFF" Offset="0"/><GradientStop Color="#DBEAFE" Offset="1"/></RadialGradientBrush></Border.Background>
              <Border.Effect><DropShadowEffect Color="#0284C7" BlurRadius="16" ShadowDepth="3" Opacity="0.45" RenderingBias="Performance"/></Border.Effect>
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#38BDF8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#E0F2FE"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Button.Template>
        <Image x:Name="AiFabImg" Margin="6" RenderOptions.BitmapScalingMode="HighQuality"/>
      </Button>
      <Border x:Name="AiDot" Width="15" Height="15" CornerRadius="8" Background="#EF4444" BorderBrush="White" BorderThickness="2" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,1,1,0" Visibility="Collapsed" IsHitTestVisible="False"/>
    </Grid>
  </Grid>
</Window>
'@

$script:current = 'Tổng quan hệ thống'
$script:compactForced = $null
$spinAnim = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 360, (New-Object System.Windows.Duration([TimeSpan]::FromSeconds(1.2))))
$spinAnim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever

# ---------------- Cập nhật phần hiển thị tác vụ ----------------
function Update-JobUi {
    if (-not $script:ui -or -not $script:ui.Status) { return }
    $running = @($script:jobs | Where-Object { $_.State -eq 'run' })
    if ($running) {
        $j = $running[0]
        $el = '{0:mm\:ss}' -f ((Get-Date) - $j.Start)
        $more = if ($running.Count -gt 1) { '  ' + ((L '(+{0} tác vụ khác)') -f ($running.Count - 1)) } else { '' }
        $ui.Status.Text = ((L 'Đang chạy ngầm: {0}') -f $j.Title) + "  ·  $el$more$(if ($j.Tail) { '  ·  ' + $j.Tail })"
        if ($ui.Busy.Visibility -ne 'Visible') { $ui.Busy.Visibility = 'Visible'; $ui.Busy.RenderTransform.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $spinAnim) }
        $ui.ActBtn.Content = (L 'Hoạt động') + " ($($running.Count))"
    } else {
        $last = $script:jobs | Select-Object -First 1
        $ui.Status.Text = if ($last) { (L 'Sẵn sàng. Tác vụ gần nhất: {0}') -f $last.Title } else { (L 'Sẵn sàng. File kết quả lưu ở: {0}') -f $env:OUTDIR }
        if ($ui.Busy.Visibility -eq 'Visible') { $ui.Busy.RenderTransform.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $null); $ui.Busy.Visibility = 'Collapsed' }
        $ui.ActBtn.Content = L 'Hoạt động'
    }
    if ($script:navLabels -and $script:navLabels['Hoạt động']) { $script:navLabels['Hoạt động'].Text = if ($running) { (L 'Hoạt động') + " ($($running.Count))" } else { L 'Hoạt động' } }
    if ($script:current -eq 'Hoạt động' -and $ui.ActivityPage.Visibility -eq 'Visible') {
        $sig = ($script:jobs | ForEach-Object { "$($_.Id)$($_.State)" }) -join ','
        if ($sig -ne $script:actSig) { Render-Activity }
        else { foreach ($j in $running) { $t = $script:actTimes[$j.Id]; if ($t) { $t.Text = "   ·   {0}   ·   {1:mm\:ss}{2}" -f $j.Start.ToString('HH:mm:ss'), ((Get-Date) - $j.Start), $(if ($j.Tail) { '   ·   ' + $j.Tail } else { '' }) } } }
    }
}
function Render-Activity {
    $ui.ActList.Children.Clear()
    $script:actSig = ($script:jobs | ForEach-Object { "$($_.Id)$($_.State)" }) -join ','
    $script:actTimes = @{}
    $run = @($script:jobs | Where-Object { $_.State -eq 'run' }).Count
    $ui.ActSummary.Text = (L '{0} tác vụ trong phiên này, {1} đang chạy. Log lưu tại {2}') -f $script:jobs.Count, $run, $logDir
    if (-not $script:jobs.Count) {
        $t = Text (L 'Chưa có tác vụ nào. Chọn một công cụ ở thanh bên trái để bắt đầu.') 13 '#64748B'; $t.Margin = '6,10'
        [void]$ui.ActList.Children.Add($t); return
    }
    foreach ($j in $script:jobs) {
        $b = New-Object System.Windows.Controls.Border
        $b.Style = $win.FindResource('Panel'); $b.Padding = '14,10'; $b.Margin = '0,0,0,8'
        $dp = New-Object System.Windows.Controls.DockPanel
        $st = switch ($j.State) { 'run' { @('E768', '#4F46E5', (L 'Đang chạy')) } 'ok' { @('E73E', '#16A34A', (L 'Hoàn tất')) } 'stop' { @('E71A', '#64748B', (L 'Đã dừng')) } default { @('E7BA', '#D97706', ((L 'Xong (mã {0})') -f $j.Code)) } }
        $badge = New-Object System.Windows.Controls.Border
        $badge.Width = 36; $badge.Height = 36; $badge.CornerRadius = 10; $badge.Margin = '0,0,12,0'; $badge.Background = Brush $(if ($j.Color) { $j.Color } else { '#4F46E5' })
        $badge.Child = Glyph $j.Icon 16 '#FFFFFF'
        [System.Windows.Controls.DockPanel]::SetDock($badge, 'Left'); [void]$dp.Children.Add($badge)
        $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'; $btns.VerticalAlignment = 'Center'
        $v = New-Object System.Windows.Controls.Button; $v.Style = $win.FindResource('Ghost'); $v.Content = L 'Xem kết quả'; $v.Tag = $j
        $v.Add_Click({ param($s, $e) Show-LogViewer $s.Tag }); [void]$btns.Children.Add($v)
        if ($j.State -eq 'run') {
            $x = New-Object System.Windows.Controls.Button; $x.Style = $win.FindResource('Ghost'); $x.Content = L 'Dừng'; $x.Tag = $j
            $x.Add_Click({ param($s, $e) if (Show-Msg ((L 'Dừng tác vụ: {0}?') -f $s.Tag.Title) 'warn' '' -YesNo) { Stop-BgTask $s.Tag } }); [void]$btns.Children.Add($x)
        }
        [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right'); [void]$dp.Children.Add($btns)
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
        $t = Text $j.Title 14; $t.FontWeight = 'SemiBold'; [void]$sp.Children.Add($t)
        $end = if ($j.End) { $j.End } else { Get-Date }
        $line = New-Object System.Windows.Controls.StackPanel; $line.Orientation = 'Horizontal'
        $g = Glyph $st[0] 11 $st[1]; $g.Margin = '0,0,5,0'; [void]$line.Children.Add($g)
        [void]$line.Children.Add((Text $st[2] 12 $st[1]))
        $tt = Text ("   ·   {0}   ·   {1:mm\:ss}{2}" -f $j.Start.ToString('HH:mm:ss'), ($end - $j.Start), $(if ($j.State -eq 'run' -and $j.Tail) { '   ·   ' + $j.Tail } else { '' })) 12 '#64748B'
        [void]$line.Children.Add($tt); $script:actTimes[$j.Id] = $tt
        [void]$sp.Children.Add($line)
        [void]$dp.Children.Add($sp)
        $b.Child = $dp
        [void]$ui.ActList.Children.Add($b)
    }
}

# ---------------- Thẻ công cụ, bố cục co giãn ----------------
function New-Card($it, $color) {
    $row = New-Object System.Windows.Controls.DockPanel
    $badge = New-Object System.Windows.Controls.Border
    $badge.Width = 44; $badge.Height = 44; $badge.CornerRadius = 12; $badge.Margin = '0,0,12,0'
    $badge.Background = Grad (Shade $color 0.1) (Shade $color -0.12)
    $badge.Child = Glyph $it.I 20 '#FFFFFF'
    [System.Windows.Controls.DockPanel]::SetDock($badge, 'Left')
    [void]$row.Children.Add($badge)
    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.VerticalAlignment = 'Center'
    $t = Text (L $it.T) 14; $t.FontWeight = 'SemiBold'
    [void]$stack.Children.Add($t)
    [void]$stack.Children.Add((Text (L $it.D) 12 '#64748B'))
    if ($it.W) { [void]$stack.Children.Add((Text ("$([char]0x26A0) " + (L 'Có thay đổi quan trọng')) 11 '#D97706')) }
    elseif ($it.V) { [void]$stack.Children.Add((Text ("$([char]0x25B8) " + (L 'Xem kết quả ngay')) 11 '#6366F1')) }
    [void]$row.Children.Add($stack)
    $card = New-Object System.Windows.Controls.Button
    $card.Style = $win.FindResource('Card'); $card.Content = $row; $card.Tag = @{ It = $it; C = $color }
    $card.ToolTip = if ($it.W) { (L $it.D) + "`n$([char]0x26A0) " + (L $it.W) } else { L $it.D }
    $card.Add_Click({ param($s, $e) Invoke-Tool $s.Tag.It $s.Tag.C })
    $card
}
function Fit-Wrap($wrap, [double]$avail, [double]$min = 270) {
    if (-not $wrap -or $avail -le 50) { return }
    $gap = 12
    $cols = [Math]::Max(1, [Math]::Floor(($avail + 0) / ($min + $gap)))
    $w = [Math]::Floor($avail / $cols) - $gap
    foreach ($c in $wrap.Children) { if ($c -is [System.Windows.FrameworkElement] -and $c.Tag -ne 'nofit') { $c.Width = $w } }
}
function Fit-All {
    if (-not $ui) { return }
    Fit-Wrap $ui.Cards ($ui.ToolPage.ActualWidth - 22)
    Fit-Wrap $ui.BuiltinCards ($ui.RepoPage.ActualWidth - 22)
    Fit-Wrap $ui.MacroCards ($ui.MToolsPanel.ActualWidth - 22)
    Fit-Wrap $ui.DashSections ($ui.DashPage.ActualWidth - 10) 430
    $w = $ui.DashPage.ActualWidth
    $ui.Tiles.Columns = if ($w -gt 980) { 4 } elseif ($w -gt 520) { 2 } else { 1 }
}
function Set-Compact([bool]$on) {
    $ui.SideCol.Width = if ($on) { 76 } else { 248 }
    $vis = if ($on) { 'Collapsed' } else { 'Visible' }
    $ui.Brand.Visibility = $vis; $ui.Logo.Visibility = $vis; $ui.Ver.Visibility = $vis
    $ui.LangViTxt.Visibility = $vis; $ui.LangEnTxt.Visibility = $vis
    $ui.LangStack.Orientation = if ($on) { 'Vertical' } else { 'Horizontal' }
    $ui.LangRow.Margin = if ($on) { '14,10,6,0' } else { '18,10,14,0' }
    foreach ($b in $ui.LangVi, $ui.LangEn) { $b.Margin = if ($on) { '0,0,0,6' } else { '0,0,6,0' } }
    foreach ($l in $script:navLabels.Values) { $l.Visibility = $vis }
    foreach ($h in $script:navHeaders) { $h.Visibility = $vis }
    $script:compact = $on
}
function Set-Banner($title, $sub, $icon, $color) {
    $ui.Banner.Background = Grad $color (Shade $color -0.35)
    $ui.Title.Text = $title; $ui.Subtitle.Text = $sub
    $ui.BigIcon.Text = [string][char][Convert]::ToInt32($icon, 16)
}

# ---------------- Trang tổng quan ----------------
function New-Tile($key, $label, $icon, $color) {
    $b = New-Object System.Windows.Controls.Border
    $b.Style = $win.FindResource('Panel'); $b.Margin = '6'; $b.Padding = '16,14'
    $sp = New-Object System.Windows.Controls.StackPanel
    $top = New-Object System.Windows.Controls.DockPanel
    $bd = New-Object System.Windows.Controls.Border; $bd.Width = 34; $bd.Height = 34; $bd.CornerRadius = 10; $bd.Background = Brush (Shade $color 0.85); $bd.Child = Glyph $icon 16 $color; $bd.Margin = '0,0,10,0'
    [System.Windows.Controls.DockPanel]::SetDock($bd, 'Left'); [void]$top.Children.Add($bd)
    $lb = Text $label 12.5 '#64748B'; $lb.VerticalAlignment = 'Center'; [void]$top.Children.Add($lb)
    [void]$sp.Children.Add($top)
    $val = Text '...' 22 '#0F172A'; $val.FontWeight = 'Bold'; $val.Margin = '0,10,0,2'; [void]$sp.Children.Add($val)
    $sub = Text '' 12 '#64748B'; [void]$sp.Children.Add($sub)
    $pb = New-Object System.Windows.Controls.ProgressBar; $pb.Maximum = 100; $pb.Margin = '0,10,0,0'; $pb.Foreground = Brush $color; [void]$sp.Children.Add($pb)
    $b.Child = $sp
    [void]$ui.Tiles.Children.Add($b)
    $script:tiles[$key] = @{ V = $val; S = $sub; P = $pb }
}
function Build-Dashboard {
    $script:tiles = @{}
    $ui.Tiles.Children.Clear()
    New-Tile 'cpu' 'CPU' 'EEA1' '#4F46E5'
    New-Tile 'ram' (L 'Bộ nhớ RAM') 'EEA0' '#8B5CF6'
    New-Tile 'disk' ((L 'Ổ hệ thống') + " $env:SystemDrive") 'EDA2' '#0EA5E9'
    New-Tile 'up' (L 'Thời gian chạy') 'E823' '#10B981'
    $script:dashBuilt = $null
    Update-Dashboard
}
function Update-Dashboard {
    $s = $script:sys
    if (-not $script:tiles.cpu) { return }
    $script:tiles.cpu.V.Text = "$($s.Cpu)%"; $script:tiles.cpu.P.Value = $s.Cpu
    $script:tiles.cpu.P.Foreground = Brush $(if ($s.Cpu -ge 90) { '#DC2626' } elseif ($s.Cpu -ge 70) { '#D97706' } else { '#4F46E5' })
    if ($s.RamTotal -gt 1) {
        $p = [Math]::Round($s.RamUsed * 100 / $s.RamTotal)
        $script:tiles.ram.V.Text = "$p%"; $script:tiles.ram.P.Value = $p
        $script:tiles.ram.S.Text = '{0} / {1}' -f (Format-GB $s.RamUsed), (Format-GB $s.RamTotal)
        $script:tiles.ram.P.Foreground = Brush $(if ($p -ge 90) { '#DC2626' } elseif ($p -ge 75) { '#D97706' } else { '#8B5CF6' })
    }
    if (-not $s.Ready) { return }
    $t = $s.Tiles
    $script:tiles.cpu.S.Text = $t.Cpu
    if ($s.Disk -and $s.Disk.Size) {
        $p = [Math]::Round($s.Disk.Used * 100 / $s.Disk.Size)
        $script:tiles.disk.V.Text = "$p%"; $script:tiles.disk.P.Value = $p
        $script:tiles.disk.S.Text = (L 'Còn trống {0} / {1}') -f (Format-GB ($s.Disk.Size - $s.Disk.Used)), (Format-GB $s.Disk.Size)
        $script:tiles.disk.P.Foreground = Brush $(if ($p -ge 90) { '#DC2626' } elseif ($p -ge 80) { '#D97706' } else { '#0EA5E9' })
    }
    if ($t.Boot) {
        $up = (Get-Date) - [datetime]$t.Boot
        $script:tiles.up.V.Text = (L '{0} ngày {1} giờ') -f $up.Days, $up.Hours
        $script:tiles.up.S.Text = "$($t.Os)  ·  IP $($t.Ip)"
        $script:tiles.up.P.Value = [Math]::Min(100, $up.TotalDays * 100 / 14)
        $script:tiles.up.P.Foreground = Brush $(if ($up.TotalDays -gt 14) { '#D97706' } else { '#10B981' })
    }
    if ($script:dashBuilt -ne $s.Stamp) { Render-Sections; $script:dashBuilt = $s.Stamp }
}
function Render-Sections {
    $ui.DashSections.Children.Clear()
    $ui.DashLoading.Visibility = 'Collapsed'
    $ui.DashStamp.Text = (L 'Cập nhật lúc {0}. CPU/RAM cập nhật liên tục.') -f ([datetime]$script:sys.Stamp).ToString('HH:mm:ss')
    foreach ($sec in @($script:sys.Sections)) {
        $b = New-Object System.Windows.Controls.Border
        $b.Style = $win.FindResource('Panel'); $b.Margin = '6'; $b.Width = 460; $b.VerticalAlignment = 'Top'
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = New-Object System.Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'; $hd.Margin = '0,0,0,10'
        $ic = New-Object System.Windows.Controls.Border; $ic.Width = 30; $ic.Height = 30; $ic.CornerRadius = 9; $ic.Background = Brush $sec.Color; $ic.Child = Glyph $sec.Icon 14 '#FFFFFF'; $ic.Margin = '0,0,10,0'
        [void]$hd.Children.Add($ic)
        $ht = Text (L $sec.Title) 15; $ht.FontWeight = 'SemiBold'; $ht.VerticalAlignment = 'Center'; [void]$hd.Children.Add($ht)
        [void]$sp.Children.Add($hd)
        foreach ($bar in @($sec.Bars)) {
            $row = New-Object System.Windows.Controls.StackPanel; $row.Margin = '0,2,0,8'
            $top = New-Object System.Windows.Controls.DockPanel
            $pc = Text "$($bar.P)%" 12.5 '#0F172A'; $pc.FontWeight = 'SemiBold'; [System.Windows.Controls.DockPanel]::SetDock($pc, 'Right'); [void]$top.Children.Add($pc)
            $k = Text $bar.K 13 '#0F172A'; $k.FontWeight = 'SemiBold'; [void]$top.Children.Add($k)
            [void]$row.Children.Add($top)
            $pb = New-Object System.Windows.Controls.ProgressBar; $pb.Maximum = 100; $pb.Value = $bar.P; $pb.Margin = '0,4,0,3'
            $pb.Foreground = Brush $(if ($bar.P -ge 90) { '#DC2626' } elseif ($bar.P -ge 80) { '#D97706' } else { $sec.Color })
            [void]$row.Children.Add($pb)
            [void]$row.Children.Add((Text (LV $bar.V) 12 '#64748B'))
            [void]$sp.Children.Add($row)
        }
        foreach ($r in @($sec.Rows)) {
            $g = New-Object System.Windows.Controls.Grid; $g.Margin = '0,3'
            $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = '150'
            $c2 = New-Object System.Windows.Controls.ColumnDefinition
            $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
            $k = Text (L $r[0]) 12.5 '#64748B'; [void]$g.Children.Add($k)
            $v = New-Object System.Windows.Controls.TextBox
            $v.Text = (LV $r[1]); $v.IsReadOnly = $true; $v.BorderThickness = 0; $v.Background = Brush '#00FFFFFF'; $v.Padding = '0'; $v.TextWrapping = 'Wrap'; $v.FontSize = 12.5; $v.Foreground = Brush '#0F172A'
            [System.Windows.Controls.Grid]::SetColumn($v, 1); [void]$g.Children.Add($v)
            [void]$sp.Children.Add($g)
        }
        $b.Child = $sp
        [void]$ui.DashSections.Children.Add($b)
    }
    Fit-All
}
# Dịch các cụm từ trạng thái nằm trong giá trị (vd: "85%  ·  Đang sạc")
$valuePhrases = @('Không thấy Office Click-to-Run', 'Tắt bảo vệ thời gian thực', 'Chưa kích hoạt', 'Đã kích hoạt', 'Đang bảo vệ', 'còn trống', 'Không rõ', 'Không có', 'Đang sạc', 'Dùng pin', 'Bật', 'Tắt')
function LV([string]$s) {
    if ($script:lang -ne 'en' -or -not $s) { return $s }
    foreach ($p in $valuePhrases) { if ($s.Contains($p)) { $s = $s.Replace($p, (L $p)) } }
    $s
}
function Get-DashText {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("Software Center - $env:COMPUTERNAME - $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
    foreach ($sec in @($script:sys.Sections)) {
        [void]$sb.AppendLine(''); [void]$sb.AppendLine("== $(L $sec.Title) ==")
        foreach ($bar in @($sec.Bars)) { [void]$sb.AppendLine(('{0,-22} {1}% - {2}' -f $bar.K, $bar.P, (LV $bar.V))) }
        foreach ($r in @($sec.Rows)) { [void]$sb.AppendLine(('{0,-22} {1}' -f (L $r[0]), (LV $r[1]))) }
    }
    $sb.ToString()
}

# ---------------- Trang Quản trị ----------------
$checkTypes = [ordered]@{ App = 'Ứng dụng'; Store = 'App Store'; Service = 'Dịch vụ'; Web = 'Website'; Path = 'Đường dẫn'; Process = 'Tiến trình' }
$checkHints = @{
    App = 'Ứng dụng: từ khóa so với tên trong danh sách phần mềm đã cài và tên dịch vụ. VD: Sophos   hoặc   Kaspersky, ESET'
    Store = 'App Store: tên gói Microsoft Store. VD: MSTeams, Microsoft.CompanyPortal'
    Service = 'Dịch vụ: tên hoặc tên hiển thị của dịch vụ Windows. VD: Zabbix Agent 2'
    Web = 'Website: địa chỉ phải truy cập được từ máy người dùng. VD: https://intranet.congty.vn'
    Path = 'Đường dẫn: file/thư mục phải tồn tại, dùng được biến môi trường. VD: %ProgramFiles%\Sophos'
    Process = 'Tiến trình: tên tiến trình phải đang chạy. VD: ZaloCall, Teams'
}
function Render-Checks {
    $ui.ChecksList.Children.Clear()
    $ui.ChecksEmpty.Visibility = if ($script:checks.Count) { 'Collapsed' } else { 'Visible' }
    foreach ($c in $script:checks) {
        $b = New-Object System.Windows.Controls.Border
        $b.BorderBrush = Brush '#E2E8F0'; $b.BorderThickness = '0,0,0,1'; $b.Padding = '4,7'
        $dp = New-Object System.Windows.Controls.DockPanel
        $x = New-Object System.Windows.Controls.Button
        $x.Content = [string][char]0xE74D; $x.FontFamily = New-Object System.Windows.Media.FontFamily($iconFont); $x.Background = Brush '#00FFFFFF'; $x.BorderThickness = 0; $x.Foreground = Brush '#DC2626'; $x.Cursor = 'Hand'; $x.Padding = '8,4'; $x.ToolTip = L 'Xóa'; $x.Tag = $c
        $x.Add_Click({ param($s, $e) [void]$script:checks.Remove($s.Tag); Render-Checks })
        [System.Windows.Controls.DockPanel]::SetDock($x, 'Right'); [void]$dp.Children.Add($x)
        $tag = New-Object System.Windows.Controls.Border; $tag.CornerRadius = 6; $tag.Background = Brush '#EEF2FF'; $tag.Padding = '8,2'; $tag.Margin = '0,0,10,0'; $tag.Width = 100
        $tt = Text (L $checkTypes[$c.Type]) 11.5 '#4338CA'; $tt.HorizontalAlignment = 'Center'; $tag.Child = $tt
        [System.Windows.Controls.DockPanel]::SetDock($tag, 'Left'); [void]$dp.Children.Add($tag)
        $n = Text $c.Name 13; $n.FontWeight = 'SemiBold'; $n.Width = 230; $n.VerticalAlignment = 'Center'
        [System.Windows.Controls.DockPanel]::SetDock($n, 'Left'); [void]$dp.Children.Add($n)
        $m = Text $c.Match 12.5 '#64748B'; $m.VerticalAlignment = 'Center'; [void]$dp.Children.Add($m)
        $b.Child = $dp
        [void]$ui.ChecksList.Children.Add($b)
    }
}
function Read-Form {
    [PSCustomObject]@{
        OutputPath = $ui.OutPath.Text.Trim(); ConfigServer = $ui.CfgServer.Text.Trim().TrimEnd('\')
        Checks = @($script:checks | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; Type = $_.Type; Match = $_.Match } })
        RequireAll = [bool]$ui.ChkRequire.IsChecked; Overwrite = [bool]$ui.ChkOverwrite.IsChecked; LocalFallback = [bool]$ui.ChkFallback.IsChecked
    }
}
function Show-Login {
    $ui.LoginPanel.Visibility = 'Visible'; $ui.SettingsPanel.Visibility = 'Collapsed'
    $ui.Pw1.Password = ''; $ui.LoginMsg.Text = ''
    $ui.LoginHint.Visibility = 'Collapsed'
    [void]$ui.Pw1.Focus()
}
# Đường dẫn gợi ý sẵn cho Admin chọn (vẫn tự nhập được)
function Fill-PathSuggestions($c) {
    $ips = @(Get-LocalIPs | ForEach-Object { $_.IP })
    $srv = New-Object System.Collections.ArrayList
    foreach ($x in @($c.ConfigServer) + @($ips | ForEach-Object { "\\$_\$shareName" })) { if ($x -and -not $srv.Contains($x)) { [void]$srv.Add($x) } }
    $out = New-Object System.Collections.ArrayList
    $cands = @($c.OutputPath) + @($srv | ForEach-Object { "$_\KetQua" }) + @((New-InvConfig).OutputPath, "$shareRoot\KetQua", (Join-Path ([Environment]::GetFolderPath('Desktop')) 'KiemKe'))
    foreach ($x in $cands) { if ($x -and -not $out.Contains($x)) { [void]$out.Add($x) } }
    foreach ($pair in @(@($ui.CfgServer, $srv), @($ui.OutPath, $out))) {
        $cb = $pair[0]; $cb.Items.Clear()
        foreach ($x in $pair[1]) { [void]$cb.Items.Add($x) }
    }
}
function Show-Settings {
    $ui.LoginPanel.Visibility = 'Collapsed'; $ui.SettingsPanel.Visibility = 'Visible'
    $c = Get-LocalInvConfig
    Fill-PathSuggestions $c
    $ui.OutPath.Text = $c.OutputPath; $ui.CfgServer.Text = $c.ConfigServer
    $script:checks = New-Object System.Collections.ArrayList
    foreach ($x in @($c.Checks)) { [void]$script:checks.Add([PSCustomObject]@{ Name = $x.Name; Type = $x.Type; Match = $x.Match }) }
    Render-Checks
    $ui.ChkRequire.IsChecked = [bool]$c.RequireAll; $ui.ChkOverwrite.IsChecked = [bool]$c.Overwrite; $ui.ChkFallback.IsChecked = [bool]$c.LocalFallback
    $ui.IpBox.Items.Clear()
    foreach ($ip in Get-LocalIPs) { $it = New-Object System.Windows.Controls.ComboBoxItem; $it.Content = "$($ip.IP)   ($($ip.Alias))"; $it.Tag = $ip.IP; [void]$ui.IpBox.Items.Add($it) }
    $cur = if ($c.ConfigServer -match '^\\\\([^\\]+)') { $matches[1] } else { '' }
    $sel = $ui.IpBox.Items | Where-Object { $_.Tag -eq $cur } | Select-Object -First 1
    $ui.IpBox.SelectedItem = if ($sel) { $sel } elseif ($ui.IpBox.Items.Count) { $ui.IpBox.Items[0] } else { $null }
    $a = Get-AdminAccount
    $ui.DefaultPwWarn.Visibility = if ($a) { 'Collapsed' } else { 'Visible' }
    $ui.AdminInfo.Text = if ($a) { (L 'Tài khoản: {0}. Đổi mật khẩu lúc {1} bởi {2}.') -f $a.User, $a.Updated, $a.By } else { L 'Tài khoản: admin (mật khẩu mặc định).' }
    $ui.AdminMsg.Text = ''; $ui.PwMsg.Text = ''
    $ui.OldPw.Password = ''; $ui.NewPw.Password = ''; $ui.NewPw2.Password = ''
    Fill-AiSettings
}
function Admin-Msg($t, $ok = $true) { $ui.AdminMsg.Foreground = Brush $(if ($ok) { '#059669' } else { '#DC2626' }); $ui.AdminMsg.Text = $t }
function Export-WithTrailer($kind, $json, $target) {
    $src = $env:SC_EXE
    if (-not $src -or -not (Test-Path -LiteralPath $src)) { Say (L 'Chỉ xuất được khi mở bằng SoftwareCenter.exe.') 'warn'; return $false }
    $bytes = [IO.File]::ReadAllBytes($src)
    $len = $bytes.Length
    # Bỏ cấu hình cũ nếu file nguồn đã có (đuôi dạng SCxxx1:<base64>:SCEND)
    $win64 = [Math]::Min(65536, $len)
    $tail = [Text.Encoding]::ASCII.GetString($bytes, $len - $win64, $win64)
    $m = [regex]::Match($tail, 'SC(INV|SRV)1:[A-Za-z0-9+/=]*:SCEND$')
    if ($m.Success) { $len = $len - $win64 + $m.Index }
    $trailer = [Text.Encoding]::ASCII.GetBytes("SC${kind}1:" + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)) + ':SCEND')
    $fs = [IO.File]::Create($target)
    try { $fs.Write($bytes, 0, $len); $fs.Write($trailer, 0, $trailer.Length) } finally { $fs.Dispose() }
    $true
}

# ---------------- Điều hướng ----------------
$script:navItems = [ordered]@{}
function Show-View {
    $name = $script:current
    $filter = $ui.Search.Text.Trim()
    foreach ($p in 'DashPage', 'InstallPage', 'ToolPage', 'AdminPage', 'RepoPage', 'MacroPage', 'ActivityPage') { $ui[$p].Visibility = 'Collapsed' }
    $ui.SearchBox.Visibility = if ($name -eq 'Quản trị') { 'Collapsed' } else { 'Visible' }
    if ($filter) {
        Set-Banner (L 'Kết quả tìm kiếm') ((L "Tìm '{0}' trong tất cả các mục") -f $filter) 'E721' '#475569'
        $ui.ToolPage.Visibility = 'Visible'; $ui.Cards.Children.Clear()
        # Thẻ đầu tiên: hỏi Trợ lý AI bằng đúng câu vừa gõ
        [void]$ui.Cards.Children.Add((New-Card @{ T = (L 'Hỏi Trợ lý AI'); D = ([string][char]0x201C + $filter + [char]0x201D); R = @{ Type = 'ai'; Arg = $filter }; W = ''; I = 'E99A'; V = $false } '#0EA5E9'))
        $seen = @{}
        $all = @(foreach ($pn in $pages.Keys) { foreach ($it in $pages[$pn].Items) { @{ It = $it; C = $pages[$pn].C; P = $pn } } }) + @(foreach ($it in $macroItems) { @{ It = $it; C = '#DB2777'; P = 'Macro Office' } }) + @(foreach ($it in $builtinItems) { @{ It = $it; C = '#0D9488'; P = 'Công cụ đi kèm' } })
        foreach ($x in $all) {
            $it = $x.It
            $hay = "$($it.T) $($it.D) $($x.P) $(L $it.T) $(L $it.D) $(L $x.P)"
            if ($hay.IndexOf($filter, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and -not $seen[$it.T]) { $seen[$it.T] = 1; [void]$ui.Cards.Children.Add((New-Card $it $x.C)) }
        }
        if ($ui.Cards.Children.Count -le 1) { $t = Text (L 'Không tìm thấy công cụ nào. Thử hỏi Trợ lý AI ở thẻ bên trên.') 14 '#64748B'; $t.Margin = '10'; $t.Tag = 'nofit'; [void]$ui.Cards.Children.Add($t) }
        Fit-All
        return
    }
    switch ($name) {
        'Tổng quan hệ thống' {
            Set-Banner (L $name) ((L 'Thông tin máy {0}, tự thu thập khi mở ứng dụng') -f $env:COMPUTERNAME) 'E7F4' '#4F46E5'
            $ui.DashPage.Visibility = 'Visible'; Update-Dashboard
        }
        'Cài phần mềm' {
            Set-Banner (L $name) ((L '{0} ứng dụng qua Winget. Chọn rồi bấm Cài đặt, mọi thứ chạy ngầm và báo khi xong.') -f ($apps.Count + $optional.Count)) 'E896' '#4F46E5'
            $ui.InstallPage.Visibility = 'Visible'
        }
        'Công cụ đi kèm' {
            Set-Banner (L $name) (L 'Nhúng sẵn trong Software Center, chạy ngay không cần cài hay tải') 'E7B8' '#0D9488'
            $ui.RepoPage.Visibility = 'Visible'
        }
        'Macro Office' {
            Set-Banner 'SC Macro Guard' (L 'Quét, chấm điểm nguy cơ, làm sạch và cách ly macro Office. Tích hợp sẵn, không cần cài thêm.') 'EA18' '#DB2777'
            $ui.MacroPage.Visibility = 'Visible'; Update-GuardStatus
        }
        'Hoạt động' {
            Set-Banner (L $name) (L 'Các tác vụ đã chạy ngầm trong phiên này và kết quả của chúng') 'E9D9' '#334155'
            $ui.ActivityPage.Visibility = 'Visible'; Render-Activity
        }
        'Quản trị' {
            Set-Banner (L $name) (L 'Cấu hình kiểm kê, nơi lưu cấu hình và tài khoản quản trị') 'E7EF' '#334155'
            $ui.AdminPage.Visibility = 'Visible'
            if ($script:isAdmin) { Show-Settings } else { Show-Login }
        }
        default {
            $pg = $pages[$name]
            Set-Banner (L $name) (L $pg.S) $pg.I $pg.C
            $ui.ToolPage.Visibility = 'Visible'; $ui.Cards.Children.Clear()
            foreach ($it in $pg.Items) { [void]$ui.Cards.Children.Add((New-Card $it $pg.C)) }
        }
    }
    $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [Action] { Fit-All }) | Out-Null
}
function Select-Nav($name) { if ($script:navItems[$name]) { $script:navItems[$name].IsChecked = $true; if ($script:current -eq $name) { Show-View } } }
function Add-NavHeader($panel, $text) {
    $t = Text (L $text).ToUpper() 10.5 '#64748B'; $t.FontWeight = 'SemiBold'; $t.Margin = '24,14,0,4'
    [void]$panel.Children.Add($t); [void]$script:navHeaders.Add($t)
}
function Add-Nav($panel, $name, $icon, $color) {
    $q = $script:q; $ps = $script:ps   # cố định, không bị biến cùng tên của hàm gọi che mất
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    $g = Glyph $icon 17 $color; $g.Width = 30
    [void]$row.Children.Add($g)
    $label = New-Object System.Windows.Controls.TextBlock
    $label.Text = if ($name -eq 'Macro Office') { 'Macro Office' } else { L $name }
    $label.FontSize = 13.5; $label.Margin = '8,0,0,0'; $label.VerticalAlignment = 'Center'
    [void]$row.Children.Add($label)
    $nav = New-Object System.Windows.Controls.RadioButton
    $nav.Style = $win.FindResource('Nav'); $nav.Content = $row; $nav.Tag = $name; $nav.GroupName = 'nav'; $nav.ToolTip = L $name
    $nav.Add_Checked({ param($s, $e) $script:current = $s.Tag; if ($ui.Search.Text) { $ui.Search.Text = '' } else { Show-View } })
    [void]$panel.Children.Add($nav)
    $script:navItems[$name] = $nav
    $script:navLabels[$name] = $label
}

# ============================== TRỢ LÝ AI ==============================
. (Join-Path $root 'ai.ps1')

# ============================== DỰNG CỬA SỔ (gọi lại khi đổi ngôn ngữ) ==============================
$buildUi = {
    $script:win = [Windows.Markup.XamlReader]::Parse($xaml)
    $win = $script:win
    if ($script:appIcon) { $win.Icon = $script:appIcon }
    $script:ui = @{}
    $ui = $script:ui
    foreach ($n in 'SideCol', 'Burger', 'Logo', 'Brand', 'PcName', 'BottomNav', 'LangRow', 'LangStack', 'Ver', 'LangVi', 'LangEn', 'LangViTxt', 'LangEnTxt', 'NavPanel', 'Banner', 'SearchBox', 'Search', 'BigIcon', 'Title', 'Subtitle',
        'AiPanel', 'AiFab', 'AiFabImg', 'AiPulse', 'AiDot', 'AiHeadImg', 'AiClose', 'AiExpand', 'AiScroll', 'AiList', 'AiInput', 'AiHint', 'AiSend', 'AiClear', 'AiMode', 'AiProv', 'AiEndpoint', 'AiModel', 'AiKey', 'AiCfgHint', 'AiSaveCfg', 'AiTestCfg', 'AiCfgMsg',
        'DashPage', 'DashRefresh', 'DashCopy', 'DashExport', 'DashStamp', 'Tiles', 'DashSections', 'DashLoading',
        'InstallPage', 'Go', 'Upgrade', 'Clear', 'Count', 'AppFilter', 'AppList', 'RepoPage', 'BuiltinCards', 'ToolPage', 'Cards',
        'MacroPage', 'MTabScan', 'MTabTools', 'MScanPanel', 'MScan', 'MBrowse', 'MPath', 'MQuickUser', 'MQuickStart', 'MQuickAll', 'MSumTotal', 'MSumHigh', 'MSumMid', 'MSumLow',
        'MSelRisk', 'MClean', 'MCleanCopy', 'MQuar', 'MOpenLoc', 'MReport', 'MGrid', 'MEmpty', 'MToolsPanel', 'MGuardOn', 'MGuardOff', 'MGuardDot', 'MGuardState', 'MacroCards',
        'ActivityPage', 'ActClear', 'ActLogs', 'ActOut', 'ActSummary', 'ActList',
        'AdminPage', 'LoginPanel', 'LoginUser', 'Pw1', 'LoginMsg', 'LoginBtn', 'LoginHint', 'SettingsPanel', 'DefaultPwWarn', 'GoChangePw', 'ShareBtn', 'IpBox', 'CfgServer', 'OutPath', 'BrowseOut', 'TestOut',
        'PickApps', 'AddCheck', 'AddType', 'AddName', 'AddMatch', 'AddHint', 'ChecksList', 'ChecksEmpty', 'ChkRequire', 'ChkOverwrite', 'ChkFallback',
        'SaveCfg', 'ExportApp', 'ExportExe', 'RunInv', 'MergeCsv', 'OpenOut', 'AdminMsg', 'AccountPanel', 'Logout', 'AdminInfo', 'OldPw', 'NewPw', 'NewPw2', 'ChangePw', 'PwMsg',
        'ActBtn', 'OutBtn', 'Busy', 'Status') {
        $ui[$n] = $win.FindName($n)
    }
    Translate-Tree $win
    if ($script:appIcon) { $ui.Logo.Source = $script:appIcon }
    $ui.PcName.Text = "$env:COMPUTERNAME  ·  $env:USERNAME"
    $ui.Ver.Text = "v$appVersion"

    # Kích thước theo màn hình đang dùng
    $wa = [System.Windows.SystemParameters]::WorkArea
    $win.Width = [Math]::Max(860, [Math]::Min(1480, $wa.Width * 0.88))
    $win.Height = [Math]::Max(560, [Math]::Min(940, $wa.Height * 0.9))
    if ($wa.Width -lt 1150 -or $wa.Height -lt 720) { $win.WindowState = 'Maximized' }
    if ($script:winState) { $win.Width = $script:winState.W; $win.Height = $script:winState.H; $win.WindowState = $script:winState.S }

    # ---- Thanh bên ----
    $script:navLabels = @{}; $script:navHeaders = New-Object System.Collections.ArrayList; $script:navItems = [ordered]@{}
    Add-NavHeader $ui.NavPanel 'Tổng quan'
    Add-Nav $ui.NavPanel 'Tổng quan hệ thống' 'E7F4' '#A5B4FC'
    Add-Nav $ui.NavPanel 'Cài phần mềm' 'E896' '#818CF8'
    Add-NavHeader $ui.NavPanel 'Công cụ'
    foreach ($name in 'Mạng', 'Dọn dẹp, tăng tốc', 'Sửa chữa', 'Office, Outlook') { Add-Nav $ui.NavPanel $name $pages[$name].I $pages[$name].C }
    Add-Nav $ui.NavPanel 'Macro Office' 'EA18' '#F472B6'
    foreach ($name in 'Bảo mật', 'Sao lưu, chuyển máy') { Add-Nav $ui.NavPanel $name $pages[$name].I $pages[$name].C }
    Add-NavHeader $ui.NavPanel 'Hệ thống'
    foreach ($name in 'Phần cứng, thông tin', 'Windows, tài khoản', 'Tối ưu Windows 11', 'Gỡ cài đặt') { Add-Nav $ui.NavPanel $name $pages[$name].I $pages[$name].C }
    Add-Nav $ui.NavPanel 'Công cụ đi kèm' 'E7B8' '#2DD4BF'
    Add-Nav $ui.BottomNav 'Hoạt động' 'E9D9' '#94A3B8'
    Add-Nav $ui.BottomNav 'Quản trị' 'E7EF' '#94A3B8'

    if ($script:lang -eq 'en') { $ui.LangEn.IsChecked = $true } else { $ui.LangVi.IsChecked = $true }
    $langSwitch = {
        param($s, $e)
        $new = if ($s.Name -eq 'LangEn') { 'en' } else { 'vi' }
        if ($new -eq $script:lang) { return }
        $script:lang = $new; $env:SC_LANG = $new
        $script:settings = [PSCustomObject]@{ Lang = $new }; Save-Settings
        $script:winState = @{ W = $win.Width; H = $win.Height; S = $win.WindowState }
        $script:restart = $true
        $win.Close()
    }
    $ui.LangVi.Add_Checked($langSwitch); $ui.LangEn.Add_Checked($langSwitch)
    $ui.Burger.Add_Click({ $script:compactForced = -not $script:compact; Set-Compact $script:compactForced })
    $win.Add_SizeChanged({
        Update-AiPanelSize
        if ($null -eq $script:compactForced) { $c = $win.ActualWidth -lt 1100; if ($c -ne $script:compact) { Set-Compact $c } }
        Fit-All
    })
    foreach ($p in 'ToolPage', 'RepoPage', 'DashPage', 'MToolsPanel') { $ui[$p].Add_SizeChanged({ Fit-All }) }

    # ---- Trang tổng quan ----
    Build-Dashboard
    $ui.DashRefresh.Add_Click({ $script:sys.Refresh = $true; $ui.DashStamp.Text = L 'Đang thu thập lại...' })
    $ui.DashCopy.Add_Click({ [System.Windows.Clipboard]::SetText((Get-DashText)); Show-Toast (L 'Đã sao chép') (L 'Thông tin máy đã được chép vào clipboard') 'ok' @() 3 })
    $ui.DashExport.Add_Click({
        $f = Join-Path $env:OUTDIR "ThongTinMay_$env:COMPUTERNAME.txt"
        [IO.File]::WriteAllText($f, (Get-DashText), (New-Object Text.UTF8Encoding $true))
        Show-Toast (L 'Đã xuất báo cáo') $f 'ok' @(@{ T = (L 'Mở file'); F = 'open'; D = $f }, @{ T = (L 'Mở vị trí file'); F = 'select'; D = $f })
    })

    # ---- Trang cài phần mềm ----
    Build-AppList
    $ui.AppFilter.Add_TextChanged({ Filter-AppList })
    $ui.Clear.Add_Click({ foreach ($c in $script:chips) { $c.IsChecked = $false } })
    $ui.Go.Add_Click({
        if (Show-Msg ($ui.Count.Text + ".`r`n" + (L 'Cài đặt chạy ngầm, không hiện cửa sổ. Bạn vẫn dùng ứng dụng bình thường, xong sẽ có thông báo.')) 'ask' (L 'Cài phần mềm') -YesNo -YesText (L 'Cài đặt')) { Start-Install }
    })
    $ui.Upgrade.Add_Click({
        if (-not (Show-Msg (L 'Cập nhật TẤT CẢ phần mềm có bản mới qua Winget? Các ứng dụng đang mở có thể bị đóng trong lúc cập nhật.') 'ask' (L 'Cập nhật tất cả') -YesNo)) { return }
        [void](Start-UpgradeAll)
    })

    # ---- Công cụ đi kèm + Macro ----
    foreach ($it in $builtinItems) { [void]$ui.BuiltinCards.Children.Add((New-Card $it '#0D9488')) }
    foreach ($it in $macroItems) { [void]$ui.MacroCards.Children.Add((New-Card $it '#DB2777')) }
    $ui.MPath.Text = [Environment]::GetFolderPath('MyDocuments')
    $ui.MTabScan.Add_Checked({ $ui.MScanPanel.Visibility = 'Visible'; $ui.MToolsPanel.Visibility = 'Collapsed' })
    $ui.MTabTools.Add_Checked({ $ui.MScanPanel.Visibility = 'Collapsed'; $ui.MToolsPanel.Visibility = 'Visible'; Update-GuardStatus; $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Loaded, [Action] { Fit-All }) | Out-Null })
    $ui.MBrowse.Add_Click({
        $f = New-Object System.Windows.Forms.FolderBrowserDialog
        if (Test-Path -LiteralPath $ui.MPath.Text) { $f.SelectedPath = $ui.MPath.Text }
        if ($f.ShowDialog() -eq 'OK') { $ui.MPath.Text = $f.SelectedPath }
    })
    $ui.MScan.Add_Click({ Start-MacroScan })
    $ui.MQuickUser.Add_Click({
        $u = $(try { $n = (Get-CimInstance Win32_ComputerSystem).UserName; $sid = ([Security.Principal.NTAccount]$n).Translate([Security.Principal.SecurityIdentifier]).Value; (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'").LocalPath } catch { $env:USERPROFILE })
        if (-not $u) { $u = $env:USERPROFILE }
        Start-MacroScan ((@('Desktop', 'Documents', 'Downloads', 'OneDrive') | ForEach-Object { Join-Path $u $_ } | Where-Object { Test-Path -LiteralPath $_ }) -join '|')
    })
    $ui.MQuickStart.Add_Click({ Start-MacroScan '*STARTUP*' })
    $ui.MQuickAll.Add_Click({ if (Show-Msg (L 'Quét toàn bộ ổ đĩa có thể mất từ vài phút đến hơn một giờ tùy số lượng file. Tác vụ chạy ngầm, bạn vẫn dùng máy bình thường.') 'ask' '' -YesNo) { Start-MacroScan '*ALL*' } })
    $ui.MSelRisk.Add_Click({ $ui.MGrid.SelectedItems.Clear(); foreach ($i in $ui.MGrid.Items) { if ($i.Score -ge 20) { [void]$ui.MGrid.SelectedItems.Add($i) } }; [void]$ui.MGrid.Focus() })
    $ui.MClean.Add_Click({ Start-MacroClean 'replace' })
    $ui.MCleanCopy.Add_Click({ Start-MacroClean 'copy' })
    $ui.MQuar.Add_Click({ Start-MacroClean 'quarantine' })
    $ui.MOpenLoc.Add_Click({ $i = $ui.MGrid.SelectedItem; if ($i) { if (Test-Path -LiteralPath $i.Path) { Start-Process explorer.exe "/select,$q$($i.Path)$q" } else { Start-Process explorer.exe "$q$($i.Folder)$q" } } })
    $ui.MGrid.Add_MouseDoubleClick({ $i = $ui.MGrid.SelectedItem; if ($i -and (Test-Path -LiteralPath $i.Path)) { Start-Process explorer.exe "/select,$q$($i.Path)$q" } })
    $ui.MReport.Add_Click({
        if (-not $script:mgData) { Say (L 'Chưa có kết quả quét.') 'warn'; return }
        $f = Join-Path $tmpDir 'mg_report.json'
        [IO.File]::WriteAllText($f, ($script:mgData | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
        [void](Start-BgTask -Title (L 'Xuất báo cáo SC Macro Guard') -Cmd "$ps $q$root\mguard.ps1$q -Action REPORT -Arg $q$f$q" -Icon 'E8A5' -Color '#DB2777')
    })
    $ui.MGuardOn.Add_Click({
        if (-not (Show-Msg (L 'Bật Auto Guard: tạo tác vụ hệ thống chạy mỗi 5 phút để tự cách ly file macro nguy hiểm trong các thư mục tự chạy của Office. Tắt lại được bất cứ lúc nào.') 'ask' 'Auto Guard' -YesNo)) { return }
        [void](Start-BgTask -Title (L 'Bật Auto Guard') -Cmd "$ps $q$root\mguard.ps1$q -Action GUARD_ON" -Icon 'EA18' -Color '#16A34A' -OnDone { param($j) Update-GuardStatus; $false })
    })
    $ui.MGuardOff.Add_Click({ [void](Start-BgTask -Title (L 'Tắt Auto Guard') -Cmd "$ps $q$root\mguard.ps1$q -Action GUARD_OFF" -Icon 'EA18' -Color '#64748B' -OnDone { param($j) Update-GuardStatus; $false }) })
    if ($script:mgData) { Set-MacroGrid @($script:mgData.Items) } else { Set-MacroGrid @() }

    # ---- Trợ lý AI ----
    Init-AiPage
    Init-AiAdmin

    # ---- Hoạt động + thanh trạng thái ----
    $ui.ActBtn.Add_Click({ Select-Nav 'Hoạt động' })
    $ui.OutBtn.Add_Click({ Start-Process explorer.exe "$q$env:OUTDIR$q" })
    $ui.ActOut.Add_Click({ Start-Process explorer.exe "$q$env:OUTDIR$q" })
    $ui.ActLogs.Add_Click({ Start-Process explorer.exe "$q$logDir$q" })
    $ui.ActClear.Add_Click({ foreach ($j in @($script:jobs | Where-Object { $_.State -ne 'run' })) { $script:jobs.Remove($j) }; Render-Activity; Update-JobUi })

    # ---- Quản trị ----
    foreach ($k in $checkTypes.Keys) { $it = New-Object System.Windows.Controls.ComboBoxItem; $it.Content = L $checkTypes[$k]; $it.Tag = $k; [void]$ui.AddType.Items.Add($it) }
    $ui.AddType.SelectedIndex = 0
    $ui.AddHint.Text = L $checkHints.App
    $ui.AddType.Add_SelectionChanged({ $k = $ui.AddType.SelectedItem.Tag; $ui.AddHint.Text = L $checkHints[$k] })
    $ui.AddCheck.Add_Click({
        $n = $ui.AddName.Text.Trim(); $m = $ui.AddMatch.Text.Trim()
        if (-not $n -and -not $m) { return }
        if (-not $n) { $n = $m }; if (-not $m) { $m = $n }
        [void]$script:checks.Add([PSCustomObject]@{ Name = $n; Type = $ui.AddType.SelectedItem.Tag; Match = $m })
        $ui.AddName.Text = ''; $ui.AddMatch.Text = ''
        Render-Checks
    })
    $ui.PickApps.Add_Click({
        $rows = New-Object System.Collections.ArrayList
        foreach ($e in Get-UninstallList) { $cn = Clean-AppName $e.DisplayName; [void]$rows.Add(@{ Main = $e.DisplayName; Sub = "$(L 'Ứng dụng')  ·  $($e.DisplayVersion)  ·  $($e.Publisher)"; Tag = [PSCustomObject]@{ Name = $cn; Type = 'App'; Match = $cn }; Search = "$($e.DisplayName) $($e.Publisher)" }) }
        foreach ($p in @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' -and -not $_.NonRemovable } | Sort-Object Name -Unique)) {
            [void]$rows.Add(@{ Main = $p.Name; Sub = "App Store  ·  $($p.Version)  ·  $($p.Publisher -replace '^CN=([^,]+).*$', '$1')"; Tag = [PSCustomObject]@{ Name = $p.Name; Type = 'Store'; Match = $p.Name }; Search = "$($p.Name) $($p.Publisher)" })
        }
        $sel = @(Show-Picker (L 'Chọn ứng dụng bắt buộc') (L 'Danh sách ứng dụng đang cài trên máy này. Tick các ứng dụng mà mọi máy phải có; tên được rút gọn (bỏ số phiên bản) để khớp cả bản cũ/mới.') @($rows) (L 'Thêm vào danh sách'))
        foreach ($x in $sel) { if (-not ($script:checks | Where-Object { $_.Name -eq $x.Name -and $_.Type -eq $x.Type })) { [void]$script:checks.Add($x) } }
        Render-Checks
        if ($sel) { Admin-Msg ((L 'Đã thêm {0} mục. Bấm Lưu cấu hình để áp dụng.') -f $sel.Count) }
    })
    $ui.LoginBtn.Add_Click({
        if (Test-AdminLogin $ui.LoginUser.Text.Trim() $ui.Pw1.Password) { $script:isAdmin = $true; Show-Settings }
        else { $ui.LoginMsg.Text = L 'Sai tên đăng nhập hoặc mật khẩu.'; Start-Sleep -Milliseconds 700 }
    })
    $ui.GoChangePw.Add_Click({ $ui.AccountPanel.BringIntoView(); [void]$ui.OldPw.Focus() })
    $ui.ChangePw.Add_Click({
        $ui.PwMsg.Foreground = Brush '#DC2626'
        $acc = Get-AdminAccount; $u = if ($acc) { $acc.User } else { 'admin' }
        if (-not (Test-AdminLogin $u $ui.OldPw.Password)) { $ui.PwMsg.Text = L 'Mật khẩu hiện tại không đúng.'; return }
        $n = $ui.NewPw.Password
        if ($n.Length -lt 6) { $ui.PwMsg.Text = L 'Mật khẩu mới tối thiểu 6 ký tự.'; return }
        if ($n -eq 'admin') { $ui.PwMsg.Text = L 'Không dùng lại mật khẩu mặc định.'; return }
        if ($n -ne $ui.NewPw2.Password) { $ui.PwMsg.Text = L 'Hai mật khẩu mới không khớp.'; return }
        Set-AdminPassword $n
        Show-Settings
        $ui.PwMsg.Foreground = Brush '#059669'; $ui.PwMsg.Text = L 'Đã đổi mật khẩu.'
        Show-Toast (L 'Đã đổi mật khẩu quản trị') (L 'Lần đăng nhập sau dùng mật khẩu mới.') 'ok' @() 5
    })
    $ui.Logout.Add_Click({ $script:isAdmin = $false; Show-Login })
    $ui.BrowseOut.Add_Click({
        $f = New-Object System.Windows.Forms.FolderBrowserDialog
        if ($ui.OutPath.Text -and (Test-Path -LiteralPath $ui.OutPath.Text)) { $f.SelectedPath = $ui.OutPath.Text }
        if ($f.ShowDialog() -eq 'OK') { $ui.OutPath.Text = $f.SelectedPath }
    })
    $ui.TestOut.Add_Click({ $p = $ui.OutPath.Text.Trim().Replace('"', ''); if ($p.EndsWith('\')) { $p += '.' }; [void](Start-BgTask -Title (L 'Kiểm tra thư mục kết quả') -Cmd "$ps $q$root\tools.ps1$q -Action NET_SHARE -Arg $q$p$q" -Icon 'E8B7' -Color '#334155' -View) })
    $ui.ShareBtn.Add_Click({
        $ip = $ui.IpBox.SelectedItem.Tag
        if (-not $ip) { Say (L 'Không tìm thấy IP của máy này.') 'warn'; return }
        if (-not (Show-Msg ((L 'Tạo thư mục chia sẻ {0} trên máy này để lưu cấu hình (mọi máy được đọc) và nhận kết quả kiểm kê (mọi máy được ghi vào thư mục KetQua)?') -f "\\$ip\$shareName") 'ask' '' -YesNo)) { return }
        $ui.CfgServer.Text = "\\$ip\$shareName"
        $ui.OutPath.Text = "\\$ip\$shareName\KetQua"
        $done = {
            param($j)
            if (Test-Path "$shareRoot\Config") {
                $c = Read-Form; Save-InvConfig $c | Out-Null
                Admin-Msg ((L 'Đã chia sẻ và lưu cấu hình tại {0}. Bấm "Xuất SoftwareCenter.exe" để phát cho các máy khác.') -f $c.ConfigServer)
                Show-Toast (L 'Đã chia sẻ cấu hình') $c.ConfigServer 'ok' @(@{ T = (L 'Xem chi tiết'); F = 'log'; D = $j })
                return $true
            }
            $false
        }
        [void](Start-BgTask -Title (L 'Chia sẻ cấu hình từ máy này') -Cmd "$ps $q$root\tools.ps1$q -Action SHARE_SETUP -Arg $q$ip$q" -Icon 'E8CE' -Color '#0D9488' -OnDone $done)
    })
    $ui.SaveCfg.Add_Click({
        $c = Read-Form
        if (-not $c.OutputPath -and -not $c.ConfigServer) { Admin-Msg (L 'Hãy nhập thư mục lưu kết quả hoặc chia sẻ cấu hình từ máy này.') $false; return }
        Save-InvConfig $c | Out-Null
        if ($c.ConfigServer) { [IO.File]::WriteAllText($serverPath, $c.ConfigServer) }
        $where = if (Test-Path "$shareRoot\Config") { "$invCfgPath`r`n$shareRoot\Config\inventory.json" } else { $invCfgPath }
        Admin-Msg ((L 'Đã lưu cấu hình ({0}): {1}') -f (Get-Date -Format 'HH:mm:ss'), $where)
        Show-Toast (L 'Đã lưu cấu hình kiểm kê') ((L '{0} mục bắt buộc') -f $c.Checks.Count) 'ok' @() 4
    })
    $ui.RunInv.Add_Click({ Save-InvConfig (Read-Form) | Out-Null; Invoke-Inventory })
    $ui.MergeCsv.Add_Click({ $p = $ui.OutPath.Text.Trim().Replace('"', ''); if ($p.EndsWith('\')) { $p += '.' }; [void](Start-BgTask -Title (L 'Gộp file kiểm kê') -Cmd "$ps $q$root\tools.ps1$q -Action INV_MERGE -Arg $q$p$q" -Icon 'E8F1' -Color '#8B5CF6') })
    $ui.OpenOut.Add_Click({ $p = $ui.OutPath.Text.Trim(); if (Test-Path -LiteralPath $p) { Start-Process explorer.exe "$q$p$q" } else { Say ((L 'Không truy cập được: {0}') -f $p) 'warn' } })
    $ui.ExportApp.Add_Click({
        $c = Read-Form
        if (-not $c.ConfigServer) { Say (L 'Hãy chọn IP và bấm "Chia sẻ từ máy này" (hoặc nhập Máy chủ cấu hình) trước.') 'warn'; return }
        Save-InvConfig $c | Out-Null
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = (L 'Ứng dụng') + ' (*.exe)|*.exe'; $dlg.FileName = 'SoftwareCenter.exe'
        $dlg.InitialDirectory = if (Test-Path $shareRoot) { $shareRoot } else { [Environment]::GetFolderPath('Desktop') }
        if ($dlg.ShowDialog() -ne 'OK') { return }
        if ($dlg.FileName -ieq $env:SC_EXE) { Say (L 'Hãy chọn vị trí khác với file đang chạy.') 'warn'; return }
        try {
            if (Export-WithTrailer 'SRV' ([PSCustomObject]@{ Server = $c.ConfigServer } | ConvertTo-Json -Compress) $dlg.FileName) {
                Admin-Msg ((L 'Đã xuất: {0}. Mang file này sang máy khác (hoặc chạy trực tiếp từ thư mục chia sẻ): mục Kiểm kê máy sẽ tự lấy cấu hình từ {1}.') -f $dlg.FileName, $c.ConfigServer)
                Show-Toast (L 'Đã xuất SoftwareCenter.exe') $dlg.FileName 'ok' @(@{ T = (L 'Mở vị trí file'); F = 'select'; D = $dlg.FileName })
            }
        } catch { Say ((L 'Không xuất được file: {0}') -f $_.Exception.Message) 'error' }
    })
    $ui.ExportExe.Add_Click({
        $c = Read-Form
        if (-not $c.OutputPath -and -not $c.ConfigServer) { Say (L 'Hãy nhập thư mục lưu kết quả trước.') 'warn'; return }
        $json = Save-InvConfig $c
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = (L 'Ứng dụng') + ' (*.exe)|*.exe'; $dlg.FileName = 'KiemKeMay.exe'
        $dlg.InitialDirectory = if (Test-Path $shareRoot) { $shareRoot } else { [Environment]::GetFolderPath('Desktop') }
        if ($dlg.ShowDialog() -ne 'OK') { return }
        try {
            if (Export-WithTrailer 'INV' $json $dlg.FileName) {
                Admin-Msg ((L 'Đã xuất: {0}. Người dùng chỉ cần chạy (không cần quyền Admin), kết quả lưu về: {1}') -f $dlg.FileName, $(if ($c.OutputPath) { $c.OutputPath } else { "$($c.ConfigServer)\KetQua" }))
                Show-Toast (L 'Đã xuất file Kiểm kê') $dlg.FileName 'ok' @(@{ T = (L 'Mở vị trí file'); F = 'select'; D = $dlg.FileName })
            }
        } catch { Say ((L 'Không xuất được file: {0}') -f $_.Exception.Message) 'error' }
    })

    # ---- Tìm kiếm, phím tắt, đóng cửa sổ ----
    $ui.Search.Add_TextChanged({ Show-View })
    $win.Add_KeyDown({ param($s, $e)
        if ($e.Key -eq 'F' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') { [void]$ui.Search.Focus() }
        if ($e.Key -eq 'K' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') { Switch-AiPanel; $e.Handled = $true }
        if ($e.Key -eq 'Escape' -and $ui.AiPanel.Visibility -eq 'Visible' -and -not $ui.Search.Text) { Hide-AiPanel }
        if ($e.Key -eq 'Escape' -and $ui.Search.Text) { $ui.Search.Text = '' }
    })
    $win.Add_Closing({
        param($s, $e)
        if ($script:restart) { return }
        $running = @($script:jobs | Where-Object { $_.State -eq 'run' })
        if ($running) {
            $names = ($running | ForEach-Object { '  • ' + $_.Title }) -join "`r`n"
            if (Show-Msg (((L 'Đang chạy {0} tác vụ:') -f $running.Count) + "`r`n$names`r`n`r`n" + (L 'Đóng ứng dụng sẽ DỪNG các tác vụ này. Đóng?')) 'warn' '' -YesNo -YesText (L 'Dừng và đóng')) { foreach ($j in $running) { Stop-BgTask $j } }
            else { $e.Cancel = $true }
        }
    })
    $win.Add_Loaded({ Fit-All; Update-JobUi })
    $win.Add_ContentRendered({ if ($null -ne $script:compactForced) { Set-Compact $script:compactForced } elseif ($win.ActualWidth -lt 1100) { Set-Compact $true } })

    $script:navItems[$script:current].IsChecked = $true
    if (-not $script:navItems[$script:current].IsChecked) { Show-View }
}

# Cập nhật thẻ CPU/RAM
$dashTimer = New-Object System.Windows.Threading.DispatcherTimer
$dashTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
$dashTimer.Add_Tick({
    $on = $script:ui -and $script:ui.DashPage -and $script:ui.DashPage.Visibility -eq 'Visible' -and $script:win -and $script:win.WindowState -ne 'Minimized'
    $script:sys.Active = [bool]$on
    if ($on) { Update-Dashboard }
})
$dashTimer.Start()

do {
    $script:restart = $false
    . $buildUi
    [void]$script:win.ShowDialog()
} while ($script:restart)

$script:sys.Stop = $true
foreach ($t in @($script:toasts)) { try { $t.Close() } catch { } }
[Environment]::Exit(0)
