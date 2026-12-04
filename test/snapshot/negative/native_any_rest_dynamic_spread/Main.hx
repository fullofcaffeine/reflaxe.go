import go.NativeAny;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;
}

/**
	Spreading a `Dynamic` value passes a Haxe Array carrier where Go needs a
	`[]any`; the generated Go failed only at run time with an interface
	conversion panic. A `haxe.Rest<go.NativeAny>` argument list refuses it.
**/
@:goNative
class Main {
	static function main():Void {
		final loose:Dynamic = ["text"];
		Sys.println(NativeFmt.sprint(...loose));
	}
}
