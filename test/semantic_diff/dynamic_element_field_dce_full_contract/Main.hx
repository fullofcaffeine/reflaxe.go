/**
	A field of a `Dynamic` element (`rows[0].n`) is read and written through the
	staged `Reflect.field` and `Reflect.setField`, although Haxe types the field
	access as structural. With `--dce full` (see `go_defines.txt`) both members
	must stay when the program has no other dynamic field access.
**/
class Main {
	static function main() {
		var rows:Dynamic = haxe.Json.parse('[{"n":1},"text"]');
		Sys.println(rows[0].n);
		rows[0].n = 5;
		Sys.println(rows[0].n);
		rows[0].n++;
		Sys.println(rows[0].n);
		Sys.println(rows[1].length);
	}
}
