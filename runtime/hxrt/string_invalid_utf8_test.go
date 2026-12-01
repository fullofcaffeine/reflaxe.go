package hxrt

import (
	"strings"
	"testing"
	"unicode/utf8"
)

// invalidUTF8Inputs hold bytes that are not valid UTF-8 next to valid text.
// Each such byte is one Haxe character (haxe_go-uq4h).
var invalidUTF8Inputs = []string{
	"a\xffb",           // a byte that never starts a sequence
	"\xe2\x82",         // the first two bytes of "€", cut short
	"\xe2\x82€",        // a cut-short sequence, then the full one
	"\xed\xa0\x80z",    // an encoded UTF-16 surrogate
	"\xc0\xaf",         // an overlong "/"
	"é\xfe\xff\uFFFDx", // invalid bytes next to a real U+FFFD
	"\x80",             // a lone continuation byte
}

// characters returns the Haxe characters of raw: one per valid UTF-8
// sequence and one per byte that does not start one.
func characters(raw string) []string {
	var out []string
	for len(raw) > 0 {
		_, width := utf8.DecodeRuneInString(raw)
		out = append(out, raw[:width])
		raw = raw[width:]
	}
	return out
}

func TestStringMethodsKeepInvalidUTF8BytesAsCharacters(t *testing.T) {
	inputs := append([]string{"", "abc", "a😀bé"}, invalidUTF8Inputs...)
	for _, input := range inputs {
		value := input
		want := characters(input)
		if got := StringLengthStringPtr(&value); got != len(want) {
			t.Fatalf("length(%q) = %d, want %d", input, got, len(want))
		}
		for index, character := range want {
			if got := *StringCharAtStringPtr(&value, index); got != character {
				t.Errorf("charAt(%q, %d) = %q, want %q", input, index, got, character)
			}
			if got := *StringSubstrStringPtr(&value, index, 1, true); got != character {
				t.Errorf("substr(%q, %d, 1) = %q, want %q", input, index, got, character)
			}
			if got := *StringSubstringStringPtr(&value, index, index+1); got != character {
				t.Errorf("substring(%q, %d, %d) = %q, want %q", input, index, index+1, got, character)
			}
			if got := *StringSliceCodePointsStringPtr(&value, index, index+1); got != character {
				t.Errorf("sliceCodePoints(%q, %d) = %q, want %q", input, index, got, character)
			}
			code, _ := utf8.DecodeRuneInString(character)
			if got := StringCharCodeAtStringPtr(&value, index); got != int(code) {
				t.Errorf("charCodeAt(%q, %d) = %#x, want %#x", input, index, got, code)
			}
			if got := StringIndexOfStringPtr(&value, &character, index, true); got != index {
				t.Errorf("indexOf(%q, %q, %d) = %d, want %d", input, character, index, got, index)
			}
		}
		empty := ""
		parts := StringSplitStringPtr(&value, &empty)
		if len(parts) != len(want) {
			t.Fatalf("split(%q, \"\") has %d parts, want %d", input, len(parts), len(want))
		}
		var joined strings.Builder
		for index, part := range parts {
			if *part != want[index] {
				t.Errorf("split(%q, \"\")[%d] = %q, want %q", input, index, *part, want[index])
			}
			joined.WriteString(*part)
		}
		if joined.String() != input {
			t.Errorf("split(%q, \"\").join(\"\") = %q", input, joined.String())
		}
	}
}

func TestStringCharCodeAtReportsReplacementCodeForInvalidByte(t *testing.T) {
	value := "a\xffb"
	if got := StringCharCodeAtStringPtr(&value, 1); got != utf8.RuneError {
		t.Fatalf("charCodeAt(1) = %#x, want U+FFFD", got)
	}
	replacement := "\uFFFD"
	if got := StringIndexOfStringPtr(&value, &replacement, 0, false); got != -1 {
		t.Fatalf("indexOf(U+FFFD) = %d, want -1: an invalid byte is not the character U+FFFD", got)
	}
}

func TestStringCaseConversionKeepsInvalidUTF8Bytes(t *testing.T) {
	tests := []struct {
		input, upper, lower string
	}{
		{input: "a\xffB", upper: "A\xffB", lower: "a\xffb"},
		{input: "é\xe2\x82Ü\x80", upper: "É\xe2\x82Ü\x80", lower: "é\xe2\x82ü\x80"},
		{input: "\uFFFDa\xff", upper: "\uFFFDA\xff", lower: "\uFFFDa\xff"},
		// Valid text with a real U+FFFD takes the fast path.
		{input: "a\uFFFDb", upper: "A\uFFFDB", lower: "a\uFFFDb"},
		// Valid text keeps Go's own conversion.
		{input: "abc", upper: strings.ToUpper("abc"), lower: "abc"},
		{input: "Straße İ", upper: strings.ToUpper("Straße İ"), lower: strings.ToLower("Straße İ")},
	}
	for _, test := range tests {
		value := test.input
		if got := *StringToUpperCaseStringPtr(&value); got != test.upper {
			t.Errorf("toUpperCase(%q) = %q, want %q", test.input, got, test.upper)
		}
		if got := *StringToLowerCaseStringPtr(&value); got != test.lower {
			t.Errorf("toLowerCase(%q) = %q, want %q", test.input, got, test.lower)
		}
	}
}

var stringCharacterBenchmarkSink *string
var stringSplitBenchmarkSink []*string

// stringBenchmarkInputs are valid UTF-8, the common case, plus one input with
// an invalid byte.
var stringBenchmarkInputs = []struct {
	name, value string
}{
	{name: "ascii", value: "BD_ROUTING_DEFAULT=https://example.com/path?q=1"},
	{name: "unicode", value: "café ☕ naïve 😀 résumé, Grüße aus Köln"},
	{name: "invalid", value: "BD_ROUTING_DEFAULT=a\xffb\xfe caf\xc3\xa9 \xe2\x82 end"},
}

func BenchmarkStringCharAt(b *testing.B) {
	for _, input := range stringBenchmarkInputs {
		value := input.value
		length := StringLengthStringPtr(&value)
		b.Run(input.name, func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				for index := 0; index < length; index++ {
					stringCharacterBenchmarkSink = StringCharAtStringPtr(&value, index)
				}
			}
		})
	}
}

func BenchmarkStringSplitEmpty(b *testing.B) {
	empty := ""
	for _, input := range stringBenchmarkInputs {
		value := input.value
		b.Run(input.name, func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				stringSplitBenchmarkSink = StringSplitStringPtr(&value, &empty)
			}
		})
	}
}

func BenchmarkStringToUpperCase(b *testing.B) {
	for _, input := range stringBenchmarkInputs {
		value := input.value
		b.Run(input.name, func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				stringCharacterBenchmarkSink = StringToUpperCaseStringPtr(&value)
			}
		})
	}
}

func BenchmarkStringToLowerCase(b *testing.B) {
	for _, input := range stringBenchmarkInputs {
		value := input.value
		b.Run(input.name, func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				stringCharacterBenchmarkSink = StringToLowerCaseStringPtr(&value)
			}
		})
	}
}

func TestStringSplitCutsOnlyAtWholeCharacters(t *testing.T) {
	tests := []struct {
		input, separator string
		want             []string
	}{
		{input: "a\xffb\xffc", separator: "\xff", want: []string{"a", "b", "c"}},
		{input: "\xffa\xff", separator: "\xff", want: []string{"", "a", ""}},
		// 0x82 inside "€" (e2 82 ac) is not a character of its own.
		{input: "€x\x82", separator: "\x82", want: []string{"€x", ""}},
		// "\xe2\x82" is two characters; at the start of "€" it is not.
		{input: "€\xe2\x82x", separator: "\xe2\x82", want: []string{"€", "x"}},
		{input: "a,b,", separator: ",", want: []string{"a", "b", ""}},
	}
	for _, test := range tests {
		value, separator := test.input, test.separator
		parts := StringSplitStringPtr(&value, &separator)
		got := make([]string, len(parts))
		for index, part := range parts {
			got[index] = *part
		}
		if strings.Join(got, "|") != strings.Join(test.want, "|") || len(got) != len(test.want) {
			t.Errorf("split(%q, %q) = %q, want %q", test.input, test.separator, got, test.want)
		}
		// split and indexOf agree on where the separator is.
		if found := StringIndexOfStringPtr(&value, &separator, 0, false) >= 0; found != (len(test.want) > 1) {
			t.Errorf("indexOf(%q, %q) found=%v, but split gives %d parts", test.input, test.separator, found, len(test.want))
		}
	}
}

func BenchmarkStringSplitSeparator(b *testing.B) {
	separator := "/"
	for _, input := range stringBenchmarkInputs {
		value := input.value
		b.Run(input.name, func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				stringSplitBenchmarkSink = StringSplitStringPtr(&value, &separator)
			}
		})
	}
}
