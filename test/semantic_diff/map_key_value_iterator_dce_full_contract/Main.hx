import haxe.iterators.MapKeyValueIterator;

/**
	A program that names `haxe.iterators.MapKeyValueIterator` compiles under
	`--dce full` (see `go_defines.txt`). The iterator calls `get` and `keys`
	through `haxe.IMap`, so dead-code elimination keeps those members for this
	use. The compiler emits the iterator only for such a program.
**/
class Main {
	static function main() {
		var map:Map<String, Int> = ["ab" => 2, "c" => 5];
		var total = 0;
		var iterator = new MapKeyValueIterator(map);
		while (iterator.hasNext()) {
			var entry = iterator.next();
			var key:String = cast entry.key;
			var value:Int = cast entry.value;
			total += key.length * value;
		}
		Sys.println(total);
	}
}
