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
