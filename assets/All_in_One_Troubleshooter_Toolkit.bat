@echo off
:: ============================================
::   ALL-IN-ONE PC TROUBLESHOOTER
:: ============================================
chcp 65001 >nul
title All-in-One PC Troubleshooter
setlocal EnableDelayedExpansion

:: Tu dong xin quyen Administrator
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Dang yeu cau quyen Administrator...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if "%~1"=="" goto MAIN
:: Che do goi tu Software Center: SC_GUI=1, khong pause/khong hoi lai (giao dien da xac nhan)
call :%~1 %2 %3
if not defined SC_GUI (echo. & pause)
exit /b

:P_CHECK
echo ===== KIEM TRA THU MUC PREFETCH =====
powershell -NoProfile -Command "$f=Get-ChildItem -LiteralPath (Join-Path $env:WINDIR 'Prefetch') -File -Recurse -Force -ErrorAction SilentlyContinue; Write-Host ('So file    : ' + @($f).Count); Write-Host ('Dung luong : ' + [math]::Round((($f | Measure-Object Length -Sum).Sum)/1MB,2) + ' MB'); Write-Host '10 file moi nhat:'; $f | Sort-Object LastWriteTime -Descending | Select-Object -First 10 Name,LastWriteTime,Length | Format-Table -AutoSize"
exit /b

:HIB_STATUS
powershell -NoProfile -Command "$v=(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power').HibernateEnabled; if($v -eq 1){'Hibernate: DANG BAT'}else{'Hibernate: DANG TAT'}"
powercfg /a
exit /b

:HIB_ON
powercfg /hibernate on
if errorlevel 1 (echo [LOI] Khong bat duoc Hibernate. May co the khong ho tro.) else (echo Da bat Hibernate.)
exit /b

:HIB_OFF
powercfg /hibernate off
if errorlevel 1 (echo [LOI] Khong tat duoc Hibernate.) else (echo Da tat Hibernate.)
exit /b

:N_IPCONFIG
ipconfig /all
exit /b

:N_FLUSH
ipconfig /flushdns
exit /b

:D_BOTH
call :D_AUDIO
call :D_CAMERA
exit /b

:: ============================================
::   MENU CHINH
:: ============================================
:MAIN
cls
echo ==========================================================
echo           ALL-IN-ONE PC TROUBLESHOOTER
echo ==========================================================
echo.
echo   1. Fix Internet Problems
echo   2. Clean Temporary Files
echo   3. Boost PC Performance
echo   4. Repair System Files
echo   5. Health Reports and Info    (Pin / O dia / Service Tag)
echo   6. Windows and Accounts       (Key / Admin / Gio / Update / BitLocker)
echo   7. Fix Devices and Apps       (Am thanh / Camera / RDP / Office)
echo   8. Remove Software            (Edge / Office)
echo.
echo   0. Thoat
echo ==========================================================
set "c="
set /p c="Chon mot muc (0-8): "
if "%c%"=="1" goto M_NET
if "%c%"=="2" goto M_CLEAN
if "%c%"=="3" goto M_BOOST
if "%c%"=="4" goto M_REPAIR
if "%c%"=="5" goto M_HEALTH
if "%c%"=="6" goto M_WIN
if "%c%"=="7" goto M_DEV
if "%c%"=="8" goto M_REMOVE
if "%c%"=="0" goto END
goto MAIN

:AFTER
echo.
pause
goto %BACK%

:: ============================================
::   1. FIX INTERNET PROBLEMS
:: ============================================
:M_NET
set "BACK=M_NET"
cls
echo ================ FIX INTERNET PROBLEMS ================
echo.
echo   1. Tu dong sua loi Internet        (all-in-one)
echo   2. Ping kiem tra ket noi           (ping)
echo   3. Xem thong tin mang              (ipconfig)
echo   4. Lam moi dia chi IP              (release/renew)
echo   5. Xoa cache DNS                   (flushdns)
echo   6. Kiem tra phan giai DNS          (nslookup)
echo   7. Trace duong ket noi             (tracert)
echo   8. Reset network stack             (netsh)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-8): "
if "%c%"=="1" call :N_AUTOFIX & goto AFTER
if "%c%"=="2" call :N_PING & goto AFTER
if "%c%"=="3" ipconfig /all & goto AFTER
if "%c%"=="4" call :N_RENEW & goto AFTER
if "%c%"=="5" ipconfig /flushdns & goto AFTER
if "%c%"=="6" call :N_NSLOOKUP & goto AFTER
if "%c%"=="7" call :N_TRACERT & goto AFTER
if "%c%"=="8" call :N_NETSHRESET & goto AFTER
if "%c%"=="0" goto MAIN
goto M_NET

:N_AUTOFIX
echo [1/5] Xoa cache DNS...
ipconfig /flushdns
echo [2/5] Giai phong dia chi IP...
ipconfig /release
echo [3/5] Cap lai dia chi IP...
ipconfig /renew
echo [4/5] Reset Winsock va TCP/IP...
netsh winsock reset
netsh int ip reset
echo [5/5] Kiem tra ket noi toi 8.8.8.8...
ping -n 4 8.8.8.8
echo.
echo Hoan tat. Nen khoi dong lai may de ap dung day du thay doi.
exit /b

:N_PING
set "target=%~1"
if not defined target set /p target="Nhap dia chi IP hoac website can ping: "
ping %target%
exit /b

:N_RENEW
echo Dang lam moi dia chi IP...
ipconfig /release
ipconfig /renew
exit /b

:N_NSLOOKUP
set "host=%~1"
if not defined host set /p host="Nhap ten mien can tra cuu DNS: "
nslookup %host%
exit /b

:N_TRACERT
set "target=%~1"
if not defined target set /p target="Nhap dia chi IP hoac website can trace: "
tracert %target%
exit /b

:N_NETSHRESET
echo Dang reset network stack (can khoi dong lai may sau khi xong)...
netsh int ip reset
netsh winsock reset
echo Hoan tat. Vui long khoi dong lai may de ap dung thay doi.
exit /b

:: ============================================
::   2. CLEAN TEMPORARY FILES
:: ============================================
:M_CLEAN
set "BACK=M_CLEAN"
cls
echo ============== CLEAN TEMPORARY FILES ==================
echo.
echo   1. Xoa Temp files he thong         (windir temp)
echo   2. Xoa Temp files nguoi dung       (%%temp%%)
echo   3. Xoa Prefetch cache              (prefetch)
echo   4. Don sach Thung rac              (Recycle Bin)
echo   5. Xoa cache Windows Update        (SoftwareDistribution)
echo   6. Chay Disk Cleanup               (cleanmgr)
echo   7. DON SACH TAT CA (1 + 2 + 3 + 4)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-7): "
if "%c%"=="1" call :C_SYSTEMP & goto AFTER
if "%c%"=="2" call :C_USERTEMP & goto AFTER
if "%c%"=="3" call :C_PREFETCH & goto AFTER
if "%c%"=="4" call :C_RECYCLE & goto AFTER
if "%c%"=="5" call :C_WUCACHE & goto AFTER
if "%c%"=="6" start cleanmgr & goto M_CLEAN
if "%c%"=="7" call :C_ALL & goto AFTER
if "%c%"=="0" goto MAIN
goto M_CLEAN

:C_SYSTEMP
echo Dang xoa Temp files he thong...
del /q /f /s "%WINDIR%\Temp\*.*" 2>nul
for /d %%i in ("%WINDIR%\Temp\*") do rd /s /q "%%i" 2>nul
echo Hoan tat.
exit /b

:C_USERTEMP
echo Dang xoa Temp files nguoi dung...
del /q /f /s "%TEMP%\*.*" 2>nul
for /d %%i in ("%TEMP%\*") do rd /s /q "%%i" 2>nul
echo Hoan tat.
exit /b

:C_PREFETCH
echo Dang xoa Prefetch cache...
del /q /f /s "%WINDIR%\Prefetch\*.*" 2>nul
echo Hoan tat.
exit /b

:C_RECYCLE
echo Dang don sach Thung rac...
powershell -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue"
echo Hoan tat.
exit /b

:C_WUCACHE
echo Dang xoa cache Windows Update...
net stop wuauserv >nul 2>&1
net stop bits >nul 2>&1
del /q /f /s "%WINDIR%\SoftwareDistribution\Download\*.*" 2>nul
for /d %%i in ("%WINDIR%\SoftwareDistribution\Download\*") do rd /s /q "%%i" 2>nul
net start wuauserv >nul 2>&1
net start bits >nul 2>&1
echo Hoan tat.
exit /b

:C_ALL
call :C_SYSTEMP
call :C_USERTEMP
call :C_PREFETCH
call :C_RECYCLE
echo.
echo Da don sach tat ca file tam.
exit /b

:: ============================================
::   3. BOOST PC PERFORMANCE
:: ============================================
:M_BOOST
set "BACK=M_BOOST"
cls
echo ============== BOOST PC PERFORMANCE ===================
echo.
echo   1. Mo Task Manager                 (taskmgr)
echo   2. Mo Services                     (services.msc)
echo   3. Quan ly ung dung khoi dong      (Startup apps)
echo   4. Bat che do High Performance     (powercfg)
echo   5. Toi uu o dia                    (defrag /O)
echo   6. Khoi dong lai Explorer          (explorer.exe)
echo   7. TANG TOC TOAN BO (4 + don file tam + DNS + toi uu o C:)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-7): "
if "%c%"=="1" start taskmgr & goto M_BOOST
if "%c%"=="2" start services.msc & goto M_BOOST
if "%c%"=="3" start ms-settings:startupapps & goto M_BOOST
if "%c%"=="4" call :B_HIGHPERF & goto AFTER
if "%c%"=="5" call :B_OPTIMIZE_ASK & goto AFTER
if "%c%"=="6" call :B_EXPLORER & goto AFTER
if "%c%"=="7" call :B_ALL & goto AFTER
if "%c%"=="0" goto MAIN
goto M_BOOST

:B_HIGHPERF
echo Dang bat che do nguon High Performance...
powercfg /setactive SCHEME_MIN
if %errorLevel% neq 0 (
    echo Khong tim thay plan High Performance. Dang tao plan moi...
    powercfg /duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c >nul 2>&1
    powercfg /setactive SCHEME_MIN
)
echo Hoan tat.
exit /b

:B_OPTIMIZE_ASK
set "drv=%~1"
if not defined drv set /p drv="Nhap o dia can toi uu (vd: C:): "
call :B_OPTIMIZE %drv%
exit /b

:B_OPTIMIZE
echo Dang toi uu o dia %1 - SSD: TRIM, HDD: chong phan manh...
defrag %1 /O
exit /b

:B_EXPLORER
echo Dang khoi dong lai Windows Explorer...
taskkill /f /im explorer.exe >nul 2>&1
start explorer.exe
echo Hoan tat.
exit /b

:B_ALL
echo ===== TANG TOC TOAN BO =====
call :B_HIGHPERF
call :C_ALL
ipconfig /flushdns
call :B_OPTIMIZE C:
echo.
echo Hoan tat. Nen khoi dong lai may de dat hieu qua tot nhat.
exit /b

:: ============================================
::   4. REPAIR SYSTEM FILES
:: ============================================
:M_REPAIR
set "BACK=M_REPAIR"
cls
echo =============== REPAIR SYSTEM FILES ===================
echo.
echo   1. Quet sua file he thong          (sfc /scannow)
echo   2. Sua image Windows               (DISM)
echo   3. Sua chua day du                 (DISM + SFC + chkdsk scan)
echo   4. Kiem tra va sua loi o dia       (chkdsk /f)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-4): "
if "%c%"=="1" call :R_SFC & goto AFTER
if "%c%"=="2" call :R_DISM & goto AFTER
if "%c%"=="3" call :R_FULL & goto AFTER
if "%c%"=="4" call :R_CHKDSK & goto AFTER
if "%c%"=="0" goto MAIN
goto M_REPAIR

:R_SFC
echo Dang quet va sua file he thong (co the mat vai phut)...
sfc /scannow
exit /b

:R_DISM
echo Dang kiem tra va sua image Windows (co the mat 10-20 phut)...
DISM /Online /Cleanup-Image /CheckHealth
DISM /Online /Cleanup-Image /ScanHealth
DISM /Online /Cleanup-Image /RestoreHealth
exit /b

:R_FULL
echo [1/3] Dang kiem tra va sua Windows Image...
DISM /Online /Cleanup-Image /RestoreHealth
echo.
echo [2/3] Dang quet va sua file he thong...
sfc /scannow
echo.
echo [3/3] Dang kiem tra o dia...
chkdsk C: /scan
echo.
echo Hoan tat. Nen khoi dong lai may tinh sau khi sua chua.
exit /b

:R_CHKDSK
echo Kiem tra loi o dia se can khoi dong lai may neu o dang su dung.
set "drv=%~1"
if not defined drv set /p drv="Nhap o dia can kiem tra (vd: C:): "
echo Y| chkdsk %drv% /f
exit /b

:: ============================================
::   5. HEALTH REPORTS AND INFO
:: ============================================
:M_HEALTH
set "BACK=M_HEALTH"
cls
echo ============== HEALTH REPORTS AND INFO ================
echo.
echo   1. Bao cao suc khoe Pin            (battery report)
echo   2. Kiem tra suc khoe o dia         (SMART / Health)
echo   3. Quet loi o dia - chi doc        (chkdsk /scan)
echo   4. Lay Service Tag / Serial        (xuat ra file txt)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-4): "
if "%c%"=="1" call :H_BATTERY & goto AFTER
if "%c%"=="2" call :H_DISK & goto AFTER
if "%c%"=="3" call :H_CHKDSKSCAN & goto AFTER
if "%c%"=="4" call :H_SERVICETAG & goto AFTER
if "%c%"=="0" goto MAIN
goto M_HEALTH

:H_BATTERY
set "DESK=%USERPROFILE%\Desktop"
for /f "delims=" %%i in ('powershell -NoProfile -Command "[Environment]::GetFolderPath('Desktop')"') do set "DESK=%%i"
set "BATFILE=%DESK%\battery-report.html"
echo Dang tao bao cao suc khoe Pin...
powercfg /batteryreport /output "%BATFILE%"
if not exist "%BATFILE%" goto H_BAT_FAIL
echo Da luu bao cao tai: %BATFILE%
start "" "%BATFILE%"
exit /b
:H_BAT_FAIL
echo Khong tao duoc bao cao. May cua ban co the khong co pin.
exit /b

:H_DISK
echo ===== TINH TRANG SUC KHOE O DIA =====
echo.
echo --- Thong tin tong quan ---
powershell -NoProfile -Command "Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus,@{n='SizeGB';e={[math]::Round($_.Size/1GB)}} | Format-Table -AutoSize"
echo --- Chi so do ben / nhiet do - neu o dia ho tro ---
powershell -NoProfile -Command "Get-PhysicalDisk | Get-StorageReliabilityCounter | Select-Object DeviceId,Temperature,Wear,PowerOnHours,ReadErrorsTotal,WriteErrorsTotal | Format-Table -AutoSize"
echo --- SMART co ban - wmic ---
where wmic >nul 2>&1 && wmic diskdrive get model,status 2>nul
echo.
echo HealthStatus = Healthy la tot. Neu la Warning hoac Unhealthy, hay sao luu du lieu ngay.
exit /b

:H_CHKDSKSCAN
set "drv=%~1"
if not defined drv set /p drv="Nhap o dia can quet (vd: C:): "
echo Dang quet o dia o che do chi doc (khong can khoi dong lai)...
chkdsk %drv% /scan
exit /b

:H_SERVICETAG
set "OUTFILE=%OUTDIR%\%COMPUTERNAME%.txt"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$SN=(Get-CimInstance Win32_BIOS).SerialNumber; Set-Content -Path '%OUTFILE%' -Value ('Computer Name : '+$env:COMPUTERNAME); Add-Content -Path '%OUTFILE%' -Value ('Service Tag   : '+$SN)"
if not exist "%OUTFILE%" goto H_ST_FAIL
echo Da tao file: %OUTFILE%
start notepad "%OUTFILE%"
exit /b
:H_ST_FAIL
echo Loi: Khong tao duoc file.
exit /b

:: ============================================
::   6. WINDOWS AND ACCOUNTS
:: ============================================
:M_WIN
set "BACK=M_WIN"
cls
echo ============== WINDOWS AND ACCOUNTS ===================
echo.
echo   1. Kich hoat Windows bang key      (slmgr)
echo   2. Bat tai khoan Administrator     (built-in)
echo   3. Dong bo gio he thong            (fix time sync / NTP)
echo   4. Tat dich vu Windows Update
echo   5. Bat lai dich vu Windows Update
echo   6. Tat BitLocker tren tat ca o dia (giai ma)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-6): "
if "%c%"=="1" call :W_ACTIVATE & goto AFTER
if "%c%"=="2" call :W_ENABLEADMIN & goto AFTER
if "%c%"=="3" call :W_TIMESYNC & goto AFTER
if "%c%"=="4" call :W_WU_OFF & goto AFTER
if "%c%"=="5" call :W_WU_ON & goto AFTER
if "%c%"=="6" call :W_BITLOCKER & goto AFTER
if "%c%"=="0" goto MAIN
goto M_WIN

:W_ACTIVATE
set "KEY="
for /f "usebackq delims=" %%K in (`powershell -NoProfile -Command "Add-Type -AssemblyName Microsoft.VisualBasic; $k = [Microsoft.VisualBasic.Interaction]::InputBox('Nhap key Windows cua ban (XXXXX-XXXXX-XXXXX-XXXXX-XXXXX):', 'Kich hoat Windows', '').Trim().ToUpper(); if ($k -match '^([A-Z0-9]{5}-){4}[A-Z0-9]{5}$') { $k }"`) do set "KEY=%%K"
if not defined KEY goto W_ACT_FAIL
echo.
echo Dang cai dat key: %KEY%
cscript //nologo "%windir%\system32\slmgr.vbs" /ipk %KEY%
echo.
echo Dang kich hoat truc tuyen - can ket noi Internet...
cscript //nologo "%windir%\system32\slmgr.vbs" /ato
echo.
echo Trang thai ban quyen hien tai:
cscript //nologo "%windir%\system32\slmgr.vbs" /xpr
exit /b
:W_ACT_FAIL
echo.
echo [LOI] Ban da huy hoac key khong dung dinh dang XXXXX-XXXXX-XXXXX-XXXXX-XXXXX.
exit /b

:W_ENABLEADMIN
echo Dang kich hoat tai khoan Administrator...
net user Administrator /active:yes
if %errorlevel%==0 (
    echo.
    echo Thanh cong! Tai khoan Administrator da duoc kich hoat.
    echo Luu y: mac dinh tai khoan nay chua co mat khau. Nen dat bang lenh: net user Administrator *
) else (
    echo.
    echo Khong the kich hoat tai khoan Administrator.
)
exit /b

:W_TIMESYNC
echo Kiem tra may co tham gia domain khong...
set "ISDOMAIN="
for /f %%i in ('powershell -NoProfile -Command "(Get-CimInstance Win32_ComputerSystem).PartOfDomain"') do set "ISDOMAIN=%%i"
if /i not "!ISDOMAIN!"=="True" goto W_TS_RUN
echo.
echo [CANH BAO] May nay dang join Active Directory domain.
echo May join domain nen lay gio tu Domain Controller. Chi tiep tuc neu ban chac chan.
if defined SC_GUI goto W_TS_RUN
choice /C YN /M "Tiep tuc"
if errorlevel 2 exit /b
:W_TS_RUN
sc config w32time start= demand
net stop w32time
w32tm /config /manualpeerlist:"vn.pool.ntp.org time.google.com pool.ntp.org" /syncfromflags:manual /update
net start w32time
w32tm /resync /force
echo.
echo ===== TRANG THAI DONG BO - SOURCE =====
w32tm /query /status
echo.
echo ===== DANH SACH NTP PEERS =====
w32tm /query /peers
exit /b

:W_WU_OFF
echo Tat dich vu Windows Update...
sc config wuauserv start= disabled
net stop wuauserv
if %errorlevel% equ 0 (
    echo Da tat Windows Update thanh cong.
) else (
    echo Co the dich vu da dang tat san, hoac co loi. Ma loi: %errorlevel%
)
exit /b

:W_WU_ON
echo Bat lai dich vu Windows Update...
sc config wuauserv start= auto
net start wuauserv
if %errorlevel% equ 0 (
    echo Da bat lai Windows Update thanh cong.
) else (
    echo Co the Windows Update da dang chay san, hoac co loi. Ma loi: %errorlevel%
)
exit /b

:W_BITLOCKER
echo Se tat BitLocker va giai ma TAT CA o dia dang bat BitLocker.
if defined SC_GUI goto W_BL_GO
choice /C YN /M "Tiep tuc"
if errorlevel 2 exit /b
:W_BL_GO
echo.
for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    manage-bde -status %%D: >nul 2>&1
    if !errorlevel! equ 0 (
        echo Dang xu ly o %%D:
        manage-bde -protectors -disable %%D: >nul 2>&1
        manage-bde -off %%D: >nul 2>&1
        echo [OK] Da gui lenh xu ly BitLocker tren %%D:
        echo.
    )
)
echo Dang theo doi tien trinh giai ma...
timeout /t 3 >nul
:W_BL_LOOP
if not defined SC_GUI cls
echo ============================================================
echo                TIEN TRINH GIAI MA BITLOCKER
echo ============================================================
echo.
for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    manage-bde -status %%D: >nul 2>&1
    if !errorlevel! equ 0 (
        set "STATUS="
        set "ENC="
        set "DEC="
        for /f "tokens=2 delims=:" %%A in ('manage-bde -status %%D: ^| findstr /I /C:"Conversion Status"') do set "STATUS=%%A"
        for /f "tokens=2 delims=:" %%A in ('manage-bde -status %%D: ^| findstr /I /C:"Percentage Encrypted"') do set "ENC=%%A"
        set "ENC=!ENC: =!"
        set "ENC=!ENC:%%=!"
        for /f "tokens=1 delims=." %%B in ("!ENC!") do set /a DEC=100-%%B
        echo [%%D:]
        echo    Trang thai  : !STATUS!
        echo    Da giai ma  : !DEC!%%
        echo    Con ma hoa  : !ENC!%%
        echo.
    )
)
echo ============================================================
if defined SC_GUI echo Giai ma dang chay nen. Xem tien do o muc "Trang thai BitLocker".
if defined SC_GUI exit /b
echo Tu cap nhat sau 10 giay. Bam Q de quay lai menu.
echo ============================================================
choice /C RQ /T 10 /D R /N >nul
if errorlevel 2 exit /b
goto W_BL_LOOP

:: ============================================
::   7. FIX DEVICES AND APPS
:: ============================================
:M_DEV
set "BACK=M_DEV"
cls
echo ============== FIX DEVICES AND APPS ===================
echo.
echo   1. Sua loi am thanh / loa / tai nghe
echo   2. Sua loi camera laptop
echo   3. Sua ca am thanh va camera
echo   4. Fix loi Remote Desktop          (RDP)
echo   5. Fix popup Research              (Excel / Word / PowerPoint)
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-5): "
if "%c%"=="1" call :D_AUDIO & goto AFTER
if "%c%"=="2" call :D_CAMERA & goto AFTER
if "%c%"=="3" call :D_AUDIO & call :D_CAMERA & goto AFTER
if "%c%"=="4" call :D_RDP & goto AFTER
if "%c%"=="5" call :D_RESEARCH & goto AFTER
if "%c%"=="0" goto MAIN
goto M_DEV

:D_AUDIO
echo [!] Dang tien hanh sua loi am thanh toan dien...
echo - Dang dung dich vu am thanh...
net stop Audiosrv >nul 2>&1
net stop AudioEndpointBuilder >nul 2>&1
echo - Dang khoi dong lai driver phan cung...
powershell -NoProfile -Command "Get-PnpDevice -Class Media | Where-Object {$_.Status -eq 'OK'} | Restart-PnpDevice -Confirm:$false" >nul 2>&1
echo - Dang mo lai cac dich vu am thanh...
net start AudioEndpointBuilder >nul 2>&1
net start Audiosrv >nul 2>&1
echo Da sua xong am thanh. Hay kiem tra lai tieng.
exit /b

:D_CAMERA
echo [!] Dang tien hanh sua loi camera laptop...
echo - [1/5] Dang bat quyen truy cap camera - Privacy...
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam" /v Value /t REG_SZ /d Allow /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam" /v Value /t REG_SZ /d Allow /f >nul 2>&1
echo - [2/5] Dang dung dich vu camera - Windows Camera Frame Server...
net stop FrameServer /y >nul 2>&1
net stop FrameServerMonitor /y >nul 2>&1
echo - [3/5] Dang reset thiet bi camera...
powershell -NoProfile -Command "Get-PnpDevice -Class Camera,Image -PresentOnly -ErrorAction SilentlyContinue | Where-Object {$_.Status -eq 'OK'} | Restart-PnpDevice -Confirm:$false" >nul 2>&1
echo - [4/5] Dang mo lai dich vu camera...
net start FrameServer >nul 2>&1
net start FrameServerMonitor >nul 2>&1
echo - [5/5] Dang reset ung dung Windows Camera...
powershell -NoProfile -Command "Get-AppxPackage Microsoft.WindowsCamera | Reset-AppxPackage" >nul 2>&1
echo Da sua xong camera. Hay mo lai app dung camera.
echo Neu van loi: kiem tra phim tat camera Fn + F-key, nut khoa camera vat ly,
echo hoac cap nhat driver tu hang.
exit /b

:D_RDP
echo 1. Dang cap nhat Registry cho TermService...
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "DisplayName" /t REG_SZ /d "@%%SystemRoot%%\System32\termsrv.dll,-268" /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "ErrorControl" /t REG_DWORD /d 1 /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "ImagePath" /t REG_EXPAND_SZ /d "%%SystemRoot%%\System32\svchost.exe -k NetworkServiceNull" /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "ObjectName" /t REG_SZ /d "NT Authority\NetworkService" /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "Start" /t REG_DWORD /d 2 /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "Type" /t REG_DWORD /d 32 /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService" /v "Description" /t REG_SZ /d "@%%SystemRoot%%\System32\termsrv.dll,-269" /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\TermService\Parameters" /v "ServiceDll" /t REG_EXPAND_SZ /d "%%SystemRoot%%\System32\termsrv.dll" /f
echo.
echo 2. Dang bat tinh nang Remote Desktop trong System...
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v "fDenyTSConnections" /t REG_DWORD /d 0 /f
echo.
echo 3. Dang mo port Remote Desktop trong Windows Firewall...
:: Dung ten nhom khong phu thuoc ngon ngu Windows (netsh group="remote desktop" chi chay tren ban tieng Anh)
powershell -NoProfile -Command "Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752'"
echo.
echo 4. Dang quet va khoi phuc file he thong - System File Checker...
sfc /scannow
echo.
echo 5. Dang thiet lap va khoi chay lai Service TermService...
sc config TermService start= auto
net start TermService
echo.
echo HOAN THANH! Vui long khoi dong lai may tinh.
exit /b

:D_RESEARCH
echo Dang tim cac ung dung Office dang mo - Excel, Word, PowerPoint...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$apps='Excel.Application','Word.Application','PowerPoint.Application'; $found=$false; foreach($a in $apps){ try{ $app=[Runtime.InteropServices.Marshal]::GetActiveObject($a); $found=$true; foreach($n in 'Research','Thesaurus'){ try{ $app.CommandBars.Item($n).Visible=$false }catch{} }; Write-Host ('Da thu tat Research/Thesaurus trong: ' + $a) }catch{} }; if(-not $found){ Write-Host 'Khong tim thay ung dung Office nao dang mo. Hay mo file bi loi truoc roi chay lai.' }"
echo.
echo Hay kiem tra lai thao tac click trong file Excel.
exit /b

:: ============================================
::   8. REMOVE SOFTWARE
:: ============================================
:M_REMOVE
set "BACK=M_REMOVE"
cls
echo ================= REMOVE SOFTWARE =====================
echo.
echo   1. Go Microsoft Edge               (che do ep buoc)
echo   2. Go hoan toan Microsoft Office
echo.
echo   0. Quay lai
echo =======================================================
set "c="
set /p c="Chon (0-2): "
if "%c%"=="1" call :X_EDGE & goto AFTER
if "%c%"=="2" call :X_OFFICE & goto AFTER
if "%c%"=="0" goto MAIN
goto M_REMOVE

:X_EDGE
set "LOG=%OUTDIR%\go_edge_log_v3.txt"
echo Go Edge v3 - %date% %time% > "%LOG%"
echo ============================================
echo   GO EDGE - CHE DO EP BUOC
echo ============================================
echo Script se: doi tam vung sang Ireland, go Edge,
echo neu con thi cuong che xoa file, roi khoi phuc vung.
echo Khuyen nghi tao Restore Point truoc.
echo.
if defined SC_GUI goto X_EDGE_GO
choice /C YN /M "Tiep tuc"
if errorlevel 2 exit /b
:X_EDGE_GO

echo Tao diem khoi phuc...
powershell -NoProfile -Command "Enable-ComputerRestore -Drive 'C:\' -ErrorAction SilentlyContinue; Checkpoint-Computer -Description 'Truoc khi go Edge' -RestorePointType MODIFY_SETTINGS -ErrorAction SilentlyContinue" >> "%LOG%" 2>&1

set "ORIG_NATION="
set "ORIG_NAME="
for /f "tokens=3" %%a in ('reg query "HKCU\Control Panel\International\Geo" /v Nation 2^>nul ^| find "Nation"') do set "ORIG_NATION=%%a"
for /f "tokens=3" %%a in ('reg query "HKCU\Control Panel\International\Geo" /v Name 2^>nul ^| find "Name"') do set "ORIG_NAME=%%a"
echo Vung goc: Nation=!ORIG_NATION! Name=!ORIG_NAME! >> "%LOG%"

echo Doi tam vung sang Ireland...
reg add "HKCU\Control Panel\International\Geo" /v Nation /t REG_SZ /d 68 /f >> "%LOG%" 2>&1
reg add "HKCU\Control Panel\International\Geo" /v Name /t REG_SZ /d IE /f >> "%LOG%" 2>&1

taskkill /F /IM msedge.exe >nul 2>&1
taskkill /F /IM MicrosoftEdgeUpdate.exe >nul 2>&1
sc stop edgeupdate >nul 2>&1
sc stop edgeupdatem >nul 2>&1
sc stop MicrosoftEdgeElevationService >nul 2>&1

reg add "HKLM\SOFTWARE\Microsoft\EdgeUpdate" /v AllowUninstall /t REG_DWORD /d 1 /f >> "%LOG%" 2>&1
reg add "HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate" /v AllowUninstall /t REG_DWORD /d 1 /f >> "%LOG%" 2>&1

set "SETUP="
for /d %%i in ("%ProgramFiles(x86)%\Microsoft\Edge\Application\*") do (
    if exist "%%i\Installer\setup.exe" set "SETUP=%%i\Installer\setup.exe"
)
for /d %%i in ("%ProgramFiles%\Microsoft\Edge\Application\*") do (
    if exist "%%i\Installer\setup.exe" set "SETUP=%%i\Installer\setup.exe"
)
echo SETUP=!SETUP! >> "%LOG%"

if not defined SETUP goto X_EDGE_CHECK
echo Chay setup.exe go cai dat...
"!SETUP!" --uninstall --system-level --verbose-logging --force-uninstall >> "%LOG%" 2>&1
echo Ma thoat setup: !errorlevel! >> "%LOG%"
echo Ma thoat setup: !errorlevel!
timeout /t 5 /nobreak >nul

:X_EDGE_CHECK
set "EDGE86=%ProgramFiles(x86)%\Microsoft\Edge"
set "EDGE64=%ProgramFiles%\Microsoft\Edge"
if exist "%EDGE86%\Application\msedge.exe" goto X_EDGE_FORCE
if exist "%EDGE64%\Application\msedge.exe" goto X_EDGE_FORCE
goto X_EDGE_CLEANUP

:X_EDGE_FORCE
echo.
echo Van con Edge - dang cuong che xoa file...
taskkill /F /IM msedge.exe >nul 2>&1
for %%D in ("%EDGE86%" "%EDGE64%") do (
    if exist %%D (
        takeown /f %%D /r /d y >> "%LOG%" 2>&1
        icacls %%D /grant Administrators:F /t /c /q >> "%LOG%" 2>&1
        rd /s /q %%D >> "%LOG%" 2>&1
    )
)

:X_EDGE_CLEANUP
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f >> "%LOG%" 2>&1
reg delete "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" /f >> "%LOG%" 2>&1
del /f /q "%PUBLIC%\Desktop\Microsoft Edge.lnk" >nul 2>&1
del /f /q "%USERPROFILE%\Desktop\Microsoft Edge.lnk" >nul 2>&1
del /f /q "%ProgramData%\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk" >nul 2>&1
del /f /q "%AppData%\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk" >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\EdgeUpdate" /v DoNotUpdateToEdgeWithChromium /t REG_DWORD /d 1 /f >nul 2>&1

if defined ORIG_NATION reg add "HKCU\Control Panel\International\Geo" /v Nation /t REG_SZ /d !ORIG_NATION! /f >> "%LOG%" 2>&1
if defined ORIG_NAME reg add "HKCU\Control Panel\International\Geo" /v Name /t REG_SZ /d !ORIG_NAME! /f >> "%LOG%" 2>&1
echo Da khoi phuc vung goc.

echo.
echo === KET QUA ===
if exist "%EDGE86%\Application\msedge.exe" goto X_EDGE_STILL
if exist "%EDGE64%\Application\msedge.exe" goto X_EDGE_STILL
echo [OK] Edge da bi go. Hay khoi dong lai may.
goto X_EDGE_END
:X_EDGE_STILL
echo [X] Edge VAN CON. Gui file go_edge_log_v3.txt de duoc ho tro.
:X_EDGE_END
echo Log: %LOG%
exit /b

:X_OFFICE
echo ============================================================
echo   GO BO HOAN TOAN MICROSOFT OFFICE - khong can khoi dong lai
echo ============================================================
echo.
echo CANH BAO: Script se xoa Office va du lieu cau hinh Office
echo - profile Outlook, tuy chinh, cache...
echo File tai lieu cua ban - Word, Excel, PST trong Documents... - KHONG bi xoa.
echo.
if defined SC_GUI goto X_OFFICE_GO
set "CONFIRM="
set /p CONFIRM="Nhap Y de tiep tuc: "
if /i not "%CONFIRM%"=="Y" (
    echo Da huy.
    exit /b
)
:X_OFFICE_GO

echo.
echo [1/5] Dang tat cac ung dung Office...
for %%P in (WINWORD EXCEL POWERPNT OUTLOOK ONENOTE ONENOTEM MSACCESS MSPUB VISIO WINPROJ lync teams msoia MSOSYNC OfficeC2RClient AppVShNotify integrator) do (
    taskkill /f /im %%P.exe >nul 2>&1
)

echo [2/5] Dang go cai dat cac san pham Office - co the mat vai phut...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText('%~f0'); $i=$s.LastIndexOf('#PSSTART'); Invoke-Expression $s.Substring($i)"

echo [3/5] Dang xoa dich vu Office...
for %%S in (ClickToRunSvc ose ose64 OfficeSvc) do (
    sc stop %%S >nul 2>&1
    sc delete %%S >nul 2>&1
)

echo [4/5] Dang xoa tac vu theo lich cua Office...
for /f "tokens=1 delims=," %%T in ('schtasks /query /fo csv /nh 2^>nul ^| findstr /i "\\Microsoft\\Office\\"') do (
    schtasks /delete /tn %%~T /f >nul 2>&1
)

echo [5/5] Dang don dep thu muc va registry con sot lai...
for %%D in (
    "%ProgramFiles%\Microsoft Office"
    "%ProgramFiles%\Microsoft Office 15"
    "%ProgramFiles(x86)%\Microsoft Office"
    "%ProgramFiles(x86)%\Microsoft Office 15"
    "%CommonProgramFiles%\Microsoft Shared\ClickToRun"
    "%CommonProgramFiles%\Microsoft Shared\OFFICE16"
    "%CommonProgramFiles%\Microsoft Shared\OFFICE15"
    "%CommonProgramFiles(x86)%\Microsoft Shared\OFFICE16"
    "%CommonProgramFiles(x86)%\Microsoft Shared\OFFICE15"
    "%ProgramData%\Microsoft\Office"
    "%ProgramData%\Microsoft\ClickToRun"
    "%ProgramData%\Microsoft\OfficeSoftwareProtectionPlatform"
    "%ProgramData%\Microsoft\Windows\Start Menu\Programs\Microsoft Office Tools"
    "%LocalAppData%\Microsoft\Office"
    "%LocalAppData%\Microsoft\OneNote"
    "%LocalAppData%\Microsoft\Outlook"
    "%AppData%\Microsoft\Office"
    "%AppData%\Microsoft\Outlook"
) do (
    if exist %%D rd /s /q %%D >nul 2>&1
)

for %%N in (Word Excel PowerPoint Outlook OneNote Access Publisher "Microsoft Teams classic") do (
    del /f /q "%ProgramData%\Microsoft\Windows\Start Menu\Programs\%%~N.lnk" >nul 2>&1
    del /f /q "%AppData%\Microsoft\Windows\Start Menu\Programs\%%~N.lnk" >nul 2>&1
)

for %%K in (
    "HKLM\SOFTWARE\Microsoft\Office"
    "HKLM\SOFTWARE\WOW6432Node\Microsoft\Office"
    "HKLM\SOFTWARE\Microsoft\AppVISV"
    "HKLM\SOFTWARE\Microsoft\ClickToRun"
    "HKLM\SOFTWARE\Policies\Microsoft\Office"
    "HKCU\Software\Microsoft\Office"
    "HKCU\Software\Policies\Microsoft\Office"
    "HKLM\SYSTEM\CurrentControlSet\Services\ClickToRunSvc"
) do (
    reg delete %%K /f >nul 2>&1
)

echo.
echo HOAN TAT. Office da duoc go bo, khong can khoi dong lai.
echo Neu van thay icon Office trong Start Menu, hay dang xuat
echo hoac chay lai Explorer o muc Boost PC Performance de lam moi.
exit /b

:END
echo Cam on ban da su dung All-in-One PC Troubleshooter!
timeout /t 2 >nul
exit

#PSSTART
$ErrorActionPreference = 'SilentlyContinue'
$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
$pattern = '^(Microsoft (Office|365|Visio|Project)|Microsoft 365)'

function Get-OfficeApps {
    Get-ItemProperty $keys | Where-Object { $_.DisplayName -match $pattern -and $_.UninstallString } |
        Sort-Object UninstallString -Unique
}

$apps = Get-OfficeApps
if (-not $apps) { Write-Host '  Khong tim thay Office trong danh sach cai dat (se chi don dep file con sot).'; return }

foreach ($a in $apps) {
    $u = $a.UninstallString
    Write-Host ("  Dang go: " + $a.DisplayName)
    if ($u -match 'OfficeClickToRun') {
        $exe  = (($u -split '\.exe', 2)[0] + '.exe').Trim('"').Trim()
        $rest = (($u -split '\.exe"?', 2)[1]).Trim()
        Start-Process -FilePath $exe -ArgumentList ($rest + ' DisplayLevel=False forceappshutdown=True') -Wait
    }
    elseif ($u -match '\{[0-9A-Fa-f\-]{36}\}') {
        Start-Process -FilePath 'msiexec.exe' -ArgumentList ('/x ' + $matches[0] + ' /qn /norestart') -Wait
    }
}

# Cho Click-to-Run go xong (toi da 10 phut), khong yeu cau restart
$timeout = (Get-Date).AddMinutes(10)
while ((Get-Date) -lt $timeout) {
    $left = Get-OfficeApps | Where-Object { $_.UninstallString -match 'OfficeClickToRun' }
    if (-not $left) { break }
    Start-Sleep -Seconds 5
}
