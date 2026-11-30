package go;

/**
	What: Owns one addressable native Go value for an explicit pointer boundary.
	Why: Go APIs such as variadic scanners mutate `*int`, `*string`, or `*bool`
		destinations, and Go decoders such as `json.Unmarshal` fill a
		`*map[string]any`. Passing an ordinary Haxe local through `...any` boxes
		its value instead, so native writes cannot reach it.
	How: `of` copies the input into separate Go storage and `get` reads that
		storage. Passing the carrier to an imported Go extern retains its pointer
		identity. Only `Int`, `String`, `Bool`, and `go.NativeAnyMap` are
		admitted; this does not alias or mutate the local used to create it. A
		native map is a Go reference, so the storage holds the same map: a decoder
		that adds entries to a non-nil map adds them to that map, and one that
		replaces the map (for example with nil for JSON `null`) changes only the
		storage. Read the result with `get`. Go owns the pointer's escape lifetime.
**/
extern class NativePointer<T> {
	/** Copies a supported value into fresh addressable native storage. Call directly; method values are not supported. */
	public static function of<T>(value:T):NativePointer<T>;

	/** Reads the current native value; String results are detached snapshots. Call directly; method values are not supported. */
	public function get():T;
}
