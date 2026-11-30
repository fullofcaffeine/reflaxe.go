/**
	`rows` has a typedef of `Dynamic` as its type, so Haxe's dead-code
	elimination reports `rows[0].n` as a structural read and `--dce full`
	removes the staged `Reflect.field` that the generated Go calls for it. The
	compiler must report this at the access instead of emitting Go that calls a
	removed function.
**/
typedef JsonValue = Dynamic;

class Main {
	static function main():Void {
		var rows:JsonValue = haxe.Json.parse('[{"n":1}]');
		Sys.println(rows[0].n);
	}
}
