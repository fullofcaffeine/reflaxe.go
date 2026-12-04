package hxrt

import (
	"math/rand"
	"strconv"
	"strings"
	"testing"
	"unicode/utf8"
)

// The staged StringBuf (std/go/_std/StringBuf.hx) appends through these
// helpers. The generic Haxe StringBuf appended with `b += x`, which copied
// the whole content on every add and made building a long string quadratic
// (haxe_go-n4ck).

func TestStringBufAppendsTextNullAndCharacters(t *testing.T) {
	cell := StringBufNew()
	if got := *StringBufToString(cell); got != "" || StringBufLength(cell) != 0 {
		t.Fatalf("new StringBuf = %q (length %d), want empty", got, StringBufLength(cell))
	}

	StringBufAdd(cell, StringFromLiteral("héllo "))
	StringBufAdd(cell, nil)
	StringBufAddChar(cell, 0x20AC)
	StringBufAddChar(cell, 0x1F600)
	StringBufAddChar(cell, 'A')

	want := "héllo null€😀A"
	if got := *StringBufToString(cell); got != want {
		t.Fatalf("StringBuf content = %q, want %q", got, want)
	}
	if got := StringBufLength(cell); got != utf8.RuneCountInString(want) {
		t.Fatalf("StringBuf length = %d, want %d", got, utf8.RuneCountInString(want))
	}
}

// addChar has always appended String.fromCharCode(c); an invalid code point
// keeps that result instead of gaining a new one.
func TestStringBufAddCharMatchesStringFromCharCode(t *testing.T) {
	for _, code := range []int{0, 'z', 0xE9, 0xFFFD, 0x10000, 0x10FFFF, -1, 0xD800, 0xDFFF, 0x110000, 1 << 40} {
		cell := StringBufNew()
		StringBufAddChar(cell, code)
		if got, want := *StringBufToString(cell), *StringFromCharCode(code); got != want {
			t.Fatalf("addChar(%#x) = %q, want String.fromCharCode result %q", code, got, want)
		}
		if got, want := StringBufLength(cell), StringLengthStringPtr(StringFromCharCode(code)); got != want {
			t.Fatalf("addChar(%#x) length = %d, want %d", code, got, want)
		}
	}
}

func TestStringBufToStringKeepsEarlierResultsWhenAppendingContinues(t *testing.T) {
	cell := StringBufNew()
	StringBufAdd(cell, StringFromLiteral("one"))
	first := StringBufToString(cell)
	for index := 0; index < 1000; index++ {
		StringBufAdd(cell, StringFromLiteral("-two"))
	}
	second := StringBufToString(cell)
	StringBufAddChar(cell, 0x1F600)

	if *first != "one" {
		t.Fatalf("first toString() changed to %q after more adds", *first)
	}
	if want := "one" + strings.Repeat("-two", 1000); *second != want {
		t.Fatalf("second toString() = %q, want %q", *second, want)
	}
	if got, want := *StringBufToString(cell), *second+"😀"; got != want {
		t.Fatalf("third toString() = %q, want %q", got, want)
	}
}

// A String can hold bytes that are not valid UTF-8, and one character can
// arrive split over two adds. The content keeps the exact bytes, and length
// must always equal String.length of that content.
func TestStringBufLengthCountsCharactersOfTheWholeContent(t *testing.T) {
	alphabet := []byte("a\x00\x7f\x80\xbf\xc2\xa9\xe2\x82\xac\xf0\x9f\x98\x80\xed\xa0\x80\xf4\x90\xff\xc0")
	random := rand.New(rand.NewSource(20261203))
	for trial := 0; trial < 2000; trial++ {
		cell := StringBufNew()
		var content strings.Builder
		for piece := random.Intn(12); piece >= 0; piece-- {
			if random.Intn(5) == 0 {
				code := []int{0x41, 0xE9, 0x20AC, 0x1F600, -5}[random.Intn(5)]
				StringBufAddChar(cell, code)
				content.WriteString(*StringFromCharCode(code))
			} else {
				bytes := make([]byte, random.Intn(6))
				for index := range bytes {
					bytes[index] = alphabet[random.Intn(len(alphabet))]
				}
				text := string(bytes)
				StringBufAdd(cell, &text)
				content.WriteString(text)
			}

			want := content.String()
			got := StringBufToString(cell)
			if *got != want {
				t.Fatalf("trial %d: content = %q, want %q", trial, *got, want)
			}
			if StringBufLength(cell) != StringLengthStringPtr(&want) {
				t.Fatalf("trial %d: length of %q = %d, want String.length %d", trial, want, StringBufLength(cell), StringLengthStringPtr(&want))
			}
		}
	}
}

// Appending must cost amortized constant time. Allocations show it without
// timing: a growing buffer reallocates about log2(n) times, while copying the
// whole content on every add allocates once per add.
func TestStringBufAppendsWithoutCopyingTheContentEachTime(t *testing.T) {
	const appends = 200000
	piece := StringFromLiteral("x")
	allocations := testing.AllocsPerRun(1, func() {
		cell := StringBufNew()
		for index := 0; index < appends; index++ {
			StringBufAdd(cell, piece)
		}
		if StringBufLength(cell) != appends {
			t.Fatalf("length = %d, want %d", StringBufLength(cell), appends)
		}
	})
	if allocations > 64 {
		t.Fatalf("%d adds made %.0f allocations, want at most 64", appends, allocations)
	}
}

var stringBufBenchmarkSink *string

// BenchmarkStringBufAppend compares the staged buffer with the String
// concatenation that the generic StringBuf lowered to.
func BenchmarkStringBufAppend(b *testing.B) {
	piece := StringFromLiteral("{\"k\":1},")
	for _, appends := range []int{1000, 10000} {
		b.Run("buffer/"+strconv.Itoa(appends), func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				cell := StringBufNew()
				for index := 0; index < appends; index++ {
					StringBufAdd(cell, piece)
				}
				stringBufBenchmarkSink = StringBufToString(cell)
			}
		})
		b.Run("concat/"+strconv.Itoa(appends), func(b *testing.B) {
			b.ReportAllocs()
			for iteration := 0; iteration < b.N; iteration++ {
				text := StringFromLiteral("")
				for index := 0; index < appends; index++ {
					text = StringConcatStringPtr(text, piece)
				}
				stringBufBenchmarkSink = text
			}
		})
	}
}
