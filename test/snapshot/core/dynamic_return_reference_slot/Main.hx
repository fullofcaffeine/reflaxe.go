class Box {
	public var n:Int;

	public function new(n:Int) {
		this.n = n;
	}
}

/**
	A `Dynamic` value returned from a function typed `Array<Dynamic>` or `Box`,
	or assigned to such a local, needs no Haxe cast, but Go `any` is not a
	`*hxrt.Array` or a `*Box`. The generated Go recovers it as a typed local
	declaration does: a nil-safe Array assertion and the class recovery helper
	(haxe_go-n3y1).
**/
class Main {
	static function rows():Array<Dynamic> {
		return haxe.Json.parse('[{"n":1}]');
	}

	static function box(value:Dynamic):Box {
		return value;
	}

	static function main() {
		Sys.println(rows().length);
		Sys.println(box(new Box(2)).n);
		var later:Array<Dynamic> = [];
		later = haxe.Json.parse("[1, 2, 3]");
		Sys.println(later.length);
	}
}
