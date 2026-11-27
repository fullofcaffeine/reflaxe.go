/**
	`haxe.Json.parse` throws Haxe's JsonParser errors (haxe_go-c5st).

	Haxe's JsonParser, which `--interp` runs, throws a String for text that is
	not exactly one JSON value: `Invalid char 34 at position 3`, `Invalid char
	null at position 3` at the end of the text, `Invalid number at position 0:
	01`, `Invalid escape sequence \x at position 3` and `Unclosed string`. A
	position counts characters, not bytes. haxe.go returned null instead, so a
	`catch` never ran.

	The parser also accepts what Haxe's JsonParser accepts: a raw control
	character in a string and `1.e5`. It rejects `0e5`, which Haxe's grammar
	does not allow either.
**/
class Main {
	/** Prints the character codes of a parsed String, so the output stays plain ASCII. */
	static function codes(text:String):String {
		return [for (index in 0...text.length) StringTools.hex(text.charCodeAt(index))].join(",");
	}

	/** Parses `source` and prints its value or the String that the parser threw. */
	static function check(source:String):Void {
		var label = haxe.Json.stringify(source);
		try {
			var value:Dynamic = haxe.Json.parse(source);
			if (Std.isOfType(value, String)) {
				Sys.println(label + " => string [" + codes(value) + "]");
			} else {
				Sys.println(label + " => " + haxe.Json.stringify(value) + " " + Type.typeof(value));
			}
		} catch (error:String) {
			Sys.println(label + " => throws " + error);
		}
	}

	static function main() {
		for (source in [
			// Structure errors.
			'{"""a": 1}',
			'[1,',
			'1 2',
			'',
			' ',
			'{',
			'[',
			'[1,]',
			'{"a":1,}',
			'{"a" 1}',
			'{"a":1 "b":2}',
			'{,}',
			'[,]',
			'{"a"}',
			'{:1}',
			'["a" "b"]',
			'{"a":}',
			'[1 2]',
			'{"a":1,,"b":2}',
			'[1,,2]',
			'{"a":1',
			'{"a"',
			'{"a":',
			'[1',
			'["a"',
			'1x',
			'[1x]',
			'{"a":1}x',
			'+1',
			'.5',
			'NaN',
			'Infinity',
			// Literals.
			'tru',
			't',
			'nul',
			'nulx',
			'fals',
			'falsy',
			'truex',
			'true ',
			'null',
			// Numbers.
			'0e5',
			'0.0e3',
			'1.',
			'-',
			'-01',
			'01',
			'1e5+',
			'1e',
			'1.e5',
			'-0',
			'-0.0',
			'1E+2',
			'1e-2',
			'1.5e2',
			'2147483648',
			// Strings and escapes.
			'"abc',
			'"a\\x"',
			'"\\q"',
			'"a\\',
			'"\\u12"',
			'"\\u"',
			'"\\u+123"',
			'"\\uZZZZ"',
			'"\\u00zz"',
			'"\\u00e9x"',
			'"\\u00E9"',
			'"\\/"',
			'"\\uD83D\\uDE00x"',
			'"\\uD800"',
			'"\\uD800\\n"',
			'"\\uD800\\u0041"',
			'"\\uD800abc"',
			'"\\uD800abc\\n"',
			'"\\uD800\\x"',
			'"\\uD800\\',
			'"\\uD800\\uZZZZ"',
			'"ab\\uD800',
			'"a\nb"',
			'"\t"',
			// Positions count characters, not bytes.
			'é',
			'"é" x',
			'["😀", x]',
			'"\\é"',
			'"é\\x"',
			'-é',
			'0é',
			'1eé',
			'[1é]',
			'{"é":1, x}',
			'"\\u00é9x"',
			// White space.
			'\n\t {"a" : [ 1 , 2 ] } \r\n',
		])
			check(source);

		// The thrown value is a String for a Dynamic catch, and a ValueException
		// with that String as its message for a haxe.Exception catch.
		try {
			haxe.format.JsonParser.parse('{"""a": 1}');
			Sys.println("JsonParser.parse did not throw");
		} catch (error:Dynamic) {
			Sys.println("JsonParser.parse Dynamic catch: " + error + " isString=" + Std.isOfType(error, String));
		}
		try {
			haxe.Json.parse('[1,');
			Sys.println("Json.parse did not throw");
		} catch (error:haxe.Exception) {
			Sys.println("Json.parse haxe.Exception catch: " + error.message + " isValueException=" + Std.isOfType(error, haxe.ValueException));
		}

		// A typed read does not run when the text is not JSON.
		try {
			var counter:{count:Int} = haxe.Json.parse('{"count":4');
			Sys.println("typed read count=" + counter.count);
		} catch (error:String) {
			Sys.println("typed read throws " + error);
		}
	}
}
