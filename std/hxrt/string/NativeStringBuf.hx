package hxrt.string;

/**
	What
	- Typed bridge to the growable string storage used by staged `StringBuf`.

	Why
	- Appending to a Haxe `String` copies the whole content, which makes building
	  a long string quadratic (haxe_go-n4ck). Amortized appends need Go's
	  `strings.Builder`, while `Std.string` conversion and `substr` ranges stay in
	  staged Haxe source.

	How
	- Map each operation one-for-one to an exported `runtime/hxrt/string.go`
	  function and keep the storage behind `StringBufHandle`. `add` receives an
	  already converted `String`; null appends `"null"`. `addChar` appends what
	  `String.fromCharCode` returns. `length` counts characters like
	  `String.length`.
**/
@:go.import("hxrt")
@:go.package("hxrt")
extern class NativeStringBuf {
	@:go.name("StringBufNew")
	public static function create():StringBufHandle;

	@:go.name("StringBufAdd")
	public static function add(handle:StringBufHandle, value:String):Void;

	@:go.name("StringBufAddChar")
	public static function addChar(handle:StringBufHandle, code:Int):Void;

	@:go.name("StringBufLength")
	public static function length(handle:StringBufHandle):Int;

	@:go.name("StringBufToString")
	public static function toString(handle:StringBufHandle):String;
}
