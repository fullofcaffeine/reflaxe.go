import haxe.ds.Option;

class Box {
	public var n:Int;

	public function new(n:Int) {
		this.n = n;
	}
}

class Holder {
	public var items:Array<Dynamic>;
	public var box:Box;

	public function new(items:Array<Dynamic>, box:Box) {
		this.items = items;
		this.box = box;
	}
}

class Child extends Holder {
	public function new(items:Dynamic, box:Dynamic) {
		super(items, box);
	}
}

/**
	`Dynamic` values that enter typed reference slots without a cast: an Array,
	a class, a Map, an enum and a function value. Haxe adds no conversion, and
	`--interp` keeps the value, so the generated Go must recover it from its
	`any` storage at a return (also inside `try`), an `=` assignment to a
	local, a field, a static and an array index, a constructor and `super`
	argument, an arrow function body and an `Array.indexOf` value
	(haxe_go-n3y1). A `Dynamic` call result is Go `any` like a `Dynamic` local.
**/
class Main {
	static var shared:Array<Dynamic> = [];

	static function rows():Array<Dynamic> {
		return haxe.Json.parse('[{"n":1}, {"n":2}]');
	}

	static function numbers(value:Dynamic):Array<Int> {
		return value;
	}

	static function box(value:Dynamic):Box {
		return value;
	}

	static function scores(value:Dynamic):Map<String, Int> {
		return value;
	}

	static function option(value:Dynamic):Option<Int> {
		return value;
	}

	static function adder(value:Dynamic):Int->Int {
		return value;
	}

	static function guarded(text:String, fail:Bool):Array<Dynamic> {
		try {
			if (fail)
				throw "stop";
			return haxe.Json.parse(text);
		} catch (error:String) {
			return [];
		}
	}

	static function main() {
		var parsed = rows();
		Sys.println(parsed.length);
		Sys.println(parsed[1].n);
		Sys.println(numbers([3, 4, 5]).length);
		Sys.println(box(new Box(6)).n);
		var map = new Map<String, Int>();
		map.set("seven", 7);
		Sys.println(scores(map).get("seven"));
		Sys.println(option(Some(8)));
		Sys.println(adder((x:Int) -> x + 1)(8));
		Sys.println(guarded("[1, 2, 3]", false).length);
		Sys.println(guarded("[1, 2, 3]", true).length);

		var assigned:Array<Dynamic> = [];
		assigned = haxe.Json.parse("[1, 2, 3, 4]");
		Sys.println(assigned.length);
		var dynamicBox:Dynamic = new Box(10);
		var target = new Box(0);
		target = dynamicBox;
		Sys.println(target.n);
		var holder = new Holder(haxe.Json.parse("[1]"), dynamicBox);
		Sys.println(holder.items.length + holder.box.n);
		holder.items = haxe.Json.parse("[1, 2]");
		Sys.println(holder.items.length);
		shared = haxe.Json.parse("[1, 2, 3]");
		Sys.println(shared.length);
		var grid:Array<Array<Dynamic>> = [[]];
		grid[0] = haxe.Json.parse("[5, 6]");
		Sys.println(grid[0].length);
		var child = new Child(haxe.Json.parse("[1, 2, 3]"), dynamicBox);
		Sys.println(child.items.length + child.box.n);
		var load:() -> Array<Dynamic> = () -> haxe.Json.parse("[7, 8]");
		Sys.println(load().length);
		var dynamicOption:Dynamic = None;
		var chosen = Some(1);
		chosen = dynamicOption;
		Sys.println(chosen);
		var boxes = [new Box(1), target];
		Sys.println(boxes.indexOf(dynamicBox));
	}
}
