import go.NativeAny;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;
}

/**
	An `Any` value converts to every type through an unchecked cast, so it
	would keep its Haxe carrier: Go would receive a `*string`, not a `string`.
	A `haxe.Rest<go.NativeAny>` argument list refuses it.
**/
@:goNative
class Main {
	static function main():Void {
		final opaque:Any = "text";
		Sys.println(NativeFmt.sprint(opaque));
	}
}
