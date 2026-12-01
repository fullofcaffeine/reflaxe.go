package go;

/**
	What: One native Go value held in a Go `any`, for data that a Go API reads
	with reflection, such as the data argument of `text/template` or
	`encoding/json`.

	Why: Haxe values keep their Haxe carriers when they become `Dynamic`: a
	String is a `*string`, an anonymous object is a runtime map, and an Array is
	a shared `hxrt.Array`. Go code that inspects an `any` sees those carriers,
	so `%T` prints `*string` and `eq .Type "blocks"` fails in a template. A port
	of Go code that builds `map[string]interface{}` data needs the values that
	Go code would store instead.

	How: The compiler stores the abstract as a Go `any`. Each constructor stores
	the Go value that Go code would use: `ofString` a Go `string`, `ofInt` an
	`int`, `ofFloat` a `float64` (also for an integral literal such as `2`),
	`ofBool` a `bool`, `ofInt64` an exact `int64`, `ofIntPointer` and the other
	pointer constructors the `*T` destination of a `go.NativePointer<T>`
	itself, `ofMap` a `map[string]any`,
	`ofSlice` a `[]any`, `ofStrings` a `[]string`, `ofValue` the Go value of a
	precise extern value type such as `time.Time`, and `nil` a nil interface.
	All but `ofValue` and `nil` are implicit casts, so `map.set("Title", title)`
	converts `title`. Call them directly; method values are not supported. A
	null String becomes "null", as it does at every Go `string` parameter; use
	`nil()` for Go `nil`.

	An imported extern can declare a Go `...any` parameter as
	`haxe.Rest<NativeAny>`, as for `fmt.Sprint` or the SQL argument and scan
	destination lists of `database/sql`. Each argument then converts through
	these constructors, so `NativeAny.nil()` binds SQL NULL, a String arrives
	as a Go `string` and a `go.NativePointer<Int>` as the `*int` that Go
	writes through. In such a list the compiler refuses a `Dynamic` or `Any`
	argument and a value cast to `NativeAny` from another type, because those
	keep their Haxe carriers.

	A `NativeAny` holds Go data. Read it back only through its typed reads:
	`asString` and `asMap` narrow it as Go's comma-ok type assertion does, and
	give null for any other Go type. Format any other value with a Go API, such
	as an extern over `fmt.Sprint` that takes a `NativeAny`. Compare it with
	null to test for Go nil. A `Dynamic` value unifies with this type without
	conversion and keeps its Haxe carrier, so convert typed values instead of
	passing Dynamic; a Haxe String in a `Dynamic` is not a Go `string`.
	`Any` is the honest storage for a Go `any`, and it stays inside this
	explicit go.* boundary.
**/
abstract NativeAny(Any) {
	/** Stores the Go `string` value of `value`. A null String becomes "null". */
	@:from public static extern function ofString(value:String):NativeAny;

	/** Stores a Go `int`. */
	@:from public static extern function ofInt(value:Int):NativeAny;

	/** Stores a Go `float64`, also for an integral value such as `2`. */
	@:from public static extern function ofFloat(value:Float):NativeAny;

	/** Stores a Go `bool`. */
	@:from public static extern function ofBool(value:Bool):NativeAny;

	/** Stores the exact Go `int64`, as Go code passes `int64(n)` to `...any`. */
	@:from public static extern function ofInt64(value:NativeInt64):NativeAny;

	/**
		Stores the `*int` destination itself, not a copy of its value, so a Go
		API that writes through it, such as `fmt.Sscan` or `(*sql.Rows).Scan`,
		changes the value that `pointer.get()` reads.

		Why one constructor for each element: `go.NativePointer` admits only
		`Int`, `String`, `Bool` and `go.NativeAnyMap`, and one `@:from` per
		element states that set in the type of the cast. A type-parameterized
		`@:from` leaves its type parameter unbound in the typed call.
	**/
	@:from public static extern function ofIntPointer(value:NativePointer<Int>):NativeAny;

	/** Stores the `*string` destination itself, as `ofIntPointer` does. */
	@:from public static extern function ofStringPointer(value:NativePointer<String>):NativeAny;

	/** Stores the `*bool` destination itself, as `ofIntPointer` does. */
	@:from public static extern function ofBoolPointer(value:NativePointer<Bool>):NativeAny;

	/** Stores the `*map[string]any` destination itself, as `ofIntPointer` does. */
	@:from public static extern function ofMapPointer(value:NativePointer<NativeAnyMap>):NativeAny;

	/** Stores the Go `map[string]any` itself, not a copy. */
	@:from public static extern function ofMap(value:NativeAnyMap):NativeAny;

	/** Stores the Go `[]any` itself, not a copy. */
	@:from public static extern function ofSlice(value:NativeSlice<NativeAny>):NativeAny;

	/** Stores the Go `[]string` itself, not a copy. */
	@:from public static extern function ofStrings(value:NativeStringSlice):NativeAny;

	/**
		Stores the Go value of a precise extern value type: a `@:go.struct`
		extern such as `time.Time`, or a `@:go.valueType` extern such as
		`time.Duration` or a named Go string type such as `json.Number`.

		Why: Haxe keeps these externs pointer-backed, so a `time.Time` is a
		`*time.Time` in Haxe, and a `Dynamic` value keeps that pointer. Go code
		stores the value itself, and reflection sees the difference: template
		`%T` printed `*time.Time`, and `eq` failed on a pointer to a named
		string.

		How: The compiler lowers `ofValue(t)` to the Go dereference `*t`, so the
		`any` holds a copy of the Go value with its Go type and methods
		(`{{.CreatedAt.Year}}`, `%T` is `time.Time`). The argument's static type
		must be the extern class itself; the compiler rejects any other type,
		including `Null<T>`. A null carrier is not a Go zero value: it fails with
		Go's nil pointer dereference, as at a named-value extern parameter.
		This constructor is not an implicit cast because Haxe has no type
		constraint that admits only these externs.
	**/
	public static extern function ofValue<T>(value:T):NativeAny;

	/** The Go nil interface, as Go code stores `nil` in a map. */
	public static extern function nil():NativeAny;

	/**
		The Go `string` that this value holds, as a Haxe String, or null when it
		holds any other Go type or Go nil.

		Why: Go code narrows an `any` with `s, ok := val.(string)`. A Haxe String
		is a `*string` carrier, not a Go `string`, so a Haxe cast or
		`Std.isOfType` cannot answer for Go data.

		How: The compiler lowers the call to that comma-ok type assertion and
		returns a copy of the string. As in Go, only the type `string` matches:
		a named string type such as `json.Number` gives null.
	**/
	public extern function asString():Null<String>;

	/**
		The Go `map[string]any` that this value holds, or null when it holds any
		other Go type or Go nil.

		Why: Go decoders such as `encoding/json` and `gopkg.in/yaml.v3` store a
		nested object as a `map[string]interface{}` inside the outer map, and Go
		code reads it with `m, ok := val.(map[string]interface{})`.

		How: The compiler lowers the call to that comma-ok type assertion. The
		result is the stored map itself, not a copy, so `set` on it changes the
		nested map. A nil map stored in the value also gives null.
	**/
	public extern function asMap():Null<NativeAnyMap>;
}
