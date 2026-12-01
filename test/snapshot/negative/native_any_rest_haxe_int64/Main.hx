import go.NativeAny;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;
}

/**
	`go.NativeAny` converts the exact Go `go.NativeInt64`, not the portable
	`haxe.Int64`, whose Go carrier is a Haxe object. Passing a portable value
	to a `haxe.Rest<go.NativeAny>` argument list is a Haxe type error.
**/
@:goNative
class Main {
	static function main():Void {
		Sys.println(NativeFmt.sprint(haxe.Int64.make(0, 1)));
	}
}
