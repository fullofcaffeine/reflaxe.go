/**
	`counter.hits++` on a `Dynamic` value reads with `Reflect.field` and writes
	with `Reflect.setField`. Haxe's dead-code elimination reports this update as
	a dynamic read only, so `--dce full` (see `go_defines.txt`) must still keep
	`Reflect.setField` when no plain assignment names a dynamic write.
**/
class Main {
	static function main() {
		var counter:Dynamic = haxe.Json.parse('{"hits":41}');
		counter.hits++;
		Sys.println(counter.hits);
		var before = counter.hits--;
		Sys.println(before);
		Sys.println(counter.hits);
	}
}
