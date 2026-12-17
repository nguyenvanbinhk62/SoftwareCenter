<# : batch
@echo off
chcp 65001 >nul
title Xuat key Windows
set "SCRIPT=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ([IO.File]::ReadAllText($env:SCRIPT, [Text.Encoding]::UTF8))"
echo.
pause
exit /b
#>

# ===================== PHAN POWERSHELL =====================
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ErrorActionPreference = 'SilentlyContinue'

function Write-Line($text, $color = 'Gray') { Write-Host $text -ForegroundColor $color }

# Giai ma key tu DigitalProductId trong registry
function Decode-ProductKey([byte[]]$digitalId) {
    if (-not $digitalId -or $digitalId.Length -lt 67) { return $null }
    $key = [byte[]]$digitalId[52..66]
    $isWin8 = [int]([math]::Floor($key[14] / 6)) -band 1
    $key[14] = $key[14] -band 0xF7
    $chars = 'BCDFGHJKMPQRTVWXY2346789'
    $out = ''
    $last = 0
    for ($i = 24; $i -ge 0; $i--) {
        $cur = 0
        for ($x = 14; $x -ge 0; $x--) {
            $cur = $cur * 256 + $key[$x]
            $key[$x] = [byte][math]::Floor($cur / 24)
            $cur = $cur % 24
        }
        $out = $chars.Substring($cur, 1) + $out
        $last = $cur
    }
    if ($isWin8) { $out = $out.Substring(1).Insert($last, 'N') }
    return (($out -split '(.{5})' | Where-Object { $_ }) -join '-')
}

# Key chung (generic) Microsoft dung cho may kich hoat bang digital license
$genericKeys = @{
    'YTMG3-N6DKC-DKB77-7M9GH-8HVX7' = 'Home'
    'BT79Q-G7N6G-PGBYW-4YWX6-6F4BT' = 'Home Single Language'
    'VK7JG-NPHTM-C97JM-9MPGT-3V66T' = 'Pro'
    '2B87N-8KFHP-DKV6R-Y2C8J-PKCKT' = 'Pro N'
    'YNMGQ-8RYV3-4PGQ3-C8XTP-7CFBY' = 'Education'
    'DXG7C-N36C4-C4HTG-X4T3X-2YV77' = 'Pro for Workstations'
}

$statusText = @{
    0 = 'Chưa kích hoạt'
    1 = 'Đã kích hoạt'
    2 = 'Đang trong thời gian dùng thử ban đầu'
    3 = 'Hết hạn, cần kích hoạt lại'
    4 = 'Không chính hãng (đang gia hạn)'
    5 = 'Chế độ thông báo (chưa kích hoạt)'
    6 = 'Đang trong thời gian gia hạn'
}

Write-Line 'Đang đọc thông tin bản quyền, vui lòng chờ...' DarkGray

$winAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
$os   = Get-CimInstance Win32_OperatingSystem
$svc  = Get-CimInstance SoftwareLicensingService
$prod = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='$winAppId' AND PartialProductKey IS NOT NULL" | Select-Object -First 1

Write-Host ''
Write-Line '=================================================' Cyan
Write-Line '          THÔNG TIN BẢN QUYỀN WINDOWS' Cyan
Write-Line '=================================================' Cyan
Write-Line ("Phiên bản       : {0} (build {1})" -f $os.Caption, $os.BuildNumber)

if (-not $prod) {
    Write-Line 'Không tìm thấy key nào đang được cài cho Windows.' Red
} else {
    $desc = [string]$prod.Description
    $channel = switch -Regex ($desc) {
        'VOLUME_KMSCLIENT' { 'Volume - KMS'; break }
        'VOLUME_MAK'       { 'Volume - MAK'; break }
        'OEM'              { 'OEM (key theo máy)'; break }
        'RETAIL'           { 'Retail (mua lẻ)'; break }
        default            { $desc }
    }
    $status = $statusText[[int]$prod.LicenseStatus]
    if (-not $status) { $status = "Không xác định ($($prod.LicenseStatus))" }

    Write-Line ("Kênh bản quyền  : {0}" -f $channel)
    Write-Line ("Trạng thái      : {0}" -f $status)
    Write-Line ("5 ký tự cuối    : {0}" -f $prod.PartialProductKey)
    Write-Line '-------------------------------------------------' Cyan

    if ($desc -match 'VOLUME_KMSCLIENT') {
        # ---------------- MAY DUNG KMS ----------------
        Write-Line '[!] MÁY ĐANG ĐƯỢC KÍCH HOẠT BẰNG KMS' Yellow
        Write-Host ''
        Write-Line 'Key cài trên máy là key KMS công khai (GVLK) mà Microsoft'
        Write-Line 'công bố chung cho phiên bản này, KHÔNG phải key bản quyền riêng.'
        Write-Line 'Vì vậy không có key riêng nào để xuất.'
        Write-Host ''

        $kmsServer = $prod.KeyManagementServiceMachine
        if (-not $kmsServer) { $kmsServer = $prod.DiscoveredKeyManagementServiceMachineName }
        if (-not $kmsServer) { $kmsServer = $svc.KeyManagementServiceMachine }
        if ($kmsServer) { Write-Line ("Máy chủ KMS     : {0}" -f $kmsServer) }

        if ($prod.GracePeriodRemaining -gt 0) {
            $days = [math]::Round($prod.GracePeriodRemaining / 1440)
            Write-Line ("Còn hiệu lực    : {0} ngày (máy sẽ tự gia hạn với máy chủ KMS)" -f $days)
        }
        Write-Host ''
        Write-Line 'Ghi chú: KMS thường dùng cho máy công ty/trường học. Nếu đây là' DarkYellow
        Write-Line 'máy cá nhân, nhiều khả năng Windows được kích hoạt bằng công cụ' DarkYellow
        Write-Line 'KMS không chính thức.' DarkYellow
    } else {
        # ---------------- KHONG PHAI KMS: GIAI MA KEY ----------------
        $digitalId = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DigitalProductId
        $decoded = Decode-ProductKey $digitalId

        if (-not $decoded) {
            Write-Line 'Không đọc được key từ registry.' Red
        } elseif ($genericKeys.ContainsKey($decoded)) {
            Write-Line '[i] MÁY KÍCH HOẠT BẰNG DIGITAL LICENSE' Yellow
            Write-Host ''
            Write-Line ("Key trên máy là key chung của bản {0}:" -f $genericKeys[$decoded])
            Write-Line ("  {0}" -f $decoded) White
            Write-Line 'Bản quyền gắn với phần cứng hoặc tài khoản Microsoft, không có'
            Write-Line 'key riêng. Cài lại Windows cùng phiên bản sẽ tự kích hoạt.'
        } else {
            Write-Line 'KEY WINDOWS:' Green
            Write-Host ''
            Write-Line ("    {0}" -f $decoded) White
            Write-Host ''
            if ($prod.PartialProductKey -and $decoded.EndsWith($prod.PartialProductKey)) {
                Write-Line '[OK] Khớp với key đang được Windows sử dụng.' Green
            } else {
                Write-Line '[!] Key giải mã được KHÔNG khớp 5 ký tự cuối của key đang dùng.' Yellow
                Write-Line '    Có thể key đã được đổi bằng cách không cập nhật registry.' Yellow
            }
        }
    }
}

# ---------------- KEY OEM TRONG BIOS ----------------
$biosKey = $svc.OA3xOriginalProductKey
Write-Line '-------------------------------------------------' Cyan
if ($biosKey) {
    Write-Line ("Key OEM trong BIOS: {0}" -f $biosKey)
    Write-Line '(Key hãng cài sẵn theo máy, có thể khác phiên bản đang dùng)' DarkGray
} else {
    Write-Line 'Key OEM trong BIOS: không có' DarkGray
}
Write-Line '=================================================' Cyan
Write-Line 'Lưu ý: không chia sẻ key này lên mạng hoặc cho người lạ.' DarkGray
