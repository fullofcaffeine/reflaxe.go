/**
	What: the Go shape and runtime behavior of the staged `StringBuf`.

	Why: the generic Haxe `StringBuf` stores a String and appends with
	`b += x`. On Go that copied the whole content on every add, so building a
	long string took quadratic time (haxe_go-n4ck). The staged class appends
	to a growable runtime buffer instead.

	How: the intended output shows each add as one buffer call, both for a
	buffer that Haxe inlines into locals and for one held in a field. The
	runtime smoke pins `addSub` ranges outside the string, which the Haxe docs
	leave unspecified and the interpreter rejects, to `String.substr`, as the
	generic class did. It also builds a string with 600,000 adds, which took
	over a minute with the old lowering and now takes milliseconds.
	`runtime/hxrt/string_buf_test.go` proves the amortized growth without
	timing.
**/
class Report {
	public var out:StringBuf;

	public function new() {
		out = new StringBuf();
	}

	public function line(text:String):Void {
		out.add(text);
		out.addChar("\n".code);
	}
}

class Main {
	static function sub(report:Report, label:String, text:String, pos:Int, ?len:Int):Void {
		var buf = new StringBuf();
		buf.addSub(text, pos, len);
		var viaSubstr = len == null ? text.substr(pos) : text.substr(pos, len);
		report.line(label + " <" + buf.toString() + "> [" + buf.length + "] same=" + (buf.toString() == viaSubstr));
	}

	static function main() {
		var report = new Report();
		sub(report, "negative pos", "abcdef", -2);
		sub(report, "negative pos len", "abcdef", -4, 2);
		sub(report, "pos before start", "abcdef", -100, 2);
		sub(report, "len past end", "abcdef", 4, 100);
		sub(report, "pos past end len", "abcdef", 10, 2);
		sub(report, "negative len", "abcdef", 1, -2);
		sub(report, "unicode negative pos", "a😀bé", -3, 2);
		sub(report, "unicode len past end", "a😀bé", 2, 10);
		report.out.add(null);
		report.out.addChar(0x1F600);
		report.out.addSub("xyz", 1, null);
		Sys.println(report.out.toString());
		Sys.println(report.out.length);

		var big = new StringBuf();
		for (i in 0...300000) {
			big.add("ab");
			big.addChar(0xE9);
		}
		var text = big.toString();
		big.add("!");
		Sys.println(big.length + " " + text.length + " " + text.substr(0, 6) + " " + big.toString().substr(-4));
	}
}
