class Key {
	public final id:Int;

	public function new(id:Int) {
		this.id = id;
	}
}

/**
	Map programs compile under `--dce full` (see `go_defines.txt`). The staged
	`StringMap`, `IntMap` and `ObjectMap` iterate keys and values without
	`haxe.iterators.MapKeyValueIterator`. This program never names that
	iterator, so dead-code elimination removes the `haxe.IMap` members that
	the iterator calls, and the compiler must not require the iterator.
**/
class Main {
	static function sorted(values:Array<String>):Array<String> {
		values.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return values;
	}

	static function main() {
		var names = new Map<String, Int>();
		names.set("alpha", 1);
		names["beta"] = 2;
		Sys.println(names.get("alpha"));
		Sys.println(names["beta"]);
		Sys.println(names.exists("gamma"));
		var weighted = 0;
		for (key => value in names) {
			weighted += key.length * value;
		}
		Sys.println(weighted);
		Sys.println(sorted([for (key in names.keys()) key]).join(","));
		var valueSum = 0;
		for (value in names) {
			valueSum += value;
		}
		Sys.println(valueSum);
		Sys.println(names.remove("alpha"));
		Sys.println(names.exists("alpha"));
		names.clear();
		Sys.println(names.exists("beta"));

		var numbers = new Map<Int, String>();
		numbers.set(1, "one");
		numbers.set(2, "two");
		var joined = [];
		for (key => value in numbers) {
			joined.push(key + "=" + value);
		}
		Sys.println(sorted(joined).join(","));

		var objects = new Map<Key, String>();
		var first = new Key(7);
		objects.set(first, "seven");
		objects.set(new Key(8), "eight");
		Sys.println(objects.get(first));
		var ids = 0;
		for (key in objects.keys()) {
			ids += key.id;
		}
		Sys.println(ids);
	}
}
