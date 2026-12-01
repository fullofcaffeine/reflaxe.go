typedef Window = {
	var maybe:Null<Int>;
}

class Holder {
	public static var shared:Null<Int> = 74;

	public var maybe:Null<Int>;

	public function new(maybe:Null<Int>) {
		this.maybe = maybe;
	}
}

/**
	A `Null<Int>` value passed where `String.fromCharCode`, a String method or
	an Array method needs an `Int` (haxe_go-su31).

	Haxe unifies `Null<Int>` with `Int`, so
	`String.fromCharCode(s.charCodeAt(i))` is valid Haxe, and `charCodeAt`
	returns `Null<Int>`. haxe.go passed the Go `any` that holds such a value
	straight to the `int` parameter of the runtime helper, so the generated
	program did not build. Generated calls (`plusOne(s.charCodeAt(0))`)
	already converted the value.

	The values come from `charCodeAt`, `Std.parseInt`, locals, instance,
	static and structure fields, `Array<Null<Int>>` elements, a `Map` read,
	call results and `Dynamic` values. They are the character code of
	`fromCharCode`, a position of `charAt`, `charCodeAt`, `substr` and
	`substring`, and an index, position or length of an Array.

	A null value raises the catchable error `Invalid operation: null`, as a
	null `Null<Int>` passed to a generated function's `Int` parameter does.
	`--interp` raises `Null Access` there, so the semantic-diff case
	`nullable_int_builtin_int_args_contract` compares only that an error is
	raised; this snapshot prints the message. The `order` line checks that
	the receiver and the arguments run once, in source order.
**/
class Main {
	static var trail:Array<String> = [];

	static function someInt(value:Int):Null<Int> {
		return value;
	}

	static function noInt():Null<Int> {
		return null;
	}

	static function plusOne(value:Int):Int {
		return value + 1;
	}

	static function tick(label:String, value:Null<Int>):Null<Int> {
		trail.push(label);
		return value;
	}

	static function tickText(label:String, value:String):String {
		trail.push(label);
		return value;
	}

	static function threw(run:() -> Dynamic):String {
		try {
			run();
			return "none";
		} catch (e:Dynamic) {
			return Std.string(e);
		}
	}

	// A parameter keeps the elements as Array reads.
	static function fromElements(codes:Array<Null<Int>>, index:Int):String {
		return String.fromCharCode(codes[index]) + String.fromCharCode(codes[index + 1]);
	}

	static function main() {
		// The reported form: copy a String one character code at a time.
		var text = "abc";
		var copy = "";
		for (i in 0...text.length) {
			copy += String.fromCharCode(text.charCodeAt(i));
		}
		Sys.println("copy=" + copy);

		var accented = "héllo€";
		var accentedCopy = "";
		for (i in 0...accented.length) {
			accentedCopy += String.fromCharCode(accented.charCodeAt(i));
		}
		Sys.println("unicode=" + accentedCopy);

		// Other `Null<Int>` values as the character code.
		var local:Null<Int> = text.charCodeAt(1);
		var holder = new Holder(67);
		var window:Window = {maybe: 68};
		var dynamicCode:Dynamic = 69;
		var codes = ["k" => 70];
		var object = {code: 71};
		Sys.println("sources=" + [
			String.fromCharCode(Std.parseInt("65")),
			String.fromCharCode(local),
			String.fromCharCode(holder.maybe),
			String.fromCharCode(window.maybe),
			String.fromCharCode(dynamicCode),
			String.fromCharCode(codes.get("k")),
			String.fromCharCode(Reflect.field(object, "code")),
			String.fromCharCode(someInt(72)),
			String.fromCharCode(Holder.shared),
			fromElements([75, 76], 0)
		].join(""));

		// String positions. `digits` holds the character codes 1, 2 and 3.
		var s = "abcdef";
		var digits = "\x01\x02\x03";
		var one:Null<Int> = someInt(1);
		Sys.println("string=" + [
			s.charAt(digits.charCodeAt(0)),
			Std.string(s.charCodeAt(digits.charCodeAt(1))),
			s.substr(digits.charCodeAt(0)),
			s.substr(digits.charCodeAt(0), 2),
			s.substr(one, digits.charCodeAt(2)),
			s.substring(digits.charCodeAt(1)),
			s.substring(digits.charCodeAt(0), 4),
			s.substring(one, digits.charCodeAt(2)),
			s.charAt(Std.parseInt("3")),
			s.charAt(holder.maybe - 64),
			s.charAt(one)
		].join("|"));

		// Array positions and lengths.
		var values = [10, 20, 30, 40, 50];
		values[digits.charCodeAt(0)] = 21;
		values.insert(digits.charCodeAt(0), 15);
		Sys.println("array=" + [
			Std.string(values[digits.charCodeAt(1)]),
			Std.string(values[one]),
			Std.string(values.slice(digits.charCodeAt(2))),
			Std.string(values.slice(digits.charCodeAt(0), 3)),
			Std.string(values.splice(digits.charCodeAt(2), digits.charCodeAt(0)))
		].join("|"));
		values.resize(digits.charCodeAt(2));
		Sys.println("resized=" + values);

		// Generated calls already converted these; they stay as they were.
		Sys.println("calls=" + [
			Std.string(plusOne(text.charCodeAt(0))),
			Std.string(text.charCodeAt(0)),
			Std.string(plusOne(Std.parseInt("4")))
		].join("|"));

		// The receiver and the arguments run once, in source order.
		var order = [
			tickText("a", s).substr(tick("b", 1), tick("c", 2)),
			String.fromCharCode(tick("d", 77)),
			tickText("e", s).charAt(tick("f", 3)),
			tickText("g", s).substring(tick("h", 2), tick("i", 4))
		];
		Sys.println("order=" + order.join("|") + ":" + trail.join(","));

		// A null value raises an error that `try` and `catch` handle.
		Sys.println("null=" + [
			threw(() -> String.fromCharCode(noInt())),
			threw(() -> s.charAt(noInt())),
			threw(() -> s.charCodeAt(noInt())),
			threw(() -> s.substr(noInt())),
			threw(() -> s.substring(noInt(), 2)),
			threw(() -> values[noInt()]),
			threw(() -> values.slice(noInt())),
			threw(() -> values.splice(noInt(), 1)),
			threw(() -> {
				values.insert(noInt(), 1);
				values;
			}),
			threw(() -> {
				values.resize(noInt());
				values;
			}),
			threw(() -> plusOne(noInt()))
		].join("|"));
		Sys.println("after=" + values);
	}
}
