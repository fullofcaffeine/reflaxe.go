package bindings.os;

/**
	What: A typed extern for Go's `os` package.

	Why: Its Haxe package ends in `os`, the same word as the Go import, as in
	binding libraries that mirror Go package names. The quoted Haxe names of
	classes in this package, such as `"bindings.os.LookupResult"`, then contain
	`os.`.

	How: `LookupEnv` returns two values, which `LookupResult` carries.
**/
@:go.import("os")
@:go.package("os")
@:goNative
extern class Env {
	/** `os.LookupEnv`: the variable's value, and whether it is set. */
	@:go.tupleReturn
	@:go.name("LookupEnv") public static function lookupEnv(key:String):LookupResult;
}
