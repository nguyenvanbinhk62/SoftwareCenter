// Bộ giải nén deflate (RFC 1951) tối giản, thay cho compress/flate.
// Lý do: compress/flate kéo theo fmt + reflect làm exe to thêm ~200 KB.
// Chỉ dùng để giải nén gói assets.pack do chính ./pack tạo ra (nén bằng compress/flate chuẩn).
// Thuật toán theo puff.c (zlib): giải mã Huffman canonical từng bit, đủ nhanh cho vài MB.
package main

import "errors"

var errCorrupt = errors.New("dữ liệu nén bị hỏng")

type inflater struct {
	in     []byte
	pos    int
	bitbuf uint32
	bitcnt uint
	out    []byte
}

func (s *inflater) bits(n uint) (int, error) {
	for s.bitcnt < n {
		if s.pos >= len(s.in) {
			return 0, errCorrupt
		}
		s.bitbuf |= uint32(s.in[s.pos]) << s.bitcnt
		s.pos++
		s.bitcnt += 8
	}
	v := s.bitbuf & (1<<n - 1)
	s.bitbuf >>= n
	s.bitcnt -= n
	return int(v), nil
}

type huffman struct {
	count [16]int
	sym   []int
}

func (h *huffman) build(lengths []int) {
	h.count = [16]int{}
	for _, l := range lengths {
		h.count[l]++
	}
	h.count[0] = 0
	// Vị trí bắt đầu của từng độ dài mã trong bảng ký hiệu (count[0] = 0 nên offs[1] = 0)
	var offs [16]int
	for l := 1; l < 16; l++ {
		offs[l] = offs[l-1] + h.count[l-1]
	}
	h.sym = make([]int, len(lengths))
	for s, l := range lengths {
		if l != 0 {
			h.sym[offs[l]] = s
			offs[l]++
		}
	}
}

func (s *inflater) decode(h *huffman) (int, error) {
	code, first, index := 0, 0, 0
	for l := 1; l < 16; l++ {
		b, err := s.bits(1)
		if err != nil {
			return 0, err
		}
		code |= b
		cnt := h.count[l]
		if code-cnt < first {
			return h.sym[index+(code-first)], nil
		}
		index += cnt
		first += cnt
		first <<= 1
		code <<= 1
	}
	return 0, errCorrupt
}

var (
	lbase = [29]int{3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258}
	lext  = [29]uint{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0}
	dbase = [30]int{1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577}
	dext  = [30]uint{0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13}
	order = [19]int{16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}
)

func (s *inflater) codes(lc, dc *huffman) error {
	for {
		sym, err := s.decode(lc)
		if err != nil {
			return err
		}
		if sym < 256 {
			s.out = append(s.out, byte(sym))
			continue
		}
		if sym == 256 {
			return nil
		}
		sym -= 257
		if sym >= 29 {
			return errCorrupt
		}
		e, err := s.bits(lext[sym])
		if err != nil {
			return err
		}
		n := lbase[sym] + e
		ds, err := s.decode(dc)
		if err != nil {
			return err
		}
		if ds >= 30 {
			return errCorrupt
		}
		e, err = s.bits(dext[ds])
		if err != nil {
			return err
		}
		dist := dbase[ds] + e
		if dist > len(s.out) {
			return errCorrupt
		}
		start := len(s.out) - dist
		for i := 0; i < n; i++ {
			s.out = append(s.out, s.out[start+i])
		}
	}
}

func (s *inflater) dynamic() error {
	nlen, err := s.bits(5)
	if err != nil {
		return err
	}
	ndist, err := s.bits(5)
	if err != nil {
		return err
	}
	ncode, err := s.bits(4)
	if err != nil {
		return err
	}
	nlen += 257
	ndist++
	ncode += 4
	if nlen > 286 || ndist > 30 {
		return errCorrupt
	}
	var lengths [320]int
	for i := 0; i < ncode; i++ {
		if lengths[order[i]], err = s.bits(3); err != nil {
			return err
		}
	}
	var lencode huffman
	lencode.build(lengths[:19])
	for i := range lengths[:19] {
		lengths[i] = 0
	}
	for idx := 0; idx < nlen+ndist; {
		sym, err := s.decode(&lencode)
		if err != nil {
			return err
		}
		if sym < 16 {
			lengths[idx] = sym
			idx++
			continue
		}
		val, rep := 0, 0
		switch sym {
		case 16:
			if idx == 0 {
				return errCorrupt
			}
			val = lengths[idx-1]
			r, err := s.bits(2)
			if err != nil {
				return err
			}
			rep = 3 + r
		case 17:
			r, err := s.bits(3)
			if err != nil {
				return err
			}
			rep = 3 + r
		default:
			r, err := s.bits(7)
			if err != nil {
				return err
			}
			rep = 11 + r
		}
		if idx+rep > nlen+ndist {
			return errCorrupt
		}
		for ; rep > 0; rep-- {
			lengths[idx] = val
			idx++
		}
	}
	var lc, dc huffman
	lc.build(lengths[:nlen])
	dc.build(lengths[nlen : nlen+ndist])
	return s.codes(&lc, &dc)
}

var fixedL, fixedD *huffman

func (s *inflater) fixed() error {
	if fixedL == nil {
		var l [288]int
		for i := range l {
			switch {
			case i < 144:
				l[i] = 8
			case i < 256:
				l[i] = 9
			case i < 280:
				l[i] = 7
			default:
				l[i] = 8
			}
		}
		var d [30]int
		for i := range d {
			d[i] = 5
		}
		fixedL, fixedD = &huffman{}, &huffman{}
		fixedL.build(l[:])
		fixedD.build(d[:])
	}
	return s.codes(fixedL, fixedD)
}

func (s *inflater) stored() error {
	s.bitbuf, s.bitcnt = 0, 0 // bỏ phần bit lẻ, căn về ranh giới byte
	if s.pos+4 > len(s.in) {
		return errCorrupt
	}
	n := int(s.in[s.pos]) | int(s.in[s.pos+1])<<8
	nn := int(s.in[s.pos+2]) | int(s.in[s.pos+3])<<8
	s.pos += 4
	if n != ^nn&0xffff || s.pos+n > len(s.in) {
		return errCorrupt
	}
	s.out = append(s.out, s.in[s.pos:s.pos+n]...)
	s.pos += n
	return nil
}

// inflate giải nén toàn bộ luồng deflate thô; sizeHint để cấp phát bộ nhớ một lần
func inflate(in []byte, sizeHint int) ([]byte, error) {
	s := &inflater{in: in, out: make([]byte, 0, sizeHint)}
	for {
		last, err := s.bits(1)
		if err != nil {
			return nil, err
		}
		typ, err := s.bits(2)
		if err != nil {
			return nil, err
		}
		switch typ {
		case 0:
			err = s.stored()
		case 1:
			err = s.fixed()
		case 2:
			err = s.dynamic()
		default:
			err = errCorrupt
		}
		if err != nil {
			return nil, err
		}
		if last == 1 {
			return s.out, nil
		}
	}
}
