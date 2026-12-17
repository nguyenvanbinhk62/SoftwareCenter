#!/bin/sh
# Build SoftwareCenter.exe (chạy được trên Linux/macOS/Windows có Go 1.24+)
set -e
cd "$(dirname "$0")"
# .ps1 phải có ĐÚNG MỘT BOM UTF-8 (PowerShell 5.1 cần BOM để đọc tiếng Việt; BOM thừa làm hỏng lệnh đầu tiên)
for f in assets/*.ps1; do
  h=$(head -c 6 "$f" | od -An -tx1 | tr -d ' \n')
  case "$h" in efbbbfefbbbf*) echo "LOI: $f co 2 BOM"; exit 1;; efbbbf*) ;; *) echo "LOI: $f thieu BOM UTF-8"; exit 1;; esac
done
# Đóng gói assets/ thành assets.pack (nén) để file exe nhỏ hơn
go run ./pack
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-H=windowsgui -s -w" -o SoftwareCenter.exe .
echo "Done: SoftwareCenter.exe"
