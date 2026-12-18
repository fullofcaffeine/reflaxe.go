package hxrt

import (
	"fmt"
	"testing"
)

func TestStringMapSemanticsAndNilKey(t *testing.T) {
	cell := StringMapNew()
	kA := StringFromLiteral("alpha")
	kB := StringFromLiteral("beta")
	kU := StringFromLiteral("café-☕")

	if StringMapExists(cell, kA) || StringMapGet(cell, kA) != nil {
		t.Fatal("empty map reported existing key")
	}

	StringMapSet(cell, kA, 1)
	StringMapSet(cell, nil, 2)
	StringMapSet(cell, kB, 3)
	StringMapSet(cell, kU, 4)
	StringMapSet(cell, kA, 10) // overwrite preserves insertion order

	if got := StringMapGet(cell, kA); got != 10 {
		t.Fatalf("get(alpha) = %v, want 10", got)
	}
	if !StringMapExists(cell, nil) || StringMapGet(cell, nil) != 2 {
		t.Fatalf("nil key get = %v, want 2", StringMapGet(cell, nil))
	}
	kNull := StringFromLiteral("null")
	if !StringMapExists(cell, kNull) || StringMapGet(cell, kNull) != 2 {
		t.Fatalf("null string key get = %v, want 2", StringMapGet(cell, kNull))
	}
	if got := StringMapGet(cell, kU); got != 4 {
		t.Fatalf("get(unicode) = %v, want 4", got)
	}

	keys := StringMapKeys(cell)
	wantOrder := []string{"alpha", "null", "beta", "café-☕"}
	if len(keys) != len(wantOrder) {
		t.Fatalf("keys len = %d, want %d", len(keys), len(wantOrder))
	}
	for i, want := range wantOrder {
		if *keys[i] != want {
			t.Fatalf("keys[%d] = %q, want %q", i, *keys[i], want)
		}
	}

	if !StringMapRemove(cell, nil) {
		t.Fatal("remove(nil) returned false")
	}
	if StringMapExists(cell, kNull) {
		t.Fatal("key still exists after remove(nil)")
	}
	if StringMapRemove(cell, nil) {
		t.Fatal("second remove(nil) returned true")
	}
}

var stringMapBenchSink any

func BenchmarkStringMapGet(b *testing.B) {
	cell := StringMapNew()
	keys := make([]*string, 128)
	for i := range keys {
		keys[i] = StringFromLiteral(fmt.Sprintf("beadshx-issue-%04d", i))
		StringMapSet(cell, keys[i], i)
	}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		stringMapBenchSink = StringMapGet(cell, keys[i&127])
	}
}

func BenchmarkStringMapExists(b *testing.B) {
	cell := StringMapNew()
	keys := make([]*string, 128)
	for i := range keys {
		keys[i] = StringFromLiteral(fmt.Sprintf("beadshx-issue-%04d", i))
		StringMapSet(cell, keys[i], i)
	}
	var hit bool
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		hit = StringMapExists(cell, keys[i&127])
	}
	if !hit {
		b.Fatal("expected hit")
	}
}

func BenchmarkStringMapSetOverwrite(b *testing.B) {
	cell := StringMapNew()
	keys := make([]*string, 128)
	for i := range keys {
		keys[i] = StringFromLiteral(fmt.Sprintf("beadshx-issue-%04d", i))
		StringMapSet(cell, keys[i], i)
	}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		StringMapSet(cell, keys[i&127], i)
	}
}
