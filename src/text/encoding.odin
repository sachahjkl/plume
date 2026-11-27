package plume_text

// A file's bytes to the model's text and back: its encoding and its line ending found when it is read, and kept when it
// is written. A file is UTF-8 (with or without its byte order mark), UTF-16 (little or big endian, by its mark), or, when
// its bytes are not UTF-8, Latin-1 (each byte its character). A NUL byte in a file with no UTF-16 mark says it is not
// text. Whatever is read is written back byte for byte: bytes that would not come back the same (UTF-16 cut in a unit,
// a surrogate alone) are refused, and a character the encoding cannot hold makes the write refuse, never a '?'.

import "core:unicode/utf16"
import "core:unicode/utf8"

Encoding :: enum u8 {
	Utf8,
	Utf8_Bom,
	Utf16_Le,
	Utf16_Be,
	Latin1,
}

Ending :: enum u8 {
	Lf,
	Crlf,
}

ENCODING_NAMES := [Encoding]string{
	.Utf8     = "UTF-8",
	.Utf8_Bom = "UTF-8 BOM",
	.Utf16_Le = "UTF-16 LE",
	.Utf16_Be = "UTF-16 BE",
	.Latin1   = "Latin-1",
}

ENDING_NAMES := [Ending]string{.Lf = "LF", .Crlf = "CRLF"}

ending_text :: proc(e: Ending) -> string { return e == .Crlf ? "\r\n" : "\n" }

Decode_Error :: enum u8 {
	None,
	Binary,    // a NUL byte: not a text
	Invalid,   // UTF-16 that does not decode (an odd byte, a surrogate alone): written back, it would change
}

// The bytes read in the first look for a NUL.
BINARY_PROBE :: 8 * 1024

// The file's text in UTF-8 with its endings taken off ('\n' alone between lines), its encoding and its ending. The ending
// is the one most of its lines have; with CRLF, a '\r' before a '\n' goes, any other '\r' stays. `mixed`, when given:
// whether some lines end otherwise (they are written with the file's ending: the person is told).
decode :: proc(data: []u8, allocator := context.allocator, mixed: ^bool = nil) -> (text: string, enc: Encoding, ending: Ending, err: Decode_Error) {
	utf8_text: []u8
	switch {
	case len(data) >= 3 && data[0] == 0xef && data[1] == 0xbb && data[2] == 0xbf:
		enc = .Utf8_Bom
		utf8_text = data[3:]
	case len(data) >= 2 && data[0] == 0xff && data[1] == 0xfe:
		enc = .Utf16_Le
		ok: bool
		if utf8_text, ok = utf16_decode(data[2:], false, context.temp_allocator); !ok { return "", enc, .Lf, .Invalid }
	case len(data) >= 2 && data[0] == 0xfe && data[1] == 0xff:
		enc = .Utf16_Be
		ok: bool
		if utf8_text, ok = utf16_decode(data[2:], true, context.temp_allocator); !ok { return "", enc, .Lf, .Invalid }
	case:
		probe := data[:min(len(data), BINARY_PROBE)]
		for b in probe { if b == 0 { return "", .Utf8, .Lf, .Binary } }
		if utf8.valid_string(string(data)) {
			enc = .Utf8
			utf8_text = data
		} else {
			enc = .Latin1
			utf8_text = latin1_decode(data, context.temp_allocator)
		}
	}
	crlf, lf := 0, 0
	for b, i in utf8_text {
		if b != '\n' { continue }
		if i > 0 && utf8_text[i - 1] == '\r' { crlf += 1 } else { lf += 1 }
	}
	ending = crlf > lf ? .Crlf : .Lf
	if mixed != nil { mixed^ = crlf > 0 && lf > 0 }
	out := make([]u8, len(utf8_text), allocator)
	n := 0
	for b, i in utf8_text {
		if ending == .Crlf && b == '\r' && i + 1 < len(utf8_text) && utf8_text[i + 1] == '\n' { continue }
		out[n] = b
		n += 1
	}
	return string(out[:n]), enc, ending, .None
}

// The bytes of a file in `enc`, from the model's UTF-8 (its endings already put in). `exact` false: a character the
// encoding cannot hold (Latin-1 past U+00FF, UTF-16 from bytes that are not UTF-8): the bytes are not to be written.
encode :: proc(text: []u8, enc: Encoding, allocator := context.allocator) -> (out: []u8, exact: bool) {
	switch enc {
	case .Utf8:
		out = make([]u8, len(text), allocator)
		copy(out, text)
		return out, true
	case .Utf8_Bom:
		out = make([]u8, len(text) + 3, allocator)
		out[0], out[1], out[2] = 0xef, 0xbb, 0xbf
		copy(out[3:], text)
		return out, true
	case .Utf16_Le, .Utf16_Be:
		big := enc == .Utf16_Be
		buf := make([dynamic]u8, 0, len(text) * 2 + 2, allocator)
		append(&buf, big ? 0xfe : 0xff, big ? 0xff : 0xfe)
		put :: proc(out: ^[dynamic]u8, u: u16, big: bool) {
			if big { append(out, u8(u >> 8), u8(u)) } else { append(out, u8(u), u8(u >> 8)) }
		}
		exact = true
		for r, i in string(text) {
			// (a byte that is not UTF-8 decodes as U+FFFD: written, it would not be the byte the text held)
			if r == utf8.RUNE_ERROR {
				if _, size := utf8.decode_rune_in_string(string(text[i:])); size != 3 { exact = false }
			}
			if r >= 0x10000 {
				hi, lo := utf16.encode_surrogate_pair(r)
				put(&buf, u16(hi), big)
				put(&buf, u16(lo), big)
			} else {
				put(&buf, u16(r), big)
			}
		}
		return buf[:], exact
	case .Latin1:
		buf := make([dynamic]u8, 0, len(text), allocator)
		exact = true
		for r in string(text) {
			if r >= 0x100 { exact = false; append(&buf, '?'); continue }
			append(&buf, u8(r))
		}
		return buf[:], exact
	}
	return nil, false
}

// UTF-16 to UTF-8; false when the bytes are not whole UTF-16 (an odd byte at the end, a surrogate alone): such a file
// is not read, since writing it back would change those bytes.
@(private)
utf16_decode :: proc(data: []u8, big: bool, allocator := context.allocator) -> ([]u8, bool) {
	if len(data) % 2 != 0 { return nil, false }
	units := make([]u16, len(data) / 2, context.temp_allocator)
	for i in 0 ..< len(units) {
		a, b := u16(data[2 * i]), u16(data[2 * i + 1])
		units[i] = big ? a << 8 | b : b << 8 | a
	}
	out := make([dynamic]u8, 0, len(units), allocator)
	for i := 0; i < len(units); i += 1 {
		r := rune(units[i])
		if utf16.is_surrogate(r) {
			if i + 1 >= len(units) { return nil, false }
			d := utf16.decode_surrogate_pair(r, rune(units[i + 1]))
			if d == utf8.RUNE_ERROR { return nil, false }
			r = d
			i += 1
		}
		bytes, n := utf8.encode_rune(r)
		append(&out, ..bytes[:n])
	}
	return out[:], true
}

@(private)
latin1_decode :: proc(data: []u8, allocator := context.allocator) -> []u8 {
	out := make([dynamic]u8, 0, len(data) + len(data) / 8, allocator)
	for b in data {
		if b < 0x80 { append(&out, b); continue }
		bytes, n := utf8.encode_rune(rune(b))
		append(&out, ..bytes[:n])
	}
	return out[:]
}
