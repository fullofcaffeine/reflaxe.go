import haxe.Constraints.IMap;
import haxe.ds.BalancedTree;

enum Color {
	Red;
	Green;
	Blue;
}

class Key {
	public final id:Int;

	public function new(id:Int) {
		this.id = id;
	}
}

class Holder {
	public var scores:Map<String, Int>;

	public function new() {
		scores = new Map();
		scores.set("held", 7);
	}
}

/**
	`Map.copy()` returns an independent map of the same kind for every key
	type. Haxe inlines it as `cast this.copy()`: the selected `StringMap`,
	`IntMap`, `ObjectMap` or `EnumValueMap` copy is cast to `haxe.IMap` and then
	back to the `Map`. The first cast keeps the concrete map pointer in Go, so
	the second must not assert that pointer again (haxe_go-mfa1). The program
	also copies a map read from a field, returned from a function, copied twice
	and recovered from an explicit `IMap` view, which still needs its Go type
	assertion, and copies a `BalancedTree` directly.
**/
class Main {
	static function sortedKeys<K>(keys:Iterator<K>):String {
		var texts = [for (key in keys) Std.string(key)];
		texts.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return texts.join(",");
	}

	static function copyOf(source:Map<String, Int>):Map<String, Int> {
		return source.copy();
	}

	static function main() {
		var names = new Map<String, Int>();
		names.set("alpha", 1);
		var copied = names.copy();
		copied.set("beta", 2);
		Sys.println(copied.exists("alpha"));
		Sys.println(copied.get("beta"));
		Sys.println(names.exists("beta"));
		Sys.println(sortedKeys(copied.keys()));

		var numbers = new Map<Int, String>();
		numbers.set(1, "one");
		var numbersCopy = numbers.copy();
		numbersCopy.remove(1);
		numbersCopy.set(2, "two");
		Sys.println(numbers.get(1));
		Sys.println(numbersCopy.exists(1));
		Sys.println(numbersCopy.get(2));

		var first = new Key(3);
		var objects = new Map<Key, String>();
		objects.set(first, "three");
		var objectsCopy = objects.copy();
		objectsCopy.set(new Key(4), "four");
		Sys.println(objectsCopy.get(first));
		Sys.println(sortedKeys(objects.iterator()));
		Sys.println(sortedKeys(objectsCopy.iterator()));

		var colors = new Map<Color, Int>();
		colors.set(Red, 10);
		colors.set(Blue, 30);
		var colorsCopy = colors.copy();
		colorsCopy.set(Green, 20);
		Sys.println(colorsCopy.get(Red));
		Sys.println(colors.exists(Green));
		Sys.println(sortedKeys(colorsCopy.keys()));

		var holder = new Holder();
		var heldCopy = holder.scores.copy();
		heldCopy.set("held", 8);
		Sys.println(holder.scores.get("held"));
		Sys.println(heldCopy.get("held"));

		var returned = copyOf(names);
		returned.set("gamma", 3);
		Sys.println(sortedKeys(returned.keys()));
		Sys.println(names.exists("gamma"));

		var twice = names.copy().copy();
		twice.set("delta", 4);
		Sys.println(sortedKeys(twice.keys()));

		var view:IMap<String, Int> = names;
		var recovered:Map<String, Int> = cast view;
		var recoveredCopy = recovered.copy();
		recoveredCopy.set("epsilon", 5);
		Sys.println(sortedKeys(recoveredCopy.keys()));
		Sys.println(sortedKeys(names.keys()));

		var tree = new BalancedTree<String, Int>();
		tree.set("left", 1);
		var treeCopy = tree.copy();
		treeCopy.set("right", 2);
		Sys.println(sortedKeys(tree.keys()));
		Sys.println(sortedKeys(treeCopy.keys()));
	}
}
