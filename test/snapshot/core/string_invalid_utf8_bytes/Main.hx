import haxe.io.Bytes;

/**
	What: String methods on text that holds bytes that are not valid UTF-8.
	Why: haxe_go-uq4h. `charAt`, `split("")` and `toUpperCase` changed such a
	byte to U+FFFD while `substr` kept it, so `s.charAt(i) == s.substr(i, 1)`
	was false. Haxe `--interp` cannot run this program: it stops on the first
	character method with an OCaml `Invalid_argument("UTF8.look")`.
	How: Each byte that does not start a valid UTF-8 sequence is one character.
	Methods that return text keep the byte; `charCodeAt` reports 0xFFFD for it,
	as Go's UTF-8 decoder does. The program prints bytes in hex so that
	expected.stdout stays valid UTF-8.
**/
class Main {
	static function hex(text:String):String {
		return Bytes.ofString(text).toHex();
	}

	static function hexAll(parts:Array<String>):String {
		return [for (part in parts) hex(part)].join(",");
	}

	static function main() {
		// "a", 0xFF, "b": 0xFF never starts a UTF-8 sequence.
		final s = Bytes.ofHex("61ff62").toString();
		Sys.println("bytes=" + hex(s) + " length=" + s.length);
		Sys.println("charAt=" + hex(s.charAt(1)) + " substr=" + hex(s.substr(1, 1)) + " substring=" + hex(s.substring(1, 2)));
		Sys.println("charAt.equals.substr=" + (s.charAt(1) == s.substr(1, 1)));
		Sys.println("charCodeAt=" + s.charCodeAt(0) + "," + s.charCodeAt(1) + "," + s.charCodeAt(2));
		Sys.println("split.empty=" + hexAll(s.split("")) + " join=" + hex(s.split("").join("")));
		Sys.println("split.byte=" + hexAll(s.split(s.charAt(1))) + " split.b=" + hexAll(s.split("b")));
		Sys.println("indexOf="
			+ s.indexOf("b")
			+ ","
			+ s.indexOf(s.charAt(1))
			+ ","
			+ s.indexOf("\u{FFFD}")
			+ " lastIndexOf="
			+ s.lastIndexOf(s.charAt(1)));
		Sys.println("upper=" + hex(s.toUpperCase()) + " lower=" + hex(Bytes.ofHex("41ff42").toString().toLowerCase()));

		// "é", the first two bytes of "€", then "€": each cut-short byte is its own character.
		final cut = Bytes.ofHex("c3a9e282e282ac").toString();
		Sys.println("cut.length=" + cut.length + " chars=" + hexAll([for (index in 0...cut.length) cut.charAt(index)]));
		Sys.println("cut.split=" + hexAll(cut.split("")) + " codes=" + [for (index in 0...cut.length) cut.charCodeAt(index)].join(","));
		Sys.println("cut.upper=" + hex(cut.toUpperCase()));
		// The separator 0x82 is the third character, not the 0x82 inside "€".
		Sys.println("cut.split.byte="
			+ hexAll(cut.split(Bytes.ofHex("82").toString()))
			+ " indexOf="
			+ cut.indexOf(Bytes.ofHex("82").toString()));

		// StringTools reads characters through the same methods.
		Sys.println("trim=" + hex(StringTools.trim(" " + s + " ")) + " replace=" + hex(StringTools.replace(s, "b", "c")));
		Sys.println("urlDecode=" + hex(StringTools.urlDecode(s + "%41")) + " fastCodeAt=" + StringTools.fastCodeAt(s, 1));

		// UnicodeString compares characters by their bytes, as String does.
		final unicode:UnicodeString = s;
		Sys.println("unicode.charAt=" + hex(unicode.charAt(1)) + " substr=" + hex(unicode.substr(1, 1)));
		Sys.println("unicode.indexOf="
			+ unicode.indexOf(s.charAt(1))
			+ ","
			+ unicode.indexOf("\u{FFFD}")
			+ " lastIndexOf="
			+ unicode.lastIndexOf("\u{FFFD}"));
		final fe:UnicodeString = Bytes.ofHex("fe").toString();
		final ff:UnicodeString = Bytes.ofHex("ff").toString();
		Sys.println("unicode.order=" + (fe < ff) + "," + (ff > fe) + "," + (fe <= ff) + "," + (fe == ff));
	}
}
