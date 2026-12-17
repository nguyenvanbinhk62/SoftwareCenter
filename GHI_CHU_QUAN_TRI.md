# Ghi chú quản trị Software Center (chỉ dành cho IT, không hiển thị trong ứng dụng)

## Tài khoản trang Quản trị
- Mặc định: **admin / admin**. Sau khi đăng nhập, đổi mật khẩu ở mục "4. Tài khoản quản trị".
- Mật khẩu lưu dạng băm PBKDF2-SHA256 (100.000 vòng) trong `%ProgramData%\SoftwareCenter\admin.json`.
  Thư mục này chỉ Administrators/SYSTEM sửa được, Users chỉ đọc.
- **Quên mật khẩu:** xóa file `%ProgramData%\SoftwareCenter\admin.json` (cần quyền Administrator trên máy đó),
  mở lại trang Quản trị, đăng nhập lại bằng admin / admin rồi đổi mật khẩu mới.
  Lệnh nhanh (PowerShell chạy quyền Admin): `Remove-Item "$env:ProgramData\SoftwareCenter\admin.json"`
- Mật khẩu là theo từng máy (mỗi máy có file admin.json riêng).

## Dữ liệu trên máy
| Đường dẫn | Nội dung |
|---|---|
| `%ProgramData%\SoftwareCenter\inventory.json` | Cấu hình kiểm kê (bản trên máy) |
| `%ProgramData%\SoftwareCenter\server.txt` | Địa chỉ máy Admin đã nhớ (`\\IP\SoftwareCenter$`) |
| `%ProgramData%\SoftwareCenter\settings.json` | Ngôn ngữ giao diện |
| `%ProgramData%\SoftwareCenter\ai.json` | Cấu hình Trợ lý AI (nhà cung cấp, model, API key mã hóa DPAPI). Chỉ Administrators/SYSTEM đọc được |
| `%ProgramData%\SoftwareCenter\Logs` | Log các tác vụ (giữ 150 file gần nhất) |
| `%ProgramData%\SoftwareCenter\Quarantine` | File macro đã cách ly + `manifest.csv` (SHA256, vị trí gốc) |
| `%ProgramData%\SoftwareCenter\MacroGuard` | `guard.log` của Auto Guard, lịch sử quét |
| `C:\SoftwareCenterShare` (chỉ máy Admin) | Share `SoftwareCenter$`: `Config\inventory.json`, `KetQua\*.csv` |
| `Desktop\SoftwareCenter` | File kết quả của các công cụ |

## Xử lý sự cố
- Đổi máy Admin: trên máy mới bấm "Chia sẻ từ máy này" rồi xuất lại SoftwareCenter.exe; máy cũ có thể xóa share bằng `Remove-SmbShare -Name 'SoftwareCenter$'`.
- Máy người dùng đang nhớ sai máy Admin: xóa `%ProgramData%\SoftwareCenter\server.txt`.
- Trợ lý AI về lại chế độ offline: Quản trị > 5. Trợ lý AI > chọn Offline > Lưu, hoặc xóa `%ProgramData%\SoftwareCenter\ai.json`.
- Trợ lý AI báo "Không kết nối được AI online": bấm *Kiểm tra kết nối* trong Quản trị để xem lỗi (key sai, model sai, proxy chặn). Máy sau proxy công ty dùng thông tin đăng nhập Windows hiện tại để qua proxy.
- Tắt Auto Guard bằng lệnh: `Unregister-ScheduledTask -TaskName 'SoftwareCenter Macro Guard' -Confirm:$false`
