/**
	What: the complete root `StringBuf` API against `--interp`.

	Why: haxe.go stages its own `StringBuf` over a growable runtime buffer
	(haxe_go-n4ck). The buffer must keep every observable Haxe rule: `length`
	in characters, `add` through `Std.string` (null prints "null"), `addChar`
	beyond the Basic Multilingual Plane, `addSub` with an omitted or null
	length, `toString` followed by more adds, and the class identity seen by
	`Std.isOfType`, `Dynamic` and string conversion.

	How: print each result and compare the output with the interpreter.
	`addSub` ranges outside the string are unspecified by the Haxe docs and
	the interpreter aborts on them, so `stdlib/stringbuf_amortized_buffer`
	pins those cases to `String.substr` instead.
**/
enum Shape {
	Dot;
	Box(width:Int, height:Int);
}

class Named {
	public var name:String;

	public function new(name:String) {
		this.name = name;
	}

	public function toString():String {
		return "Named(" + name + ")";
	}
}

class Main {
	static function show(label:String, buf:StringBuf):Void {
		Sys.println(label + " [" + buf.length + "] " + buf.toString());
	}

	static function codes(label:String, text:String):Void {
		var out = [];
		for (i in 0...text.length) {
			out.push(StringTools.hex(text.charCodeAt(i)));
		}
		Sys.println(label + " " + text.length + " " + out.join(","));
	}

	static function sub(label:String, text:String, pos:Int, ?len:Int):Void {
		var buf = new StringBuf();
		buf.add("<");
		buf.addSub(text, pos, len);
		buf.add(">");
		show("addSub " + label, buf);
	}

	static function appendTo(buf:StringBuf, text:String):Void {
		buf.add(text);
	}

	static function main() {
		var buf = new StringBuf();
		show("empty", buf);

		buf.add("alpha");
		var missing:String = null;
		buf.add(missing);
		buf.add(42);
		buf.add(-7);
		buf.add(1.5);
		buf.add(3.0);
		buf.add(true);
		var nothing:Dynamic = null;
		buf.add(nothing);
		buf.add([1, 2]);
		buf.add(Box(2, 3));
		buf.add(Dot);
		buf.add(new Named("n"));
		show("add", buf);

		var uni = new StringBuf();
		uni.add("héllo");
		uni.add("😀");
		uni.add("€");
		show("unicode", uni);
		codes("unicode codes", uni.toString());

		var chars = new StringBuf();
		chars.addChar(65);
		chars.addChar(0xE9);
		chars.addChar(0x20AC);
		chars.addChar(0x1F600);
		chars.addChar(0x10FFFF);
		Sys.println("addChar [" + chars.length + "]");
		codes("addChar codes", chars.toString());

		sub("pos", "abcdef", 2);
		sub("pos len", "abcdef", 1, 3);
		sub("pos past end", "abcdef", 10);
		sub("pos at end", "abcdef", 6);
		sub("zero len", "abcdef", 0, 0);
		sub("null len", "abcdef", 2, null);
		sub("unicode", "a😀bé", 1, 2);
		sub("unicode tail", "a😀bé", 3);
		var direct = new StringBuf();
		direct.addSub("abcdef", 3);
		direct.addSub("abcdef", 0, 2);
		show("addSub direct", direct);

		var grow = new StringBuf();
		grow.add("one");
		var first = grow.toString();
		grow.add("-two");
		var second = grow.toString();
		grow.addChar(0x1F600);
		grow.addSub("xyz", 1);
		Sys.println(first + " | " + second + " | " + grow.toString() + " | " + grow.length);
		Sys.println(first == "one" && second == "one-two");

		Sys.println(Std.isOfType(grow, StringBuf));
		var dyn:Dynamic = grow;
		Sys.println(Std.isOfType(dyn, StringBuf));
		Sys.println(Type.getClassName(Type.getClass(grow)));
		var back:StringBuf = dyn;
		back.add("!");
		appendTo(grow, "?");
		show("shared", grow);
		Sys.println(Std.string(dyn) + " " + Std.string(grow) + " " + ("" + grow) + ' [$grow] ' + dyn.toString());

		var holder = {buf: new StringBuf()};
		holder.buf.add("held");
		show("field", holder.buf);
		var list = [new StringBuf(), new StringBuf()];
		list[0].add("first");
		list[1].addChar(66);
		show("array 0", list[0]);
		show("array 1", list[1]);

		var big = new StringBuf();
		var expected = 0;
		for (i in 0...20000) {
			if (i % 3 == 0) {
				big.addChar(0x1F600);
				expected += 1;
			} else {
				big.add(i);
				expected += Std.string(i).length;
			}
		}
		var text = big.toString();
		Sys.println(big.length + " " + expected + " " + text.length + " " + text.substr(0, 6) + " " + text.substr(-6));
	}
}
