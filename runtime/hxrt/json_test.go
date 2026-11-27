package hxrt

import (
	"math"
	"testing"
)

func TestJsonParseBuildsPortableArrayCarriers(t *testing.T) {
	decoded := JsonParse(StringFromLiteral(`{"items":[1,[2,3]]}`))
	object, ok := decoded.(map[string]any)
	if !ok {
		t.Fatalf("decoded root type = %T, want map[string]any", decoded)
	}

	items, ok := object["items"].(*Array)
	if !ok {
		t.Fatalf("decoded items type = %T, want *Array", object["items"])
	}
	if items.Len() != 2 {
		t.Fatalf("decoded items length = %d, want 2", items.Len())
	}
	nested, ok := items.Get(1).(*Array)
	if !ok {
		t.Fatalf("decoded nested type = %T, want *Array", items.Get(1))
	}
	if nested.Len() != 2 || nested.Get(0) != 2 || nested.Get(1) != 3 {
		t.Fatalf("decoded nested values = %#v, want [2 3]", nested.Values())
	}
}

func TestJsonParseBoxesStringsForTypedDynamicCasts(t *testing.T) {
	decoded := JsonParse(StringFromLiteral(`{"name":"alpha","nested":{"name":"beta"}}`))
	object, ok := decoded.(map[string]any)
	if !ok {
		t.Fatalf("decoded root type = %T, want map[string]any", decoded)
	}

	name, ok := object["name"].(*string)
	if !ok || name == nil || *name != "alpha" {
		t.Fatalf("decoded name = %#v (%T), want *string(alpha)", object["name"], object["name"])
	}
	nested, ok := object["nested"].(map[string]any)
	if !ok {
		t.Fatalf("decoded nested type = %T, want map[string]any", object["nested"])
	}
	nestedName, ok := nested["name"].(*string)
	if !ok || nestedName == nil || *nestedName != "beta" {
		t.Fatalf("decoded nested name = %#v (%T), want *string(beta)", nested["name"], nested["name"])
	}
}

func TestJsonStringifyTraversesPortableArrayCarriers(t *testing.T) {
	value := map[string]any{
		"items": NewArray(1, NewArray(2, 3)),
	}

	got := JsonStringify(value, nil)
	if got == nil || *got != `{"items":[1,[2,3]]}` {
		t.Fatalf("JsonStringify() = %v, want nested JSON arrays", StdString(got))
	}
}

func TestJsonStringifyRejectsCyclicPortableArray(t *testing.T) {
	value := NewArray(nil)
	value.Set(0, value)

	got := JsonStringify(value, nil)
	if got == nil || *got != "null" {
		t.Fatalf("JsonStringify(cycle) = %v, want null", StdString(got))
	}
}

func TestJsonStringifyAllowsRepeatedArrayOutsideActivePath(t *testing.T) {
	shared := NewArray(1)
	value := NewArray(shared, shared)

	got := JsonStringify(value, nil)
	if got == nil || *got != `[[1],[1]]` {
		t.Fatalf("JsonStringify(repeated alias) = %v, want [[1],[1]]", StdString(got))
	}
}

func TestJsonStringifyHonorsPresentIndentation(t *testing.T) {
	value := map[string]any{"items": NewArray(1, 2)}

	for _, test := range []struct {
		name  string
		space *string
		want  string
	}{
		{name: "omitted", space: nil, want: `{"items":[1,2]}`},
		{name: "empty", space: StringFromLiteral(""), want: `{
"items": [
1,
2
]
}`},
		{name: "two spaces", space: StringFromLiteral("  "), want: `{
  "items": [
    1,
    2
  ]
}`},
		{name: "tab", space: StringFromLiteral("\t"), want: "{\n\t\"items\": [\n\t\t1,\n\t\t2\n\t]\n}"},
	} {
		t.Run(test.name, func(t *testing.T) {
			got := JsonStringify(value, test.space)
			if got == nil {
				t.Fatal("JsonStringify() = nil")
			}
			if *got != test.want {
				t.Fatalf("JsonStringify() = %q, want %q", *got, test.want)
			}
		})
	}
}

// TestJsonStringifyWritesFloatsAsHaxe checks haxe.Json against `--interp`:
// Haxe's JsonPrinter writes a finite Float as Std.string does and any other
// Float as null, without dropping the rest of the document (haxe_go-rlvo).
func TestJsonStringifyWritesFloatsAsHaxe(t *testing.T) {
	values := NewArray(1e8, 2147483647.0, 0.30000000000000004, 1e15, 1e21, 1e-7, math.Copysign(0, -1), 1.5, math.NaN(), math.Inf(1))
	if got, want := *JsonStringify(values, nil), "[100000000,2147483647,0.300000000000000044,1e+15,1e+21,1e-07,-0,1.5,null,null]"; got != want {
		t.Fatalf("JsonStringify(floats) = %s, want %s", got, want)
	}
	if got, want := *JsonStringify(map[string]any{"big": 1e8, "count": 3}, nil), `{"big":100000000,"count":3}`; got != want {
		t.Fatalf("JsonStringify(object) = %s, want %s", got, want)
	}
}

// TestJsonParseDecodesIntegralNumbersAsHaxeInt checks haxe.Json against
// `--interp` (haxe_go-2bge). Haxe's JsonParser returns an Int for a number
// written without a `.` whose value is integral and fits in 32 bits, and a
// Float for every other number. A typed `{count:Int}` read asserts a Go int.
func TestJsonParseDecodesIntegralNumbersAsHaxeInt(t *testing.T) {
	for _, test := range []struct {
		text string
		want any
	}{
		{text: "4", want: 4},
		{text: "0", want: 0},
		{text: "-5", want: -5},
		{text: "-0", want: 0},
		{text: "1e3", want: 1000},
		{text: "1E2", want: 100},
		{text: "1e+2", want: 100},
		{text: "10e-1", want: 1},
		{text: "1e-400", want: 0},
		{text: "2147483647", want: 2147483647},
		{text: "-2147483648", want: -2147483648},
		{text: "25e-1", want: 2.5},
		{text: "1.5", want: 1.5},
		{text: "4.0", want: 4.0},
		{text: "0.0", want: 0.0},
		{text: "-0.0", want: math.Copysign(0, -1)},
		{text: "2147483647.0", want: 2147483647.0},
		{text: "2147483648", want: 2147483648.0},
		{text: "-2147483649", want: -2147483649.0},
		{text: "4294967296", want: 4294967296.0},
		{text: "9007199254740993", want: 9007199254740992.0},
		{text: "12345678901234567890", want: 12345678901234567890.0},
		{text: "1e20", want: 1e20},
		{text: "1e400", want: math.Inf(1)},
		{text: "-1e400", want: math.Inf(-1)},
	} {
		t.Run(test.text, func(t *testing.T) {
			got := JsonParse(StringFromLiteral(test.text))
			if got != test.want {
				t.Fatalf("JsonParse(%s) = %#v (%T), want %#v (%T)", test.text, got, got, test.want, test.want)
			}
			if want, ok := test.want.(float64); ok && math.Signbit(want) != math.Signbit(got.(float64)) {
				t.Fatalf("JsonParse(%s) sign = %v, want %v", test.text, math.Signbit(got.(float64)), math.Signbit(want))
			}
		})
	}

	decoded, ok := JsonParse(StringFromLiteral(`{"count":4,"items":[1,2.5,{"n":-0}]}`)).(map[string]any)
	if !ok {
		t.Fatal("JsonParse(object) is not a map")
	}
	if decoded["count"] != 4 {
		t.Fatalf("count = %#v (%T), want int 4", decoded["count"], decoded["count"])
	}
	items := decoded["items"].(*Array)
	if items.Get(0) != 1 || items.Get(1) != 2.5 || items.Get(2).(map[string]any)["n"] != 0 {
		t.Fatalf("items = %#v, want [1 2.5 {n:0}]", items.Values())
	}
}

// TestJsonParseThrowsHaxeJsonParserErrors checks hxrt.JsonParse against
// `--interp` (haxe_go-c5st): text that is not exactly one JSON value throws
// the String that Haxe's JsonParser throws, with the position in characters.
func TestJsonParseThrowsHaxeJsonParserErrors(t *testing.T) {
	for _, test := range []struct {
		text string
		want string
	}{
		{text: `{"""a": 1}`, want: "error: Invalid char 34 at position 3"},
		{text: "[1,", want: "error: Invalid char null at position 3"},
		{text: "1 2", want: "error: Invalid char 50 at position 2"},
		{text: "", want: "error: Invalid char null at position 0"},
		{text: "   ", want: "error: Invalid char null at position 3"},
		{text: "[1] x", want: "error: Invalid char 120 at position 4"},
		{text: `{"a":}`, want: "error: Invalid char 125 at position 5"},
		{text: "[1,]", want: "error: Invalid char 93 at position 3"},
		{text: `{"a":1,}`, want: "error: Invalid char 125 at position 7"},
		{text: "{,}", want: "error: Invalid char 44 at position 1"},
		{text: `{"a"}`, want: "error: Invalid char 125 at position 4"},
		{text: `{"a":1 "b":2}`, want: "error: Invalid char 34 at position 7"},
		{text: ".5", want: "error: Invalid char 46 at position 0"},
		{text: "+1", want: "error: Invalid char 43 at position 0"},
		{text: "NaN", want: "error: Invalid char 78 at position 0"},
		{text: "tru", want: "error: Invalid char 116 at position 0"},
		{text: "nulx", want: "error: Invalid char 110 at position 0"},
		{text: "truex", want: "error: Invalid char 120 at position 4"},
		{text: "01", want: "error: Invalid number at position 0: 01"},
		{text: "-01", want: "error: Invalid number at position 0: -01"},
		{text: "1.", want: "error: Invalid number at position 0: 1."},
		{text: "-", want: "error: Invalid number at position 0: -"},
		{text: "1e", want: "error: Invalid number at position 0: 1e"},
		{text: "1e5+", want: "error: Invalid number at position 0: 1e5+"},
		{text: "0e5", want: "error: Invalid number at position 0: 0e"},
		{text: "0.0e3", want: "error: Invalid number at position 0: 0.0e"},
		{text: `"abc`, want: "error: Unclosed string"},
		{text: `"\u12"`, want: "error: Unclosed string"},
		{text: `"a\x"`, want: `error: Invalid escape sequence \x at position 3`},
		{text: `"\uD800\x"`, want: `error: Invalid escape sequence \x at position 8`},
		{text: `"a\`, want: "error: Null Access"},
		{text: `"\uD800\`, want: "error: Null Access"},
		{text: `"\uZZZZ"`, want: "error: Null Access"},
		{text: `"\u"`, want: "error: Null Access"},
		{text: `"\uD800\uZZZZ"`, want: "error: Invalid operation: null - 56320"},
		// Positions and character codes count Unicode characters.
		{text: "é", want: "error: Invalid char 233 at position 0"},
		{text: `"é" x`, want: "error: Invalid char 120 at position 4"},
		{text: `["😀", x]`, want: "error: Invalid char 120 at position 6"},
		{text: `"\é"`, want: `error: Invalid escape sequence \é at position 2`},
		{text: "-é", want: "error: Invalid number at position 0: -é"},
		{text: "0é", want: "error: Invalid char 233 at position 1"},
	} {
		t.Run(test.text, func(t *testing.T) {
			if got := dynamicOutcome(func() any { return JsonParse(StringFromLiteral(test.text)) }); got != test.want {
				t.Fatalf("JsonParse(%q) = %q, want %q", test.text, got, test.want)
			}
		})
	}

	// The thrown value is a Haxe String, so `catch (e:String)` receives it.
	func() {
		defer func() {
			failure, ok := recover().(HaxeException)
			if !ok {
				t.Fatal("JsonParse(invalid) did not throw a Haxe value")
			}
			if text, ok := failure.Value.(*string); !ok || text == nil {
				t.Fatalf("JsonParse(invalid) threw %#v (%T), want *string", failure.Value, failure.Value)
			}
		}()
		JsonParse(StringFromLiteral("[1,"))
	}()

	if got := JsonParse(StringFromLiteral(" 7 \n")); got != 7 {
		t.Fatalf("JsonParse(padded) = %#v, want 7", got)
	}
}

// TestJsonParseAcceptsWhatHaxeJsonParserAccepts checks the values of text
// that Haxe's JsonParser reads differently from encoding/json: a raw control
// character in a string, `1.e5`, and its handling of `\u` escapes.
func TestJsonParseAcceptsWhatHaxeJsonParserAccepts(t *testing.T) {
	for _, test := range []struct {
		text string
		want string
	}{
		{text: "\"a\nb\"", want: "S:a\nb"},
		{text: "\"\t\"", want: "S:\t"},
		{text: "1.e5", want: "F:100000"},
		{text: "-1.e-5", want: "F:-1e-05"},
		{text: "true ", want: "B:true"},
		{text: "null", want: "null"},
		{text: `"\u00e9"`, want: "S:é"},
		{text: `"\/\\\"\b\f\n\r\t"`, want: "S:/\\\"\b\f\n\r\t"},
		{text: `"\uD83D\uDE00x"`, want: "S:😀x"},
		{text: `"\uD800"`, want: "S:\uFFFD"},
		{text: `"\uD800\n"`, want: "S:\uFFFD\n"},
		{text: `"\uD800\u0041"`, want: "S:\uFFFD"},
		{text: `"\uD800abc"`, want: "S:\uFFFDabc"},
		{text: `"\uD800abc\n"`, want: "S:abc\uFFFD\n"},
		{text: `"\u00zz"`, want: "S:\x00"},
		{text: `"\u00é9x"`, want: "S:\x00x"},
		{text: `"é\u00e9é"`, want: "S:ééé"},
		{text: "\n\t {\"a\" : [ 1 , 2 ] } \r\n", want: "?:{a: [1,2]}"},
		{text: `{"a":1,"a":2}`, want: "?:{a: 2}"},
	} {
		t.Run(test.text, func(t *testing.T) {
			if got := dynamicOutcome(func() any { return JsonParse(StringFromLiteral(test.text)) }); got != test.want {
				t.Fatalf("JsonParse(%q) = %q, want %q", test.text, got, test.want)
			}
		})
	}
}

// TestJsonStringifyRoundTripsParsedNumbers checks that a decoded Int prints
// as itself and a decoded Float keeps the text Haxe's JsonPrinter writes.
func TestJsonStringifyRoundTripsParsedNumbers(t *testing.T) {
	source := `[4,4.5,[1,2.0,-0,1e3,2147483648],{"e":-0.0},{"f":-7}]`
	if got, want := *JsonStringify(JsonParse(StringFromLiteral(source)), nil), `[4,4.5,[1,2,0,1000,2147483648],{"e":-0},{"f":-7}]`; got != want {
		t.Fatalf("JsonStringify(JsonParse(...)) = %s, want %s", got, want)
	}
}
