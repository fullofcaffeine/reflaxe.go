package hxrt

import (
	"strings"
	"sync"
	"testing"
	"time"
	"unicode/utf8"
)

func naiveCharAt(raw string, index int) string {
	if index < 0 {
		return ""
	}
	runeIndex := 0
	for byteIndex, runeValue := range raw {
		if runeIndex == index {
			if runeValue == utf8.RuneError {
				return storedCharacter(raw, byteIndex)
			}
			return string(runeValue)
		}
		runeIndex++
	}
	return ""
}

func naiveCharCodeAt(raw string, index int) int {
	if index < 0 {
		return -1
	}
	runeIndex := 0
	for _, runeValue := range raw {
		if runeIndex == index {
			return int(runeValue)
		}
		runeIndex++
	}
	return -1
}

func TestStringIndexMatchesNaiveAcrossASCIIUnicodeAndInvalidBytes(t *testing.T) {
	samples := []string{
		strings.Repeat("{\"a\":1},", 40),
		strings.Repeat("aé€😀", 80),
		strings.Repeat("abc\x80\xff\xef\xbf\xbd\xc2\xa9\xf0\x9f\x98\x80", 30),
		strings.Repeat("\xff", 150),
	}
	for _, sample := range samples {
		ptr := StringFromLiteral(sample)
		wantLen := utf8.RuneCountInString(sample)
		if got := StringLengthStringPtr(ptr); got != wantLen {
			t.Fatalf("length = %d, want %d", got, wantLen)
		}
		for i := -1; i <= wantLen+1; i++ {
			if got, want := *StringCharAtStringPtr(ptr, i), naiveCharAt(sample, i); got != want {
				t.Fatalf("charAt(%d) = %x, want %x", i, got, want)
			}
			if got, want := StringCharCodeAtStringPtr(ptr, i), naiveCharCodeAt(sample, i); got != want {
				t.Fatalf("charCodeAt(%d) = %d, want %d", i, got, want)
			}
		}
		for _, pair := range [][2]int{{0, 0}, {0, 1}, {1, 5}, {60, 135}, {wantLen - 5, wantLen}, {-2, 10}, {wantLen + 5, wantLen + 10}, {10, 5}} {
			if got, want := *StringSliceCodePointsStringPtr(ptr, pair[0], pair[1]), sliceStringByRuneRange(sample, pair[0], pair[1]); got != want {
				t.Fatalf("slice(%d,%d) = %x, want %x", pair[0], pair[1], got, want)
			}
			cs, ce := clampSubstringRange(pair[0], pair[1], wantLen)
			if got, want := *StringSubstringStringPtr(ptr, pair[0], pair[1]), sliceStringByRuneRange(sample, cs, ce); got != want {
				t.Fatalf("substring(%d,%d) = %x, want %x", pair[0], pair[1], got, want)
			}
		}
	}
}

func TestStringIndexLinearScanPerformance(t *testing.T) {
	ascii := StringFromLiteral(strings.Repeat("{\"a\":12345}", 40000))
	start := time.Now()
	total := 0
	for i := 0; i < StringLengthStringPtr(ascii); i++ {
		total += StringCharCodeAtStringPtr(ascii, i)
		if *StringCharAtStringPtr(ascii, i) == "" {
			t.Fatalf("unexpected empty charAt(%d)", i)
		}
	}
	if total == 0 {
		t.Fatal("unexpected zero checksum")
	}
	if elapsed := time.Since(start); elapsed > 5*time.Second {
		t.Fatalf("440k ASCII scan took %v, expected linear time", elapsed)
	}

	unicodeText := StringFromLiteral(strings.Repeat("aé€😀", 25000))
	start = time.Now()
	n := StringLengthStringPtr(unicodeText)
	if n != 100000 {
		t.Fatalf("unicode length = %d, want 100000", n)
	}
	for i := 0; i < n; i++ {
		if StringCharCodeAtStringPtr(unicodeText, i) < 0 {
			t.Fatalf("unexpected -1 at %d", i)
		}
	}
	if elapsed := time.Since(start); elapsed > 5*time.Second {
		t.Fatalf("100k Unicode scan took %v, expected linear time", elapsed)
	}
}

func TestStringIndexConcurrentRaceFree(t *testing.T) {
	inputs := make([]*string, 16)
	for i := range inputs {
		if i%2 == 0 {
			inputs[i] = StringFromLiteral(strings.Repeat("ascii-segment-", 20))
		} else {
			inputs[i] = StringFromLiteral(strings.Repeat("ü€😀\x80", 40))
		}
	}
	var wg sync.WaitGroup
	for g := 0; g < 16; g++ {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			for round := 0; round < 50; round++ {
				s := inputs[(id+round)%len(inputs)]
				n := StringLengthStringPtr(s)
				_ = StringCharAtStringPtr(s, n/2)
				_ = StringCharCodeAtStringPtr(s, n-1)
				_ = StringSubstringStringPtr(s, 3, n-3)
			}
		}(g)
	}
	wg.Wait()
}

func naiveIndexOf(raw string, needle string, startIndex int, hasStart bool) int {
	total := utf8.RuneCountInString(raw)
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
	needleLen := utf8.RuneCountInString(needle)
	if needleLen > total-start {
		return -1
	}
	for index := start; index <= total-needleLen; index++ {
		if sliceStringByRuneRange(raw, index, index+needleLen) == needle {
			return index
		}
	}
	return -1
}

func naiveLastIndexOf(raw string, needle string, startIndex int, hasStart bool) int {
	total := utf8.RuneCountInString(raw)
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
	needleLen := utf8.RuneCountInString(needle)
	if needleLen > total || start < 0 {
		return -1
	}
	maxStart := start
	if maxStart > total-needleLen {
		maxStart = total - needleLen
	}
	for index := maxStart; index >= 0; index-- {
		if sliceStringByRuneRange(raw, index, index+needleLen) == needle {
			return index
		}
	}
	return -1
}

func TestStringIndexOfAndLastIndexOfMatchNaive(t *testing.T) {
	haystacks := []string{
		"",
		"abcabcabc",
		strings.Repeat("{\"id\":\"bd-123\",\"title\":\"hello\"}\n", 4),
		"aé€😀aé€😀b",
		"€\xe2\x82x€\x82",
		"\xe2\x82€a\xffb\xfe€",
		"a\xffb\xffc",
	}
	needles := []string{
		"",
		"a",
		"abc",
		"title",
		"missing",
		"€",
		"é€",
		"😀",
		"\xff",
		"\x82",
		"\xe2\x82",
		"\uFFFD",
	}
	for _, raw := range haystacks {
		ptr := StringFromLiteral(raw)
		total := utf8.RuneCountInString(raw)
		starts := []int{-total - 2, -2, -1, 0, 1, total / 2, total - 1, total, total + 3}
		for _, needle := range needles {
			nPtr := StringFromLiteral(needle)
			if got, want := StringIndexOfStringPtr(ptr, nPtr, 0, false), naiveIndexOf(raw, needle, 0, false); got != want {
				t.Fatalf("indexOf(%q, %q, none) = %d, want %d", raw, needle, got, want)
			}
			if got, want := StringLastIndexOfStringPtr(ptr, nPtr, 0, false), naiveLastIndexOf(raw, needle, 0, false); got != want {
				t.Fatalf("lastIndexOf(%q, %q, none) = %d, want %d", raw, needle, got, want)
			}
			for _, st := range starts {
				if got, want := StringIndexOfStringPtr(ptr, nPtr, st, true), naiveIndexOf(raw, needle, st, true); got != want {
					t.Fatalf("indexOf(%q, %q, %d) = %d, want %d", raw, needle, st, got, want)
				}
				if got, want := StringLastIndexOfStringPtr(ptr, nPtr, st, true), naiveLastIndexOf(raw, needle, st, true); got != want {
					t.Fatalf("lastIndexOf(%q, %q, %d) = %d, want %d", raw, needle, st, got, want)
				}
			}
		}
	}
}

func TestStringIndexOfLinearPerformance(t *testing.T) {
	ascii := StringFromLiteral(strings.Repeat("0123456789abcdef", 2000) + "NEEDLE")
	needle := StringFromLiteral("NEEDLE")
	start := time.Now()
	for i := 0; i < 50; i++ {
		if got := StringIndexOfStringPtr(ascii, needle, 0, false); got != 32000 {
			t.Fatalf("ascii indexOf = %d, want 32000", got)
		}
		if got := StringLastIndexOfStringPtr(ascii, needle, 0, false); got != 32000 {
			t.Fatalf("ascii lastIndexOf = %d, want 32000", got)
		}
	}
	if elapsed := time.Since(start); elapsed > 2*time.Second {
		t.Fatalf("50x 32k ASCII indexOf/lastIndexOf took %v, expected linear time", elapsed)
	}

	unicodeText := StringFromLiteral(strings.Repeat("aé€😀", 5000) + "🎯")
	target := StringFromLiteral("🎯")
	start = time.Now()
	for i := 0; i < 50; i++ {
		if got := StringIndexOfStringPtr(unicodeText, target, 0, false); got != 20000 {
			t.Fatalf("unicode indexOf = %d, want 20000", got)
		}
		if got := StringLastIndexOfStringPtr(unicodeText, target, 0, false); got != 20000 {
			t.Fatalf("unicode lastIndexOf = %d, want 20000", got)
		}
	}
	if elapsed := time.Since(start); elapsed > 2*time.Second {
		t.Fatalf("50x 20k Unicode indexOf/lastIndexOf took %v, expected linear time", elapsed)
	}
}

var stringIndexOfBenchSink int

func BenchmarkStringIndexOf(b *testing.B) {
	ascii := StringFromLiteral(strings.Repeat("0123456789abcdef", 256) + "NEEDLE")
	asciiNeedle := StringFromLiteral("NEEDLE")
	b.Run("ascii_4k", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			stringIndexOfBenchSink = StringIndexOfStringPtr(ascii, asciiNeedle, 0, false)
		}
	})
	unicodeText := StringFromLiteral(strings.Repeat("aé€😀", 1024) + "🎯")
	unicodeNeedle := StringFromLiteral("🎯")
	b.Run("unicode_4k", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			stringIndexOfBenchSink = StringIndexOfStringPtr(unicodeText, unicodeNeedle, 0, false)
		}
	})
}

func BenchmarkStringLastIndexOf(b *testing.B) {
	ascii := StringFromLiteral("NEEDLE" + strings.Repeat("0123456789abcdef", 256))
	asciiNeedle := StringFromLiteral("NEEDLE")
	b.Run("ascii_4k", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			stringIndexOfBenchSink = StringLastIndexOfStringPtr(ascii, asciiNeedle, 0, false)
		}
	})
	unicodeText := StringFromLiteral("🎯" + strings.Repeat("aé€😀", 1024))
	unicodeNeedle := StringFromLiteral("🎯")
	b.Run("unicode_4k", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			stringIndexOfBenchSink = StringLastIndexOfStringPtr(unicodeText, unicodeNeedle, 0, false)
		}
	})
}
