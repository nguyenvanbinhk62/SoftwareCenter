@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Cau hinh Windows tu dong - All in one

:: =====================================================================
:: TUY CHON: 1 = chay, 0 = bo qua. Sua o day neu muon tat muc nao do.
:: =====================================================================
set OPT_UI=1
set OPT_PRIVACY=1
set OPT_NOTIFY=1
set OPT_BROWSER=1
set OPT_POWER=1
set OPT_DEFRAG=1
set OPT_LMAUTH=1
set OPT_NLA=1
set OPT_WUPDATE=1
set OPT_SHADOW=1
set OPT_IPV6=1
set OPT_PAC=1
set OPT_NETREFRESH=1
set OPT_NTP=1
set OPT_ONEDRIVE=1
set OPT_APPS=1
set OPT_GPUPDATE=1

:: =====================================================================
:: KIEM TRA QUYEN ADMIN (tu nang quyen neu chua co)
:: Luu y: hay chay bang chinh tai khoan dang dang nhap (Run as administrator)
:: de cac thiet lap HKCU ap dung dung cho user do.
:: =====================================================================
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Can quyen Admin. Dang nang quyen...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set TOTAL=0
set CNT_OK=0
set CNT_FAIL=0
set CNT_SKIP=0
set "LOG=%OUTDIR%\Setup_Result.txt"

echo ==================================================
echo   BAT DAU CAU HINH WINDOWS
echo ==================================================
echo.

:: ---------- Buoc 1: Giao dien, Start, Taskbar, Explorer ----------
call :runsec "%OPT_UI%" "Giao dien, Start, Taskbar, Explorer" sec_ui

:: ---------- Buoc 2: Rieng tu, thong bao, trinh duyet ----------
call :runsec "%OPT_PRIVACY%" "Rieng tu va bao mat" sec_privacy
call :runsec "%OPT_NOTIFY%" "Thong bao va man hinh khoa" sec_notify
call :runsec "%OPT_BROWSER%" "Internet Options" sec_browser

:: ---------- Buoc 3: Nguon dien, o dia ----------
call :runsec "%OPT_POWER%" "Cai dat nguon dien" sec_power
call :runsec "%OPT_DEFRAG%" "Tat toi uu hoa o dia theo lich" sec_defrag

:: ---------- Buoc 4: He thong va bao mat ----------
call :runsec "%OPT_LMAUTH%" "LAN Manager authentication level" sec_lmauth
call :runsec "%OPT_NLA%" "Tat NLA active probing" sec_nla
call :runsec "%OPT_WUPDATE%" "Microsoft Update va dich vu Windows Update" sec_wupdate
call :runsec "%OPT_SHADOW%" "Shadow Storage o C: 13.5GB" sec_shadow

:: ---------- Buoc 5: Mang ----------
call :runsec "%OPT_IPV6%" "Tat IPv6 tren card vat ly" sec_ipv6
call :runsec "%OPT_PAC%" "Dat dia chi PAC proxy" sec_pac
call :runsec "%OPT_NETREFRESH%" "DNS dong va lam moi IP" sec_netrefresh

:: ---------- Buoc 6: Dong bo gio, can co mang nen chay sau buoc 5 ----------
call :runsec "%OPT_NTP%" "Dong bo gio NTP vn.pool.ntp.org" sec_ntp

:: ---------- Buoc 7: Go OneDrive va ung dung, cham nen de cuoi ----------
call :runsec "%OPT_ONEDRIVE%" "Go OneDrive" sec_onedrive
call :runsec "%OPT_APPS%" "Go ung dung khong mong muon" sec_apps

:: ---------- Buoc 8: Ap dung chinh sach ----------
call :runsec "%OPT_GPUPDATE%" "Ap dung chinh sach gpupdate" sec_gpupdate

:: =====================================================================
:: BANG KET QUA
:: =====================================================================
call :summary

:: ---------- Buoc cuoi: xac nhan khoi dong lai ----------
echo.
if %CNT_FAIL% gtr 0 echo CHU Y: con muc bi LOI o tren. Nen kiem tra lai truoc khi khoi dong lai.
if %CNT_FAIL% gtr 0 echo.
if defined SC_GUI goto :noreboot
choice /c YN /n /m "Khoi dong lai may ngay bay gio? [Y = Co, N = De sau]: "
if errorlevel 2 goto :noreboot
echo May se khoi dong lai sau 10 giay. Go "shutdown /a" de huy.
shutdown /r /t 10 /c "Hoan tat cau hinh Windows"
goto :end

:noreboot
echo.
echo Ban chon khoi dong lai sau. Dang khoi dong lai Explorer de ap dung giao dien...
taskkill /f /im explorer.exe >nul 2>&1
start explorer.exe
echo Mot so thay doi chi co hieu luc day du sau khi khoi dong lai may.
pause
goto :end

:end
endlocal
exit /b


:: =====================================================================
:: HAM HO TRO
:: =====================================================================

:: Chay mot khoi lenh va ghi nhan ket qua: runsec "bat/tat" "ten muc" ten_khoi
:runsec
set "RS_ON=%~1"
set "RS_NAME=%~2"
set "RS_SUB=%~3"
set /a TOTAL+=1
set "RES_!TOTAL!_NAME=!RS_NAME!"
set "RES_!TOTAL!_DETAIL="
if not "!RS_ON!"=="1" (
    set "RES_!TOTAL!_ST=[BO QUA ]"
    set "RES_!TOTAL!_DETAIL=da tat trong OPT"
    set /a CNT_SKIP+=1
    exit /b
)
set SEC_ERR=0
echo [!TOTAL!] !RS_NAME!
call :!RS_SUB!
if !SEC_ERR! gtr 0 (
    set "RES_!TOTAL!_ST=[  LOI  ]"
    set "RES_!TOTAL!_DETAIL=!SEC_ERR! lenh bao loi"
    set /a CNT_FAIL+=1
) else (
    set "RES_!TOTAL!_ST=[  OK   ]"
    set /a CNT_OK+=1
)
exit /b

:: Chay lenh reg, dem loi
:rg
reg %* >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:: Chay lenh bat ky, dem loi
:x
%* >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:: In bang ket qua va ghi ra file Setup_Result.txt
:summary
echo.
echo ==================================================
echo   KET QUA THUC HIEN
echo ==================================================
echo Ket qua thuc hien %date% %time% > "%LOG%" 2>nul
for /l %%i in (1,1,%TOTAL%) do (
    if "!RES_%%i_DETAIL!"=="" (
        echo   !RES_%%i_ST!  !RES_%%i_NAME!
        echo   !RES_%%i_ST!  !RES_%%i_NAME! >> "%LOG%" 2>nul
    ) else (
        echo   !RES_%%i_ST!  !RES_%%i_NAME!  - !RES_%%i_DETAIL!
        echo   !RES_%%i_ST!  !RES_%%i_NAME!  - !RES_%%i_DETAIL! >> "%LOG%" 2>nul
    )
)
echo --------------------------------------------------
echo   Thanh cong: %CNT_OK%   Loi: %CNT_FAIL%   Bo qua: %CNT_SKIP%   Tong: %TOTAL%
echo   Thanh cong: %CNT_OK%   Loi: %CNT_FAIL%   Bo qua: %CNT_SKIP%   Tong: %TOTAL% >> "%LOG%" 2>nul
echo --------------------------------------------------
if %CNT_FAIL% gtr 0 (
    echo   Cac muc LOI can kiem tra lai:
    for /l %%i in (1,1,%TOTAL%) do (
        if "!RES_%%i_ST!"=="[  LOI  ]" echo     - !RES_%%i_NAME!
    )
)
echo   Ket qua cung duoc luu tai: %LOG%
exit /b


:: =====================================================================
:: CAC KHOI LENH
:: =====================================================================

:sec_ui
:: Hien icon This PC va User Files tren Desktop
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{59031a47-3f72-44a7-89c5-5595fe6b30ee}" /t REG_DWORD /d 0 /f
:: Mo Explorer vao This PC
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v LaunchTo /t REG_DWORD /d 1 /f
:: Hieu ung hinh anh va font smoothing
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" /v VisualFXSetting /t REG_DWORD /d 2 /f
call :rg add "HKCU\Control Panel\Desktop" /v FontSmoothing /t REG_SZ /d 2 /f
call :rg add "HKCU\Control Panel\Desktop" /v FontSmoothingType /t REG_DWORD /d 2 /f
call :rg add "HKCU\Control Panel\Desktop" /v FontSmoothingGamma /t REG_DWORD /d 1500 /f
call :rg add "HKCU\Control Panel\Desktop" /v FontSmoothingOrientation /t REG_DWORD /d 1 /f
:: Tat animation cho may nhe hon
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ListviewAlphaSelect /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ListviewShadow /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v TaskbarAnimations /t REG_DWORD /d 0 /f
call :rg add "HKCU\Control Panel\Desktop" /v DragFullWindows /t REG_SZ /d 0 /f
call :rg add "HKCU\Control Panel\Desktop\WindowMetrics" /v MinAnimate /t REG_SZ /d 0 /f
call :rg add "HKCU\Control Panel\Desktop" /v SmoothScroll /t REG_DWORD /d 0 /f
:: Taskbar: canh trai, tat Copilot, Task View, Widgets, an o Search
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v TaskbarAl /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ShowCopilotButton /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ShowTaskViewButton /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v TaskbarDa /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v SearchboxTaskbarMode /t REG_DWORD /d 0 /f
:: Start menu: tat recently added, recently opened
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v Start_TrackProgs /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v Start_TrackDocs /t REG_DWORD /d 0 /f
:: Menu chuot phai kieu cu cua Windows 10
call :rg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /f /ve
exit /b

:sec_privacy
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" /v Enabled /t REG_DWORD /d 0 /f
call :rg add "HKCU\Control Panel\International\User Profile" /v HttpAcceptLanguageOptOut /t REG_DWORD /d 1 /f
call :rg add "HKCU\Software\Microsoft\Siuf\Rules" /v NumberOfSIUFInPeriod /t REG_DWORD /d 0 /f
:: Communicate with unpaired devices
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\bluetoothSync" /v Value /t REG_SZ /d Deny /f
:: Tat goi y, de xuat trong Settings, Start va Notifications
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v SubscribedContent-338387Enabled /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v SubscribedContent-338389Enabled /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v SubscribedContent-310093Enabled /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" /v SubscribedContent-353698Enabled /t REG_DWORD /d 0 /f
exit /b

:sec_notify
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v NOC_GLOBAL_SETTING_ALLOW_NOTIFICATION_SOUND /t REG_DWORD /d 0 /f
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" /v NOC_GLOBAL_SETTING_SUPPRESS_TOASTS_LOCKSCREEN /t REG_DWORD /d 1 /f
call :rg add "HKCU\Software\Policies\Microsoft\Windows\System" /v DisableLockScreenAppNotifications /t REG_DWORD /d 1 /f
call :rg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\System" /v DisableLockScreenAppNotifications /t REG_DWORD /d 1 /f
exit /b

:sec_browser
:: Bo chon Send URL path as UTF-8
call :rg add "HKCU\Software\Microsoft\Internet Explorer\Main" /v SendURLPathAsUTF8 /t REG_DWORD /d 0 /f
:: Internet zone: cho phep tai file, gia tri 1803 = 0
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings\Zones\3" /v 1803 /t REG_DWORD /d 0 /f
exit /b

:sec_power
call :x powercfg /SETACVALUEINDEX SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 0
call :x powercfg /SETDCVALUEINDEX SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 0
call :x powercfg /SETACVALUEINDEX SCHEME_CURRENT SUB_BUTTONS SBUTTONACTION 0
call :x powercfg /SETDCVALUEINDEX SCHEME_CURRENT SUB_BUTTONS SBUTTONACTION 0
call :x powercfg /SETACVALUEINDEX SCHEME_CURRENT SUB_BUTTONS LIDACTION 0
call :x powercfg /SETDCVALUEINDEX SCHEME_CURRENT SUB_BUTTONS LIDACTION 0
call :x powercfg /change monitor-timeout-ac 0
call :x powercfg /change monitor-timeout-dc 0
call :x powercfg /change standby-timeout-ac 0
call :x powercfg /change standby-timeout-dc 0
call :x powercfg /change disk-timeout-ac 0
call :x powercfg /change disk-timeout-dc 0
call :x powercfg -SetActive SCHEME_CURRENT
exit /b

:sec_defrag
schtasks /Change /TN "Microsoft\Windows\Defrag\ScheduledDefrag" /Disable >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:sec_lmauth
call :rg add "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" /v LmCompatibilityLevel /t REG_DWORD /d 0 /f
exit /b

:sec_nla
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet" /v EnableActiveProbing /t REG_DWORD /d 0 /f
exit /b

:sec_wupdate
call :rg add "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" /v AllowMicrosoftUpdateService /t REG_DWORD /d 1 /f
net stop wuauserv >nul 2>&1
net start wuauserv >nul 2>&1
exit /b

:sec_shadow
:: 13.5GB = 13824MB
vssadmin resize shadowstorage /for=C: /on=C: /maxsize=13824MB >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:sec_ipv6
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { Get-NetAdapter -Physical | ForEach-Object { Disable-NetAdapterBinding -Name $_.Name -ComponentID ms_tcpip6 -ErrorAction Stop } } catch { exit 1 }" >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:sec_pac
call :rg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v AutoConfigURL /t REG_SZ /d "http://pac.kcps1.fujikin.co.jp/proxy.pac" /f
exit /b

:sec_netrefresh
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v DisableDynamicUpdate /t REG_DWORD /d 0 /f
ipconfig /release >nul 2>&1
ipconfig /renew >nul 2>&1 || set /a SEC_ERR+=1
ipconfig /registerdns >nul 2>&1 || set /a SEC_ERR+=1
echo     Cho mang on dinh 8 giay...
timeout /t 8 /nobreak >nul
exit /b

:sec_ntp
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\W32Time\Parameters" /v NtpServer /t REG_SZ /d "vn.pool.ntp.org,0x9" /f
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\W32Time\Parameters" /v Type /t REG_SZ /d NTP /f
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\NtpClient" /v SpecialPollInterval /t REG_DWORD /d 3600 /f
call :rg add "HKLM\SYSTEM\CurrentControlSet\Services\W32Time\Config" /v AnnounceFlags /t REG_DWORD /d 5 /f
net stop w32time >nul 2>&1
net start w32time >nul 2>&1
timeout /t 3 /nobreak >nul
w32tm /config /update >nul 2>&1
w32tm /resync >nul 2>&1 || set /a SEC_ERR+=1
exit /b

:sec_onedrive
taskkill /f /im OneDrive.exe >nul 2>&1
if exist "%SystemRoot%\SysWOW64\OneDriveSetup.exe" (
    "%SystemRoot%\SysWOW64\OneDriveSetup.exe" /uninstall || set /a SEC_ERR+=1
) else if exist "%SystemRoot%\System32\OneDriveSetup.exe" (
    "%SystemRoot%\System32\OneDriveSetup.exe" /uninstall || set /a SEC_ERR+=1
) else (
    echo     Khong tim thay OneDriveSetup.exe, co the da duoc go truoc do.
)
exit /b

:sec_apps
echo     Buoc nay co the mat vai phut...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f=0; $apps='*Xbox*','*zune*','*bing*','*MixedReality*','*Officehub*','*YourPhone*','*Spotify*','*Disney*','*GetHelp*','*Getstarted*','*Clipchamp*','*MicrosoftTeams*','*Solitaire*','*GamingApp*','*FeedbackHub*'; foreach ($a in $apps) { try { Get-AppxPackage $a | Remove-AppxPackage -ErrorAction Stop; Write-Host '    Da xu ly' $a } catch { $f++; Write-Host '    Khong go duoc' $a } }; exit $f" || set /a SEC_ERR+=1
exit /b

:sec_gpupdate
echo N| gpupdate /force >nul 2>&1 || set /a SEC_ERR+=1
exit /b
