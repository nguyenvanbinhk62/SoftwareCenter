# =====================================================================
#  TRỢ LÝ AI (dot-source từ main.ps1, dùng chung hàm/biến của giao diện)
#
#  Người dùng gõ yêu cầu bằng lời -> trợ lý LIỆT KÊ các công cụ CÓ SẴN của Software Center
#  phù hợp (tick chọn, sửa giá trị nhập) -> bấm Thực hiện -> chạy lần lượt, theo dõi trạng thái.
#
#  Hai chế độ:
#   - Offline (mặc định): bộ hiểu lệnh tiếng Việt/Anh tích hợp, không cần Internet, không gửi dữ liệu ra ngoài.
#   - Online: Claude (Anthropic), OpenAI hoặc API tương thích OpenAI (Gemini, Ollama, LM Studio...).
#     Cấu hình ở Quản trị > 5. Trợ lý AI. API key mã hóa DPAPI, file chỉ Administrators đọc được.
#
#  An toàn: AI KHÔNG tự viết lệnh. Nó chỉ được chọn id trong danh mục công cụ có sẵn;
#  id lạ bị bỏ qua. Công cụ có cảnh báo luôn được hỏi lại trước khi chạy.
# =====================================================================

$aiCfgPath = Join-Path $dataDir 'ai.json'
$script:aiImg = $null
try {
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.UriSource = New-Object Uri (Join-Path $root 'ai_bot.png'); $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze()
    $script:aiImg = $bi
} catch { }

# ============================== CẤU HÌNH ==============================
$aiProviders = [ordered]@{
    offline   = @{ N = 'Offline (tích hợp sẵn, không cần Internet)'; E = ''; M = '' }
    anthropic = @{ N = 'Claude (Anthropic API)'; E = 'https://api.anthropic.com/v1/messages'; M = 'claude-haiku-5-5' }
    openai    = @{ N = 'OpenAI / API tương thích OpenAI'; E = 'https://api.openai.com/v1'; M = '' }
    ollama    = @{ N = 'Ollama / LM Studio (máy chủ AI nội bộ)'; E = 'http://localhost:11434/v1'; M = 'qwen2.5:7b' }
}
try { Add-Type -AssemblyName System.Security } catch { }
function Protect-AiKey([string]$k) {
    if (-not $k) { return '' }
    [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($k), $null, 'LocalMachine'))
}
function Unprotect-AiKey([string]$b) {
    if (-not $b) { return '' }
    try { [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($b), $null, 'LocalMachine')) } catch { '' }
}
function Get-AiConfig {
    $c = [PSCustomObject]@{ Provider = 'offline'; Endpoint = ''; Model = ''; Key = '' }
    try {
        if (Test-Path -LiteralPath $aiCfgPath) {
            $j = Get-Content -LiteralPath $aiCfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j.Provider -and $aiProviders.Contains("$($j.Provider)")) { $c.Provider = "$($j.Provider)" }
            $c.Endpoint = "$($j.Endpoint)"; $c.Model = "$($j.Model)"; $c.Key = Unprotect-AiKey "$($j.KeyEnc)"
        }
    } catch { }
    if ($c.Provider -ne 'offline') { $p = $aiProviders[$c.Provider]; if (-not $c.Endpoint) { $c.Endpoint = $p.E }; if (-not $c.Model) { $c.Model = $p.M } }
    $c
}
function Save-AiConfig($c) {
    $o = [PSCustomObject]@{ Provider = $c.Provider; Endpoint = $c.Endpoint; Model = $c.Model; KeyEnc = (Protect-AiKey $c.Key) }
    [IO.File]::WriteAllText($aiCfgPath, ($o | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
    # File chứa API key (đã mã hóa): chỉ Administrators/SYSTEM đọc được
    icacls.exe "$aiCfgPath" /inheritance:r /grant:r '*S-1-5-32-544:F' '*S-1-5-18:F' | Out-Null
    $script:aiCfg = $null
}
function AiCfg { if (-not $script:aiCfg) { $script:aiCfg = Get-AiConfig }; $script:aiCfg }
function Test-AiOnline($c = $null) {
    if (-not $c) { $c = AiCfg }
    if ($c.Provider -eq 'offline' -or -not $c.Endpoint -or -not $c.Model) { return $false }
    if ($c.Provider -eq 'anthropic' -and -not $c.Key) { return $false }
    $true
}
function Get-AiModeText {
    $c = AiCfg
    if (Test-AiOnline $c) { (L 'Chế độ: {0}') -f "$(L $aiProviders[$c.Provider].N)  ·  $($c.Model)" } else { L 'Chế độ: Offline (tích hợp, không gửi dữ liệu ra ngoài)' }
}

# ============================== CHUẨN HÓA CHỮ ==============================
# Bỏ dấu tiếng Việt, chữ thường, chỉ giữ chữ/số và vài ký tự cần cho IP, tên miền, đường dẫn
function AiNorm([string]$s) {
    if (-not $s) { return '' }
    $s = $s.ToLowerInvariant().Replace([string][char]0x0111, 'd')
    $n = $s.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($ch in $n.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) } }
    (($sb.ToString() -replace '[^a-z0-9\.:/\\_\-]+', ' ') -replace '\s+', ' ').Trim()
}
# Từ ghép tiếng Việt: gộp thành 1 từ để so khớp chính xác hơn ("máy in" khác "in")
$aiCompounds = @('may in', 'o dia', 'o cung', 'mat khau', 'tai khoan', 'am thanh', 'cap nhat', 'khoi dong', 'bao mat', 'sao luu', 'phan mem',
    'ung dung', 'tuong lua', 'toc do', 'dung luong', 'thu muc', 'man hinh', 'trinh duyet', 'kiem tra', 'dang nhap', 'dang xuat', 'thong tin',
    'cau hinh', 'toi uu', 'diem khoi phuc', 'khoi phuc', 'hen gio', 'tat may', 'nhat ky', 'chia se', 'ket noi', 'lenh in', 'ban quyen', 'mau virus')
$aiCompoundRx = @($aiCompounds | Sort-Object Length -Descending | ForEach-Object { @{ R = (New-Object regex ('(?<=^|\s)' + [regex]::Escape($_) + '(?=\s|$)')); T = $_.Replace(' ', '') } })
$aiStop = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($w in ('giup', 'toi', 'minh', 'em', 'anh', 'chi', 'ban', 'oi', 'nhe', 'nha', 'ah', 'voi', 'cho', 'cua', 'la', 'va', 'thi', 'bi', 'duoc', 'khong', 'nay', 'do', 'di',
        'hay', 'can', 'muon', 'lam', 'sao', 'the', 'nao', 'gi', 'mot', 'cac', 'nhung', 'de', 'roi', 'dang', 'vui', 'long', 'qua', 'lai', 'may', 'sau', 'xin', 'hoi', 'dum', 'ho', 'nua',
        'please', 'an', 'to', 'my', 'me', 'is', 'it', 'you', 'help', 'plz', 'pls', 'on', 'of', 'for', 'and', 'or', 'with', 'this', 'that', 'in', 'at', 'be', 'can', 'want', 'need', 'how')) { [void]$aiStop.Add($w) }
$aiDriveRx = New-Object regex '(?<=^|\s)o\s+[a-z](?=\s|$)'
function AiTokens([string]$n) {
    $n = $aiDriveRx.Replace($n, 'odia')   # "ổ D" -> ổ đĩa
    foreach ($c in $aiCompoundRx) { $n = $c.R.Replace($n, $c.T) }
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($t in $n.Split(' ')) { $t = $t.Trim('.', ':', '-', '/', '\'); if ($t.Length -ge 2 -and -not $aiStop.Contains($t)) { [void]$set.Add($t) } }
    , $set
}
function AiEn([string]$s) { if ($s -and $script:EN.ContainsKey($s)) { $script:EN[$s] } else { '' } }

# ============================== DANH MỤC CÔNG CỤ ==============================
function Get-AiId($r) {
    $a = "$($r.Arg)"
    if ($r.Type -eq 'ps' -and $r.Tpl -and $r.Tpl -ne '{0}') { $a += ':' + $r.Tpl }
    if ($r.Type -eq 'bat' -and $r.Extra) { $a += ':' + $r.Extra }
    ("$($r.Type):$a" -replace '-Silent\s*', '' -replace '\s+', '').TrimEnd(':')
}
# Tên gọi khác của phần mềm (đã bỏ dấu)
$aiAppAlias = @{
    'Microsoft.Office' = 'office|microsoft office|office 365|microsoft 365|m365|word|excel|powerpoint'; 'Google.Chrome' = 'chrome|gg chrome'; 'CocCoc.CocCoc' = 'coc coc|coccoc'
    'UniKey.UniKey' = 'unikey|bo go tieng viet|go tieng viet'; 'VNGCorp.Zalo' = 'zalo'; 'Microsoft.Teams' = 'teams|ms teams'; 'Notepad++.Notepad++' = 'notepad|notepad plus'
    '7zip.7zip' = '7zip|7-zip|7 zip|giai nen'; 'RARLab.WinRAR' = 'winrar|rar'; 'DucFabulous.UltraViewer' = 'ultraviewer|ultra viewer|ultra'; 'TeamViewer.TeamViewer' = 'teamviewer|team viewer'
    'AnyDesk.AnyDesk' = 'anydesk|any desk'; 'Foxit.FoxitReader' = 'foxit|foxit reader|doc pdf'; 'Zabbix.Agent.2' = 'zabbix|zabbix agent'; 'VideoLAN.VLC' = 'vlc|xem phim'
    'Telegram.TelegramDesktop' = 'telegram|tele'; 'Python.Python.3.13' = 'python'; 'OpenJS.NodeJS.LTS' = 'nodejs|node.js|node js|node'; 'Microsoft.VisualStudioCode' = 'vscode|vs code|visual studio code'
    'Skillbrains.Lightshot' = 'lightshot|chup man hinh'; 'Adobe.Acrobat.Reader.64-bit' = 'acrobat|adobe reader|acrobat reader'; 'Microsoft.Edge' = 'edge|microsoft edge'
    'Mozilla.Firefox' = 'firefox'; 'Mozilla.Firefox.ESR' = 'firefox esr'; 'Microsoft.PowerToys' = 'powertoys|power toys'; 'Microsoft.WindowsTerminal' = 'windows terminal|terminal'
    'Microsoft.PowerShell' = 'powershell 7|pwsh'; 'CPUID.CPU-Z' = 'cpu-z|cpuz|cpu z'; 'TechPowerUp.GPU-Z' = 'gpu-z|gpuz|gpu z'; 'Microsoft.OneDrive' = 'onedrive|one drive'
    'Google.GoogleDrive' = 'google drive|gg drive|drive'; 'SlackTechnologies.Slack' = 'slack'; 'Zoom.Zoom' = 'zoom'; 'Kingsoft.WPSOffice' = 'wps'
    'Malwarebytes.Malwarebytes' = 'malwarebytes'; 'Microsoft.DotNet.DesktopRuntime.8' = 'net 8|.net 8|dotnet 8|net desktop runtime 8'; 'Anthropic.Claude' = 'claude'
}
$aiGeneric = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($w in ('microsoft', 'google', 'adobe', 'mozilla', 'apple', 'desktop', 'reader', 'app', 'apps', 'client', 'community', 'free', 'basic', 'standard', 'runtime', 'redist', 'sdk',
        'pack', 'codec', 'player', 'media', 'office', 'for', 'the', 'and', 'assistant', 'update', 'center', 'studio', 'windows', 'web', 'viewer', 'manager', 'remote', 'network', 'scanner',
        'editor', 'explorer', 'drive', 'store', 'tools', 'tool', 'suite', 'connect', 'agent', 'library', 'business', 'pro', 'plus', 'lite', 'core', 'cloud', 'download', 'driver', 'support',
        'system', 'security', 'setup', 'creator', 'image', 'file', 'files', 'monitor', 'speed', 'test', 'command', 'universal', 'help', 'server', 'management', 'connections', 'one')) { [void]$aiGeneric.Add($w) }

# Trang có thể mở bằng lời ("mở mục Bảo mật")
function Get-AiNavPages { @('Tổng quan hệ thống', 'Cài phần mềm') + @($pages.Keys) + @('Macro Office', 'Công cụ đi kèm', 'Hoạt động') }
function New-AiNavEntry([string]$page) {
    $pn = AiNorm $page
    $hit = Get-AiNavPages | Where-Object { (AiNorm $_) -eq $pn -or (AiNorm (L $_)) -eq $pn -or (AiNorm (AiEn $_)) -eq $pn } | Select-Object -First 1
    if (-not $hit) { return $null }
    $pg = $pages[$hit]
    @{ Id = "nav:$hit"; Kind = 'nav'; Page = $hit; T = ((L 'Mở mục: {0}') -f (L $hit)); D = $(if ($pg) { L $pg.S } else { L 'Chuyển đến trang trong Software Center' }); I = $(if ($pg) { $pg.I } else { 'E8A7' }); C = $(if ($pg) { $pg.C } else { '#475569' }); W = ''; P = '' }
}
function New-AiUninstEntry([string]$filter) {
    @{ Id = "uninstall:$filter"; Kind = 'uninst'; Filter = $filter.Trim(); T = (L 'Gỡ phần mềm (chọn từ danh sách)'); D = $(if ($filter.Trim()) { (L 'Lọc sẵn: {0}') -f $filter.Trim() } else { L 'Danh sách phần mềm đã cài trên máy' }); I = 'E74D'; C = '#EF4444'; W = ''; P = (L 'Gỡ cài đặt') }
}
function New-AiUpgradeEntry {
    @{ Id = 'upgrade'; Kind = 'upgrade'; T = (L 'Cập nhật tất cả phần mềm'); D = 'winget upgrade --all'; I = 'E895'; C = '#4F46E5'; W = 'Các ứng dụng đang mở có thể bị đóng trong lúc cập nhật.'; P = (L 'Cài phần mềm') }
}

function Get-AiCatalog {
    if ($script:aiCat) { return $script:aiCat }
    $cat = New-Object System.Collections.ArrayList
    $idx = @{}
    $src = @(foreach ($pn in $pages.Keys) { foreach ($it in $pages[$pn].Items) { @{ It = $it; C = $pages[$pn].C; P = $pn } } }) +
           @(foreach ($it in $macroItems) { @{ It = $it; C = '#DB2777'; P = 'Macro Office' } }) +
           @(foreach ($it in $builtinItems) { @{ It = $it; C = '#0D9488'; P = 'Công cụ đi kèm' } })
    foreach ($x in $src) {
        $it = $x.It
        $id = Get-AiId $it.R
        if ($idx.ContainsKey($id.ToLowerInvariant())) {
            if ($idx[$id.ToLowerInvariant()].T -eq $it.T) { continue }   # cùng công cụ xuất hiện ở 2 trang
            $n = 2; while ($idx.ContainsKey(("{0}_{1}" -f $id, $n).ToLowerInvariant())) { $n++ }
            $id = "{0}_{1}" -f $id, $n
        }
        $tv = AiNorm $it.T; $te = AiNorm (AiEn $it.T)
        $e = @{ Id = $id; Kind = 'tool'; It = $it; C = $x.C; P = $x.P; T = $it.T; D = $it.D; I = $it.I; W = $it.W
            TNv = $tv; TNe = $te; TT = (AiTokens "$tv $te"); DT = (AiTokens ((AiNorm "$($it.D) $($x.P)") + ' ' + (AiNorm ((AiEn $it.D) + ' ' + (AiEn $x.P))))) }
        [void]$cat.Add($e); $idx[$id.ToLowerInvariant()] = $e
    }
    # Độ hiếm của từ (IDF): từ càng hiếm càng có giá trị khi so khớp
    $df = @{}
    foreach ($e in $cat) { $u = New-Object 'System.Collections.Generic.HashSet[string]'; foreach ($t in $e.TT) { [void]$u.Add($t) }; foreach ($t in $e.DT) { [void]$u.Add($t) }; foreach ($t in $u) { $df[$t] = 1 + [int]$df[$t] } }
    $script:aiDf = $df
    $script:aiIdf = @{}; $N = $cat.Count
    foreach ($t in $df.Keys) { $script:aiIdf[$t] = [Math]::Log(($N + 1) / ($df[$t] + 1)) + 1 }
    # Phần mềm cài qua winget
    $keys = New-Object System.Collections.ArrayList
    foreach ($a in @($apps) + @($optional)) {
        if (-not $a.Id) { continue }
        $id = "install:$($a.Id)"
        if ($idx.ContainsKey($id.ToLowerInvariant())) { continue }
        $e = @{ Id = $id; Kind = 'install'; App = $a; C = '#4F46E5'; P = 'Cài phần mềm'; T = ((L 'Cài {0}') -f (L $a.Name)); D = "winget: $($a.Id)"; I = 'E896'; W = '' }
        [void]$cat.Add($e); $idx[$id.ToLowerInvariant()] = $e
        $nm = AiNorm ($a.Name -replace '\s*\([^)]*\)', '')
        $ks = New-Object System.Collections.ArrayList
        [void]$ks.Add($nm)
        if ($aiAppAlias[$a.Id]) { foreach ($k in $aiAppAlias[$a.Id].Split('|')) { [void]$ks.Add((AiNorm $k)) } }
        foreach ($w in $nm.Split(' ')) { if ($w.Length -ge 4 -and -not $aiGeneric.Contains($w) -and $w -notmatch '^[\d\.\-x]+$') { [void]$ks.Add($w) } }
        foreach ($k in $ks) { if ($k) { [void]$keys.Add(@{ K = $k; E = $e; A = [bool]($aiAppAlias[$a.Id] -and ($aiAppAlias[$a.Id].Split('|') | ForEach-Object { AiNorm $_ }) -contains $k) }) } }
    }
    # Khóa dài trước; cùng khóa thì ưu tiên tên gọi khai báo tay
    $script:aiAppKeys = @($keys | Sort-Object @{ Expression = { $_.K.Length }; Descending = $true }, @{ Expression = { $_.A }; Descending = $true })
    $script:aiIdx = $idx
    $script:aiCat = $cat
    $cat
}
function Resolve-AiId([string]$id) {
    [void](Get-AiCatalog)
    $id = "$id".Trim()
    if (-not $id) { return $null }
    $k = $id.ToLowerInvariant()
    if ($script:aiIdx.ContainsKey($k)) { return $script:aiIdx[$k] }
    if ($k -eq 'upgrade') { return New-AiUpgradeEntry }
    if ($id -match '^(?i)nav:(.+)$') { return New-AiNavEntry $matches[1] }
    if ($id -match '^(?i)uninstall:(.*)$') { return New-AiUninstEntry $matches[1] }
    # AI viết sai hoa/thường hoặc thiếu tiền tố "install:"
    if ($script:aiIdx.ContainsKey("install:$k")) { return $script:aiIdx["install:$k"] }
    $null
}

# ============================== BỘ HIỂU LỆNH OFFLINE ==============================
# Cụm từ thường gặp -> các công cụ nên dùng (theo thứ tự: chẩn đoán trước, sửa sau). Cụm từ viết KHÔNG DẤU.
$aiIntents = @(
    @{ K = 'mang cham|mang yeu|mang lag|wifi cham|wifi yeu|internet cham|mang cham qua|toc do mang|do toc do mang|speedtest|speed test|slow internet|slow network|internet is slow'; A = 'ps:NET_SPEED', 'ps:NET_PUBLIC', 'kit:N_PING' }
    @{ K = 'mat mang|mat ket noi|khong vao duoc mang|khong vao mang|khong vao duoc internet|khong vao duoc web|khong co mang|rot mang|hay rot mang|loi mang|sua mang|sua loi mang|no internet|internet loi|loi internet|khong ket noi duoc|network down|fix internet|fix network|no network'; A = 'kit:N_AUTOFIX', 'ps:NET_PUBLIC', 'kit:N_PING' }
    @{ K = 'loi dns|dns loi|khong phan giai|dns error'; A = 'kit:N_FLUSH', 'kit:N_NSLOOKUP' }
    @{ K = 'mat khau wifi|pass wifi|password wifi|wifi password|xem wifi|wifi da luu'; A = 'ps:NET_WIFI' }
    @{ K = 'dia chi ip|ip may|ip cua may|xem ip|ip public|my ip|ip address|ip la gi'; A = 'ps:NET_PUBLIC', 'kit:N_IPCONFIG' }
    @{ K = 'loi proxy|proxy loi|bao loi proxy|proxy error'; A = 'ps:NET_PROXY_RESET' }
    @{ K = 'may cham|may lag|may yeu|may giat|may chay cham|may giat lag|may treo|may dung|may i|toi uu may|tang toc|tang toc may|slow pc|computer slow|computer is slow|pc is slow|speed up'; A = 'ps:CL_REPORT', 'kit:C_ALL', 'open:ms-settings:startupapps', 'kit:B_HIGHPERF' }
    @{ K = 'day o|het dung luong|o c day|o day|full disk|disk full|giai phong dung luong|don rac|don dep|xoa rac|xoa file tam|clean up|cleanup|free space|free up space|low disk'; A = 'ps:CL_REPORT', 'kit:C_ALL', 'ps:CL_DEEP' }
    @{ K = 'may in|khong in duoc|ket giay|ket lenh in|lenh in bi ket|printer|cannot print|cant print'; A = 'ps:WN_PRINTERS', 'ps:RP_PRINTER' }
    @{ K = 'khong co tieng|mat tieng|mat am thanh|loi am thanh|khong nghe duoc|loa|tai nghe|headphone|no sound|audio'; A = 'kit:D_AUDIO' }
    @{ K = 'camera|webcam|cam khong len'; A = 'kit:D_CAMERA' }
    @{ K = 'virus|ma doc|malware|trojan|bi hack|nhiem doc|quet virus|diet virus|scan virus'; A = 'ps:SEC_DEF_UPDATE', 'ps:RP_DEFENDER', 'ps:SEC_THREATS' }
    @{ K = 'bao mat|kiem tra bao mat|an toan khong|security check|security status|check security'; A = 'ps:SEC_STATUS' }
    @{ K = 'outlook loi|loi outlook|outlook khong mo|outlook khong mo duoc|outlook treo|outlook cham|outlook not|outlook crash'; A = 'ps:OF_SAFE:outlook', 'ps:OF_ADDINS', 'ps:OF_OUTLOOK_RESETNAV', 'ps:RP_SCANPST' }
    @{ K = 'office loi|loi office|word loi|loi word|excel loi|loi excel|excel treo|word treo|excel cham|word cham|sua office|office crash|excel crash'; A = 'ps:OF_ADDINS', 'ps:CL_OFFICE', 'ps:RP_OFFICE_REPAIR:quick' }
    @{ K = 'doi tai khoan office|dang xuat office|license office|ban quyen office|office chua kich hoat'; A = 'ps:IF_OFFICE', 'ps:OF_SIGNOUT' }
    @{ K = 'man hinh xanh|bsod|blue screen|tu tat may|may tu tat|tu khoi dong lai|may tu khoi dong lai|sap nguon'; A = 'ps:IF_CRASH', 'ps:WN_EVENTS', 'kit:R_SFC' }
    @{ K = 'loi windows|sua windows|loi he thong|file he thong|windows bi loi|repair windows|fix windows'; A = 'kit:R_SFC', 'kit:R_DISM', 'ps:WN_EVENTS' }
    @{ K = 'windows update|cap nhat windows|update windows|update win|cap nhat win'; A = 'ps:WN_PENDING', 'ps:WN_UPDATE_INSTALL' }
    @{ K = 'update loi|loi update|khong update duoc|update bi loi|windows update loi|update error'; A = 'ps:RP_WU_RESET', 'ps:WN_UPDATE_INSTALL' }
    @{ K = 'start menu|nut start|khong bam duoc start|o tim kiem|thanh tim kiem|search bi loi'; A = 'ps:RP_STARTMENU' }
    @{ K = 'taskbar treo|taskbar bi treo|taskbar loi|thanh tac vu bi treo|thanh tac vu treo|explorer treo|explorer bi treo'; A = 'kit:B_EXPLORER' }
    @{ K = 'chai pin|pin yeu|pin nhanh het|het pin nhanh|pin chai|battery'; A = 'ps:HW_BATTERY_HEALTH', 'kit:H_BATTERY' }
    @{ K = 'suc khoe o|o cung hong|o cung loi|kiem tra o cung|kiem tra o dia|o dia loi|smart|disk health'; A = 'kit:H_DISK', 'kit:H_CHKDSKSCAN' }
    @{ K = 'thong tin may|cau hinh may|xem cau hinh|thong so may|system info|may nay cau hinh'; A = 'nav:Tổng quan hệ thống' }
    @{ K = 'sao luu|backup|chuyen may|doi may moi|truoc khi cai lai win'; A = 'ps:BK_USER', 'ps:BK_WIFI_EXPORT', 'ps:BK_APPS_EXPORT', 'ps:BK_DRIVERS' }
    @{ K = 'macro|file excel co virus|file word co virus|excel tu chay macro'; A = 'nav:Macro Office', 'ps:RP_MACRO' }
    @{ K = 'teams loi|teams cham|loi teams|teams khong tai'; A = 'ps:CL_TEAMS' }
    @{ K = 'trinh duyet cham|chrome cham|edge cham|xoa cache trinh duyet|cache trinh duyet|browser slow'; A = 'ps:CL_BROWSER' }
    @{ K = 'bat remote desktop|bat rdp|enable rdp|enable remote desktop|mo remote desktop'; A = 'ps:WN_RDP_ON' }
    @{ K = 'loi remote desktop|remote desktop loi|rdp loi|loi rdp|khong remote duoc|khong rdp duoc|remote desktop khong vao duoc'; A = 'kit:D_RDP' }
    @{ K = 'kiem ke'; A = 'inv' }
    @{ K = 'gio sai|sai gio|dong bo gio|chinh gio|time sync|wrong time'; A = 'kit:W_TIMESYNC', 'ps:WN_TIMEZONE_VN' }
    @{ K = 'kich hoat win|kich hoat windows|active win|ban quyen win|ban quyen windows|key win|key windows'; A = 'bat:Export_Key_Windown.bat', 'kit:W_ACTIVATE' }
    @{ K = 'driver loi|loi driver|thieu driver|thiet bi loi|driver error'; A = 'ps:IF_DRIVERS', 'open:devmgmt.msc' }
    @{ K = 'can khoi dong lai khong|co can restart|pending reboot'; A = 'ps:WN_PENDING' }
    @{ K = 'khoi dong lai may sau|khoi dong lai sau|restart sau|hen gio khoi dong|restart in|restart after'; A = 'ps:WN_RESTART_IN' }
    @{ K = 'tat may sau|shutdown sau|hen gio tat|shut down in|shutdown in|shutdown after'; A = 'ps:WN_SHUTDOWN_IN' }
)
$aiNavVerb = '(^|\s)(mo muc|vao muc|mo trang|vao trang|chuyen sang|chuyen den|den muc|go to|open page|show page)(\s|$)'
$aiInsVerb = '(^|\s)(cai dat|cai them|cai|install|setup|tai ve|tai(?!\s+(khoan|lieu|len|nguyen|san))|download)(\s|$)'
# "gỡ" chỉ tính khi đứng đầu vế (tránh nhầm với "gõ" trong "bộ gõ tiếng Việt")
$aiUnVerb = '^(?:(?:giup|hay|vui long|ban|minh|toi|em|anh|chi|can|muon|xin|please|plz)\s+)*(?:go bo|go cai dat|go(?!\s+to(\s|$))|uninstall|remove|xoa ung dung|xoa phan mem)\s+\S'
$aiUpgradeRx = '(^|\s)(cap nhat|update|nang cap|upgrade)\s.*(tat ca|toan bo|het|all)\s.*(phan mem|ung dung|app|apps|software)|(^|\s)upgrade all(\s|$)|(^|\s)(cap nhat|update) (tat ca|het)$'

# Chấm điểm công cụ theo từ khóa (title nặng gấp 3 mô tả, nhân độ hiếm của từ)
function Match-AiTokens([string]$cn, [switch]$Uninst) {
    $toks = AiTokens $cn
    if (-not $toks.Count) { return @() }
    $pad = " $cn "
    $scored = foreach ($e in $script:aiCat) {
        if ($e.Kind -ne 'tool') { continue }
        if ($Uninst -and (-not $e.T.StartsWith('Gỡ ') -or $e.Id -eq 'ui:Uninstall')) { continue }
        $s = 0.0; $hitT = 0; $rare = $false
        foreach ($t in $toks) {
            $w = $script:aiIdf[$t]
            if (-not $w) { continue }
            if ($e.TT.Contains($t)) { $s += 3 * $w; $hitT++ } elseif ($e.DT.Contains($t)) { $s += $w } else { continue }
            if ($script:aiDf[$t] -le 8) { $rare = $true }
        }
        $full = ($e.TNv -and $pad.Contains(" $($e.TNv) ")) -or ($e.TNe -and $pad.Contains(" $($e.TNe) "))
        if ($full) { $s += 8 }
        if ($s -le 0 -or -not ($rare -or $full)) { continue }   # chỉ khớp từ quá phổ biến ("sửa", "kiểm tra") thì bỏ
        $f = if ($e.TT.Count) { $hitT / $e.TT.Count } else { 0 }
        [PSCustomObject]@{ E = $e; S = $s * (0.6 + 0.4 * $f) }
    }
    $scored = @($scored | Sort-Object S -Descending)
    if (-not $scored.Count -or $scored[0].S -lt 5) { return @() }
    $top = $scored[0].S
    @($scored | Where-Object { $_.S -ge [Math]::Max(5, $top * 0.7) } | Select-Object -First 3)
}
function Find-AiApps([string]$cn) {
    $pad = " $cn "
    $out = New-Object System.Collections.ArrayList; $seen = @{}
    foreach ($k in $script:aiAppKeys) {
        if ($pad.Contains(" $($k.K) ")) {
            if (-not $seen[$k.E.Id]) { $seen[$k.E.Id] = 1; [void]$out.Add($k.E) }
            $pad = $pad.Replace(" $($k.K) ", '  ')
        }
    }
    , $out
}
# Lấy giá trị nhập (IP, ổ đĩa, số phút...) từ câu của người dùng
function Get-AiArg($e, [string]$orig) {
    if ($e.Kind -ne 'tool' -or -not $e.It.R.Ask) { return '' }
    $lab = AiNorm $e.It.R.Ask.Label
    $n = AiNorm $orig
    if ($e.It.R.Ask.Folder -or $lab -match 'thu muc|duong dan|file') {
        if ($orig -match '([A-Za-z]:\\[^\s"'']*|\\\\[^\s"'']+)') { return $matches[1] }
        return ''
    }
    if ($lab -match 'ip|website|ten mien|may:cong') {
        if ($orig -match '(?i)\b((?:\d{1,3}\.){3}\d{1,3}|(?:[a-z0-9][a-z0-9\-]*\.)+[a-z]{2,})(:\d{1,5})?\b') {
            $h = $matches[1] + $matches[2]
            if ($lab -match 'cong' -and -not $matches[2] -and $n -match '(cong|port)\s*(\d{1,5})') { $h += ':' + $matches[2] }
            return $h
        }
        return ''
    }
    if ($lab -match 'o dia') {
        if ($orig -match '\b([A-Za-z]):') { return $matches[1].ToUpper() + ':' }
        if ($n -match '(^|\s)(o|drive|disk)\s+([a-z])(\s|$)') { return $matches[3].ToUpper() + ':' }
        return ''
    }
    if ($lab -match 'so phut') {
        if ($n -match '(\d+)\s*(phut|min|minute|minutes|p)(\s|$)') { return $matches[1] }
        if ($n -match '(\d+)\s*(tieng|gio|hour|hours|h)(\s|$)') { return [string]([int]$matches[1] * 60) }
        return ''
    }
    if ($lab -match 'ten may moi') {
        if ($orig -match '(?i)(?:thành|thanh|là|la|to)\s+([A-Za-z0-9\-]{2,15})\s*$') { return $matches[1] }
        return ''
    }
    ''
}

$aiFiller = '(?<=^|\s)(bi|hay|rat|hoi|qua|cu|luon|nhieu|thuong|la|cai|nay|do|a|oi|nhe|giup|minh|toi|em)(?=\s|$)'
function AiCompact([string]$n) { (($n -replace $aiFiller, ' ') -replace '\s+', ' ').Trim() }
function Get-AiOfflinePlan([string]$text) {
    [void](Get-AiCatalog)
    $norm = AiNorm $text
    $acts = New-Object System.Collections.ArrayList
    $seen = @{}
    $miss = New-Object System.Collections.ArrayList
    $add = { param($e, $arg) if ($e -and -not $seen[$e.Id]) { $seen[$e.Id] = 1; [void]$acts.Add(@{ Entry = $e; Arg = "$arg"; Why = '' }) } }
    $pad = " $norm "
    $cpad = " $(AiCompact $norm) "

    # 1) Cụm từ triệu chứng thường gặp (xét trên cả câu, cả dạng đã bỏ từ đệm: "máy bị chậm quá" -> "may cham")
    $intentWords = New-Object System.Collections.ArrayList
    # "Mở mục Bảo mật" là yêu cầu chuyển trang, không chạy công cụ theo triệu chứng
    $intents = if ($norm -match $aiNavVerb) { @() } else { $aiIntents }
    foreach ($in in $intents) {
        foreach ($k in $in.K.Split('|')) {
            if ($pad.Contains(" $k ") -or $cpad.Contains(" $k ")) {
                [void]$intentWords.Add($k)
                foreach ($id in $in.A) { $e = Resolve-AiId $id; & $add $e (Get-AiArg $e $text) }
                break
            }
        }
    }
    # 2) Từng vế câu: cài / gỡ / cập nhật / mở mục / khớp tên công cụ
    $clauses = @([regex]::Split($text, '(?i)\s*(?:[,;\n]|\s(?:và|va|rồi|roi|sau đó|sau do|xong rồi|then|and|also)\s)\s*') | Where-Object { "$_".Trim() })
    $carry = ''
    foreach ($cl in $clauses) {
        $cn = AiNorm $cl
        if (-not $cn) { continue }
        if ($cn -match $aiUpgradeRx) { & $add (New-AiUpgradeEntry) ''; $carry = ''; continue }
        $isUn = $cn -match $aiUnVerb
        $isIns = (-not $isUn) -and ($cn -match $aiInsVerb)
        if ($isIns -or ($carry -eq 'ins' -and -not $isUn)) {
            $found = Find-AiApps $cn
            if ($found.Count) { foreach ($e in $found) { & $add $e '' }; $carry = 'ins'; continue }
        }
        if ($isUn -or ($carry -eq 'un' -and $cn.Split(' ').Count -le 3)) {
            # Bỏ động từ "gỡ/uninstall" rồi mới so tên (tránh khớp chữ "Uninstall" trong tên công cụ)
            $rest = ($cn -replace '^.*?(?:^|\s)(?:go bo|go cai dat|go|uninstall|remove|xoa ung dung|xoa phan mem)\s+', '').Trim()
            $m = @(if ($rest) { Match-AiTokens $rest -Uninst })
            if ($m.Count) { foreach ($x in $m) { & $add $x.E '' } }
            else {
                $f = ($cl -replace '(?i)^.*?(?:gỡ bỏ|gỡ cài đặt|gỡ|go bo|go cai dat|go|uninstall|remove|xóa ứng dụng|xóa phần mềm|xoa ung dung|xoa phan mem)\s+', '').Trim(' ', '.', '!', '?')
                if ($f -and $f -ne $cl.Trim()) { & $add (New-AiUninstEntry $f) $f } else { & $add (New-AiUninstEntry '') '' }
            }
            $carry = 'un'; continue
        }
        $carry = ''
        if ($cn -match $aiNavVerb) {
            $nav = $null
            foreach ($p in Get-AiNavPages) { foreach ($pn in (@((AiNorm $p), (AiNorm (AiEn $p))) | Where-Object { $_ })) { if ((" $cn ").Contains(" $pn ")) { $nav = $p } } }
            if ($nav) { & $add (New-AiNavEntry $nav) ''; continue }
        }
        # Vế đã khớp cụm triệu chứng: chỉ lấy thêm công cụ khớp tên rất rõ
        $cc = " $(AiCompact $cn) "
        $inClause = @($intentWords | Where-Object { (" $cn ").Contains(" $_ ") -or $cc.Contains(" $_ ") }).Count -gt 0
        $tm = @(Match-AiTokens $cn)
        foreach ($x in $tm) { if (-not $inClause -or $x.S -ge 22) { & $add $x.E (Get-AiArg $x.E $cl) } }
        if ($isIns -and -not $inClause -and -not $tm.Count) {
            # Chỉ báo "không có trong danh sách" khi người dùng thật sự viết động từ cài/tải
            $nm = ($cl -replace '(?i)^.*?(?:cài đặt|cài thêm|cài|cai dat|cai them|cai|install|setup|tải về|tải|tai ve|tai|download)\s+', '').Trim(' ', '.', '!', '?')
            if ($nm -and $nm -ne $cl.Trim()) { [void]$miss.Add($nm) }
        }
    }
    $list = @($acts | Select-Object -First 8)
    # Câu trả lời
    $reply = ''
    if ($list.Count) {
        $reply = (L 'Mình đề xuất {0} việc cho yêu cầu này, xếp theo thứ tự nên chạy. Bỏ tick việc không cần, sửa giá trị nếu cần rồi bấm Thực hiện.') -f $list.Count
        if (@($list | Where-Object { $_.Entry.W }).Count) { $reply += ' ' + (L 'Việc có dấu ⚠ sẽ thay đổi hệ thống, hãy đọc cảnh báo.') }
    } elseif ($norm -match '^(xin chao|chao|chao ban|hello|hi|hey|alo|good morning)(\s|$)') {
        $reply = L 'Xin chào! Bạn cần mình giúp gì với máy tính này? Ví dụ: "mạng chậm", "máy in không in được", "cài Zalo và Chrome".'
    } elseif ($norm -match '(lam duoc gi|giup duoc gi|biet lam gi|huong dan|cach dung|what can you do|^help$)') {
        $reply = L 'Mình hiểu yêu cầu bằng lời và chọn công cụ có sẵn trong Software Center: sửa mạng, dọn dẹp, sửa máy in/âm thanh/camera, Office/Outlook, quét virus, sao lưu, cài/gỡ phần mềm, hẹn giờ tắt máy... Mình luôn liệt kê để bạn duyệt trước khi chạy.'
    } else {
        $reply = L 'Mình chưa tìm thấy công cụ phù hợp. Hãy mô tả cụ thể hơn (triệu chứng, phần mềm, thiết bị) hoặc thử các gợi ý bên dưới.'
        if (-not (Test-AiOnline)) { $reply += ' ' + (L 'Admin có thể bật AI online (Claude, OpenAI, Ollama...) ở mục Quản trị để hiểu các câu phức tạp hơn.') }
    }
    if ($miss.Count) {
        $reply += ' ' + ((L 'Không có "{0}" trong danh sách phần mềm của Software Center, bạn xem danh sách đầy đủ ở mục Cài phần mềm.') -f ($miss -join '", "'))
        if (-not $list.Count) { $list = @(@{ Entry = (New-AiNavEntry 'Cài phần mềm'); Arg = ''; Why = '' }) }
    }
    @{ Reply = $reply; Actions = $list; Note = '' }
}

# ============================== AI ONLINE ==============================
function Get-AiCatalogText {
    if ($script:aiCatText) { return $script:aiCatText }
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('## CÔNG CỤ (id | tên | mô tả | mục | nhập | cảnh báo)')
    foreach ($e in Get-AiCatalog) {
        if ($e.Kind -ne 'tool') { continue }
        $ask = ''
        if ($e.It.R.Ask) { $ask = " | nhập: $($e.It.R.Ask.Label)"; if ($e.It.R.Ask.Def) { $ask += " (vd: $($e.It.R.Ask.Def))" } }
        $w = if ($e.W) { " | CẢNH BÁO: $($e.W)" } else { '' }
        [void]$sb.AppendLine("$($e.Id) | $($e.T) | $($e.D) | $($e.P)$ask$w")
    }
    [void]$sb.AppendLine('## PHẦN MỀM CÀI ĐƯỢC QUA WINGET (id | tên)')
    foreach ($e in Get-AiCatalog) { if ($e.Kind -eq 'install') { [void]$sb.AppendLine("$($e.Id) | $($e.App.Name)") } }
    [void]$sb.AppendLine('## KHÁC')
    [void]$sb.AppendLine('upgrade | Cập nhật tất cả phần mềm đã cài (winget upgrade --all) | CẢNH BÁO: ứng dụng đang mở có thể bị đóng')
    [void]$sb.AppendLine('uninstall:<từ khóa> | Mở danh sách gỡ phần mềm đã lọc sẵn theo từ khóa (dùng cho phần mềm không có công cụ gỡ riêng)')
    foreach ($p in Get-AiNavPages) { [void]$sb.AppendLine("nav:$p | Mở mục $p của Software Center") }
    $script:aiCatText = $sb.ToString()
    $script:aiCatText
}
function Get-AiContext {
    $o = New-Object System.Collections.ArrayList
    [void]$o.Add("Tên máy: $env:COMPUTERNAME"); [void]$o.Add("Người dùng: $env:USERNAME")
    $t = $script:sys.Tiles
    if ($t -and $t.Os) { [void]$o.Add("Windows: $($t.Os)"); [void]$o.Add("CPU: $($t.Cpu)"); [void]$o.Add("IP: $($t.Ip)") }
    [void]$o.Add("CPU đang dùng: $($script:sys.Cpu)%")
    if ($script:sys.RamTotal -gt 1) { [void]$o.Add(('RAM đang dùng: {0:N0}% của {1:N1} GB' -f ($script:sys.RamUsed * 100 / $script:sys.RamTotal), ($script:sys.RamTotal / 1GB))) }
    if ($script:sys.Disk -and $script:sys.Disk.Size) { [void]$o.Add(('Ổ {0} còn trống {1:N1} GB / {2:N1} GB' -f $env:SystemDrive, (($script:sys.Disk.Size - $script:sys.Disk.Used) / 1GB), ($script:sys.Disk.Size / 1GB))) }
    $run = @($script:jobs | Where-Object { $_.State -eq 'run' } | ForEach-Object { $_.Title })
    if ($run) { [void]$o.Add('Tác vụ đang chạy: ' + ($run -join ', ')) }
    $o -join '; '
}
function Get-AiSystemPrompt {
    $lang = if ($script:lang -eq 'en') { 'English' } else { 'tiếng Việt' }
    @"
Bạn là "Trợ lý AI" bên trong Software Center: công cụ IT nội bộ chạy trên Windows của công ty, đang mở với quyền Administrator trên máy người dùng.
Nhiệm vụ: hiểu yêu cầu (tiếng Việt hoặc tiếng Anh) và đề xuất các công cụ CÓ SẴN trong danh mục bên dưới để xử lý.

QUY TẮC
- CHỈ dùng id có trong danh mục. Không bịa id. Không viết lệnh PowerShell/cmd/registry tự chế.
- Chọn ít công cụ nhất mà đủ (thường 1-4), xếp theo thứ tự nên chạy: chẩn đoán/xem thông tin trước, sửa/thay đổi sau.
- Công cụ có "nhập": điền "arg" lấy từ yêu cầu (IP, tên miền, ổ đĩa như C:, số phút, đường dẫn...). Không rõ thì để "".
- Cài phần mềm: dùng id "install:<WingetId>" trong danh sách. Phần mềm không có trong danh sách: nói rõ và đề xuất "nav:Cài phần mềm".
- Gỡ phần mềm không có công cụ gỡ riêng: dùng "uninstall:<tên phần mềm>".
- Câu hỏi chỉ cần giải thích hoặc không có công cụ phù hợp: trả lời ngắn và để actions rỗng.
- Hành động có CẢNH BÁO: vẫn được đề xuất nếu đúng yêu cầu, nhưng nhắc người dùng ngắn gọn trong reply.
- Khi nhận [KẾT QUẢ CÁC TÁC VỤ]: giải thích dễ hiểu cho người không chuyên (ổn hay có vấn đề gì, nên làm gì tiếp) và có thể đề xuất công cụ tiếp theo.
- "reply" bằng $lang (hoặc theo ngôn ngữ người dùng đang viết), thân thiện, tối đa 4 câu, không dùng markdown.
- "why": lý do rất ngắn (dưới 12 từ) cho từng công cụ.

CHỈ TRẢ VỀ ĐÚNG MỘT ĐỐI TƯỢNG JSON, không thêm chữ nào khác:
{"reply":"...","actions":[{"id":"...","arg":"","why":"..."}]}

THÔNG TIN MÁY HIỆN TẠI: $(Get-AiContext)
Thời gian: $(Get-Date -Format 'HH:mm dd/MM/yyyy')

DANH MỤC
$(Get-AiCatalogText)
"@
}

# Gọi API trong runspace riêng để giao diện không bị đơ
$aiHttpScript = {
    param($cfg, $system, $msgs, $maxTokens)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient
        $wc.Encoding = [Text.Encoding]::UTF8
        try { if ($wc.Proxy) { $wc.Proxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials } } catch { }
        $wc.Headers['Content-Type'] = 'application/json; charset=utf-8'
        $list = @($msgs | ForEach-Object { @{ role = $_.role; content = "$($_.content)" } })
        if ($cfg.Provider -eq 'anthropic') {
            $wc.Headers['x-api-key'] = $cfg.Key
            $wc.Headers['anthropic-version'] = '2023-06-01'
            $body = @{ model = $cfg.Model; max_tokens = $maxTokens; temperature = 0.2; system = $system; messages = $list } | ConvertTo-Json -Depth 6 -Compress
            $res = $wc.UploadString($cfg.Endpoint, 'POST', $body) | ConvertFrom-Json
            $text = (@($res.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ''
        } else {
            $url = "$($cfg.Endpoint)".TrimEnd('/')
            if ($url -notmatch '/chat/completions$') { $url += '/chat/completions' }
            if ($cfg.Key) { $wc.Headers['Authorization'] = "Bearer $($cfg.Key)" }
            $all = @(@{ role = 'system'; content = $system }) + $list
            $req = @{ model = $cfg.Model; messages = $all }
            # Model OpenAI đời mới không nhận temperature/max_tokens: chỉ gửi cho máy chủ nội bộ
            if ($cfg.Provider -eq 'ollama') { $req.temperature = 0.2; $req.max_tokens = $maxTokens }
            $body = $req | ConvertTo-Json -Depth 6 -Compress
            $res = $wc.UploadString($url, 'POST', $body) | ConvertFrom-Json
            $text = "$(@($res.choices)[0].message.content)"
        }
        [PSCustomObject]@{ Ok = [bool]$text; Text = $(if ($text) { $text } else { 'API trả về rỗng.' }) }
    } catch [Net.WebException] {
        $msg = $_.Exception.Message
        try {
            $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream(), [Text.Encoding]::UTF8)
            $b = $sr.ReadToEnd()
            try { $ej = $b | ConvertFrom-Json; if ($ej.error.message) { $b = $ej.error.message } elseif ($ej.error) { $b = "$($ej.error)" } } catch { }
            if ($b) { $msg += ' ' + $b.Substring(0, [Math]::Min(300, $b.Length)) }
        } catch { }
        [PSCustomObject]@{ Ok = $false; Text = $msg }
    } catch { [PSCustomObject]@{ Ok = $false; Text = $_.Exception.Message } }
}
$script:aiReqs = New-Object System.Collections.ArrayList
function Send-AiRequest($msgs, [scriptblock]$OnDone, $Data = $null, $Cfg = $null, [string]$System = '', [int]$MaxTokens = 1200) {
    if (-not $Cfg) { $Cfg = AiCfg }
    if (-not $System) { $System = Get-AiSystemPrompt }
    $rq = [powershell]::Create()
    [void]$rq.AddScript($aiHttpScript).AddArgument(@{ Provider = $Cfg.Provider; Endpoint = $Cfg.Endpoint; Model = $Cfg.Model; Key = $Cfg.Key }).AddArgument($System).AddArgument(@($msgs)).AddArgument($MaxTokens)
    $h = $rq.BeginInvoke()
    [void]$script:aiReqs.Add(@{ Ps = $rq; H = $h; Done = $OnDone; Data = $Data; T = (Get-Date) })
    $script:aiTimer.Start()
}
function Poll-AiRequests {
    foreach ($r in @($script:aiReqs)) {
        $late = ((Get-Date) - $r.T).TotalSeconds -gt 120
        if (-not $r.H.IsCompleted -and -not $late) { continue }
        $res = $null
        if ($r.H.IsCompleted) {
            try { $o = $r.Ps.EndInvoke($r.H); if ($o.Count) { $res = $o[0] } } catch { $res = [PSCustomObject]@{ Ok = $false; Text = $_.Exception.Message } }
            if (-not $res) { $err = @($r.Ps.Streams.Error | ForEach-Object { "$_" }) -join ' '; $res = [PSCustomObject]@{ Ok = $false; Text = $(if ($err) { $err } else { 'Không có phản hồi.' }) } }
        } else {
            try { $r.Ps.Stop() } catch { }
            $res = [PSCustomObject]@{ Ok = $false; Text = (L 'Hết thời gian chờ phản hồi (120 giây).') }
        }
        try { $r.Ps.Dispose() } catch { }
        [void]$script:aiReqs.Remove($r)
        try { & $r.Done $res $r.Data } catch { }
    }
}
function ConvertFrom-AiReply([string]$txt) {
    $t = "$txt".Trim()
    $obj = $null
    $i = $t.IndexOf('{'); $k = $t.LastIndexOf('}')
    if ($i -ge 0 -and $k -gt $i) { try { $obj = $t.Substring($i, $k - $i + 1) | ConvertFrom-Json } catch { } }
    if (-not $obj) { return @{ Reply = ($t -replace '```(json)?', '').Trim(); Actions = @(); Note = '' } }
    $acts = New-Object System.Collections.ArrayList; $drop = 0; $seen = @{}
    foreach ($x in @($obj.actions)) {
        if (-not $x) { continue }
        $id = if ($x -is [string]) { $x } else { "$($x.id)" }
        $e = Resolve-AiId $id
        if ($e -and -not $seen[$e.Id]) {
            $seen[$e.Id] = 1
            $arg = if ($e.Kind -eq 'uninst') { $e.Filter } else { "$($x.arg)" }
            [void]$acts.Add(@{ Entry = $e; Arg = $arg; Why = "$($x.why)" })
        } elseif (-not $e) { $drop++ }
    }
    $note = if ($drop) { (L 'Đã bỏ qua {0} đề xuất không có trong danh mục công cụ.') -f $drop } else { '' }
    @{ Reply = "$($obj.reply)"; Actions = @($acts | Select-Object -First 8); Note = $note }
}
# Che mật khẩu/khóa trong log trước khi gửi cho AI online
$aiNoShare = @('ps:NET_WIFI', 'bat:Export_Key_Windown.bat', 'ps:BK_WIFI_EXPORT', 'ps:WN_USER_ADD', 'ps:WN_USER_RESETPW', 'ps:WN_LOCALUSERS')
function Protect-AiLog([string]$s) {
    [regex]::Replace($s, '(?im)^(.*?(?:key content|nội dung khóa|noi dung khoa|mật khẩu|mat khau|password|passwd|product ?key|khóa sản phẩm|serial|service tag)[^:=\r\n]*[:=]\s*).+$', '$1***')
}

# ============================== GIAO DIỆN CHAT ==============================
$script:aiHistory = New-Object System.Collections.ArrayList
$script:aiRuns = New-Object System.Collections.ArrayList
$script:aiWatch = New-Object System.Collections.ArrayList
$script:aiBusy = $false
$aiSuggest = @('Mạng chậm quá, kiểm tra giúp mình', 'Máy chạy chậm, dọn dẹp giúp', 'Cài Zalo, UltraViewer và Chrome', 'Máy in không in được', 'Kiểm tra bảo mật máy này', 'Hẹn giờ tắt máy sau 60 phút')

function AiTB([string]$t, [double]$size = 13, [string]$color = '#0F172A', [switch]$Bold) {
    $x = New-Object System.Windows.Controls.TextBlock
    $x.Text = $t; $x.FontSize = $size; $x.Foreground = Brush $color; $x.TextWrapping = 'Wrap'
    if ($Bold) { $x.FontWeight = 'SemiBold' }
    $x
}
function Start-AiFloat($el, [double]$px = 4, [double]$sec = 1.8) {
    $tt = New-Object System.Windows.Media.TranslateTransform
    $el.RenderTransform = $tt
    $an = New-Object System.Windows.Media.Animation.DoubleAnimation(0, (-$px), (New-Object System.Windows.Duration([TimeSpan]::FromSeconds($sec))))
    # Chỉ nhún 2 nhịp rồi đứng yên: hiệu ứng chạy mãi làm WPF vẽ lại liên tục (tốn CPU)
    $an.AutoReverse = $true; $an.RepeatBehavior = New-Object System.Windows.Media.Animation.RepeatBehavior(2)
    [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($an, 30)
    $ez = New-Object System.Windows.Media.Animation.SineEase; $ez.EasingMode = 'EaseInOut'; $an.EasingFunction = $ez
    $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $an)
}
# Avatar robot: ảnh trong khung tròn sáng, có quầng sáng xanh
function New-AiAvatar([double]$size = 40, [switch]$Float, [switch]$Glow) {
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $size; $b.Height = $size; $b.CornerRadius = $size / 2
    $rg = New-Object System.Windows.Media.RadialGradientBrush
    $rg.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.ColorConverter]::ConvertFromString('#FFFFFF')), 0))
    $rg.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.ColorConverter]::ConvertFromString('#E0F2FE')), 1))
    $b.Background = $rg; $b.BorderBrush = Brush '#BAE6FD'; $b.BorderThickness = 1
    # Bóng đổ chỉ cho avatar lớn (tĩnh). Avatar nhỏ trong chat không dùng Effect: máy không có GPU (máy ảo) phải vẽ Effect bằng CPU
    if ($size -ge 60) {
        $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
        $fx.Color = [System.Windows.Media.ColorConverter]::ConvertFromString('#38BDF8'); $fx.ShadowDepth = 0; $fx.BlurRadius = 14; $fx.Opacity = 0.4
        $b.Effect = $fx
    }
    if ($script:aiImg) {
        $im = New-Object System.Windows.Controls.Image
        $im.Source = $script:aiImg; $im.Margin = [System.Windows.Thickness]::new($size * 0.08)
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($im, 'HighQuality')
        $b.Child = $im
    } else { $b.Child = Glyph 'E99A' ($size * 0.45) '#0EA5E9' }
    if ($Float) { Start-AiFloat $b ([Math]::Max(3, $size / 18)) }
    if ($Glow) { $b.BorderBrush = Brush '#38BDF8'; $b.BorderThickness = 2 }   # đang suy nghĩ: viền sáng (tĩnh)
    $b
}
function Scroll-AiEnd { $script:win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action] { try { $script:ui.AiScroll.ScrollToEnd() } catch { } }) | Out-Null }

function Add-AiWelcome {
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.HorizontalAlignment = 'Center'; $sp.Margin = '0,14,0,6'
    $av = New-AiAvatar 84; $av.Margin = '0,0,0,10'
    [void]$sp.Children.Add($av)
    $h = AiTB (L 'Xin chào, mình là Trợ lý AI') 17 '#0F172A' -Bold; $h.TextAlignment = 'Center'
    [void]$sp.Children.Add($h)
    $s = AiTB (L 'Mô tả việc bạn cần bằng lời. Mình sẽ liệt kê các công cụ phù hợp trong Software Center để bạn duyệt, rồi chạy giúp bạn.') 12.5 '#475569'; $s.TextAlignment = 'Center'; $s.Margin = '8,4,8,0'
    [void]$sp.Children.Add($s)
    # Gợi ý nhanh
    $wp = New-Object System.Windows.Controls.WrapPanel; $wp.HorizontalAlignment = 'Center'; $wp.Margin = '0,12,0,0'
    foreach ($g in $aiSuggest) {
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $script:win.FindResource('Ghost'); $b.Margin = '3'; $b.Content = L $g; $b.Tag = L $g; $b.FontSize = 12
        $b.Add_Click({ param($x, $ev) Ask-Ai $x.Tag })
        [void]$wp.Children.Add($b)
    }
    [void]$sp.Children.Add($wp)
    [void]$script:ui.AiList.Children.Add($sp)
}
function Add-AiUser([string]$text) {
    $b = New-Object System.Windows.Controls.Border
    $b.HorizontalAlignment = 'Right'; $b.Margin = '40,6,0,6'; $b.CornerRadius = '16,4,16,16'; $b.Padding = '12,8'
    $b.Background = Grad '#6366F1' '#4338CA'
    $t = AiTB $text 13.5 '#FFFFFF'
    $b.Child = $t
    [void]$script:ui.AiList.Children.Add($b)
    Scroll-AiEnd
}
function New-AiBotRow([switch]$Glow) {
    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = '0,6,0,6'; $row.LastChildFill = $true
    $av = New-AiAvatar 32 -Glow:$Glow; $av.VerticalAlignment = 'Top'; $av.Margin = '0,2,8,0'
    [System.Windows.Controls.DockPanel]::SetDock($av, 'Left'); [void]$row.Children.Add($av)
    $col = New-Object System.Windows.Controls.StackPanel
    $nm = AiTB (L 'Trợ lý AI') 11.5 '#64748B' -Bold; $nm.Margin = '2,0,0,3'
    [void]$col.Children.Add($nm)
    $bub = New-Object System.Windows.Controls.Border
    $bub.Background = Brush '#FFFFFF'; $bub.BorderBrush = Brush '#E2E8F0'; $bub.BorderThickness = 1; $bub.CornerRadius = '4,16,16,16'; $bub.Padding = '12,10'
    $bub.HorizontalAlignment = 'Left'
    $body = New-Object System.Windows.Controls.StackPanel
    $bub.Child = $body
    [void]$col.Children.Add($bub)
    [void]$row.Children.Add($col)
    [void]$script:ui.AiList.Children.Add($row)
    @{ Row = $row; Body = $body; Bubble = $bub }
}
function Add-AiTyping {
    $r = New-AiBotRow -Glow
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'; $sp.Margin = '2,4'
    $r.Dots = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt 3; $i++) {
        $d = New-Object System.Windows.Shapes.Ellipse; $d.Width = 8; $d.Height = 8; $d.Margin = '0,0,6,0'; $d.Fill = Brush '#818CF8'; $d.Opacity = 0.25
        $an = New-Object System.Windows.Media.Animation.DoubleAnimation(0.25, 1, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(450))))
        $an.AutoReverse = $true; $an.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever; $an.BeginTime = [TimeSpan]::FromMilliseconds(150 * $i)
        [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($an, 15)   # chỉ chạy lúc chờ trả lời
        $d.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $an)
        [void]$sp.Children.Add($d); [void]$r.Dots.Add($d)
    }
    [void]$r.Body.Children.Add($sp)
    $lb = AiTB (L 'Đang suy nghĩ...') 12 '#94A3B8'; $lb.Margin = '2,6,0,0'
    [void]$r.Body.Children.Add($lb)
    Scroll-AiEnd
    $r
}
function Remove-AiTyping($r) {
    if (-not $r) { return }
    # Dừng hẳn hoạt ảnh (đồng hồ hoạt ảnh vẫn chạy dù phần tử đã bị gỡ khỏi giao diện)
    foreach ($d in @($r.Dots)) { if ($d) { $d.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null) } }
    if ($r.Row) { try { [void]$script:ui.AiList.Children.Remove($r.Row) } catch { } }
}
function Set-AiBusy([bool]$busy) {
    $script:aiBusy = $busy
    if ($script:ui -and $script:ui.AiSend) { $script:ui.AiSend.IsEnabled = -not $busy }
}

function New-AiActionCard($a, $msg) {
    $e = $a.Entry
    $b = New-Object System.Windows.Controls.Border
    $b.Background = Brush '#F8FAFC'; $b.BorderBrush = Brush $(if ($e.W) { '#FDE68A' } else { '#E2E8F0' }); $b.BorderThickness = 1; $b.CornerRadius = 10; $b.Padding = '10,8'; $b.Margin = '0,6,0,0'
    $dp = New-Object System.Windows.Controls.DockPanel
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.IsChecked = $true; $cb.VerticalAlignment = 'Top'; $cb.Margin = '0,8,8,0'; $cb.Tag = $msg; $cb.Cursor = 'Hand'
    $cb.Add_Checked({ param($s, $ev) Update-AiRunBtn $s.Tag }); $cb.Add_Unchecked({ param($s, $ev) Update-AiRunBtn $s.Tag })
    [System.Windows.Controls.DockPanel]::SetDock($cb, 'Left'); [void]$dp.Children.Add($cb)
    $bd = New-Object System.Windows.Controls.Border
    $bd.Width = 32; $bd.Height = 32; $bd.CornerRadius = 9; $bd.Margin = '0,0,10,0'; $bd.VerticalAlignment = 'Top'
    $bd.Background = Grad (Shade $e.C 0.1) (Shade $e.C -0.12); $bd.Child = Glyph $e.I 15 '#FFFFFF'
    [System.Windows.Controls.DockPanel]::SetDock($bd, 'Left'); [void]$dp.Children.Add($bd)
    # Hàng trạng thái + nút xem kết quả (nằm dưới nội dung, hợp với khung chat hẹp)
    $rs = New-Object System.Windows.Controls.StackPanel
    $rs.Orientation = 'Horizontal'
    $st = AiTB '' 12 '#64748B' -Bold; $st.VerticalAlignment = 'Center'; $st.TextWrapping = 'NoWrap'
    [void]$rs.Children.Add($st)
    $vb = New-Object System.Windows.Controls.Button
    $vb.Content = L 'Xem kết quả'; $vb.Style = $script:win.FindResource('Ghost'); $vb.Margin = '10,0,0,0'; $vb.FontSize = 12; $vb.Visibility = 'Collapsed'; $vb.Tag = $a
    $vb.Add_Click({ param($s, $ev) if ($s.Tag.Job) { Show-LogViewer $s.Tag.Job } })
    [void]$rs.Children.Add($vb)
    # Giữa: tên, mô tả, lý do, cảnh báo, ô nhập
    $sp = New-Object System.Windows.Controls.StackPanel
    $tl = New-Object System.Windows.Controls.TextBlock; $tl.TextWrapping = 'Wrap'
    $r1 = New-Object System.Windows.Documents.Run (L $e.T); $r1.FontWeight = 'SemiBold'; $r1.FontSize = 13.5; $r1.Foreground = Brush '#0F172A'
    [void]$tl.Inlines.Add($r1)
    if ($e.P) { $r2 = New-Object System.Windows.Documents.Run ('   ' + (L $e.P)); $r2.FontSize = 11.5; $r2.Foreground = Brush '#94A3B8'; [void]$tl.Inlines.Add($r2) }
    [void]$sp.Children.Add($tl)
    if ($e.D) { [void]$sp.Children.Add((AiTB (L $e.D) 12 '#64748B')) }
    if ($a.Why) { $w = AiTB ([string][char]0x2192 + ' ' + $a.Why) 12 '#4F46E5'; $w.FontStyle = 'Italic'; $w.Margin = '0,2,0,0'; [void]$sp.Children.Add($w) }
    if ($e.W) { $w = AiTB ([string][char]0x26A0 + ' ' + (L $e.W)) 12 '#B45309'; $w.Margin = '0,3,0,0'; [void]$sp.Children.Add($w) }
    $a.Input = $null
    $ask = if ($e.Kind -eq 'tool') { $e.It.R.Ask } else { $null }
    if ($ask -or $e.Kind -eq 'uninst') {
        $lb = AiTB $(if ($ask) { L $ask.Label } else { L 'Lọc theo tên' }) 12 '#334155'; $lb.Margin = '0,6,0,3'
        [void]$sp.Children.Add($lb)
        $row = New-Object System.Windows.Controls.DockPanel
        $tb = New-Object System.Windows.Controls.TextBox
        $tb.Padding = '6,4'; $tb.Text = $(if ($a.Arg) { $a.Arg } elseif ($ask) { $ask.Def } else { '' })
        if ($ask -and $ask.Folder) {
            $br = New-Object System.Windows.Controls.Button; $br.Content = L 'Chọn...'; $br.Style = $script:win.FindResource('Ghost'); $br.Tag = $tb; $br.FontSize = 12
            $br.Add_Click({ param($s, $ev) $f = New-Object System.Windows.Forms.FolderBrowserDialog; if ($s.Tag.Text -and (Test-Path -LiteralPath $s.Tag.Text)) { $f.SelectedPath = $s.Tag.Text }; if ($f.ShowDialog() -eq 'OK') { $s.Tag.Text = $f.SelectedPath } })
            [System.Windows.Controls.DockPanel]::SetDock($br, 'Right'); [void]$row.Children.Add($br)
        }
        [void]$row.Children.Add($tb)
        [void]$sp.Children.Add($row)
        $a.Input = $tb
    }
    $rs.Margin = '0,6,0,0'; [void]$sp.Children.Add($rs)
    [void]$dp.Children.Add($sp)
    $b.Child = $dp
    $a.Check = $cb; $a.Status = $st; $a.View = $vb; $a.Card = $b
    $rs.Visibility = 'Collapsed'
    $a.Title = L $e.T
    $b
}
function Update-AiRunBtn($msg) {
    if (-not $msg.RunBtn) { return }
    $n = @($msg.Actions | Where-Object { $_.Check.IsChecked -and -not $_.Done }).Count
    $msg.RunTxt.Text = if ($n) { (L 'Thực hiện {0} việc đã chọn') -f $n } else { L 'Thực hiện' }
    $msg.RunBtn.IsEnabled = ($n -gt 0)
}
function Show-AiPlan($plan) {
    $r = New-AiBotRow
    $msg = @{ Actions = (New-Object System.Collections.ArrayList); Body = $r.Body; RunBtn = $null; RunTxt = $null; Explained = $false }
    [void]$r.Body.Children.Add((AiTB "$($plan.Reply)" 13.5 '#0F172A'))
    if ($plan.Note) { $n = AiTB $plan.Note 12 '#B45309'; $n.Margin = '0,6,0,0'; [void]$r.Body.Children.Add($n) }
    $acts = @($plan.Actions | Where-Object { $_ -and $_.Entry })
    if ($acts.Count) {
        $box = New-Object System.Windows.Controls.StackPanel; $box.Margin = '0,6,0,0'
        foreach ($x in $acts) {
            $a = @{ Entry = $x.Entry; Arg = "$($x.Arg)"; Why = "$($x.Why)"; Done = $false; Res = ''; Job = $null; Group = $null }
            [void]$msg.Actions.Add($a)
            [void]$box.Children.Add((New-AiActionCard $a $msg))
        }
        [void]$r.Body.Children.Add($box)
        $ft = New-Object System.Windows.Controls.StackPanel; $ft.Margin = '0,10,0,0'
        $btn = New-Object System.Windows.Controls.Button
        $btn.Style = $script:win.FindResource('Primary'); $btn.Tag = $msg
        $bsp = New-Object System.Windows.Controls.StackPanel; $bsp.Orientation = 'Horizontal'
        $gi = Glyph 'E768' 13 '#FFFFFF'; $gi.Margin = '0,0,8,0'; [void]$bsp.Children.Add($gi)
        $bt = New-Object System.Windows.Controls.TextBlock; [void]$bsp.Children.Add($bt)
        $btn.Content = $bsp
        $btn.Add_Click({ param($s, $ev) Start-AiRun $s.Tag })
        $btn.HorizontalAlignment = 'Left'; [void]$ft.Children.Add($btn)
        $hint = AiTB (L 'Chạy lần lượt từ trên xuống, chạy ngầm và báo khi xong.') 11 '#94A3B8'; $hint.Margin = '2,6,0,0'
        [void]$ft.Children.Add($hint)
        [void]$r.Body.Children.Add($ft)
        $msg.RunBtn = $btn; $msg.RunTxt = $bt
        Update-AiRunBtn $msg
    }
    Scroll-AiEnd
    Set-AiUnread
    $msg
}

# ============================== GỬI YÊU CẦU ==============================
function Trim-AiHistory {
    while ($script:aiHistory.Count -gt 16) { $script:aiHistory.RemoveAt(0) }
    while ($script:aiHistory.Count -and $script:aiHistory[0].role -ne 'user') { $script:aiHistory.RemoveAt(0) }
}
# $content: gửi cho AI; $show: hiện trong khung chat ($null = không hiện bong bóng người dùng)
function Send-AiTurn([string]$content, $show, [string]$offlineText = '') {
    if ($script:aiBusy) { return }
    if ($null -ne $show) { Add-AiUser $show }
    $typing = Add-AiTyping
    Set-AiBusy $true
    if (Test-AiOnline) {
        [void]$script:aiHistory.Add(@{ role = 'user'; content = $content })
        Trim-AiHistory
        Send-AiRequest @($script:aiHistory) {
            param($res, $d)
            Remove-AiTyping $d.Typing
            Set-AiBusy $false
            if ($res.Ok) {
                [void]$script:aiHistory.Add(@{ role = 'assistant'; content = "$($res.Text)" })
                [void](Show-AiPlan (ConvertFrom-AiReply $res.Text))
            } else {
                if ($script:aiHistory.Count) { $script:aiHistory.RemoveAt($script:aiHistory.Count - 1) }
                $err = "$($res.Text)"; if ($err.Length -gt 220) { $err = $err.Substring(0, 220) + '...' }
                if ($d.Offline) {
                    $plan = Get-AiOfflinePlan $d.Offline
                    $plan.Note = (L 'Không kết nối được AI online nên đã dùng bộ hiểu lệnh offline.') + " ($err)"
                } else { $plan = @{ Reply = ((L 'Không kết nối được AI online: {0}') -f $err); Actions = @(); Note = '' } }
                [void](Show-AiPlan $plan)
            }
        } @{ Typing = $typing; Offline = $offlineText }
    } else {
        # Offline: trả lời sau một nhịp ngắn cho tự nhiên
        $tm = New-Object System.Windows.Threading.DispatcherTimer
        $tm.Interval = [TimeSpan]::FromMilliseconds(450)
        $tm.Tag = @{ Typing = $typing; Text = $offlineText }
        $tm.Add_Tick({
            param($s, $ev)
            $s.Stop()
            Remove-AiTyping $s.Tag.Typing
            Set-AiBusy $false
            if ($s.Tag.Text) { [void](Show-AiPlan (Get-AiOfflinePlan $s.Tag.Text)) }
        })
        $tm.Start()
    }
}
function Ask-Ai([string]$text) {
    $text = "$text".Trim()
    if (-not $text -or $script:aiBusy) { return }
    if ($script:ui.AiInput) { $script:ui.AiInput.Text = '' }
    Send-AiTurn $text $text $text
}
# Mở trang Trợ lý AI và hỏi ngay (dùng từ ô tìm kiếm)
function Open-AiChat([string]$text = '') {
    Show-AiPanel
    if ($text) {
        $script:aiPending = $text
        $script:win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action] { $t = $script:aiPending; $script:aiPending = $null; Ask-Ai $t }) | Out-Null
    }
}

# ============================== THỰC HIỆN ==============================
function Copy-AiItem($it, [string]$val) {
    $n = $it.Clone(); $n.R = $it.R.Clone()
    if ($it.R.Ask) { $n.R.Ask = $it.R.Ask.Clone(); if ($val) { $n.R.Ask.Def = $val } }
    $n
}
function Start-AiRun($msg) {
    $sel = @($msg.Actions | Where-Object { $_.Check.IsChecked -and -not $_.Done })
    if (-not $sel.Count) { return }
    # Ô nhập bắt buộc
    foreach ($a in $sel) {
        $ask = if ($a.Entry.Kind -eq 'tool') { $a.Entry.It.R.Ask } else { $null }
        if ($ask -and -not $ask.Empty -and $a.Input -and -not $a.Input.Text.Trim()) {
            $a.Input.BorderBrush = Brush '#DC2626'; [void]$a.Input.Focus()
            Say ((L 'Hãy nhập "{0}" cho: {1}') -f (L $ask.Label), $a.Title) 'warn'
            return
        }
    }
    # Một hộp xác nhận chung cho các việc có cảnh báo
    $warn = @($sel | Where-Object { $_.Entry.W })
    if ($warn.Count) {
        $lines = ($sel | ForEach-Object { '  • ' + $_.Title + $(if ($_.Entry.W) { "`r`n      " + [char]0x26A0 + ' ' + (L $_.Entry.W) } else { '' }) }) -join "`r`n"
        $txt = ((L 'Sẽ chạy lần lượt {0} việc:') -f $sel.Count) + "`r`n$lines`r`n`r`n" + (L 'Có việc kèm cảnh báo ở trên. Bạn đã đọc kỹ và muốn chạy?')
        if (-not (Show-Msg $txt 'warn' (L 'Xác nhận') -YesNo -YesText (L 'Vẫn chạy'))) { return }
    }
    # Gộp các phần mềm cần cài thành 1 lượt cài
    # Lưu ý: KHÔNG đặt tên biến trùng biến của main.ps1 ($q, $ps, $root...): PowerShell tra biến theo chuỗi hàm đang gọi
    $runQ = New-Object System.Collections.ArrayList
    $ins = @($sel | Where-Object { $_.Entry.Kind -eq 'install' })
    foreach ($a in $sel) {
        $a.Done = $true; $a.Check.IsEnabled = $false; $a.Res = 'wait'
        if ($a.Input) { $a.Input.IsReadOnly = $true }
        if ($a.Entry.Kind -eq 'install') { if ($a -eq $ins[0]) { $a.Group = $ins; [void]$runQ.Add($a) } }
        else { [void]$runQ.Add($a) }
        Update-AiStatus $a
    }
    Update-AiRunBtn $msg
    [void]$script:aiRuns.Add(@{ Msg = $msg; Q = $runQ; Cur = $null; All = $sel })
    Step-AiRuns
    $script:aiTimer.Start()
}
function Start-AiAction($a) {
    $e = $a.Entry
    $val = if ($a.Input) { $a.Input.Text.Trim() } else { "$($a.Arg)" }
    # Giá trị do AI tự điền (người dùng không sửa) đi vào dòng lệnh: bỏ ký tự điều khiển của cmd
    if ($val -and $val -eq "$($a.Arg)".Trim()) { $val = $val -replace '[&<>\^%"\r\n]', '' }
    try {
        switch ($e.Kind) {
            'tool' {
                $r = $e.It.R
                $it = if ($r.Ask) { Copy-AiItem $e.It $val } else { $e.It }
                $out = @(Invoke-Tool $it $e.C $(if ($r.Ask) { $val } else { $null }) -NoConfirm)
                $j = $out | Where-Object { $_ -is [hashtable] -and $_.ContainsKey('Log') } | Select-Object -Last 1
                if (@('kit', 'bat', 'ps', 'deb', 'debcfg') -contains $r.Type) {
                    if ($j) { $a.Job = $j; $a.Res = 'job'; [void]$script:aiWatch.Add($a) } else { $a.Res = 'cancel' }
                } else { $a.Res = 'opened' }
            }
            'install' {
                $grp = if ($a.Group) { @($a.Group) } else { @($a) }
                $j = Start-InstallQueue @($grp | ForEach-Object { $_.Entry.App })
                foreach ($m in $grp) { if ($j) { $m.Job = $j; $m.Res = 'job'; [void]$script:aiWatch.Add($m) } else { $m.Res = 'dup' } }
            }
            'upgrade' { $j = Start-UpgradeAll; if ($j) { $a.Job = $j; $a.Res = 'job'; [void]$script:aiWatch.Add($a) } else { $a.Res = 'dup' } }
            'nav' { Select-Nav $e.Page; $a.Res = 'opened' }
            'uninst' { Show-Uninstall $val; $a.Res = 'opened' }
        }
    } catch { $a.Res = 'err'; $a.Err = $_.Exception.Message }
}
function Update-AiStatus($a) {
    if (-not $a.Status) { return }
    $t = ''; $c = '#64748B'
    if ($a.Res -eq 'job' -and $a.Job) {
        $j = $a.Job
        switch ($j.State) {
            'run' { $t = (L 'Đang chạy') + '  ' + ('{0:mm\:ss}' -f ((Get-Date) - $j.Start)); $c = '#4F46E5' }
            'ok' { $t = [string][char]0x2713 + ' ' + (L 'Hoàn tất'); $c = '#16A34A' }
            'stop' { $t = L 'Đã dừng'; $c = '#64748B' }
            default { $t = [string][char]0x26A0 + ' ' + ((L 'Xong (mã {0})') -f $j.Code); $c = '#D97706' }
        }
        $a.View.Visibility = 'Visible'
    } else {
        switch ($a.Res) {
            'wait' { $t = L 'Chờ lượt'; $c = '#94A3B8' }
            'cancel' { $t = L 'Đã hủy'; $c = '#94A3B8' }
            'opened' { $t = [string][char]0x2713 + ' ' + (L 'Đã mở'); $c = '#16A34A' }
            'dup' { $t = L 'Đang chạy ở tác vụ khác'; $c = '#D97706' }
            'err' { $t = L 'Lỗi'; $c = '#DC2626'; $a.Status.ToolTip = $a.Err }
        }
    }
    $a.Status.Text = $t; $a.Status.Foreground = Brush $c
    $a.Status.Parent.Visibility = if ($t) { 'Visible' } else { 'Collapsed' }
}
function Step-AiRuns {
    # Hộp thoại (xác nhận, chọn file...) mở trong lúc chạy vẫn cho đồng hồ chạy: chặn gọi lồng nhau
    if ($script:aiStepping) { return }
    $script:aiStepping = $true
    try { Step-AiRunsCore } finally { $script:aiStepping = $false }
}
function Step-AiRunsCore {
    foreach ($run in @($script:aiRuns)) {
        while ($true) {
            $cur = $run.Cur
            if ($cur -and $cur.Res -eq 'job' -and $cur.Job -and $cur.Job.State -eq 'run') { break }
            if ($run.Q.Count -eq 0) { [void]$script:aiRuns.Remove($run); Complete-AiRun $run; break }
            $a = $run.Q[0]; $run.Q.RemoveAt(0); $run.Cur = $a
            Start-AiAction $a
            if ($a.Group) { foreach ($m in $a.Group) { Update-AiStatus $m } } else { Update-AiStatus $a }
        }
    }
}
function Complete-AiRun($run) {
    $all = @($run.All)
    $jobs = @{}; foreach ($a in $all) { if ($a.Job) { $jobs[$a.Job.Id] = $a.Job } }
    $ok = @($jobs.Values | Where-Object { $_.State -eq 'ok' }).Count
    $warn = @($jobs.Values | Where-Object { $_.State -eq 'warn' }).Count
    $stop = @($jobs.Values | Where-Object { $_.State -eq 'stop' }).Count
    $opened = @($all | Where-Object { $_.Res -eq 'opened' }).Count
    $skip = @($all | Where-Object { @('cancel', 'dup', 'err') -contains $_.Res }).Count
    $parts = New-Object System.Collections.ArrayList
    if ($ok) { [void]$parts.Add(((L '{0} hoàn tất') -f $ok)) }
    if ($warn) { [void]$parts.Add(((L '{0} có cảnh báo') -f $warn)) }
    if ($stop) { [void]$parts.Add(((L '{0} đã dừng') -f $stop)) }
    if ($opened) { [void]$parts.Add(((L '{0} đã mở') -f $opened)) }
    if ($skip) { [void]$parts.Add(((L '{0} không chạy') -f $skip)) }
    $txt = (L 'Xong rồi: {0}.') -f ($parts -join ', ')
    if ($jobs.Count) { $txt += ' ' + (L 'Bấm "Xem kết quả" ở từng mục để xem chi tiết.') }
    $r = New-AiBotRow
    [void]$r.Body.Children.Add((AiTB $txt 13.5 '#0F172A'))
    if ($jobs.Count -and (Test-AiOnline)) {
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $script:win.FindResource('Ghost'); $b.Margin = '0,10,0,0'; $b.HorizontalAlignment = 'Left'
        $bsp = New-Object System.Windows.Controls.StackPanel; $bsp.Orientation = 'Horizontal'
        $gi = Glyph 'E99A' 13 '#4F46E5'; $gi.Margin = '0,0,8,0'; [void]$bsp.Children.Add($gi)
        [void]$bsp.Children.Add((AiTB (L 'Nhờ AI đọc và giải thích kết quả') 13 '#334155'))
        $b.Content = $bsp; $b.Tag = @{ Run = $run; Btn = $b }
        $b.Add_Click({ param($s, $ev) $s.IsEnabled = $false; Request-AiExplain $s.Tag.Run })
        [void]$r.Body.Children.Add($b)
    }
    Scroll-AiEnd
    Set-AiUnread
}
function Request-AiExplain($run) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('[KẾT QUẢ CÁC TÁC VỤ] Hãy đọc và giải thích ngắn gọn cho người dùng: việc nào ổn, phát hiện vấn đề gì, nên làm gì tiếp.')
    $seen = @{}
    foreach ($a in @($run.All)) {
        $j = $a.Job
        if (-not $j -or $seen[$j.Id]) { continue }
        $seen[$j.Id] = 1
        [void]$sb.AppendLine("### $($j.Title) | trạng thái: $($j.State) | mã thoát: $($j.Code)")
        if ($aiNoShare -contains $a.Entry.Id) { [void]$sb.AppendLine('(Không gửi nội dung vì có thông tin nhạy cảm.)'); continue }
        $log = Read-LogText $j.Log
        if ($log.Length -gt 3000) { $log = '...' + $log.Substring($log.Length - 3000) }
        [void]$sb.AppendLine((Protect-AiLog $log))
    }
    Send-AiTurn $sb.ToString() $null ''
}

# Đồng hồ chung: nhận phản hồi API, chạy lần lượt, cập nhật trạng thái
$script:aiTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:aiTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:aiTimer.Add_Tick({
    try { Poll-AiRequests } catch { }
    try { Step-AiRuns } catch { }
    foreach ($a in @($script:aiWatch)) { Update-AiStatus $a; if (-not $a.Job -or $a.Job.State -ne 'run') { [void]$script:aiWatch.Remove($a) } }
    if (-not $script:aiReqs.Count -and -not $script:aiRuns.Count -and -not $script:aiWatch.Count) { $script:aiTimer.Stop() }
})

# ============================== KHUNG CHAT Ở GÓC (gọi trong $buildUi) ==============================
$script:aiWide = $false
function Update-AiPanelSize {
    $ui = $script:ui
    if (-not $ui -or -not $ui.AiPanel -or -not $script:win) { return }
    $h = $script:win.ActualHeight; $w = $script:win.ActualWidth
    if ($h -le 0) { return }
    $ui.AiPanel.Height = [Math]::Max(320, [Math]::Min(680, $h - 150))
    $ui.AiPanel.Width = if ($script:aiWide) { [Math]::Max(430, [Math]::Min(780, $w - 140)) } else { [Math]::Min(430, [Math]::Max(320, $w - 60)) }
}
function Show-AiPanel {
    $ui = $script:ui
    if ($ui.AiPanel.Visibility -ne 'Visible') {
        Update-AiPanelSize
        $ui.AiPanel.Visibility = 'Visible'
        # Bật lên từ góc nút robot
        $d = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(190))
        $ez = New-Object System.Windows.Media.Animation.CubicEase; $ez.EasingMode = 'EaseOut'
        foreach ($p in [System.Windows.Media.ScaleTransform]::ScaleXProperty, [System.Windows.Media.ScaleTransform]::ScaleYProperty) {
            $an = New-Object System.Windows.Media.Animation.DoubleAnimation(0.6, 1, $d); $an.EasingFunction = $ez
            [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($an, 30)
            $ui.AiPanel.RenderTransform.BeginAnimation($p, $an)
        }
        $ui.AiPanel.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, $d)))
    }
    $ui.AiDot.Visibility = 'Collapsed'
    $ui.AiMode.Text = Get-AiModeText
    $script:win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Input, [Action] { [void]$script:ui.AiInput.Focus() }) | Out-Null
    Scroll-AiEnd
}
function Hide-AiPanel { $script:ui.AiPanel.Visibility = 'Collapsed' }
function Switch-AiPanel { if ($script:ui.AiPanel.Visibility -eq 'Visible') { Hide-AiPanel } else { Show-AiPanel } }
# Vòng sóng quanh nút robot: chỉ lan vài lần (lúc mở app, khi có tin mới) rồi dừng hẳn, không chạy nền
function Start-AiPulse([int]$times = 2) {
    $ui = $script:ui
    if (-not $ui -or -not $ui.AiPulse) { return }
    $pd = New-Object System.Windows.Duration([TimeSpan]::FromSeconds(1.6))
    $rb = New-Object System.Windows.Media.Animation.RepeatBehavior($times)
    foreach ($p in [System.Windows.Media.ScaleTransform]::ScaleXProperty, [System.Windows.Media.ScaleTransform]::ScaleYProperty) {
        $an = New-Object System.Windows.Media.Animation.DoubleAnimation(1, 1.45, $pd); $an.RepeatBehavior = $rb
        [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($an, 30)
        $ui.AiPulse.RenderTransform.BeginAnimation($p, $an)
    }
    $op = New-Object System.Windows.Media.Animation.DoubleAnimation(0.9, 0, $pd); $op.RepeatBehavior = $rb
    [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($op, 30)
    $ui.AiPulse.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $op)
}
# Có trả lời mới khi khung chat đang đóng: chấm đỏ trên nút robot
function Set-AiUnread { if ($script:ui.AiPanel.Visibility -ne 'Visible') { $script:ui.AiDot.Visibility = 'Visible'; Start-AiPulse 2 } }

function Init-AiPage {
    $ui = $script:ui
    $script:aiCat = $null; $script:aiCatText = $null   # tên hiển thị theo ngôn ngữ đang chọn
    $script:aiHistory.Clear()
    $ui.AiList.Children.Clear()
    Add-AiWelcome
    $ui.AiMode.Text = Get-AiModeText
    if ($script:aiImg) { $ui.AiFabImg.Source = $script:aiImg; $ui.AiHeadImg.Source = $script:aiImg }
    $ui.AiPulse.Opacity = 0
    Start-AiPulse 2
    $ui.AiFab.Add_Click({ Switch-AiPanel })
    $ui.AiClose.Add_Click({ Hide-AiPanel })
    $ui.AiExpand.Add_Click({ $script:aiWide = -not $script:aiWide; $script:ui.AiExpand.Content = [string][char]$(if ($script:aiWide) { 0xE73F } else { 0xE740 }); Update-AiPanelSize; Scroll-AiEnd })
    $ui.AiInput.Add_TextChanged({ $script:ui.AiHint.Visibility = if ($script:ui.AiInput.Text) { 'Collapsed' } else { 'Visible' } })
    $ui.AiInput.Add_PreviewKeyDown({
        param($s, $ev)
        if ($ev.Key -eq 'Return') {
            if ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) {
                $i = $s.CaretIndex; $s.Text = $s.Text.Insert($i, "`r`n"); $s.CaretIndex = $i + 2
            } else { Ask-Ai $s.Text }
            $ev.Handled = $true
        }
    })
    $ui.AiSend.Add_Click({ Ask-Ai $script:ui.AiInput.Text })
    $ui.AiClear.Add_Click({
        $script:aiHistory.Clear(); $script:ui.AiList.Children.Clear(); Add-AiWelcome
        $script:ui.AiMode.Text = Get-AiModeText; [void]$script:ui.AiInput.Focus()
    })
    if ($script:aiWasOpen) { $ui.AiPanel.Visibility = 'Visible' }
    Set-AiBusy $false
}

# ============================== QUẢN TRỊ: CẤU HÌNH AI ==============================
function Fill-AiSettings {
    $ui = $script:ui
    $c = Get-AiConfig
    $script:aiFormFill = $true
    $ui.AiProv.Items.Clear()
    foreach ($k in $aiProviders.Keys) {
        $it = New-Object System.Windows.Controls.ComboBoxItem; $it.Content = L $aiProviders[$k].N; $it.Tag = $k
        [void]$ui.AiProv.Items.Add($it)
        if ($k -eq $c.Provider) { $ui.AiProv.SelectedItem = $it }
    }
    $ui.AiEndpoint.Text = $c.Endpoint; $ui.AiModel.Text = $c.Model; $ui.AiKey.Password = ''
    $script:aiKeySaved = [bool]$c.Key; $script:aiKeyProv = $c.Provider
    $script:aiFormFill = $false
    Update-AiForm
    $ui.AiCfgMsg.Text = ''
}
function Update-AiForm {
    $ui = $script:ui
    $k = $ui.AiProv.SelectedItem.Tag
    $online = ($k -ne 'offline')
    foreach ($x in $ui.AiEndpoint, $ui.AiModel, $ui.AiKey, $ui.AiTestCfg) { $x.IsEnabled = $online }
    $ui.AiCfgHint.Text = switch ($k) {
        'anthropic' { L 'Lấy API key tại console.anthropic.com. Model gợi ý: claude-haiku-5-5 (nhanh, rẻ) hoặc claude-sonnet-5-5.' }
        'openai' { L 'Dùng được cho OpenAI và mọi API tương thích OpenAI (Gemini, OpenRouter, Azure AI Foundry...). Nhập địa chỉ gốc API (…/v1) và tên model.' }
        'ollama' { L 'Máy chủ AI nội bộ: dữ liệu không ra khỏi mạng công ty. Ollama: http://IP-may-chu:11434/v1, LM Studio: http://IP:1234/v1. API key để trống.' }
        default { L 'Không cần Internet. Hiểu các yêu cầu thường gặp bằng từ khóa tiếng Việt/Anh và luôn để người dùng duyệt trước khi chạy.' }
    }
    if ($online) { $ui.AiCfgHint.Text += ' ' + $(if ($script:aiKeySaved -and $script:aiKeyProv -eq $k) { L 'Đã lưu API key (để trống ô API key nếu giữ nguyên).' } else { '' }) }
}
function Read-AiForm {
    $ui = $script:ui
    $k = "$($ui.AiProv.SelectedItem.Tag)"
    $key = $ui.AiKey.Password
    # Giữ key đã lưu chỉ khi không đổi nhà cung cấp (không gửi key của hãng này sang hãng khác)
    if (-not $key -and $script:aiKeySaved -and $script:aiKeyProv -eq $k) { $old = Get-AiConfig; $key = $old.Key }
    [PSCustomObject]@{ Provider = $k; Endpoint = $ui.AiEndpoint.Text.Trim(); Model = $ui.AiModel.Text.Trim(); Key = $key }
}
function Init-AiAdmin {
    $ui = $script:ui
    $ui.AiProv.Add_SelectionChanged({
        if ($script:aiFormFill -or -not $script:ui.AiProv.SelectedItem) { return }
        $p = $aiProviders["$($script:ui.AiProv.SelectedItem.Tag)"]
        $defs = @($aiProviders.Values | ForEach-Object { $_.E }) + @('')
        $mods = @($aiProviders.Values | ForEach-Object { $_.M }) + @('')
        if ($defs -contains $script:ui.AiEndpoint.Text.Trim()) { $script:ui.AiEndpoint.Text = $p.E }
        if ($mods -contains $script:ui.AiModel.Text.Trim()) { $script:ui.AiModel.Text = $p.M }
        Update-AiForm
    })
    $ui.AiSaveCfg.Add_Click({
        $c = Read-AiForm
        if ($c.Provider -ne 'offline' -and (-not $c.Endpoint -or -not $c.Model)) { $script:ui.AiCfgMsg.Foreground = Brush '#DC2626'; $script:ui.AiCfgMsg.Text = L 'Hãy nhập địa chỉ API và model.'; return }
        if ($c.Provider -eq 'anthropic' -and -not $c.Key) { $script:ui.AiCfgMsg.Foreground = Brush '#DC2626'; $script:ui.AiCfgMsg.Text = L 'Claude cần API key.'; return }
        try {
            Save-AiConfig $c
            $script:aiKeySaved = [bool]$c.Key; $script:aiKeyProv = $c.Provider; $script:ui.AiKey.Password = ''
            $script:ui.AiCfgMsg.Foreground = Brush '#059669'; $script:ui.AiCfgMsg.Text = (L 'Đã lưu cấu hình AI ({0}).') -f (Get-Date -Format 'HH:mm:ss')
            $script:ui.AiMode.Text = Get-AiModeText
            Update-AiForm
            Show-Toast (L 'Đã lưu cấu hình Trợ lý AI') (Get-AiModeText) 'ok' @() 4
        } catch { $script:ui.AiCfgMsg.Foreground = Brush '#DC2626'; $script:ui.AiCfgMsg.Text = $_.Exception.Message }
    })
    $ui.AiTestCfg.Add_Click({
        $c = Read-AiForm
        if (-not (Test-AiOnline $c)) { $script:ui.AiCfgMsg.Foreground = Brush '#DC2626'; $script:ui.AiCfgMsg.Text = L 'Thiếu địa chỉ API, model hoặc API key.'; return }
        $script:ui.AiTestCfg.IsEnabled = $false
        $script:ui.AiCfgMsg.Foreground = Brush '#64748B'; $script:ui.AiCfgMsg.Text = L 'Đang kiểm tra kết nối...'
        $t0 = Get-Date
        Send-AiRequest @(@{ role = 'user'; content = 'ping' }) {
            param($res, $d)
            $script:ui.AiTestCfg.IsEnabled = $true
            $ms = [int]((Get-Date) - $d).TotalMilliseconds
            $ans = ("$($res.Text)".Trim() -replace '\s+', ' '); if ($ans.Length -gt 80) { $ans = $ans.Substring(0, 80) + '...' }
            if ($res.Ok) { $script:ui.AiCfgMsg.Foreground = Brush '#059669'; $script:ui.AiCfgMsg.Text = (L 'Kết nối tốt ({0} ms). AI trả lời: {1}') -f $ms, $ans }
            else { $script:ui.AiCfgMsg.Foreground = Brush '#DC2626'; $script:ui.AiCfgMsg.Text = (L 'Không kết nối được: {0}') -f $res.Text }
        } $t0 $c 'Reply with exactly: OK' 20
    })
}
