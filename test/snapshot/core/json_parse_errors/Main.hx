/**
	Text that is not one JSON value throws (haxe_go-c5st).

	haxe.Json.parse and haxe.format.JsonParser.parse throw the String that
	Haxe's JsonParser throws in `--interp` (expected.stdout is the `--interp`
	output). haxe.go returned null instead, so the catch blocks below never ran.
	A Dynamic catch receives the String, and a haxe.Exception catch receives a
	ValueException with the String as its message.
**/
class Main {
	static function main() {
		for (text in ['{"""a": 1}', '[1,', '1 2', '', '01', '"abc', '"a\\x"', '["é", x]']) {
			try {
				var value:Dynamic = haxe.Json.parse(text);
				Sys.println(text + " => " + value);
			} catch (error:String) {
				Sys.println(text + " => " + error);
			}
		}
		try {
			haxe.format.JsonParser.parse('{"""a": 1}');
		} catch (error:Dynamic) {
			Sys.println("Dynamic: " + error);
		}
		try {
			haxe.Json.parse('{"a":1,}');
		} catch (error:haxe.Exception) {
			Sys.println("haxe.Exception: " + error.message);
		}
	}
}
