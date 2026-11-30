/**
	A field read, a field write and a method call on a `Dynamic` value call the
	staged `Reflect.field` and `Reflect.setField`. Nothing here names `Reflect`,
	so `--dce full` must still keep both members for the generated calls.
**/
class Main {
	static function main():Void {
		var parsed:Dynamic = haxe.Json.parse('{"x":-4500}');
		Sys.println(parsed.x);
		parsed.y = 3;
		parsed.y += 4;
		Sys.println(parsed.y);
		var text:Dynamic = "abc";
		Sys.println(text.toUpperCase());
	}
}
