// Software Center - launcher.
//
// Build (không hiện cửa sổ console):
//
//	GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-H=windowsgui -s -w" -o SoftwareCenter.exe
//
// Hai chế độ:
//  1. Bình thường: xin quyền Admin, giải nén script vào Program Files\SoftwareCenter
//     (chỉ khi phiên bản thay đổi) rồi mở giao diện PowerShell/WPF ẩn console.
//  2. File kiểm kê do Admin xuất ra: cuối file exe có cấu hình "SCINV1:<base64 json>:SCEND".
//     Khi đó KHÔNG xin quyền Admin, chỉ chạy inventory.ps1 và báo kết quả.
//  3. SoftwareCenter.exe do Admin xuất ra: cuối file có "SCSRV1:<base64 json>:SCEND" ({"Server":"\\IP\SoftwareCenter$"}).
//     Chạy như bình thường, truyền SC_SERVER cho giao diện để tự lấy cấu hình kiểm kê từ máy Admin.
package main

import (
	"bytes"
	_ "embed"
	"errors"
	"hash/fnv"
	"io"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

// Toàn bộ thư mục assets/ được đóng gói nén sẵn (go run ./pack) để file exe nhỏ hơn.
// Định dạng gói (assets.pack): "SCP1" + uint32 (độ dài sau giải nén) + luồng deflate chứa lần lượt từng file:
// uvarint(độ dài tên) + tên (dấu /) + uvarint(độ dài nội dung) + nội dung.
// Không dùng tar/gzip/flate/fmt/os/exec (kéo theo reflect, fmt...) để file exe nhỏ hơn ~0,5 MB.
//
//go:generate go run ./pack
//go:embed assets.pack
var assetsPack []byte

const trailerEnd = ":SCEND"

var trailerKinds = []string{"SCINV1:", "SCSRV1:"}

var (
	shell32 = syscall.NewLazyDLL("shell32.dll")
	user32  = syscall.NewLazyDLL("user32.dll")
)

func message(text string, flags uintptr) {
	t, _ := syscall.UTF16PtrFromString(text)
	c, _ := syscall.UTF16PtrFromString("Software Center")
	user32.NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(t)), uintptr(unsafe.Pointer(c)), flags)
}

func fail(err error) {
	message(err.Error(), 0x10)
	os.Exit(1)
}

func powershell() string {
	for _, root := range []string{os.Getenv("SystemRoot"), os.Getenv("windir"), `C:\Windows`} {
		if root == "" {
			continue
		}
		p := filepath.Join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe`
}

// Lệnh PowerShell cần chạy (đường dẫn exe + tham số + biến môi trường thêm)
type psCmd struct {
	argv []string
	env  []string
}

// Chạy PowerShell với cửa sổ console bị ẩn (SW_HIDE). Không dùng CREATE_NO_WINDOW vì khi đó
// các lệnh console con (winget, ipconfig...) sẽ tự tạo cửa sổ console mới và hiện lên.
func psCommand(args ...string) *psCmd {
	base := []string{powershell(), "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden"}
	return &psCmd{argv: append(base, args...)}
}

// Đọc cấu hình gắn ở cuối file exe (nếu có). Trả về loại ("SCINV1:"/"SCSRV1:") và dữ liệu JSON.
func readTrailer(exe string) (string, []byte) {
	f, err := os.Open(exe)
	if err != nil {
		return "", nil
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil {
		return "", nil
	}
	n := int64(65536)
	if st.Size() < n {
		n = st.Size()
	}
	buf := make([]byte, n)
	if _, err := f.ReadAt(buf, st.Size()-n); err != nil {
		return "", nil
	}
	if !bytes.HasSuffix(buf, []byte(trailerEnd)) {
		return "", nil
	}
	best, kind := -1, ""
	for _, k := range trailerKinds {
		if i := bytes.LastIndex(buf, []byte(k)); i > best {
			best, kind = i, k
		}
	}
	if best < 0 {
		return "", nil
	}
	data, err := b64decode(string(buf[best+len(kind) : len(buf)-len(trailerEnd)]))
	if err != nil {
		return "", nil
	}
	return kind, data
}

var errPack = errors.New("gói tài nguyên bị hỏng")

func uvarint(b []byte, pos *int) (uint64, error) {
	var x uint64
	for shift := uint(0); shift < 64; shift += 7 {
		if *pos >= len(b) {
			return 0, errPack
		}
		c := b[*pos]
		*pos++
		x |= uint64(c&0x7f) << shift
		if c < 0x80 {
			return x, nil
		}
	}
	return 0, errPack
}

// Giải nén assets (hoặc chỉ các file trong only) vào dir
func extract(dir string, only map[string]bool) error {
	if len(assetsPack) < 8 || string(assetsPack[:4]) != "SCP1" {
		return errPack
	}
	size := int(assetsPack[4]) | int(assetsPack[5])<<8 | int(assetsPack[6])<<16 | int(assetsPack[7])<<24
	raw, err := inflate(assetsPack[8:], size)
	if err != nil {
		return err
	}
	pos := 0
	for pos < len(raw) {
		n, err := uvarint(raw, &pos)
		if err != nil || n == 0 || n > 4096 || pos+int(n) > len(raw) {
			return errPack
		}
		name := string(raw[pos : pos+int(n)])
		pos += int(n)
		sz, err := uvarint(raw, &pos)
		if err != nil || sz > uint64(len(raw)-pos) {
			return errPack
		}
		data := raw[pos : pos+int(sz)]
		pos += int(sz)
		if strings.Contains(name, "..") || strings.HasPrefix(name, "/") || strings.Contains(name, ":") {
			return errors.New("tên file không hợp lệ trong gói: " + name)
		}
		if only != nil && !only[name] {
			continue
		}
		target := filepath.Join(dir, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(target), 0755); err != nil {
			return err
		}
		if err := os.WriteFile(target, data, 0644); err != nil {
			return err
		}
	}
	return nil
}

// Giải mã base64 chuẩn (thay encoding/base64 để exe nhỏ hơn)
func b64decode(s string) ([]byte, error) {
	const alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	out := make([]byte, 0, len(s)*3/4)
	var acc uint32
	n := 0
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c == '=' {
			break
		}
		v := strings.IndexByte(alpha, c)
		if v < 0 {
			return nil, errors.New("base64 không hợp lệ")
		}
		acc = acc<<6 | uint32(v)
		n++
		if n == 4 {
			out = append(out, byte(acc>>16), byte(acc>>8), byte(acc))
			acc, n = 0, 0
		}
	}
	switch n {
	case 2:
		out = append(out, byte(acc>>4))
	case 3:
		out = append(out, byte(acc>>10), byte(acc>>2))
	case 1:
		return nil, errors.New("base64 không hợp lệ")
	}
	return out, nil
}

// Dấu vân tay của bộ script nhúng: chỉ giải nén lại khi bản build thay đổi
func assetsHash() string {
	// FNV-128 thay cho SHA-256: chỉ cần phát hiện thay đổi, không cần chống giả mạo
	// (thư mục cài đặt nằm trong Program Files). Tránh kéo cả bộ crypto vào file exe.
	h := fnv.New128a()
	h.Write(assetsPack)
	const digits = "0123456789abcdef"
	sum := h.Sum(nil)
	out := make([]byte, len(sum)*2)
	for i, b := range sum {
		out[i*2], out[i*2+1] = digits[b>>4], digits[b&15]
	}
	return string(out)
}

// Chạy và chờ; nếu PowerShell báo lỗi (vd: script bị chặn, lỗi cú pháp) thì hiện ra cho người dùng
func runAndReport(c *psCmd) {
	r, w, err := os.Pipe()
	if err != nil {
		fail(err)
	}
	env := os.Environ()
	if len(c.env) > 0 {
		env = append(env, c.env...)
	}
	// Giống os/exec: stdin/stdout nối vào NUL, stderr vào ống để đọc lỗi
	nul, err := os.OpenFile(os.DevNull, os.O_RDWR, 0)
	if err != nil {
		fail(err)
	}
	defer nul.Close()
	p, err := os.StartProcess(c.argv[0], c.argv, &os.ProcAttr{
		Env:   env,
		Files: []*os.File{nul, nul, w},
		Sys:   &syscall.SysProcAttr{HideWindow: true},
	})
	w.Close()
	if err != nil {
		r.Close()
		message("Không khởi động được PowerShell:\r\n\r\n"+err.Error(), 0x10)
		return
	}
	var stderr bytes.Buffer
	io.Copy(&stderr, r)
	r.Close()
	st, err := p.Wait()
	if err != nil || !st.Success() {
		if s := strings.TrimSpace(stderr.String()); s != "" {
			if len(s) > 1500 {
				s = s[:1500] + "..."
			}
			message("Không khởi động được:\r\n\r\n"+s, 0x10)
		}
	}
}

func runInventory(cfg []byte) {
	dir := filepath.Join(os.TempDir(), "SoftwareCenter_KiemKe")
	if err := os.MkdirAll(dir, 0755); err != nil {
		fail(err)
	}
	if err := extract(dir, map[string]bool{"inventory.ps1": true, "app.ico": true}); err != nil {
		fail(err)
	}
	cfgPath := filepath.Join(dir, "config.json")
	if err := os.WriteFile(cfgPath, cfg, 0644); err != nil {
		fail(err)
	}
	runAndReport(psCommand("-File", filepath.Join(dir, "inventory.ps1"), "-ConfigFile", cfgPath, "-Popup"))
}

func main() {
	exe, err := os.Executable()
	if err != nil {
		fail(err)
	}
	kind, cfg := readTrailer(exe)
	if kind == "SCINV1:" {
		runInventory(cfg)
		return
	}

	if admin, _, _ := shell32.NewProc("IsUserAnAdmin").Call(); admin == 0 {
		verb, _ := syscall.UTF16PtrFromString("runas")
		file, _ := syscall.UTF16PtrFromString(exe)
		shell32.NewProc("ShellExecuteW").Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(file)), 0, 0, 1)
		return
	}

	// Giải nén vào Program Files: chỉ Admin mới sửa được các script này
	dir := filepath.Join(os.Getenv("ProgramFiles"), "SoftwareCenter")
	stamp := filepath.Join(dir, ".build")
	hash := assetsHash()
	if old, _ := os.ReadFile(stamp); string(old) != hash {
		os.RemoveAll(dir) // xóa script cũ không còn dùng; lỗi (file đang mở) thì ghi đè
		if err := os.MkdirAll(dir, 0755); err != nil {
			fail(err)
		}
		if err := extract(dir, nil); err != nil {
			fail(err)
		}
		os.WriteFile(stamp, []byte(hash), 0644)
	}

	cmd := psCommand("-File", filepath.Join(dir, "main.ps1"))
	cmd.env = []string{"SC_EXE=" + exe}
	if kind == "SCSRV1:" {
		cmd.env = append(cmd.env, "SC_SERVER="+string(cfg))
	}
	runAndReport(cmd)
}
