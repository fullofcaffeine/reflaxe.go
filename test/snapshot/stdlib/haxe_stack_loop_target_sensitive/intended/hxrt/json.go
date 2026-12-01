package hxrt

import (
	"bytes"
	"encoding/json"
	"math"
	"reflect"
	"strconv"
	"strings"
	"unicode/utf8"
)

// jsonVisit identifies one reference-shaped value along the active encoding path.
type jsonVisit struct {
	kind byte
	ptr  uintptr
}

// jsonFromHaxeValue exposes Haxe containers in the shapes encoding/json accepts.
//
// What: It recursively converts portable Array carriers to ordinary JSON slices.
// Why: Array deliberately hides its erased storage; marshaling the carrier struct
// directly would emit {} instead of a JSON array.
// How: Copy only the container graph needed by the encoder and track active maps,
// slices, and carriers that expose the internal Values protocol, so cyclic Dynamic
// values retain the previous "null on error" behavior instead of recursing forever.
// A Float becomes the number text Haxe's JsonPrinter writes: Std.string's text
// when it is finite, else null (encoding/json would reject the whole document).
func jsonFromHaxeValue(value any, visiting map[jsonVisit]bool) (any, bool) {
	value = ObjectSource(value)
	switch current := value.(type) {
	case float64:
		if math.IsNaN(current) || math.IsInf(current, 0) {
			return nil, true
		}
		return json.Number(formatHaxeFloat(current, 64)), true
	case functionValue:
		if current.functionIdentity() == nil {
			return nil, true
		}
		return "<fun>", true
	case interface{ Values() []any }:
		ref := reflect.ValueOf(current)
		if !ref.IsValid() || (ref.Kind() == reflect.Pointer && ref.IsNil()) {
			return nil, true
		}
		if ref.Kind() != reflect.Pointer {
			return value, true
		}
		visit := jsonVisit{kind: 'a', ptr: ref.Pointer()}
		if visiting[visit] {
			return nil, false
		}
		visiting[visit] = true
		defer delete(visiting, visit)

		values := current.Values()
		out := make([]any, len(values))
		for index, item := range values {
			converted, ok := jsonFromHaxeValue(item, visiting)
			if !ok {
				return nil, false
			}
			out[index] = converted
		}
		return out, true
	case []any:
		if current == nil {
			return nil, true
		}
		visit := jsonVisit{kind: 's', ptr: reflect.ValueOf(current).Pointer()}
		if visiting[visit] {
			return nil, false
		}
		visiting[visit] = true
		defer delete(visiting, visit)

		out := make([]any, len(current))
		for index, item := range current {
			converted, ok := jsonFromHaxeValue(item, visiting)
			if !ok {
				return nil, false
			}
			out[index] = converted
		}
		return out, true
	case map[string]any:
		if current == nil {
			return nil, true
		}
		visit := jsonVisit{kind: 'm', ptr: reflect.ValueOf(current).Pointer()}
		if visiting[visit] {
			return nil, false
		}
		visiting[visit] = true
		defer delete(visiting, visit)

		out := make(map[string]any, len(current))
		for key, item := range current {
			if fn, ok := item.(functionValue); ok && fn.functionIdentity() != nil {
				continue
			}
			converted, ok := jsonFromHaxeValue(item, visiting)
			if !ok {
				return nil, false
			}
			out[key] = converted
		}
		return out, true
	default:
		return value, true
	}
}

// jsonNumberToHaxe returns the Haxe value of one JSON number.
//
// What: An Int for a number written without a `.` whose value is integral and
// fits in Haxe's 32-bit Int (`4`, `-0`, `1e3`), and a Float for every other
// number (`4.0`, `2.5e0`, `2147483648`, `1e400`).
// Why: Haxe's JsonParser, which `--interp`, neko, Java, C++ and HashLink use,
// makes this choice: it reads the number as a Float and returns `Std.int(f)`
// when the text has no `.` and that Int equals `f`. A typed `{count:Int}` read
// needs a Go int, and Std.isOfType, Type.typeof, Std.string (`-0` is the Int 0)
// and the Serializer (`i4`) report the Int. An integral value beyond 32 bits
// stays a Float, as Haxe's Int is 32-bit on every target.
// How: jsonParser.parseNumber has already checked the grammar and tells
// whether the text has a `.`, so ParseFloat can only report a value out of
// range. It then returns the infinity that `Std.parseFloat` gives in
// `--interp`.
func jsonNumberToHaxe(text string, fraction bool) any {
	value, _ := strconv.ParseFloat(text, 64)
	if !fraction && value == math.Trunc(value) && value >= math.MinInt32 && value <= math.MaxInt32 {
		return int(value)
	}
	return value
}

// JsonParse reads one JSON document into Haxe runtime values, as Haxe's
// haxe.format.JsonParser does, and throws its error String when the text is
// not exactly one JSON value.
//
// What: Objects become map[string]any, arrays the portable Array carrier,
// strings *string, numbers an Int or a Float (jsonNumberToHaxe), and true,
// false and null their Go values. Invalid text throws, through Throw, the
// String that `--interp` throws: `Invalid char 34 at position 3`, `Invalid
// char null at position 3` at the end of the text, `Invalid number at
// position 0: 01`, `Invalid escape sequence \x at position 3` or `Unclosed
// string`. A null source returns null; Haxe leaves that result unspecified.
// Why: haxe.go used encoding/json and returned null for every error, so a
// Haxe `catch` never ran (haxe_go-c5st). encoding/json also reads a slightly
// different grammar: it rejects a raw control character in a string and `1.e5`,
// which Haxe accepts, and accepts `0e5`, which Haxe rejects. Its errors carry
// byte offsets and other messages.
// How: jsonParser is a direct port of the parser in Haxe 4.3.7's
// std/haxe/format/JsonParser.hx, so it accepts, builds and rejects what that
// parser does, and builds the Haxe values in the same pass.
func JsonParse(source *string) any {
	if source == nil {
		return nil
	}
	parser := jsonParser{text: *source}
	return parser.parse()
}

// jsonEnd is the character jsonParser.next reads past the end of the text,
// where Haxe's JsonParser reads null in `--interp`.
const jsonEnd = -1

// jsonComma is the state of the `comma:Null<Bool>` local of Haxe's JsonParser
// in an object or an array: no value yet (null), after a value (true), or
// after a comma (false).
type jsonComma byte

const (
	jsonCommaNone jsonComma = iota
	jsonCommaAfterValue
	jsonCommaAfterComma
)

// jsonParser ports Haxe's haxe.format.JsonParser to Go.
//
// What: Its methods follow the Haxe methods of the same role (doParse, parseRec,
// parseString, parseNumber, invalidChar and invalidNumber), with the same
// checks in the same order, so it throws the same errors at the same positions.
// Why: The error messages name the character code and the position at which
// Haxe's parser stops, so a different parser cannot report them exactly.
// How: pos is a byte offset into text, and next decodes one UTF-8 character,
// so every structural character costs one byte comparison. Haxe counts
// positions in characters, as String.length does on haxe.go, so position
// converts a byte offset only when an error message needs it. Reading past
// the end moves pos on by one, as Haxe's `pos++` does, so pos can pass
// len(text) by the number of characters read there.
//
// Provenance: the grammar, the error rules and the `\u` handling follow Haxe
// 4.3.7's std/haxe/format/JsonParser.hx, Copyright (C)2005-2019 Haxe
// Foundation, under the MIT license that the package keeps in
// licenses/HAXE-STDLIB-MIT.txt and every generated program in
// LICENSES/HAXE-STDLIB-MIT.txt.
type jsonParser struct {
	text string
	// pos is the byte offset of the next character.
	pos int
	// width is the byte length of the character that next read last, so rewind
	// can step back over it, as Haxe's `pos--` does.
	width int
}

// jsonThrow throws message as a Haxe String, as Haxe's `throw "..."` does.
func jsonThrow(message string) {
	Throw(StringFromLiteral(message))
}

// next reads one character (StringTools.fastCodeAt(str, pos++)): its Unicode
// code point, or jsonEnd past the end.
func (p *jsonParser) next() int {
	if p.pos >= len(p.text) {
		p.pos++
		p.width = 1
		return jsonEnd
	}
	if c := p.text[p.pos]; c < utf8.RuneSelf {
		p.pos++
		p.width = 1
		return int(c)
	}
	code, width := utf8.DecodeRuneInString(p.text[p.pos:])
	p.pos += width
	p.width = width
	return int(code)
}

// rewind steps back over the character that next read last.
func (p *jsonParser) rewind() {
	p.pos -= p.width
}

// position returns the character index of the byte offset pos, as Haxe counts it.
func (p *jsonParser) position(pos int) int {
	if pos > len(p.text) {
		return utf8.RuneCountInString(p.text) + pos - len(p.text)
	}
	return utf8.RuneCountInString(p.text[:pos])
}

// parse is doParse: one value, then only white space up to the end.
func (p *jsonParser) parse() any {
	result := p.parseValue()
	for {
		switch p.next() {
		case jsonEnd:
			return result
		case ' ', '\r', '\n', '\t':
		default:
			p.invalidChar()
		}
	}
}

// parseValue is parseRec: it skips white space and reads one value.
func (p *jsonParser) parseValue() any {
	for {
		c := p.next()
		switch c {
		case ' ', '\r', '\n', '\t':
		case '{':
			return p.parseObject()
		case '[':
			return p.parseArray()
		case 't':
			p.parseLiteral("true")
			return true
		case 'f':
			p.parseLiteral("false")
			return false
		case 'n':
			p.parseLiteral("null")
			return nil
		case '"':
			return StringFromLiteral(p.parseString())
		case '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '-':
			return p.parseNumber(c)
		default:
			p.invalidChar()
		}
	}
}

// parseObject reads the members of an object after its `{`.
func (p *jsonParser) parseObject() any {
	object := map[string]any{}
	field, hasField := "", false
	comma := jsonCommaNone
	for {
		switch p.next() {
		case ' ', '\r', '\n', '\t':
		case '}':
			if hasField || comma == jsonCommaAfterComma {
				p.invalidChar()
			}
			return object
		case ':':
			if !hasField {
				p.invalidChar()
			}
			object[field] = p.parseValue()
			hasField = false
			comma = jsonCommaAfterValue
		case ',':
			if comma != jsonCommaAfterValue {
				p.invalidChar()
			}
			comma = jsonCommaAfterComma
		case '"':
			if hasField || comma == jsonCommaAfterValue {
				p.invalidChar()
			}
			field, hasField = p.parseString(), true
		default:
			p.invalidChar()
		}
	}
}

// parseArray reads the elements of an array after its `[`.
func (p *jsonParser) parseArray() any {
	values := []any{}
	comma := jsonCommaNone
	for {
		switch p.next() {
		case ' ', '\r', '\n', '\t':
		case ']':
			if comma == jsonCommaAfterComma {
				p.invalidChar()
			}
			return portableArrayFromValues(values)
		case ',':
			if comma != jsonCommaAfterValue {
				p.invalidChar()
			}
			comma = jsonCommaAfterComma
		default:
			if comma == jsonCommaAfterValue {
				p.invalidChar()
			}
			p.rewind()
			values = append(values, p.parseValue())
			comma = jsonCommaAfterValue
		}
	}
}

// parseLiteral reads the rest of the keyword `true`, `false` or `null`,
// whose first letter the caller has already read. It takes the whole word so
// that no truncated word appears in the source. On a mismatch Haxe's parser
// reports the first letter.
func (p *jsonParser) parseLiteral(keyword string) {
	save := p.pos
	for index := 1; index < len(keyword); index++ {
		if p.next() != int(keyword[index]) {
			p.pos = save
			p.width = 1
			p.invalidChar()
		}
	}
}

// parseString reads a string after its opening `"`.
//
// It follows the `target.unicode` branch of Haxe's parseString, which
// `--interp` takes. A high surrogate escape waits for a low one. Another
// escape after it, or the end of the string, writes U+FFFD in its place; a
// `\u` escape that is not a low surrogate is then dropped, and the U+FFFD for
// a high surrogate that raw characters follow lands after those characters
// when an escape ends them. A lone low surrogate becomes U+FFFD, as a String
// of haxe.go holds Unicode characters only; `--interp` keeps it. `\u` reads the next four characters as
// Std.parseInt("0x" + them) does: their leading hexadecimal digits. Without one,
// `--interp` raises `Null Access`, or `Invalid operation: null - 56320` after a
// high surrogate; so does this parser.
func (p *jsonParser) parseString() string {
	start := p.pos
	var buffer []byte
	escaped := false
	pending := -1
	for {
		c := p.next()
		if c == '"' {
			break
		}
		if c == '\\' {
			escaped = true
			buffer = append(buffer, p.text[start:p.pos-1]...)
			c = p.next()
			if c != 'u' && pending != -1 {
				buffer = utf8.AppendRune(buffer, utf8.RuneError)
				pending = -1
			}
			switch c {
			case 'r':
				buffer = append(buffer, '\r')
			case 'n':
				buffer = append(buffer, '\n')
			case 't':
				buffer = append(buffer, '\t')
			case 'b':
				buffer = append(buffer, '\b')
			case 'f':
				buffer = append(buffer, '\f')
			case '/', '\\', '"':
				buffer = append(buffer, byte(c))
			case 'u':
				code, ok := p.parseHexEscape()
				switch {
				case pending != -1:
					if !ok {
						jsonThrow("Invalid operation: null - 56320")
					}
					if code < 0xDC00 || code > 0xDFFF {
						buffer = utf8.AppendRune(buffer, utf8.RuneError)
					} else {
						buffer = utf8.AppendRune(buffer, rune(((pending-0xD800)<<10)+(code-0xDC00)+0x10000))
					}
					pending = -1
				case !ok:
					jsonThrow("Null Access")
				case code >= 0xD800 && code <= 0xDBFF:
					pending = code
				default:
					buffer = utf8.AppendRune(buffer, rune(code))
				}
			case jsonEnd:
				// Haxe's String.fromCharCode(null) raises this in `--interp`.
				jsonThrow("Null Access")
			default:
				jsonThrow("Invalid escape sequence \\" + string(rune(c)) + " at position " + strconv.Itoa(p.position(p.pos)-1))
			}
			start = p.pos
		} else if c == jsonEnd {
			jsonThrow("Unclosed string")
		}
	}
	if pending != -1 {
		buffer = utf8.AppendRune(buffer, utf8.RuneError)
	}
	if !escaped {
		// A copy, so a kept string does not keep the whole document alive.
		return strings.Clone(p.text[start : p.pos-1])
	}
	return string(append(buffer, p.text[start:p.pos-1]...))
}

// parseHexEscape reads the four characters after `\u` as Haxe's parser does:
// Std.parseInt("0x" + str.substr(pos, 4)), then `pos += 4`. ok is false where
// Std.parseInt returns null, when the first character is no hexadecimal digit.
func (p *jsonParser) parseHexEscape() (code int, ok bool) {
	reading := true
	for index := 0; index < 4; index++ {
		if p.pos >= len(p.text) {
			p.pos += 4 - index
			break
		}
		c := p.text[p.pos]
		width := 1
		if c >= utf8.RuneSelf {
			_, width = utf8.DecodeRuneInString(p.text[p.pos:])
		}
		p.pos += width
		if !reading {
			continue
		}
		switch {
		case c >= '0' && c <= '9':
			code = code<<4 | int(c-'0')
		case c >= 'a' && c <= 'f':
			code = code<<4 | int(c-'a'+10)
		case c >= 'A' && c <= 'F':
			code = code<<4 | int(c-'A'+10)
		default:
			reading = false
			continue
		}
		ok = true
	}
	return code, ok
}

// parseNumber reads a number whose first character c (a digit or `-`) next
// has read, with the state machine of Haxe's parseNumber.
func (p *jsonParser) parseNumber(c int) any {
	start := p.pos - 1
	minus := c == '-'
	digit := !minus
	zero := c == '0'
	point, exponent, sign := false, false, false
	for {
		c = p.next()
		switch c {
		case '0':
			if zero && !point {
				p.invalidNumber(start)
			}
			if minus {
				minus = false
				zero = true
			}
			digit = true
		case '1', '2', '3', '4', '5', '6', '7', '8', '9':
			if zero && !point {
				p.invalidNumber(start)
			}
			minus = false
			digit = true
			zero = false
		case '.':
			if minus || point || exponent {
				p.invalidNumber(start)
			}
			digit = false
			point = true
		case 'e', 'E':
			if minus || zero || exponent {
				p.invalidNumber(start)
			}
			digit = false
			exponent = true
		case '+', '-':
			if !exponent || sign {
				p.invalidNumber(start)
			}
			digit = false
			sign = true
		default:
			if !digit {
				p.invalidNumber(start)
			}
			p.rewind()
			return jsonNumberToHaxe(p.text[start:p.pos], point)
		}
	}
}

// invalidChar throws `Invalid char <code> at position <index>` for the
// character that next read last, with `null` for the end of the text.
func (p *jsonParser) invalidChar() {
	p.rewind()
	code := "null"
	if p.pos < len(p.text) {
		value, _ := utf8.DecodeRuneInString(p.text[p.pos:])
		code = strconv.Itoa(int(value))
	}
	jsonThrow("Invalid char " + code + " at position " + strconv.Itoa(p.position(p.pos)))
}

// invalidNumber throws `Invalid number at position <start>: <text>`, where the
// text runs from the number's start through the character that next read last.
func (p *jsonParser) invalidNumber(start int) {
	end := min(p.pos, len(p.text))
	jsonThrow("Invalid number at position " + strconv.Itoa(p.position(start)) + ": " + p.text[start:end])
}

func JsonStringify(value any, space *string) *string {
	normalized, ok := jsonFromHaxeValue(value, make(map[jsonVisit]bool))
	if !ok {
		return StringFromLiteral("null")
	}
	// Haxe JSON does not use HTML escaping. Preserve a present empty indent as
	// pretty-printing too; Encoder.SetIndent alone cannot represent that state.
	var encoded bytes.Buffer
	encoder := json.NewEncoder(&encoded)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(normalized); err != nil {
		return StringFromLiteral("null")
	}
	data := bytes.TrimSuffix(encoded.Bytes(), []byte{'\n'})
	if space != nil {
		var indented bytes.Buffer
		if err := json.Indent(&indented, data, "", *space); err != nil {
			return StringFromLiteral("null")
		}
		data = indented.Bytes()
	}
	return StringFromLiteral(string(data))
}
