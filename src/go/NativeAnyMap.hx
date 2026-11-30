package go;

/**
	What: One native Go `map[string]any` whose values are native Go values.

	Why: Go APIs such as `text/template` and `encoding/json` read data through
	reflection. A Haxe anonymous object reaches them as a runtime map whose
	String fields are `*string` carriers, and a Haxe class has no exported Go
	fields. Ports of Go code that pass `map[string]interface{}` data, such as a
	template data root, need the map that Go code would build. Go decoders such
	as `json.Unmarshal` fill the same map type, and ports read it back.

	How: The compiler maps this type to `map[string]any`. `new` creates an empty
	map, and `set` stores one entry with the key as a Go `string` and the value
	as a `go.NativeAny`, so `map.set("Count", 3)` stores a Go `int`. Pass the map
	to a Go parameter typed `go.NativeAny`, `Dynamic` or `Any`, or nest it with
	`set`. Go `%T` prints `map[string]interface {}`, and a template reads
	`.Issue.Title` from the key "Title" of the nested map stored under "Issue".
	`exists` and `get` read an entry as Go code does with `val, ok := m[key]`;
	narrow the value with `NativeAny.asString` or `NativeAny.asMap`. A decoder
	that needs the map's address takes a `go.NativePointer<NativeAnyMap>`.
	A null map is a nil Go map: it reads as empty, and `set` on it fails as in
	Go. Call the methods directly; method values are not supported.
**/
extern class NativeAnyMap {
	/** Creates an empty native map. */
	public function new();

	/** Stores `value` under the Go string `key`, replacing an earlier entry. */
	public function set(key:String, value:NativeAny):Void;

	/**
		True when the map has an entry for the Go string `key`, also when that
		entry holds Go nil. This is the `ok` of Go's `_, ok := m[key]`. A null
		(nil) map has no entries.
	**/
	public function exists(key:String):Bool;

	/**
		The value stored under the Go string `key`: Go's `m[key]`. An absent key
		reads the Go nil interface, as a stored nil does; use `exists` to tell
		them apart. A null (nil) map reads nil for every key.
	**/
	public function get(key:String):NativeAny;
}
