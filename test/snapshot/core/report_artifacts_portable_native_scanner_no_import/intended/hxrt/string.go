package hxrt

import (
	"fmt"
	"math"
	"math/bits"
	"reflect"
	"strconv"
	"strings"
	"sync/atomic"
	"unicode"
	"unicode/utf8"
)

func isAnyNil(value any) bool {
	if value == nil {
		return true
	}

	switch v := value.(type) {
	case *string:
		return v == nil
	case bool, string, int, int8, int16, int32, int64, uint, uint8, uint16, uint32, uint64, uintptr, float32, float64:
		return false
	}

	inner := reflect.ValueOf(value)
	if !inner.IsValid() {
		return true
	}

	switch inner.Kind() {
	case reflect.Chan, reflect.Func, reflect.Interface, reflect.Map, reflect.Pointer, reflect.Slice:
		return inner.IsNil()
	default:
		return false
	}
}

// ObjectSource resolves structural views without importing their optional runtime
// implementation. It then resolves the live logical receiver of generated base
// carriers. Nil checks precede protocol calls, including typed nil pointers.
// Function carriers do not implement either protocol and keep their own identity.
func ObjectSource(value any) any {
	for !isAnyNil(value) {
		source, ok := value.(interface{ sourceObject() any })
		if !ok {
			break
		}
		value = source.sourceObject()
	}
	if isAnyNil(value) {
		return nil
	}
	if receiver, ok := value.(interface{ HxFunctionReceiver() any }); ok {
		return receiver.HxFunctionReceiver()
	}
	return value
}

// StdString implements Haxe's `Std.string` for an erased value.
//
// What: Strings, numbers, booleans, and null keep their direct conversion.
// Arrays, enum values, anonymous objects, and class instances print the way
// the Haxe interpreter prints them: `[a,b]`, `Some(1)`, `{a: 1, b: x}`, the
// result of `toString()`, or the class path (`pack.Point`).
// Why: Go's own formatting (`&{1 [1]}`, `map[a:1]`) leaks the runtime carriers.
// How: Scalars return early. Other values go through one depth-limited writer;
// generated enums and classes supply their Haxe names through small exported
// methods (see haxeEnumValue and haxeClassName).
func StdString(value any) *string {
	value = ObjectSource(value)
	if isAnyNil(value) {
		return StringFromLiteral("null")
	}
	if text, ok := value.(*string); ok {
		return text
	}
	if text, ok := scalarHaxeString(value); ok {
		return StringFromLiteral(text)
	}
	var text strings.Builder
	writeResolvedHaxeString(&text, value, 0)
	return StringFromLiteral(text.String())
}

func scalarHaxeString(value any) (string, bool) {
	switch v := value.(type) {
	case string:
		return v, true
	case bool:
		return strconv.FormatBool(v), true
	case float64:
		return formatHaxeFloat(v, 64), true
	case float32:
		return formatHaxeFloat(float64(v), 32), true
	case int:
		return strconv.FormatInt(int64(v), 10), true
	case int8:
		return strconv.FormatInt(int64(v), 10), true
	case int16:
		return strconv.FormatInt(int64(v), 10), true
	case int32:
		return strconv.FormatInt(int64(v), 10), true
	case int64:
		return strconv.FormatInt(v, 10), true
	case uint:
		return strconv.FormatUint(uint64(v), 10), true
	case uint8:
		return strconv.FormatUint(uint64(v), 10), true
	case uint16:
		return strconv.FormatUint(uint64(v), 10), true
	case uint32:
		return strconv.FormatUint(uint64(v), 10), true
	case uint64:
		return strconv.FormatUint(v, 10), true
	case uintptr:
		return strconv.FormatUint(uint64(v), 10), true
	default:
		return "", false
	}
}

// formatHaxeFloat returns the text Haxe's Std.string gives a Float.
func formatHaxeFloat(value float64, bitSize int) string {
	var buffer [32]byte
	return string(appendHaxeFloat(buffer[:0], value, bitSize))
}

// appendHaxeFloat appends the text Haxe's Std.string gives a Float.
//
// What: NaN and the infinities print `nan`, `infinity` and `neg_infinity`,
// and negative zero prints `-0`. Other values print with 12 significant
// digits, or 15, or 18: the first of 12 and 15 that reads back as the same
// Float, else 18. The layout is C's `%g`: exponent form (`1e+15`, `1e-05`)
// when the decimal exponent is below -4 or at least the digit count, plain
// digits otherwise. So 2147483647.0 prints `2147483647`, 1e12 prints
// `1e+12`, and 0.1 + 0.2 prints `0.300000000000000044`. A Go float32 (bitSize
// 32), which Haxe does not have, keeps its own shortest digits in this layout.
// Why: This is how the Haxe interpreter, the semantic reference, prints a
// Float (`Numeric.float_repres` with OCaml's `%.12g`, `%.15g` and `%.18g`).
// Go's fmt.Sprint printed 1e8 as `1e+08` and 0.1 + 0.2 as
// `0.30000000000000004`.
// How: Whole numbers below 1e12 print as integers, which `%.12g` gives. Else
// one strconv call gives the shortest digits that read back exactly. For a
// normal Float, two 12-digit (or 15-digit) decimals are further apart than
// one Float step, so the 12-digit text reads back exactly if and only if the
// shortest digits number 12 or fewer, and then both are the same digits; the
// same holds for 15. The shortest digits are therefore laid out with the
// precision they select. Only 16 or 17 shortest digits need a second call,
// for the exact 18-digit text. Subnormal Floats have wider steps and take the
// three tries literally.
func appendHaxeFloat(dst []byte, value float64, bitSize int) []byte {
	switch {
	case value != value:
		return append(dst, "nan"...)
	case value > math.MaxFloat64:
		return append(dst, "infinity"...)
	case value < -math.MaxFloat64:
		return append(dst, "neg_infinity"...)
	case value == 0 && math.Signbit(value):
		return append(dst, "-0"...)
	case value > -1e12 && value < 1e12 && value == math.Trunc(value):
		return strconv.AppendInt(dst, int64(value), 10)
	case bitSize == 64 && value > -0x1p-1022 && value < 0x1p-1022:
		for _, precision := range [...]int{12, 15} {
			start := len(dst)
			dst = strconv.AppendFloat(dst, value, 'g', precision, 64)
			if parsed, _ := strconv.ParseFloat(string(dst[start:]), 64); parsed == value {
				return dst
			}
			dst = dst[:start]
		}
		return strconv.AppendFloat(dst, value, 'g', 18, 64)
	}

	// shortest is `[-]d[.ddd]e±dd[d]`.
	var scratch [32]byte
	shortest := strconv.AppendFloat(scratch[:0], value, 'e', -1, bitSize)
	start := 0
	if shortest[0] == '-' {
		start = 1
	}
	mark := start + 1
	for shortest[mark] != 'e' {
		mark++
	}
	var digitBuffer [17]byte
	digits := append(digitBuffer[:0], shortest[start])
	if mark > start+1 {
		digits = append(digits, shortest[start+2:mark]...)
	}
	if len(digits) > 15 {
		return strconv.AppendFloat(dst, value, 'g', 18, 64)
	}
	exponent := 0
	for _, digit := range shortest[mark+2:] {
		exponent = exponent*10 + int(digit-'0')
	}
	if shortest[mark+1] == '-' {
		exponent = -exponent
	}
	precision := 12
	if len(digits) > 12 {
		precision = 15
	}
	if exponent < -4 || exponent >= precision {
		return append(dst, shortest...)
	}

	dst = append(dst, shortest[:start]...)
	if exponent < 0 {
		dst = append(dst, "0.0000"[:1-exponent]...)
		return append(dst, digits...)
	}
	whole := exponent + 1
	if len(digits) <= whole {
		dst = append(dst, digits...)
		return append(dst, "000000000000000"[:whole-len(digits)]...)
	}
	dst = append(dst, digits[:whole]...)
	dst = append(dst, '.')
	return append(dst, digits[whole:]...)
}

// haxeStringMaxDepth is how deep Std.string looks into nested values.
//
// What: A value nested more than five levels inside Arrays, enum arguments, or
// anonymous objects prints as `<...>`; so does a `toString()` result at depth 5.
// Why: This is the Haxe interpreter's default print depth (`eval-print-depth`),
// and the interpreter is this repository's semantic reference. The limit also
// stops an Array or object that contains itself from overflowing the Go stack.
// How: Every container passes depth+1 to its children, as the interpreter does.
const haxeStringMaxDepth = 5

// haxeEnumValue is implemented by every generated Haxe enum carrier. It returns
// the constructor name and its arguments, which hold Haxe values.
type haxeEnumValue interface {
	HxEnumValue() (string, []any)
}

// haxeClassName is implemented by generated classes that have no `toString()`.
// It returns the dotted Haxe class path. Classes with `toString()` implement
// fmt.Stringer instead.
type haxeClassName interface {
	HxClassName() string
}

// haxeStringWriter is implemented by the optional Array carrier (array.go). It
// writes its elements inside the same depth-limited pass, and string.go stays
// independent of that file.
type haxeStringWriter interface {
	writeHaxeString(text *strings.Builder, depth int)
}

// haxeFunction matches the optional Function carrier (function.go) through a
// method it already has. A new method would be copied into every Function[F]
// instantiation and grow each program's binary; this needs none.
type haxeFunction interface {
	functionPayload() any
}

func writeHaxeString(text *strings.Builder, value any, depth int) {
	if depth > haxeStringMaxDepth {
		text.WriteString("<...>")
		return
	}
	value = ObjectSource(value)
	if isAnyNil(value) {
		text.WriteString("null")
		return
	}
	writeResolvedHaxeString(text, value, depth)
}

// writeResolvedHaxeString writes a value that ObjectSource already resolved and
// that is not null. Type tests run in this order: runtime carriers, enums,
// anonymous objects, toString() adapters, class names, then scalars and Go's
// own formatting for native values.
func writeResolvedHaxeString(text *strings.Builder, value any, depth int) {
	switch v := value.(type) {
	case *string:
		text.WriteString(*v)
	case haxeStringWriter:
		v.writeHaxeString(text, depth)
	case haxeFunction:
		// Haxe prints a function as `#fun` at its own depth, unlike a toString()
		// result, which is printed one level deeper.
		text.WriteString("#fun")
	case haxeEnumValue:
		name, params := v.HxEnumValue()
		text.WriteString(name)
		if len(params) > 0 {
			text.WriteByte('(')
			for index, param := range params {
				if index > 0 {
					text.WriteByte(',')
				}
				writeHaxeString(text, param, depth+1)
			}
			text.WriteByte(')')
		}
	case map[string]any:
		writeAnonymousHaxeString(text, v, depth+1)
	case fmt.Stringer:
		// A generated toString() adapter. Haxe calls toString first and then
		// prints its result one level deeper.
		result := v.String()
		writeHaxeString(text, &result, depth+1)
	case haxeClassName:
		text.WriteString(v.HxClassName())
	default:
		if scalar, ok := scalarHaxeString(value); ok {
			text.WriteString(scalar)
		} else {
			text.WriteString(fmt.Sprint(value))
		}
	}
}

// writeAnonymousHaxeString prints a Haxe anonymous object.
//
// What: An object with a callable `toString` field prints that call's result.
// Otherwise it prints `{name: value, ...}`, or `{}` when it has no fields.
// Why: Haxe does not define the field order. Go map order is random, so the
// writer needs a fixed order, and it uses the interpreter's order so generated
// programs print the same text as `haxe --interp`.
// How: The interpreter keeps fields in a little-endian Patricia tree keyed by
// OCaml's `Hashtbl.hash` of the name; reading that tree visits keys by their
// bit-reversed value. haxeInterpFieldOrderKey computes the same key.
func writeAnonymousHaxeString(text *strings.Builder, fields map[string]any, depth int) {
	if method, found := fields["toString"].(haxeFunction); found {
		// Only the `() -> String` and `() -> Dynamic` shapes are called; typed
		// assertions keep reflection out of this path.
		switch call := method.functionPayload().(type) {
		case func() *string:
			writeHaxeString(text, call(), depth)
			return
		case func() any:
			writeHaxeString(text, call(), depth)
			return
		}
	}
	ordered := make([]anonymousFieldOrder, 0, len(fields))
	for name := range fields {
		ordered = append(ordered, anonymousFieldOrder{key: haxeInterpFieldOrderKey(name), name: name})
	}
	sortAnonymousFieldOrder(ordered)
	text.WriteByte('{')
	for index, field := range ordered {
		if index > 0 {
			text.WriteString(", ")
		}
		text.WriteString(field.name)
		text.WriteString(": ")
		writeHaxeString(text, fields[field.name], depth)
	}
	text.WriteByte('}')
}

type anonymousFieldOrder struct {
	key  uint32
	name string
}

// sortAnonymousFieldOrder sorts by key, then by name, with an in-place heap sort.
// A small hand-written sort keeps package sort and its reflection helper out of
// every generated program: sort.Slice added about 35 KB to an example binary.
func sortAnonymousFieldOrder(fields []anonymousFieldOrder) {
	less := func(left, right anonymousFieldOrder) bool {
		return left.key < right.key || left.key == right.key && left.name < right.name
	}
	siftDown := func(root, end int) {
		for {
			child := 2*root + 1
			if child >= end {
				return
			}
			if child+1 < end && less(fields[child], fields[child+1]) {
				child++
			}
			if !less(fields[root], fields[child]) {
				return
			}
			fields[root], fields[child] = fields[child], fields[root]
			root = child
		}
	}
	for root := len(fields)/2 - 1; root >= 0; root-- {
		siftDown(root, len(fields))
	}
	for end := len(fields) - 1; end > 0; end-- {
		fields[0], fields[end] = fields[end], fields[0]
		siftDown(0, end)
	}
}

// haxeInterpFieldOrderKey returns the sort key of one anonymous-object field in
// the Haxe interpreter: OCaml's `Hashtbl.hash` of the name (MurmurHash3 mixing
// over little-endian 32-bit blocks, folded to 30 bits), bit-reversed.
func haxeInterpFieldOrderKey(name string) uint32 {
	mix := func(hash, data uint32) uint32 {
		data *= 0xcc9e2d51
		data = bits.RotateLeft32(data, 15)
		data *= 0x1b873593
		hash ^= data
		hash = bits.RotateLeft32(hash, 13)
		return hash*5 + 0xe6546b64
	}
	var hash uint32
	index := 0
	for ; index+4 <= len(name); index += 4 {
		hash = mix(hash, uint32(name[index])|uint32(name[index+1])<<8|uint32(name[index+2])<<16|uint32(name[index+3])<<24)
	}
	if rest := len(name) - index; rest > 0 {
		var data uint32
		for offset := rest - 1; offset >= 0; offset-- {
			data = data<<8 | uint32(name[index+offset])
		}
		hash = mix(hash, data)
	}
	hash ^= uint32(len(name))
	hash ^= hash >> 16
	hash *= 0x85ebca6b
	hash ^= hash >> 13
	hash *= 0xc2b2ae35
	hash ^= hash >> 16
	return bits.Reverse32(hash & 0x3fffffff)
}

// StringParseFloatExact converts one source-validated numeric token.
//
// What: Returns the Go float64 value for an exact decimal/exponent token.
// Why: Native IEEE-754 conversion is representation work, while staged Std owns
// whitespace, prefix scanning, malformed exponents, and trailing input policy.
// How: Parse the complete supplied token and map every native error to Haxe NaN.
func StringParseFloatExact(value *string) float64 {
	if value == nil {
		return math.NaN()
	}
	parsed, err := strconv.ParseFloat(*value, 64)
	if err != nil {
		return math.NaN()
	}
	return parsed
}

func StringSlice(values []*string) []string {
	out := make([]string, len(values))
	for i := 0; i < len(values); i++ {
		out[i] = *StdString(values[i])
	}
	return out
}

func StringConcatAny(left any, right any) *string {
	l := StdString(left)
	r := StdString(right)
	return StringFromLiteral(*l + *r)
}

func StringEqualAny(left any, right any) bool {
	l := StdString(left)
	r := StdString(right)
	return *l == *r
}

func AnyEqualsNull(value any) bool {
	return isAnyNil(value)
}

// DynamicToString converts a `Dynamic` value for a String slot
// (`var s:String = d`): null stays null, a String stays the same String, and
// another value becomes its `Std.string` text.
//
// Why: a null value must stay null (`s == null` is true in `--interp`), and
// StdString would turn it into the text "null". `--interp` keeps another
// value unchanged, and a Go `*string` slot cannot hold it, so the slot stores
// the text that `--interp` prints for that value. See DynamicToFloatSlot
// (dynamic_ops.go) for the other slots. It lives here, next to StdString,
// because the String slot of baseline std code (the Map key bridges) needs
// it without the dynamic_ops slice.
func DynamicToString(value any) *string {
	if isAnyNil(value) {
		return nil
	}
	return StdString(value)
}

func stringValueOrNullToken(value *string) string {
	if value == nil {
		return "null"
	}
	return *value
}

func StringConcatStringPtr(left *string, right *string) *string {
	return StringFromLiteral(stringValueOrNullToken(left) + stringValueOrNullToken(right))
}

// StringEqualStringPtr preserves Haxe equality for pointer-backed strings.
//
// What: Compare nullable string carriers by value.
// Why: Haxe null is distinct from the literal string "null" even though string
// conversion and concatenation intentionally render both with the same text.
// How: Resolve nil identity before dereferencing two present string values.
func StringEqualStringPtr(left *string, right *string) bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	return *left == *right
}

const (
	stringIndexMinBytes   = 64
	stringIndexCacheSlots = 8
	stringIndexStride     = 64
)

// stringIndexEntry caches rune counts and checkpoint byte offsets for one
// immutable Haxe *string carrier of at least stringIndexMinBytes bytes.
//
// Why: Haxe code commonly scans strings in a loop with `s.length`, `s.charAt(i)`,
// and `s.charCodeAt(i)`. Walking UTF-8 runes from byte 0 on every call turns
// a linear scan over an N-character string into O(N^2) (haxe_go-tc1h).
// How: Haxe-generated Go treats *string values as immutable pointers (never
// mutating *p in place), and retaining ptr pins its address in GC so a live
// cache entry cannot collide with a reallocated *string. ASCII strings index
// directly in O(1) without allocating an offsets slice; non-ASCII strings
// store one byte offset every stringIndexStride runes so every lookup scans at
// most stringIndexStride-1 runes.
type stringIndexEntry struct {
	ptr     *string
	byteLen int
	runeLen int
	ascii   bool
	offsets []int
}

var (
	stringIndexCache [stringIndexCacheSlots]atomic.Pointer[stringIndexEntry]
	stringIndexNext  atomic.Uint32
)

func lookupStringIndex(value *string) *stringIndexEntry {
	if value == nil {
		return nil
	}
	raw := *value
	if len(raw) < stringIndexMinBytes {
		return nil
	}
	for slot := 0; slot < stringIndexCacheSlots; slot++ {
		if entry := stringIndexCache[slot].Load(); entry != nil && entry.ptr == value && entry.byteLen == len(raw) {
			return entry
		}
	}
	entry := buildStringIndex(value, raw)
	slot := stringIndexNext.Add(1) & (stringIndexCacheSlots - 1)
	stringIndexCache[slot].Store(entry)
	return entry
}

func buildStringIndex(value *string, raw string) *stringIndexEntry {
	ascii := true
	for i := 0; i < len(raw); i++ {
		if raw[i] >= utf8.RuneSelf {
			ascii = false
			break
		}
	}
	if ascii {
		return &stringIndexEntry{
			ptr:     value,
			byteLen: len(raw),
			runeLen: len(raw),
			ascii:   true,
		}
	}
	offsets := make([]int, 0, len(raw)/stringIndexStride+1)
	runeCount := 0
	for byteIndex := range raw {
		if runeCount&(stringIndexStride-1) == 0 {
			offsets = append(offsets, byteIndex)
		}
		runeCount++
	}
	return &stringIndexEntry{
		ptr:     value,
		byteLen: len(raw),
		runeLen: runeCount,
		ascii:   false,
		offsets: offsets,
	}
}

func (entry *stringIndexEntry) byteOffsetForRune(raw string, target int) int {
	if target <= 0 {
		return 0
	}
	if target >= entry.runeLen {
		return len(raw)
	}
	if entry.ascii {
		return target
	}
	chunk := target / stringIndexStride
	byteIndex := entry.offsets[chunk]
	runeIndex := chunk * stringIndexStride
	for runeIndex < target && byteIndex < len(raw) {
		_, size := utf8.DecodeRuneInString(raw[byteIndex:])
		byteIndex += size
		runeIndex++
	}
	return byteIndex
}

func StringLengthStringPtr(value *string) int {
	if entry := lookupStringIndex(value); entry != nil {
		return entry.runeLen
	}
	return utf8.RuneCountInString(stringValueOrNullToken(value))
}

// storedCharacter returns the stored bytes of the character that starts at
// byteIndex of raw, where ranging over raw gave utf8.RuneError.
//
// What: A byte that does not start a valid UTF-8 sequence comes back
// unchanged; a real U+FFFD comes back as its three bytes.
// Why: A String can hold any bytes (Bytes.toString, files, Go APIs). Haxe
// requires `s.charAt(i) == s.substr(i, 1)`, and substr slices the stored
// bytes, but `string(runeValue)` turned such a byte into U+FFFD
// (haxe_go-uq4h).
// How: Go decodes an invalid byte as RuneError with width 1, so the width is
// decoded again to tell it from a real U+FFFD. Callers test for RuneError
// first and keep `string(runeValue)` inline for every valid character.
func storedCharacter(raw string, byteIndex int) string {
	_, width := utf8.DecodeRuneInString(raw[byteIndex:])
	return raw[byteIndex : byteIndex+width]
}

// StringCharAtStringPtr implements Haxe String.charAt in character space.
//
// What: Returns the character at index, or "" outside the string. A byte
// that is not valid UTF-8 is one character and comes back unchanged.
// Why/How: See storedCharacter. StringCharCodeAtStringPtr reports 0xFFFD for
// such a byte, the code point Go's decoder gives it.
func StringCharAtStringPtr(value *string, index int) *string {
	if index < 0 {
		return StringFromLiteral("")
	}
	if entry := lookupStringIndex(value); entry != nil {
		if index >= entry.runeLen {
			return StringFromLiteral("")
		}
		raw := *value
		if entry.ascii {
			return StringFromLiteral(raw[index : index+1])
		}
		byteIndex := entry.byteOffsetForRune(raw, index)
		_, width := utf8.DecodeRuneInString(raw[byteIndex:])
		return StringFromLiteral(raw[byteIndex : byteIndex+width])
	}
	raw := stringValueOrNullToken(value)
	runeIndex := 0
	for byteIndex, runeValue := range raw {
		if runeIndex == index {
			if runeValue == utf8.RuneError {
				return StringFromLiteral(storedCharacter(raw, byteIndex))
			}
			return StringFromLiteral(string(runeValue))
		}
		runeIndex++
	}
	return StringFromLiteral("")
}

func StringCharCodeAtStringPtr(value *string, index int) int {
	if index < 0 {
		return -1
	}
	if entry := lookupStringIndex(value); entry != nil {
		if index >= entry.runeLen {
			return -1
		}
		raw := *value
		if entry.ascii {
			return int(raw[index])
		}
		byteIndex := entry.byteOffsetForRune(raw, index)
		runeValue, _ := utf8.DecodeRuneInString(raw[byteIndex:])
		return int(runeValue)
	}
	raw := stringValueOrNullToken(value)
	runeIndex := 0
	for _, runeValue := range raw {
		if runeIndex == index {
			return int(runeValue)
		}
		runeIndex++
	}
	return -1
}

// StringSliceCodePointsStringPtr exposes Go's rune-aware string representation
// to typed staged std code. Haxe owns bounds and range policy; this helper only
// converts an already-normalized half-open code-point range into a string.
func StringSliceCodePointsStringPtr(value *string, start int, end int) *string {
	if entry := lookupStringIndex(value); entry != nil {
		if start < 0 || start >= end || start >= entry.runeLen {
			return StringFromLiteral("")
		}
		if end > entry.runeLen {
			end = entry.runeLen
		}
		raw := *value
		if entry.ascii {
			return StringFromLiteral(raw[start:end])
		}
		return StringFromLiteral(raw[entry.byteOffsetForRune(raw, start):entry.byteOffsetForRune(raw, end)])
	}
	return StringFromLiteral(sliceStringByRuneRange(stringValueOrNullToken(value), start, end))
}

func StringCharCodeAtAnyStringPtr(value *string, index int) any {
	code := StringCharCodeAtStringPtr(value, index)
	if code < 0 {
		return nil
	}
	return code
}

func StringSubstringStringPtr(value *string, start int, end int) *string {
	if entry := lookupStringIndex(value); entry != nil {
		clampedStart, clampedEnd := clampSubstringRange(start, end, entry.runeLen)
		if clampedStart >= clampedEnd {
			return StringFromLiteral("")
		}
		raw := *value
		if entry.ascii {
			return StringFromLiteral(raw[clampedStart:clampedEnd])
		}
		return StringFromLiteral(raw[entry.byteOffsetForRune(raw, clampedStart):entry.byteOffsetForRune(raw, clampedEnd)])
	}
	raw := stringValueOrNullToken(value)
	total := utf8.RuneCountInString(raw)
	clampedStart, clampedEnd := clampSubstringRange(start, end, total)
	return StringFromLiteral(sliceStringByRuneRange(raw, clampedStart, clampedEnd))
}

func StringSubstrStringPtr(value *string, pos int, length int, hasLength bool) *string {
	entry := lookupStringIndex(value)
	raw := stringValueOrNullToken(value)
	total := 0
	if entry != nil {
		total = entry.runeLen
	} else {
		total = utf8.RuneCountInString(raw)
	}

	start := pos
	if start < 0 {
		start = total + start
	}
	if start < 0 {
		start = 0
	}
	if start > total {
		start = total
	}

	end := total
	if hasLength {
		if length < 0 {
			end = total + length
		} else {
			end = start + length
		}
		if end > total {
			end = total
		}
	}
	if end < start {
		end = start
	}
	if entry != nil {
		if start >= end {
			return StringFromLiteral("")
		}
		if entry.ascii {
			return StringFromLiteral(raw[start:end])
		}
		return StringFromLiteral(raw[entry.byteOffsetForRune(raw, start):entry.byteOffsetForRune(raw, end)])
	}
	return StringFromLiteral(sliceStringByRuneRange(raw, start, end))
}

func byteOffsetForRuneLinear(raw string, target int) int {
	if target <= 0 {
		return 0
	}
	byteIndex := 0
	runeIndex := 0
	for runeIndex < target && byteIndex < len(raw) {
		_, size := utf8.DecodeRuneInString(raw[byteIndex:])
		byteIndex += size
		runeIndex++
	}
	return byteIndex
}

// isValidUTF8Needle reports whether needle is valid UTF-8. A valid UTF-8 needle
// can only match on whole-character boundaries in any raw byte string (valid or
// invalid UTF-8), so byte search via strings.Index / strings.LastIndex is exact.
func isValidUTF8Needle(needle string) bool {
	if len(needle) == 1 {
		return needle[0] < utf8.RuneSelf
	}
	return utf8.ValidString(needle)
}

// StringIndexOfStringPtr implements Haxe String.indexOf in code-point space.
// Why: Go strings expose byte indexes, but portable Haxe string operations use
// character indexes. What: the helper returns the first matching code-point
// offset at or after the optional start. How: it clamps start like Haxe, uses
// byte-level strings.Index when the needle is valid UTF-8 (with O(1) offset
// mapping for ASCII and single-pass rune counting for UTF-8), and falls back to
// a linear whole-character scan for needles containing invalid UTF-8 bytes.
func StringIndexOfStringPtr(value *string, search *string, startIndex int, hasStart bool) int {
	entry := lookupStringIndex(value)
	raw := stringValueOrNullToken(value)
	needle := stringValueOrNullToken(search)
	total := 0
	if entry != nil {
		total = entry.runeLen
	} else {
		total = utf8.RuneCountInString(raw)
	}

	start := 0
	if hasStart {
		start = startIndex
		if start < 0 {
			if needle == "" {
				return 0
			}
			start = total + start
			if start < 0 {
				start = 0
			}
		}
		if start > total {
			start = total
		}
	}

	if needle == "" {
		return start
	}

	if isValidUTF8Needle(needle) {
		if total == len(raw) {
			if len(needle) > total-start {
				return -1
			}
			rel := strings.Index(raw[start:], needle)
			if rel < 0 {
				return -1
			}
			return start + rel
		}
		startByte := 0
		if start > 0 {
			if entry != nil {
				startByte = entry.byteOffsetForRune(raw, start)
			} else {
				startByte = byteOffsetForRuneLinear(raw, start)
			}
		}
		if len(needle) > len(raw)-startByte {
			return -1
		}
		rel := strings.Index(raw[startByte:], needle)
		if rel < 0 {
			return -1
		}
		return start + utf8.RuneCountInString(raw[startByte:startByte+rel])
	}

	startByte := 0
	if start > 0 {
		if entry != nil {
			startByte = entry.byteOffsetForRune(raw, start)
		} else {
			startByte = byteOffsetForRuneLinear(raw, start)
		}
	}
	runeIndex := start
	for byteIndex := startByte; byteIndex+len(needle) <= len(raw); {
		if strings.HasPrefix(raw[byteIndex:], needle) && endsOnCharacterBoundary(raw, byteIndex, byteIndex+len(needle)) {
			return runeIndex
		}
		_, width := utf8.DecodeRuneInString(raw[byteIndex:])
		byteIndex += width
		runeIndex++
	}
	return -1
}

// StringLastIndexOfStringPtr implements Haxe String.lastIndexOf in code-point
// space with the same valid-UTF-8 byte-search fast path and linear invalid-byte
// fallback as StringIndexOfStringPtr.
func StringLastIndexOfStringPtr(value *string, search *string, startIndex int, hasStart bool) int {
	entry := lookupStringIndex(value)
	raw := stringValueOrNullToken(value)
	needle := stringValueOrNullToken(search)
	total := 0
	if entry != nil {
		total = entry.runeLen
	} else {
		total = utf8.RuneCountInString(raw)
	}

	start := total
	if hasStart {
		start = startIndex
		if start < 0 {
			return -1
		}
		if start > total {
			start = total
		}
	}

	if needle == "" {
		return start
	}

	if isValidUTF8Needle(needle) {
		if total == len(raw) {
			if len(needle) > total {
				return -1
			}
			maxStart := start
			if maxStart > total-len(needle) {
				maxStart = total - len(needle)
			}
			return strings.LastIndex(raw[:maxStart+len(needle)], needle)
		}
		needleLen := utf8.RuneCountInString(needle)
		if needleLen > total {
			return -1
		}
		maxStart := start
		if maxStart > total-needleLen {
			maxStart = total - needleLen
		}
		maxStartByte := 0
		if entry != nil {
			maxStartByte = entry.byteOffsetForRune(raw, maxStart)
		} else {
			maxStartByte = byteOffsetForRuneLinear(raw, maxStart)
		}
		endByte := maxStartByte + len(needle)
		if endByte > len(raw) {
			endByte = len(raw)
		}
		matchByte := strings.LastIndex(raw[:endByte], needle)
		if matchByte < 0 {
			return -1
		}
		return utf8.RuneCountInString(raw[:matchByte])
	}

	needleLen := utf8.RuneCountInString(needle)
	if needleLen > total {
		return -1
	}
	maxStart := start
	if maxStart > total-needleLen {
		maxStart = total - needleLen
	}
	lastMatch := -1
	runeIndex := 0
	for byteIndex := 0; byteIndex+len(needle) <= len(raw) && runeIndex <= maxStart; {
		if strings.HasPrefix(raw[byteIndex:], needle) && endsOnCharacterBoundary(raw, byteIndex, byteIndex+len(needle)) {
			lastMatch = runeIndex
		}
		_, width := utf8.DecodeRuneInString(raw[byteIndex:])
		byteIndex += width
		runeIndex++
	}
	return lastMatch
}

func StringSplitStringPtr(value *string, delimiter *string) []*string {
	raw := stringValueOrNullToken(value)
	sep := stringValueOrNullToken(delimiter)
	if raw == "" {
		return []*string{}
	}
	if sep == "" {
		// One part per character; a byte that is not valid UTF-8 stays as it is.
		out := make([]*string, 0, utf8.RuneCountInString(raw))
		for byteIndex, runeValue := range raw {
			if runeValue == utf8.RuneError {
				out = append(out, StringFromLiteral(storedCharacter(raw, byteIndex)))
				continue
			}
			out = append(out, StringFromLiteral(string(runeValue)))
		}
		return out
	}
	// A valid separator starts and ends on a character boundary wherever its
	// bytes occur, so the byte search cuts only between characters. A
	// one-byte ASCII separator, the common case, skips the validity check.
	if (len(sep) > 1 || sep[0] >= utf8.RuneSelf) && !utf8.ValidString(sep) {
		return splitAtWholeCharacters(raw, sep)
	}
	parts := strings.Split(raw, sep)
	out := make([]*string, 0, len(parts))
	for _, part := range parts {
		out = append(out, StringFromLiteral(part))
	}
	return out
}

// splitAtWholeCharacters implements String.split for a separator that is not
// valid UTF-8.
//
// What: Splits raw at each place where the characters of raw spell sep.
// Why: Such a separator can match bytes inside one character: "\x82" occurs
// in the bytes of "€" (e2 82 ac). indexOf compares whole characters and finds
// no match there, so split must not cut there either (haxe_go-uq4h).
// How: Step through raw one character at a time. A match counts only when
// the characters of raw that start there end exactly where sep ends.
func splitAtWholeCharacters(raw string, sep string) []*string {
	out := []*string{}
	start := 0
	for index := 0; index < len(raw); {
		if strings.HasPrefix(raw[index:], sep) && endsOnCharacterBoundary(raw, index, index+len(sep)) {
			out = append(out, StringFromLiteral(raw[start:index]))
			index += len(sep)
			start = index
			continue
		}
		_, width := utf8.DecodeRuneInString(raw[index:])
		index += width
	}
	return append(out, StringFromLiteral(raw[start:]))
}

// endsOnCharacterBoundary tells whether the characters of raw that start at
// the character boundary index end exactly at end.
func endsOnCharacterBoundary(raw string, index int, end int) bool {
	for index < end {
		_, width := utf8.DecodeRuneInString(raw[index:])
		index += width
	}
	return index == end
}

// StringToLowerCaseStringPtr implements Haxe String.toLowerCase. A byte that
// is not valid UTF-8 stays unchanged; see mapCaseKeepingInvalidBytes.
func StringToLowerCaseStringPtr(value *string) *string {
	raw := stringValueOrNullToken(value)
	lowered := strings.ToLower(raw)
	if strings.IndexByte(lowered, 0xEF) >= 0 && !utf8.ValidString(raw) {
		lowered = mapCaseKeepingInvalidBytes(raw, unicode.ToLower)
	}
	return StringFromLiteral(lowered)
}

// StringToUpperCaseStringPtr implements Haxe String.toUpperCase. A byte that
// is not valid UTF-8 stays unchanged; see mapCaseKeepingInvalidBytes.
func StringToUpperCaseStringPtr(value *string) *string {
	raw := stringValueOrNullToken(value)
	uppered := strings.ToUpper(raw)
	if strings.IndexByte(uppered, 0xEF) >= 0 && !utf8.ValidString(raw) {
		uppered = mapCaseKeepingInvalidBytes(raw, unicode.ToUpper)
	}
	return StringFromLiteral(uppered)
}

// mapCaseKeepingInvalidBytes converts the case of text that is not valid
// UTF-8.
//
// What: Maps each valid character with mapping, the function that
// strings.ToUpper or strings.ToLower uses, and copies each byte that is not
// valid UTF-8 unchanged.
// Why: strings.ToUpper and strings.ToLower write U+FFFD for such a byte, and
// every other String method keeps it (haxe_go-uq4h).
// How: The callers convert with the strings function first. U+FFFD is
// encoded as EF BF BD, so a result with no 0xEF byte, which is most text,
// costs one fast byte search. Otherwise they check raw for valid UTF-8:
// valid text (a real U+FFFD, or another character that starts with 0xEF)
// keeps the first result, and only other text comes here.
func mapCaseKeepingInvalidBytes(raw string, mapping func(rune) rune) string {
	var out strings.Builder
	out.Grow(len(raw))
	for byteIndex, runeValue := range raw {
		if runeValue == utf8.RuneError {
			if _, width := utf8.DecodeRuneInString(raw[byteIndex:]); width == 1 {
				out.WriteByte(raw[byteIndex])
				continue
			}
		}
		out.WriteRune(mapping(runeValue))
	}
	return out.String()
}

func StringJoinAny(values []any, delimiter *string) *string {
	sep := stringValueOrNullToken(delimiter)
	parts := make([]string, 0, len(values))
	for _, value := range values {
		parts = append(parts, *StdString(value))
	}
	return StringFromLiteral(strings.Join(parts, sep))
}

func StringFromCharCode(code int) *string {
	return StringFromLiteral(string(rune(code)))
}

func clampSubstringRange(start int, end int, total int) (int, int) {
	if start < 0 {
		start = 0
	}
	if end < 0 {
		end = 0
	}
	if start > total {
		start = total
	}
	if end > total {
		end = total
	}
	if end < start {
		end = start
	}
	return start, end
}

func sliceStringByRuneRange(raw string, start int, end int) string {
	if start >= end {
		return ""
	}

	runeIndex := 0
	byteIndex := 0
	startByte := -1
	endByte := -1
	for byteIndex < len(raw) {
		if runeIndex == start && startByte == -1 {
			startByte = byteIndex
		}
		if runeIndex == end {
			endByte = byteIndex
			break
		}
		_, size := utf8.DecodeRuneInString(raw[byteIndex:])
		byteIndex += size
		runeIndex++
	}

	if startByte == -1 {
		startByte = len(raw)
	}
	if endByte == -1 {
		if runeIndex == end {
			endByte = byteIndex
		} else {
			endByte = len(raw)
		}
	}
	if endByte < startByte {
		endByte = startByte
	}
	return raw[startByte:endByte]
}

func StringLength(value any) int {
	return StringLengthStringPtr(StdString(value))
}

func StringCharAt(value any, index int) *string {
	return StringCharAtStringPtr(StdString(value), index)
}

func StringCharCodeAt(value any, index int) int {
	return StringCharCodeAtStringPtr(StdString(value), index)
}

func StringCharCodeAtAny(value any, index int) any {
	return StringCharCodeAtAnyStringPtr(StdString(value), index)
}

func StringSubstring(value any, start int, end int) *string {
	return StringSubstringStringPtr(StdString(value), start, end)
}

func StringSubstr(value any, pos int, length int, hasLength bool) *string {
	return StringSubstrStringPtr(StdString(value), pos, length, hasLength)
}

func StringIndexOf(value any, search any, startIndex int, hasStart bool) int {
	return StringIndexOfStringPtr(StdString(value), StdString(search), startIndex, hasStart)
}

func StringLastIndexOf(value any, search any, startIndex int, hasStart bool) int {
	return StringLastIndexOfStringPtr(StdString(value), StdString(search), startIndex, hasStart)
}

func StringSplit(value any, delimiter any) []*string {
	return StringSplitStringPtr(StdString(value), StdString(delimiter))
}

func StringToLowerCase(value any) *string {
	return StringToLowerCaseStringPtr(StdString(value))
}

func StringToUpperCase(value any) *string {
	return StringToUpperCaseStringPtr(StdString(value))
}

// StringBufCell is the growable storage of the staged StringBuf
// (std/go/_std/StringBuf.hx).
//
// What: It holds the exact bytes added so far and the number of characters
// they form, which is the String.length of the content.
// Why: The generic Haxe StringBuf stores a String and appends with `b += x`.
// Each add then copied the whole content, so building a long string took
// quadratic time (haxe_go-n4ck). A strings.Builder grows its byte slice by
// doubling, so an add costs amortized constant time, and String() returns
// the bytes without a copy. The builder never changes bytes it already
// holds, so a String returned earlier stays valid while adds continue.
// How: runes counts the characters of text[:counted]. After an add, the
// character that starts at the last non-continuation byte may still be
// incomplete; its bytes stay after counted until a later add completes it.
// See countCompleteCharacters.
type StringBufCell struct {
	text    strings.Builder
	runes   int
	counted int
}

// StringBufNew returns empty StringBuf storage.
func StringBufNew() *StringBufCell {
	return &StringBufCell{}
}

// StringBufAdd appends a String; null appends "null", as `b += x` did.
func StringBufAdd(cell *StringBufCell, value *string) {
	cell.text.WriteString(stringValueOrNullToken(value))
	cell.countCompleteCharacters()
}

// StringBufAddChar appends the character with the code point code. It writes
// what String.fromCharCode(code) returns, so an invalid code point appends
// U+FFFD as before.
func StringBufAddChar(cell *StringBufCell, code int) {
	cell.text.WriteRune(rune(code))
	cell.countCompleteCharacters()
}

// StringBufLength returns the String.length of the content in characters.
func StringBufLength(cell *StringBufCell) int {
	return cell.runes + utf8.RuneCountInString(cell.text.String()[cell.counted:])
}

// StringBufToString returns the content without copying its bytes.
func StringBufToString(cell *StringBufCell) *string {
	return StringFromLiteral(cell.text.String())
}

// countCompleteCharacters moves counted past every character that later adds
// cannot change, so StringBufLength reads at most three uncounted bytes.
//
// String.length counts characters the way utf8.RuneCountInString does: each
// byte that does not start a valid UTF-8 sequence is one character. A later
// byte can change that count only for a lead byte whose sequence runs past
// the current end. Such a lead byte is the last non-continuation byte and
// sits in the last three bytes. A non-continuation byte never continues an
// earlier sequence, so the count of the bytes before it is final.
func (cell *StringBufCell) countCompleteCharacters() {
	pending := cell.text.String()[cell.counted:]
	complete := len(pending)
	for back := 1; back < utf8.UTFMax && back <= len(pending); back++ {
		start := len(pending) - back
		if utf8.RuneStart(pending[start]) {
			if !utf8.FullRuneInString(pending[start:]) {
				complete = start
			}
			break
		}
	}
	cell.runes += utf8.RuneCountInString(pending[:complete])
	cell.counted += complete
}
