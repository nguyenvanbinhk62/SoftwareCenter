param([string]$Action, [string]$Arg = '', [string]$Out = '')
# =====================================================================
#  SC Macro Guard - bộ quét/làm sạch macro Office của Software Center
#  SCAN    -Arg "thư mục1|thư mục2|*ALL*"   -Out result.json
#  CLEAN   -Arg danh_sách.json (Files, Mode=replace|copy|quarantine) -Out result.json
#  RESTORE -Arg danh_sách.json (các dòng trong manifest)
#  GUARD   (Scheduled Task chạy mỗi 5 phút, quyền SYSTEM)
#  GUARD_ON / GUARD_OFF / REPORT -Arg result.json
#  Không cần Office để làm sạch file định dạng mới (xlsm/docm/pptm...): gỡ thẳng vbaProject.bin.
# =====================================================================
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$dataRoot = Join-Path $env:ProgramData 'SoftwareCenter'
$qRoot = Join-Path $dataRoot 'Quarantine'
$manifest = Join-Path $qRoot 'manifest.csv'
$guardDir = Join-Path $dataRoot 'MacroGuard'
$OUTDIR = if ($env:OUTDIR) { $env:OUTDIR } else { Join-Path ([Environment]::GetFolderPath('Desktop')) 'SoftwareCenter' }
$latin1 = [Text.Encoding]::GetEncoding(28591)

function Log($t) { Write-Host $t }
function Save-Json($obj, $path) { if ($path) { [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false)) } }

$ooxmlExt = '.xlsm', '.xltm', '.xlam', '.docm', '.dotm', '.pptm', '.potm', '.ppsm', '.ppam', '.xlsx', '.xltx', '.docx', '.dotx', '.pptx', '.ppsx', '.potx'
$binExt = '.xlsb'
$oleExt = '.xls', '.xlt', '.xla', '.doc', '.dot', '.ppt', '.pps', '.pot'
$allExt = $ooxmlExt + $binExt + $oleExt

# ---------------- Giải nén mã nguồn VBA (MS-OVBA 2.4.1) ----------------
function Expand-VbaContainer([byte[]]$d, [int]$start) {
    $out = New-Object System.Collections.Generic.List[byte]
    $len = $d.Length; $pos = $start + 1
    while ($pos + 2 -le $len -and $out.Count -lt 2000000) {
        $hdr = [int]$d[$pos] -bor ([int]$d[$pos + 1] -shl 8)
        if ((($hdr -shr 12) -band 7) -ne 3) { break }
        $chunkEnd = [Math]::Min($len, $pos + ($hdr -band 0x0FFF) + 3)
        $compressed = ($hdr -shr 15) -band 1
        $pos += 2
        $cs = $out.Count
        if (-not $compressed) { for ($i = 0; $i -lt 4096 -and $pos -lt $len; $i++) { $out.Add($d[$pos]); $pos++ }; continue }
        while ($pos -lt $chunkEnd) {
            $fb = $d[$pos]; $pos++
            for ($bit = 0; $bit -lt 8 -and $pos -lt $chunkEnd; $bit++) {
                if ((($fb -shr $bit) -band 1) -eq 0) { $out.Add($d[$pos]); $pos++; continue }
                if ($pos + 1 -ge $chunkEnd) { $pos = $chunkEnd; break }
                $tok = [int]$d[$pos] -bor ([int]$d[$pos + 1] -shl 8); $pos += 2
                $dl = $out.Count - $cs
                $bc = 4; while ((1 -shl $bc) -lt $dl -and $bc -lt 12) { $bc++ }
                $lm = 0xFFFF -shr $bc
                $off = ($tok -shr (16 - $bc)) + 1
                $l = ($tok -band $lm) + 3
                $src = $out.Count - $off
                if ($src -lt $cs) { return $latin1.GetString($out.ToArray()) }
                for ($k = 0; $k -lt $l; $k++) { $out.Add($out[$src + $k]) }
            }
        }
    }
    $latin1.GetString($out.ToArray())
}
# Tìm và giải nén mọi module VBA trong dữ liệu thô (vbaProject.bin hoặc file .xls/.doc)
function Get-VbaSource([byte[]]$d) {
    $s = $latin1.GetString($d)
    $src = New-Object System.Text.StringBuilder
    $i = 0; $n = 0
    while (($i = $s.IndexOf('Attribut', $i, [StringComparison]::Ordinal)) -ge 0 -and $n -lt 200) {
        $st = $i - 4
        if ($st -ge 0 -and $d[$st] -eq 1 -and $d[$i - 1] -eq 0) {
            $code = Expand-VbaContainer $d $st
            if ($code -match 'Attribute\s+VB_') { [void]$src.AppendLine($code); $n++ }
        }
        $i += 8
    }
    $src.ToString()
}

# ---------------- Luật chấm điểm ----------------
$rules = @(
    @{ P = '\bShell\s*\(|WScript\.Shell|Shell\.Application|ShellExecute'; S = 30; R = 'Chạy lệnh/chương trình ngoài (Shell)' }
    @{ P = 'URLDownloadToFile|MSXML2\.(Server)?XMLHTTP|WinHttp\.WinHttpRequest|InternetExplorer\.Application|Net\.WebClient'; S = 35; R = 'Tải file từ Internet' }
    @{ P = 'powershell|cmd(\.exe)?\s*/c|mshta|rundll32|regsvr32|certutil|bitsadmin|wmic|schtasks'; S = 30; R = 'Gọi công cụ hệ thống (PowerShell, cmd, mshta...)' }
    @{ P = 'ADODB\.Stream|SaveToFile'; S = 20; R = 'Ghi file nhị phân ra đĩa' }
    @{ P = 'Declare\s+(PtrSafe\s+)?Function|VirtualAlloc|CreateThread|RtlMoveMemory|kernel32|CallWindowProc'; S = 25; R = 'Gọi API Windows trực tiếp' }
    @{ P = 'VBProject|VBComponents|CodeModule|InsertLines|AddFromString|AddFromFile|OrganizerCopy'; S = 30; R = 'Tự sửa/chép mã VBA (lây lan)' }
    @{ P = 'XLSTART|StartupPath|Normal\.dotm|NormalTemplate|AltStartup'; S = 25; R = 'Ghi vào thư mục tự chạy của Office (lây lan)' }
    @{ P = 'AccessVBOM|Security\\|VBAWarnings|DisableAllMacros'; S = 25; R = 'Can thiệp cài đặt bảo mật macro' }
    @{ P = 'Auto_?Open|Workbook_Open|Document_Open|AutoExec|Auto_?Close|Workbook_BeforeClose|Document_Close|Workbook_Activate|Document_New|App_WorkbookOpen'; S = 12; R = 'Tự chạy khi mở/đóng file' }
    @{ P = 'ExecuteExcel4Macro|CallByName|MacScript|Application\.Run\s'; S = 20; R = 'Thực thi mã gián tiếp' }
    @{ P = 'StrReverse|FromBase64|Base64|Chr[BW]?\$?\(\s*\d+\s*\)\s*&\s*Chr'; S = 12; R = 'Che giấu mã (obfuscation)' }
    @{ P = '\bKill\s|FileCopy|\.SaveCopyAs|\.CopyFile|Open\s+.+\s+For\s+(Output|Binary|Append)'; S = 10; R = 'Xóa/chép/ghi file' }
    @{ P = 'Environ\s*\(|GetObject\s*\(\s*"winmgmts'; S = 8; R = 'Đọc thông tin hệ thống' }
    @{ P = 'Application\.EnableEvents\s*=\s*False|Application\.DisplayAlerts\s*=\s*False|ScreenUpdating\s*=\s*False'; S = 3; R = 'Ẩn cảnh báo/thao tác' }
)
function Get-Level($score) { if ($score -ge 50) { 'Cao' } elseif ($score -ge 20) { 'Trung bình' } elseif ($score -gt 0) { 'Thấp' } else { 'Sạch' } }
function Get-Sha256($path) { try { (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash } catch { '' } }

function Test-OfficeFile([IO.FileInfo]$f) {
    $ext = $f.Extension.ToLower()
    $res = [ordered]@{ Path = $f.FullName; Name = $f.Name; Folder = $f.DirectoryName; Ext = $ext; Size = $f.Length; Modified = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); HasMacro = $false; Score = 0; Level = 'Sạch'; Reasons = ''; Status = ''; Sha256 = '' }
    $reasons = New-Object System.Collections.ArrayList
    $score = 0
    $vba = $null; $raw = $null
    try {
        if ($ooxmlExt -contains $ext -or $ext -eq $binExt) {
            $z = [IO.Compression.ZipFile]::OpenRead($f.FullName)
            try {
                foreach ($e in $z.Entries) {
                    $n = $e.FullName
                    if ($e.Name -ieq 'vbaProject.bin') {
                        $res.HasMacro = $true
                        $ms = New-Object IO.MemoryStream; $st = $e.Open(); $st.CopyTo($ms); $st.Dispose()
                        $raw = $ms.ToArray(); $ms.Dispose()
                    } elseif ($n -like 'xl/macrosheets/*') {
                        if (-not ($reasons -contains 'Macro Excel 4.0 (XLM)')) { $res.HasMacro = $true; $score += 30; [void]$reasons.Add('Macro Excel 4.0 (XLM)') }
                    } elseif ($n -like '*/embeddings/oleObject*.bin' -and $e.Length -lt 20MB) {
                        $ms = New-Object IO.MemoryStream; $st = $e.Open(); $st.CopyTo($ms); $st.Dispose()
                        $t = $latin1.GetString($ms.ToArray()); $ms.Dispose()
                        if ($t -match '(?i)\.(exe|scr|bat|cmd|ps1|vbs|js|hta|lnk)\b') { $score += 35; [void]$reasons.Add('Đối tượng OLE nhúng chứa file thực thi/script') }
                        elseif ($t.Contains('Package')) { $score += 10; [void]$reasons.Add('Đối tượng OLE nhúng (Package)') }
                    } elseif ($n -like '*/activeX/*.xml') {
                        if (-not ($reasons -contains 'Có điều khiển ActiveX')) { $score += 5; [void]$reasons.Add('Có điều khiển ActiveX') }
                    } elseif ($n -match '^(word/document\.xml|word/_rels/settings\.xml\.rels|xl/externalLinks/_rels/.*\.rels)$' -and $e.Length -lt 30MB) {
                        $sr = New-Object IO.StreamReader($e.Open()); $t = $sr.ReadToEnd(); $sr.Dispose()
                        if ($t -match '(?i)DDEAUTO|\bDDE\b') { $score += 35; [void]$reasons.Add('Trường DDE (chạy lệnh khi mở)') }
                        if ($n -like '*settings.xml.rels' -and $t -match '(?i)attachedTemplate"[^>]+Target="https?://') { $score += 35; [void]$reasons.Add('Tải template từ Internet (template injection)') }
                    }
                }
            } finally { $z.Dispose() }
        } elseif ($oleExt -contains $ext) {
            if ($f.Length -le 60MB) {
                $raw0 = [IO.File]::ReadAllBytes($f.FullName)
                $u = [Text.Encoding]::Unicode.GetString($raw0)
                if ($u.Contains('_VBA_PROJECT') -or $u.Contains('Macros')) { $res.HasMacro = $true; $raw = $raw0 }
                $l = $latin1.GetString($raw0)
                if ($l -match '(?i)DDEAUTO') { $score += 35; [void]$reasons.Add('Trường DDE (chạy lệnh khi mở)') }
            }
        }
    } catch { $res.Status = "Không đọc được: $($_.Exception.Message)"; return [PSCustomObject]$res }

    if ($raw) {
        $vba = Get-VbaSource $raw
        $text = $vba + "`n" + $latin1.GetString($raw)   # bảng định danh trong p-code cũng chứa tên hàm/đối tượng
        $hit = $false
        foreach ($r in $rules) { if ($text -match "(?i)$($r.P)") { $score += $r.S; [void]$reasons.Add($r.R); $hit = $true } }
        if (-not $hit) { $score += 5; [void]$reasons.Add('Có macro VBA (không thấy hành vi nguy hiểm)') }
        $res.HasMacro = $true
    }
    $res.Score = [Math]::Min(100, $score)
    $res.Level = Get-Level $res.Score
    $res.Reasons = ($reasons | Select-Object -Unique) -join '; '
    if ($res.Score -ge 20) { $res.Sha256 = Get-Sha256 $f.FullName }
    [PSCustomObject]$res
}

function Get-TargetFiles([string[]]$roots, [switch]$NoSkip) {
    $skip = if ($NoSkip) { '^$' } else { '\\(Windows|Program Files|Program Files \(x86\)|ProgramData\\Microsoft|\$Recycle\.Bin|System Volume Information|_DaLamSach|SoftwareCenter\\Quarantine)(\\|$)' }
    foreach ($r in $roots) {
        if (-not (Test-Path -LiteralPath $r)) { Log "[!] Không truy cập được: $r"; continue }
        Get-ChildItem -LiteralPath $r -File -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { $allExt -contains $_.Extension.ToLower() -and $_.Name -notlike '~$*' -and $_.FullName -notmatch $skip }
    }
}
function Get-StartupFolders {
    $t = New-Object System.Collections.ArrayList
    foreach ($base in "$env:ProgramFiles\Microsoft Office", "${env:ProgramFiles(x86)}\Microsoft Office") {
        Get-ChildItem -LiteralPath $base -Directory -Recurse -Depth 3 -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'XLSTART', 'STARTUP' } | ForEach-Object { [void]$t.Add($_.FullName) }
    }
    foreach ($p in Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue | Where-Object { -not $_.Special -and $_.LocalPath }) {
        foreach ($s in 'AppData\Roaming\Microsoft\Excel\XLSTART', 'AppData\Roaming\Microsoft\Word\STARTUP', 'AppData\Roaming\Microsoft\AddIns', 'AppData\Roaming\Microsoft\Templates') { [void]$t.Add((Join-Path $p.LocalPath $s)) }
    }
    $t | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique
}

# ---------------- Cách ly / khôi phục ----------------
function Move-ToQuarantine($path, $why) {
    New-Item -ItemType Directory -Force -Path $qRoot | Out-Null
    $hash = Get-Sha256 $path
    $dest = Join-Path $qRoot ('{0}_{1}{2}.quarantine' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ([IO.Path]::GetFileNameWithoutExtension($path) -replace '[^\w\-\.]', '_'), [IO.Path]::GetExtension($path))
    Move-Item -LiteralPath $path -Destination $dest -Force -ErrorAction Stop
    $row = [PSCustomObject]@{ Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); Original = $path; Quarantined = $dest; Sha256 = $hash; Reason = $why; By = "$env:USERDOMAIN\$env:USERNAME" }
    $row | Export-Csv -LiteralPath $manifest -NoTypeInformation -Encoding UTF8 -Append
    $dest
}

# ---------------- Làm sạch ----------------
$ctMap = @{
    'application/vnd.ms-excel.sheet.macroEnabled.main+xml'                   = @('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml', '.xlsx')
    'application/vnd.ms-excel.template.macroEnabled.main+xml'                = @('application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml', '.xltx')
    'application/vnd.ms-excel.addin.macroEnabled.main+xml'                   = @('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml', '.xlsx')
    'application/vnd.ms-word.document.macroEnabled.main+xml'                 = @('application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml', '.docx')
    'application/vnd.ms-word.template.macroEnabledTemplate.main+xml'         = @('application/vnd.openxmlformats-officedocument.wordprocessingml.template.main+xml', '.dotx')
    'application/vnd.ms-powerpoint.presentation.macroEnabled.main+xml'       = @('application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml', '.pptx')
    'application/vnd.ms-powerpoint.slideshow.macroEnabled.main+xml'          = @('application/vnd.openxmlformats-officedocument.presentationml.slideshow.main+xml', '.ppsx')
    'application/vnd.ms-powerpoint.template.macroEnabled.main+xml'           = @('application/vnd.openxmlformats-officedocument.presentationml.template.main+xml', '.potx')
}
# Gỡ macro VBA khỏi file định dạng mới mà KHÔNG cần Office. Trả về đường dẫn file sạch.
function Remove-OoxmlMacro($src, $dstDir) {
    $tmp = Join-Path $env:TEMP ('mg_' + [guid]::NewGuid().ToString('N') + '.zip')
    Copy-Item -LiteralPath $src $tmp -Force
    $newExt = [IO.Path]::GetExtension($src)
    $z = [IO.Compression.ZipFile]::Open($tmp, 'Update')
    try {
        $drop = New-Object System.Collections.Generic.HashSet[string]
        foreach ($e in @($z.Entries)) {
            if ($e.Name -ieq 'vbaProject.bin' -or $e.Name -ieq 'vbaData.xml' -or $e.Name -ieq 'vbaProject.bin.rels' -or $e.Name -ieq 'vbaProjectSignature.bin') { [void]$drop.Add('/' + $e.FullName) }
        }
        # các part chỉ dùng cho VBA (vbaData.xml, customizations.xml phím tắt macro) cũng bỏ
        foreach ($e in @($z.Entries | Where-Object { $_.Name -ieq 'vbaProject.bin.rels' -or $_.FullName -match '_rels/(workbook|document|presentation)\.xml\.rels$' })) {
            $sr = New-Object IO.StreamReader($e.Open()); $t = $sr.ReadToEnd(); $sr.Dispose()
            $base = '/' + ($e.FullName -replace '_rels/[^/]+$', '')
            $pat = if ($e.Name -ieq 'vbaProject.bin.rels') { '<Relationship[^>]*>' } else { '<Relationship[^>]+Type="[^"]+/keyMapCustomizations"[^>]*>' }
            foreach ($m in [regex]::Matches($t, $pat)) {
                if ($m.Value -match 'Target="([^"]+)"' -and $m.Value -notmatch 'TargetMode="External"') {
                    $tg = $matches[1]
                    $full = if ($tg.StartsWith('/')) { $tg } else { $base + $tg }
                    while ($full -match '/[^/]+/\.\./') { $full = $full -replace '/[^/]+/\.\./', '/' }
                    [void]$drop.Add($full)
                }
            }
        }
        foreach ($e in @($z.Entries)) {
            if ($drop.Contains('/' + $e.FullName)) { $e.Delete(); continue }
            if ($e.Name -ieq '[Content_Types].xml' -or $e.FullName -match '_rels/(workbook|document|presentation)\.xml\.rels$') {
                $sr = New-Object IO.StreamReader($e.Open()); $t = $sr.ReadToEnd(); $sr.Dispose()
                $o = $t
                if ($e.Name -ieq '[Content_Types].xml') {
                    foreach ($k in $ctMap.Keys) { if ($t.Contains($k)) { $t = $t.Replace($k, $ctMap[$k][0]); $newExt = $ctMap[$k][1] } }
                    $t = [regex]::Replace($t, '<Override[^>]+PartName="([^"]+)"[^>]*/>', { param($m) if ($drop.Contains($m.Groups[1].Value)) { '' } else { $m.Value } })
                    $t = [regex]::Replace($t, '<Default[^>]+ContentType="application/vnd\.ms-office\.vbaProject"[^>]*/>', '')
                } else {
                    $t = [regex]::Replace($t, '<Relationship[^>]+Type="[^"]+/(vbaProject|wordVbaData|keyMapCustomizations)"[^>]*/>', '')
                }
                if ($t -ne $o) {
                    $name = $e.FullName; $e.Delete()
                    $ne = $z.CreateEntry($name)
                    $sw = New-Object IO.StreamWriter($ne.Open(), (New-Object Text.UTF8Encoding $false)); $sw.Write($t); $sw.Dispose()
                }
            }
        }
    } finally { $z.Dispose() }
    if ($newExt -match 'm$') { $newExt = $newExt.Substring(0, $newExt.Length - 1) + 'x' }   # .xlsx/.docx chứa vbaProject giữ nguyên đuôi
    $dest = Join-Path $dstDir ([IO.Path]::GetFileNameWithoutExtension($src) + $newExt)
    if ((Test-Path -LiteralPath $dest) -and ($dest -ne $src)) { $dest = Join-Path $dstDir ([IO.Path]::GetFileNameWithoutExtension($src) + ' (sach)' + $newExt) }
    Move-Item -LiteralPath $tmp -Destination $dest -Force
    $dest
}
$script:xl = $null; $script:wd = $null; $script:pp = $null
function Convert-WithOffice($src, $dstDir) {
    $ext = [IO.Path]::GetExtension($src).ToLower()
    $base = [IO.Path]::GetFileNameWithoutExtension($src)
    if ($ext -match '^\.(doc|dot)$') {
        if (-not $script:wd) { $script:wd = New-Object -ComObject Word.Application; $script:wd.Visible = $false; $script:wd.DisplayAlerts = 0; $script:wd.AutomationSecurity = 3 }
        $dest = Join-Path $dstDir "$base.docx"; if (Test-Path -LiteralPath $dest) { $dest = Join-Path $dstDir "$base (sach).docx" }
        $doc = $script:wd.Documents.Open($src, $false, $true, $false); $doc.SaveAs2($dest, 16); $doc.Close(0)
    } elseif ($ext -match '^\.(ppt|pps|pot)$') {
        if (-not $script:pp) { $script:pp = New-Object -ComObject PowerPoint.Application; $script:pp.AutomationSecurity = 3 }
        $dest = Join-Path $dstDir "$base.pptx"; if (Test-Path -LiteralPath $dest) { $dest = Join-Path $dstDir "$base (sach).pptx" }
        $pr = $script:pp.Presentations.Open($src, -1, 0, 0); $pr.SaveAs($dest, 24); $pr.Close()
    } else {
        if (-not $script:xl) { $script:xl = New-Object -ComObject Excel.Application; $script:xl.Visible = $false; $script:xl.DisplayAlerts = $false; $script:xl.AutomationSecurity = 3; $script:xl.EnableEvents = $false }
        $dest = Join-Path $dstDir "$base.xlsx"; if (Test-Path -LiteralPath $dest) { $dest = Join-Path $dstDir "$base (sach).xlsx" }
        $wb = $script:xl.Workbooks.Open($src, 0, $true); $wb.SaveAs($dest, 51); $wb.Close($false)
    }
    $dest
}
function Close-Office {
    foreach ($a in $script:xl, $script:wd, $script:pp) { if ($a) { try { $a.Quit() } catch { }; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($a) } }
    $script:xl = $null; $script:wd = $null; $script:pp = $null
}
function Test-HasVbaPart($path) {
    try { $z = [IO.Compression.ZipFile]::OpenRead($path); try { [bool]($z.Entries | Where-Object { $_.Name -ieq 'vbaProject.bin' } | Select-Object -First 1) } finally { $z.Dispose() } } catch { $false }
}

# ---------------- Báo cáo HTML ----------------
function Write-Report($items, $path) {
    $enc = { param($s) [Net.WebUtility]::HtmlEncode("$s") }
    $rows = foreach ($i in $items) {
        $c = switch ($i.Level) { 'Cao' { '#fee2e2' } 'Trung bình' { '#fef3c7' } 'Thấp' { '#e0f2fe' } default { '#f1f5f9' } }
        "<tr style='background:$c'><td><b>$(& $enc $i.Level)</b></td><td>$($i.Score)</td><td>$(& $enc $i.Path)</td><td>$(& $enc $i.Reasons)</td><td>$(& $enc $i.Status)</td><td style='font-family:Consolas;font-size:11px'>$(& $enc $i.Sha256)</td></tr>"
    }
    $sum = $items | Group-Object Level | ForEach-Object { "$($_.Name): $($_.Count)" }
    $html = @"
<!DOCTYPE html><html><head><meta charset="utf-8"><title>SC Macro Guard - $env:COMPUTERNAME</title>
<style>body{font-family:'Segoe UI',sans-serif;margin:24px;color:#0f172a}h1{color:#db2777;margin:0}table{border-collapse:collapse;width:100%;margin-top:16px;font-size:13px}td,th{border:1px solid #e2e8f0;padding:6px 8px;text-align:left;vertical-align:top}th{background:#0f172a;color:#fff}.m{color:#64748b}</style></head>
<body><h1>SC Macro Guard</h1><div class="m">Software Center &middot; Máy $env:COMPUTERNAME &middot; $(Get-Date -Format 'dd/MM/yyyy HH:mm') &middot; $($sum -join ' &middot; ')</div>
<table><tr><th>Mức độ</th><th>Điểm</th><th>File</th><th>Lý do</th><th>Trạng thái</th><th>SHA256</th></tr>$($rows -join '')</table></body></html>
"@
    [IO.File]::WriteAllText($path, $html, (New-Object Text.UTF8Encoding $false))
}

switch ($Action) {
'SCAN' {
    $roots = @()
    foreach ($p in ($Arg -split '\|') | Where-Object { $_.Trim() }) {
        if ($p -eq '*ALL*') { $roots += @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object { $_.DeviceID + '\' }) }
        elseif ($p -eq '*STARTUP*') { $roots += @(Get-StartupFolders); $noSkip = $true }
        else { $roots += $p.Trim() }
    }
    Log "SC Macro Guard - quét: $($roots -join ', ')"
    $files = @(Get-TargetFiles $roots -NoSkip:([bool]$noSkip))
    Log "Tìm thấy $($files.Count) file Office. Đang phân tích..."
    $found = New-Object System.Collections.ArrayList
    $k = 0
    foreach ($f in $files) {
        $k++
        if ($k % 25 -eq 0) { Log ("  [{0}/{1}] {2}" -f $k, $files.Count, $f.Name) }
        $r = Test-OfficeFile $f
        if ($r.HasMacro -or $r.Score -gt 0 -or $r.Status) {
            [void]$found.Add($r)
            Log ("  [{0,-10}] {1,3}  {2}" -f $r.Level, $r.Score, $r.Path)
        }
    }
    $res = [PSCustomObject]@{ Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); Roots = $roots; Total = $files.Count; Items = @($found | Sort-Object Score -Descending) }
    Save-Json $res $Out
    $hist = Join-Path $guardDir 'History'; New-Item -ItemType Directory -Force -Path $hist | Out-Null
    Save-Json $res (Join-Path $hist ("scan_{0}.json" -f (Get-Date -Format 'yyyyMMdd_HHmmss')))
    $hi = @($found | Where-Object { $_.Score -ge 50 }).Count; $md = @($found | Where-Object { $_.Score -ge 20 -and $_.Score -lt 50 }).Count
    Log "Xong. $($files.Count) file, $($found.Count) file có macro/dấu hiệu: $hi nguy cơ cao, $md trung bình."
}
'CLEAN' {
    $job = Get-Content -LiteralPath $Arg -Raw -Encoding UTF8 | ConvertFrom-Json
    $mode = "$($job.Mode)"
    $results = New-Object System.Collections.ArrayList
    $needOffice = @($job.Files | Where-Object { $_ -match '\.(xls|xlt|xla|xlsb|doc|dot|ppt|pps|pot)$' })
    if ($needOffice -and $mode -ne 'quarantine') {
        $p = Get-Process EXCEL, WINWORD, POWERPNT -ErrorAction SilentlyContinue
        if ($p) { Log 'Đóng Excel/Word/PowerPoint để chuyển đổi file định dạng cũ...'; $p | Stop-Process -Force; Start-Sleep 2 }
    }
    foreach ($src in @($job.Files)) {
        $st = ''; $clean = ''
        try {
            if (-not (Test-Path -LiteralPath $src)) { throw 'File không còn tồn tại' }
            if ($mode -eq 'quarantine') {
                $q = Move-ToQuarantine $src 'Cách ly thủ công'
                $st = 'Đã cách ly'
            } else {
                $dir = Split-Path $src
                $dstDir = if ($mode -eq 'copy') { Join-Path $dir '_DaLamSach' } else { $dir }
                $ext = [IO.Path]::GetExtension($src).ToLower()
                # Làm sạch trên bản sao trong thư mục tạm, kiểm tra xong mới đụng tới file gốc
                $work = Join-Path $env:TEMP ('mgw_' + [guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Force -Path $work | Out-Null
                try {
                    $copy = Join-Path $work (Split-Path $src -Leaf)
                    Copy-Item -LiteralPath $src $copy -Force
                    $tmpClean = if ($ooxmlExt -contains $ext) { Remove-OoxmlMacro $copy $work } else { Convert-WithOffice $copy $work }
                    if (-not (Test-Path -LiteralPath $tmpClean)) { throw 'Không tạo được bản sạch' }
                    if ((Test-HasVbaPart $tmpClean) -or ($tmpClean -match '\.(xlsm|docm|pptm|xlsb)$')) { throw 'Vẫn còn macro sau khi làm sạch' }
                    New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
                    if ($mode -eq 'replace') { [void](Move-ToQuarantine $src 'Đã thay bằng bản sạch') }
                    $clean = Join-Path $dstDir (Split-Path $tmpClean -Leaf)
                    if (Test-Path -LiteralPath $clean) { $clean = Join-Path $dstDir ([IO.Path]::GetFileNameWithoutExtension($tmpClean) + ' (sach)' + [IO.Path]::GetExtension($tmpClean)) }
                    Move-Item -LiteralPath $tmpClean -Destination $clean -Force
                    $st = if ($mode -eq 'replace') { 'Đã làm sạch (bản gốc đã cách ly)' } else { 'Đã tạo bản sạch' }
                } finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
            }
            Log "[OK] $src  ->  $(if ($clean) { $clean } else { $st })"
        } catch { $st = "Lỗi: $($_.Exception.Message)"; Log "[!]  $src : $($_.Exception.Message)" }
        [void]$results.Add([PSCustomObject]@{ Path = $src; Clean = $clean; Status = $st })
    }
    Close-Office
    Save-Json ([PSCustomObject]@{ Mode = $mode; Items = @($results) }) $Out
    $ok = @($results | Where-Object { $_.Status -notlike 'Lỗi*' }).Count
    Log "Hoàn tất: $ok/$($results.Count) file."
}
'RESTORE' {
    $list = Get-Content -LiteralPath $Arg -Raw -Encoding UTF8 | ConvertFrom-Json
    $all = @(Import-Csv -LiteralPath $manifest -Encoding UTF8)
    $done = New-Object System.Collections.Generic.HashSet[string]
    foreach ($r in @($list)) {
        try {
            $dest = $r.Original
            if (Test-Path -LiteralPath $dest) { $dest = Join-Path (Split-Path $dest) ([IO.Path]::GetFileNameWithoutExtension($dest) + ' (khoi phuc)' + [IO.Path]::GetExtension($dest)) }
            New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
            Move-Item -LiteralPath $r.Quarantined -Destination $dest -Force -ErrorAction Stop
            [void]$done.Add($r.Quarantined); Log "[OK] Đã khôi phục: $dest"
        } catch { Log "[!]  $($r.Original): $($_.Exception.Message)" }
    }
    $all | Where-Object { -not $done.Contains($_.Quarantined) } | Export-Csv -LiteralPath $manifest -NoTypeInformation -Encoding UTF8
}
'GUARD' {
    # Chạy ngầm bằng SYSTEM: cách ly file có macro nguy hiểm trong thư mục tự chạy của Office
    New-Item -ItemType Directory -Force -Path $guardDir | Out-Null
    $log = Join-Path $guardDir 'guard.log'
    $hits = @()
    foreach ($f in Get-TargetFiles @(Get-StartupFolders) -NoSkip) {
        $r = Test-OfficeFile $f
        if ($r.Score -ge 20) {
            try { $q = Move-ToQuarantine $f.FullName "Auto Guard: $($r.Reasons)"; $hits += $f.FullName; Add-Content $log "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  CÁCH LY [$($r.Level) $($r.Score)] $($f.FullName) -> $q" -Encoding UTF8 }
            catch { Add-Content $log "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  LỖI $($f.FullName): $($_.Exception.Message)" -Encoding UTF8 }
        }
    }
    if ($hits) {
        $msg = "SC Macro Guard đã cách ly $($hits.Count) file macro nguy hiểm:`n" + (($hits | Select-Object -First 5) -join "`n")
        $m = Join-Path $env:windir 'System32\msg.exe'
        if (Test-Path $m) { & $m * /TIME:60 $msg 2>$null }
    }
    if ((Test-Path $log) -and (Get-Item $log).Length -gt 1MB) { Get-Content $log -Tail 2000 | Set-Content $log -Encoding UTF8 }
}
'GUARD_ON' {
    New-Item -ItemType Directory -Force -Path $guardDir | Out-Null
    $dst = Join-Path $guardDir 'mguard.ps1'
    Copy-Item -LiteralPath $PSCommandPath $dst -Force
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $act = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$dst`" -Action GUARD"
    $t1 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
    $t2 = New-ScheduledTaskTrigger -AtLogOn
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -MultipleInstances IgnoreNew
    $pr = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName 'SoftwareCenter Macro Guard' -Action $act -Trigger $t1, $t2 -Settings $set -Principal $pr -Description 'Software Center: cách ly macro nguy hiểm trong XLSTART/STARTUP mỗi 5 phút' -Force | Out-Null
    Log '[OK] Đã bật Auto Guard: kiểm tra thư mục tự chạy của Office mỗi 5 phút và khi đăng nhập.'
    Log "     Nhật ký: $guardDir\guard.log"
}
'GUARD_OFF' {
    Unregister-ScheduledTask -TaskName 'SoftwareCenter Macro Guard' -Confirm:$false -ErrorAction SilentlyContinue
    Log '[OK] Đã tắt Auto Guard.'
}
'REPORT' {
    $res = Get-Content -LiteralPath $Arg -Raw -Encoding UTF8 | ConvertFrom-Json
    New-Item -ItemType Directory -Force -Path $OUTDIR | Out-Null
    $base = Join-Path $OUTDIR ("MacroGuard_{0}_{1}" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmm'))
    Write-Report @($res.Items) "$base.html"
    @($res.Items) | Select-Object Level, Score, Path, Reasons, Status, Modified, Sha256 | Export-Csv "$base.csv" -NoTypeInformation -Encoding UTF8
    Log "[OK] Báo cáo: $base.html"
    Log "[OK] CSV    : $base.csv"
    Start-Process "$base.html"
}
default { Log "Không có lệnh: $Action"; exit 1 }
}
