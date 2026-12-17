@echo off
cd /d "%~dp0"
rem Dong goi assets\ thanh assets.pack (nen) de file exe nho hon
go run ./pack
if errorlevel 1 (echo Loi dong goi assets & pause & exit /b 1)
set GOOS=windows
set GOARCH=amd64
set CGO_ENABLED=0
go build -trimpath -ldflags "-H=windowsgui -s -w" -o SoftwareCenter.exe .
if errorlevel 1 (echo Build loi & pause & exit /b 1)
echo Da build: SoftwareCenter.exe
pause
