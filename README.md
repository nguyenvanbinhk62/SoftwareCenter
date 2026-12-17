# Software Center 3.1

Công cụ IT tất cả-trong-một cho Windows 10/11: thông tin máy, cài phần mềm, mạng, dọn dẹp, sửa chữa, Office/Outlook, bảo mật, macro Office (SC Macro Guard), sao lưu/chuyển máy, kiểm kê, tối ưu Windows 11, gỡ cài đặt. Giao diện Tiếng Việt / English.

## Cấu trúc

```
main.go                     Launcher (Go): xin quyền Admin, giải nén script, mở giao diện. Không hiện console.
pack/main.go                Đóng gói assets/ thành assets.pack (nén deflate) trước khi build
assets.pack                 File sinh ra khi build (go run ./pack), được nhúng vào exe
rsrc_windows_amd64.syso     Icon + manifest + thông tin phiên bản (biên dịch từ res/)
res/                        app.ico, app.manifest, app.rc
build.sh / build.bat        Lệnh build
assets/
  main.ps1                  Giao diện WPF, bộ chạy tác vụ ngầm + thông báo, Tổng quan hệ thống, Quản trị
  ai.ps1                    Trợ lý AI: hiểu yêu cầu bằng lời, liệt kê và chạy công cụ có sẵn (offline + AI online)
  ai_bot.png                Ảnh robot của Trợ lý AI (nền trong suốt)
  tools.ps1                 Các công cụ (mạng, dọn dẹp, sửa chữa, Office, bảo mật, sao lưu, phần cứng, Windows...)
  mguard.ps1                SC Macro Guard: quét/chấm điểm/làm sạch/cách ly macro, Auto Guard
  install.ps1               Cài phần mềm hàng loạt qua Winget (tự sửa Winget), chạy ngầm
  inventory.ps1             Kiểm kê máy (dùng chung cho app và file .exe phát cho người dùng)
  lang/en.txt               Bản dịch tiếng Anh (Tiếng Việt <TAB> English) - thêm ngôn ngữ khác theo cùng định dạng
  app.ico                   Icon dùng cho cửa sổ, hộp thoại, thông báo
  *.bat, Win11Debloat/, tools/ (FastCopy, UniKey)
```

## Thay đổi ở bản 3.1: Trợ lý AI

**Trợ lý AI** là nút robot nổi ở **góc phải dưới** cửa sổ (không nằm trên thanh bên). Bấm vào (hoặc **Ctrl+K**) thì khung chat bật lên ngay tại góc đó, đè lên trang đang mở; bấm lại, nút thu nhỏ hoặc **Esc** để ẩn, cuộc trò chuyện vẫn giữ nguyên. Khi khung đang ẩn mà có trả lời/kết quả mới, nút robot hiện chấm đỏ. Nút ⤢ trên đầu khung để mở rộng khung chat. Người dùng gõ yêu cầu bằng lời, ví dụ *"mạng chậm quá, kiểm tra giúp rồi cài Zalo"*, trợ lý:
1. **Liệt kê** các công cụ có sẵn phù hợp, xếp theo thứ tự nên chạy (chẩn đoán trước, sửa sau), mỗi mục có mô tả, lý do, cảnh báo và ô nhập giá trị đã điền sẵn (IP, ổ đĩa, số phút, thư mục...).
2. Người dùng **tick/bỏ tick, sửa giá trị** rồi bấm **Thực hiện**: các việc chạy **lần lượt**, chạy ngầm như bấm thẻ công cụ; trạng thái từng mục cập nhật trực tiếp (Chờ lượt / Đang chạy / Hoàn tất / Có cảnh báo) kèm nút *Xem kết quả*.
3. Phần mềm cần cài được gộp thành một lượt cài winget. Gỡ phần mềm mở sẵn danh sách gỡ đã lọc theo tên.

**An toàn**: AI **không tự viết lệnh**. Nó chỉ được chọn id trong danh mục công cụ của Software Center (các thẻ ở mọi trang, phần mềm winget, cập nhật tất cả, mở mục); id lạ bị bỏ qua. Việc có cảnh báo luôn được hỏi lại trong một hộp xác nhận chung. Giá trị AI tự điền được lọc ký tự điều khiển của cmd.

**Hai chế độ** (Quản trị > *5. Trợ lý AI*):
- **Offline** (mặc định): bộ hiểu lệnh tiếng Việt (có dấu/không dấu) và tiếng Anh tích hợp, không cần Internet, không gửi dữ liệu ra ngoài. Hiểu triệu chứng thường gặp (mạng chậm, máy in kẹt, mất tiếng, màn hình xanh, Outlook không mở...), tên công cụ, "cài/gỡ <phần mềm>", "hẹn giờ tắt máy sau 30 phút", "ping 8.8.8.8", "tối ưu ổ D"...
- **Online**: Claude (Anthropic API), OpenAI hoặc mọi API tương thích OpenAI (Gemini, OpenRouter...), hoặc **máy chủ AI nội bộ** Ollama / LM Studio (dữ liệu không ra khỏi mạng công ty). Hiểu câu phức tạp hơn, trả lời tự nhiên, và có nút **Nhờ AI đọc và giải thích kết quả** sau khi chạy xong (log đã che mật khẩu/key; kết quả Wi-Fi, key Windows, tài khoản không được gửi đi). Không kết nối được thì tự quay về chế độ offline.
- API key mã hóa DPAPI (LocalMachine), file `%ProgramData%\SoftwareCenter\ai.json` chỉ Administrators/SYSTEM đọc được. Cấu hình theo từng máy.

Ô tìm kiếm cũng có thẻ **Hỏi Trợ lý AI** ở đầu kết quả, bấm là chuyển câu vừa gõ sang trợ lý.

Thêm/sửa cách trợ lý hiểu câu offline: sửa bảng `$aiIntents` (cụm từ không dấu -> id công cụ) và `$aiAppAlias` (tên gọi khác của phần mềm) trong `assets/ai.ps1`. Id công cụ có dạng `loại:tham số`, ví dụ `ps:NET_SPEED`, `kit:N_PING`, `open:ms-settings:startupapps`.

## Thay đổi ở bản 3.0

**Chạy ngầm, có thông báo, không còn khung lệnh**
- Bỏ khung log dưới đáy. Mọi tác vụ chạy ngầm; xong sẽ hiện **thông báo góc màn hình** (icon Software Center, không còn icon PowerShell) kèm nút *Xem kết quả* / *Thư mục kết quả*.
- Có thể chạy nhiều tác vụ cùng lúc. Trang **Hoạt động** liệt kê mọi tác vụ, thời gian, trạng thái, nút Xem kết quả / Dừng.
- Công cụ dạng "xem thông tin" (Ping, IP, Wi-Fi, tổng quan bảo mật...) mở ngay cửa sổ kết quả đẹp, cập nhật trực tiếp.
- Chỉ hỏi xác nhận khi công cụ có cảnh báo hoặc cần nhập liệu; còn lại bấm là chạy.
- Mọi hộp thoại (thay MessageBox) dùng icon và phong cách của ứng dụng.

**Giao diện co giãn theo màn hình**
- Cửa sổ tự đặt kích thước theo màn hình (màn nhỏ thì phóng to toàn màn hình). Thẻ công cụ tự chia cột theo độ rộng.
- Thanh bên tự thu gọn thành biểu tượng khi cửa sổ hẹp (nút ☰ để thu/mở). Thanh bên chia nhóm Tổng quan / Công cụ / Hệ thống.
- Banner chuyển màu, thẻ bo góc có bóng, icon Segoe Fluent.

**Tổng quan hệ thống (mục riêng, trang mở đầu)**
- Tự thu thập ngay khi mở app (chạy nền, không làm đơ giao diện): hệ điều hành, bản quyền Windows, hãng/model/serial, BIOS, mainboard, CPU, RAM (từng thanh, khe), card đồ họa, pin, từng ổ đĩa (thanh % dùng), ổ vật lý (SSD/HDD, sức khỏe), mạng (IP/MAC/gateway/DNS, Wi-Fi, IP public), Office, antivirus, Defender, tường lửa, BitLocker, bản cập nhật gần nhất.
- 4 ô CPU / RAM cập nhật liên tục, ổ hệ thống, thời gian chạy. Nút Làm mới, Sao chép, Xuất báo cáo.

**Quản trị**
- Tài khoản cố định **admin / admin**. Đăng nhập xong có mục **Đổi mật khẩu** (mật khẩu hiện tại + mới). Khi còn dùng mật khẩu mặc định sẽ có cảnh báo nhắc đổi. Chi tiết lưu trữ/khôi phục mật khẩu: xem `GHI_CHU_QUAN_TRI.md`.

**Kiểm kê máy: chọn ứng dụng từ máy Admin + lưu cấu hình trên máy Admin**
- **Chọn từ ứng dụng trên máy này**: liệt kê toàn bộ phần mềm đã cài (và app Store) trên máy Admin, tick để thêm vào danh sách bắt buộc (tên tự bỏ số phiên bản để khớp bản cũ/mới).
- Thêm thủ công 6 loại kiểm tra: **Ứng dụng**, **App Store**, **Dịch vụ**, **Website** (phải truy cập được), **Đường dẫn** (file/thư mục tồn tại), **Tiến trình** (đang chạy).
- **IP máy Admin + Chia sẻ từ máy này**: tạo share ẩn `\\IP\SoftwareCenter$` (`C:\SoftwareCenterShare`): `Config\inventory.json` (mọi máy đọc), `KetQua\` (mọi máy ghi CSV), mở tường lửa File and Printer Sharing.
- **Xuất SoftwareCenter.exe (đã gắn máy Admin)**: bản exe mang theo địa chỉ máy Admin. Ở máy khác chỉ cần bấm *Kiểm kê máy*, ứng dụng tự lấy cấu hình **mới nhất** từ máy Admin (không cần đăng nhập Admin). Chạy exe trực tiếp từ thư mục chia sẻ cũng tự nhận cấu hình. Máy chưa có địa chỉ sẽ hỏi IP Admin một lần rồi nhớ.
- File Kiểm kê riêng (KiemKeMay.exe, không cần quyền Admin) cũng tự lấy cấu hình mới nhất từ máy Admin, cấu hình gắn trong file chỉ là dự phòng.
- Kết quả: hộp thông báo **xanh "đã cài đủ"** hoặc **cam "còn thiếu"** kèm danh sách ✓/✗ từng mục; CSV có thêm cột `Compliant`.

**SC Macro Guard (thay MacroCleanerPro, tích hợp vào mục Macro Office)**
- Không còn dùng exe bên thứ ba; toàn bộ là mã của Software Center, chạy trong giao diện của app.
- Quét thư mục / tài liệu người dùng / thư mục tự chạy Office / toàn bộ ổ đĩa. Giải nén mã VBA (MS-OVBA) và chấm điểm nguy cơ: Shell, tải file từ Internet, gọi PowerShell/cmd/mshta, API Windows, tự chép mã VBA (lây lan), ghi vào XLSTART, can thiệp bảo mật macro, Auto_Open, che giấu mã, macro Excel 4.0, DDE, OLE nhúng file thực thi, template injection.
- Bảng kết quả màu theo mức Cao / Trung bình / Thấp. Làm sạch (thay file gốc, bản gốc vào cách ly), tạo bản sạch giữ bản gốc, cách ly; file xlsm/docm/pptm được gỡ macro **trực tiếp không cần Office**; xls/doc/xlsb dùng Office với macro bị vô hiệu.
- Cách ly có SHA256 + nhật ký (`%ProgramData%\SoftwareCenter\Quarantine`), khôi phục chọn từng file. Báo cáo HTML/CSV.
- **Auto Guard**: tác vụ hệ thống mỗi 5 phút + khi đăng nhập, tự cách ly macro nguy hiểm trong XLSTART/STARTUP/AddIns/Templates của mọi user và báo cho người dùng.

**Ngôn ngữ**: nút cờ 🇻🇳 VI / 🇬🇧 EN ở cuối thanh bên, đổi là áp dụng ngay (ghi nhớ trong `%ProgramData%\SoftwareCenter\settings.json`). Kết quả chi tiết bên trong log của một số công cụ vẫn là tiếng Việt.

**Cài phần mềm**: tăng lên 174 ứng dụng, chia nhóm Văn phòng, Trình duyệt, Giao tiếp, Đồ họa, Tiện ích, Thư viện, IT, Mạng/điều khiển từ xa, Bảo mật, Phần cứng/driver, Doanh nghiệp (có Zabbix Agent 2). Mọi ID đã đối chiếu với kho microsoft/winget-pkgs. Có ô lọc. Cài và "Cập nhật tất cả" chạy ngầm, báo số ứng dụng thành công/lỗi.

**Công cụ mới**
- Mạng: đo tốc độ mạng, quét thiết bị LAN (IP/MAC/tên máy), share và ổ mạng, sửa file hosts, Network Connections.
- Office, Outlook (mục mới): cập nhật Office, đăng xuất tài khoản/license Office, add-in COM, mở Excel/Word/Outlook chế độ an toàn, đặt lại khung thư mục Outlook, quản lý profile Outlook (+ các mục sửa Office cũ).
- Bảo mật (mục mới): tổng quan bảo mật (Defender, tường lửa, UAC, SMBv1, Secure Boot, TPM, BitLocker, RDP, USB, bản cập nhật, nhóm Administrators), quét toàn bộ, cập nhật mẫu virus, mối đe dọa, bật tường lửa, chặn/cho phép USB lưu trữ, tắt SMBv1, đăng nhập thất bại, chương trình tự chạy, lịch sử USB.
- Sao lưu, chuyển máy (mục mới): sao lưu/khôi phục dữ liệu người dùng (Desktop, Documents, bookmark, chữ ký Outlook, Sticky Notes...), xuất/nhập Wi-Fi, sao lưu driver, xuất/nhập danh sách phần mềm (winget), sao lưu máy in.
- Phần cứng: độ chai pin, đo tốc độ ổ đĩa, chi tiết RAM, màn hình, phân tích điện năng, Memory Diagnostic.
- Windows: cài Windows Update, lịch sử cập nhật, kiểm tra chờ khởi động lại, lỗi hệ thống 24 giờ, Reliability Monitor, tài khoản cục bộ (xem/tạo/đặt lại mật khẩu), múi giờ Việt Nam, hẹn giờ tắt/khởi động lại.

## Build

Cần Go 1.24+ (máy nào cũng được). Chạy `build.bat` (Windows) hoặc `build.sh`, hoặc thủ công 2 bước:

```
go run ./pack
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-H=windowsgui -s -w" -o SoftwareCenter.exe .
```

Bước `go run ./pack` nén thư mục `assets/` thành `assets.pack` (khoảng 3,1 MB → 1,65 MB) để exe chỉ còn ~3,3 MB. Launcher tự giải nén bằng bộ inflate gọn (`inflate.go`) thay cho tar/gzip/fmt/os/exec, nhỏ hơn ~0,5 MB. Win11Debloat chỉ giữ bản dịch en-US và vi-VN (ngôn ngữ khác tự dùng tiếng Anh); README/ảnh minh họa của Win11Debloat không được đóng gói. **Sửa bất kỳ file nào trong `assets/` thì phải chạy lại bước này** (build.bat/build.sh đã tự làm), nếu không exe vẫn mang bộ script cũ.

Lưu ý: file `.ps1` phải là UTF-8 **có BOM** (PowerShell 5.1 mới đọc đúng tiếng Việt), `.bat` giữ CRLF. `lang/en.txt` là UTF-8, mỗi dòng `Tiếng Việt<TAB>English`.

## Ghi chú vận hành

- Máy trong **Workgroup** (không có domain) muốn đọc `\\IP-Admin\SoftwareCenter$` cần đăng nhập được vào máy Admin (cùng tài khoản/mật khẩu, hoặc lưu thông tin đăng nhập bằng `cmdkey`). Máy trong domain dùng được ngay.
- File exe xuất ra có gắn thêm dữ liệu ở cuối; nếu sau này ký số (code signing) thì chữ ký không còn hợp lệ cho file xuất.
- Dữ liệu và xử lý sự cố: xem `GHI_CHU_QUAN_TRI.md`.
