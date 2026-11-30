/**
	A `Map` program compiled with `--dce full`. The staged string and integer
	maps iterate keys and values on their own, so the generated Go needs no
	`haxe.iterators.MapKeyValueIterator` module. Dead-code elimination removes
	the `haxe.IMap` members that iterator calls, and the compiler must not ask
	for it.
**/
class Main {
	static function main():Void {
		var scores = new Map<String, Int>();
		scores.set("ada", 3);
		Sys.println(scores.get("ada"));
		Sys.println(scores.exists("bob"));
		for (name => score in scores) {
			Sys.println(name + "=" + score);
		}

		var labels = new Map<Int, String>();
		labels.set(4, "four");
		for (key in labels.keys()) {
			Sys.println(key + ":" + labels.get(key));
		}
	}
}
