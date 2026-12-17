// Đóng gói thư mục assets/ thành assets.pack (nén deflate tối đa) để nhúng vào SoftwareCenter.exe.
// Chạy từ thư mục gốc của dự án:  go run ./pack
// Định dạng: "SCP1" + uint32 LE (độ dài sau giải nén) + luồng deflate gồm lần lượt từng file: uvarint(độ dài tên) + tên + uvarint(độ dài) + nội dung.
// Kết quả luôn giống hệt nhau nếu assets không đổi (thứ tự cố định, không lưu thời gian),
// nên dấu vân tay bản build chỉ đổi khi script thực sự thay đổi.
package main

import (
	"bytes"
	"compress/flate"
	"encoding/binary"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// File không cần cho ứng dụng khi chạy (tài liệu, ảnh minh họa của README)
var skip = []string{".git/", ".github/", "Win11Debloat/Assets/Images/", "Win11Debloat/README.md"}

func main() {
	src, out := "assets", "assets.pack"
	var files []string
	err := filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			return nil
		}
		rel, _ := filepath.Rel(src, p)
		rel = filepath.ToSlash(rel)
		for _, s := range skip {
			if strings.HasPrefix(rel, s) || rel == s {
				return nil
			}
		}
		files = append(files, rel)
		return nil
	})
	if err != nil {
		fail(err)
	}
	sort.Strings(files)

	var raw bytes.Buffer
	var total int64
	buf := make([]byte, binary.MaxVarintLen64)
	for _, rel := range files {
		data, err := os.ReadFile(filepath.Join(src, filepath.FromSlash(rel)))
		if err != nil {
			fail(err)
		}
		raw.Write(buf[:binary.PutUvarint(buf, uint64(len(rel)))])
		raw.WriteString(rel)
		raw.Write(buf[:binary.PutUvarint(buf, uint64(len(data)))])
		raw.Write(data)
		total += int64(len(data))
	}
	var z bytes.Buffer
	z.WriteString("SCP1")
	var hdr [4]byte
	binary.LittleEndian.PutUint32(hdr[:], uint32(raw.Len()))
	z.Write(hdr[:])
	zw, _ := flate.NewWriter(&z, flate.BestCompression)
	zw.Write(raw.Bytes())
	if err := zw.Close(); err != nil {
		fail(err)
	}
	if err := os.WriteFile(out, z.Bytes(), 0644); err != nil {
		fail(err)
	}
	fmt.Printf("%s: %d file, %d -> %d byte\n", out, len(files), total, z.Len())
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, "Lỗi:", err)
	os.Exit(1)
}
