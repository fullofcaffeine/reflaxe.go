import go.NativeAny;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;
}

class Item {
	public function new() {}
}

/**
	An unchecked `cast` to `go.NativeAny` converts nothing, so Go would receive
	the Haxe class carrier `*main.Item`. A `haxe.Rest<go.NativeAny>` argument
	list refuses a value cast from another type.
**/
@:goNative
class Main {
	static function main():Void {
		Sys.println(NativeFmt.sprint(cast new Item()));
	}
}
