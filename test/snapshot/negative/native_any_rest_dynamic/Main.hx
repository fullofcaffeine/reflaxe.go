import go.NativeAny;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;
}

/**
	A `Dynamic` value unifies with `go.NativeAny` without a conversion, so it
	would keep its Haxe carrier: Go would receive a `*string`, not a `string`.
	A `haxe.Rest<go.NativeAny>` argument list refuses it.
**/
@:goNative
class Main {
	static function main():Void {
		final loose:Dynamic = "text";
		Sys.println(NativeFmt.sprint(loose));
	}
}
