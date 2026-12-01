import go.NativeAny;
import go.NativeInt64;
import go.NativePointer;
import go.Result;

/**
	Contract for haxe_go-eg9v: an imported Go `...any` parameter declared as
	`haxe.Rest<go.NativeAny>` receives the Go values that Go code would pass.

	Go code binds SQL arguments and scan destinations through `...any`, as in
	`db.Exec(query, nil, title, int64(n))` and `rows.Scan(&count, &word)`. A
	`haxe.Rest<Dynamic>` declaration turns a null String into the text "null",
	so a write cannot bind SQL NULL. With `haxe.Rest<go.NativeAny>`,
	`NativeAny.nil()` arrives as the Go nil interface, a String as a Go
	`string`, a `go.NativeInt64` as an exact Go `int64` and a
	`go.NativePointer<T>` as the same `*T` destination. `fmt` prints the Go
	type of each operand with `%T`, so the expected output is what upstream Go
	code prints for the same operands.
**/
@:go.import("fmt")
extern class NativeFmt {
	// func Sprint(a ...any) string
	@:go.name("Sprint") static function sprint(values:haxe.Rest<NativeAny>):String;

	// func Sprintf(format string, a ...any) string
	@:go.name("Sprintf") static function sprintf(format:String, values:haxe.Rest<NativeAny>):String;

	// func Sscan(str string, a ...any) (n int, err error)
	@:go.name("Sscan") static function sscan(input:String, destinations:haxe.Rest<NativeAny>):Void;
}

@:go.import("strconv")
extern class NativeStrconv {
	@:go.name("ParseInt") @:go.valueError
	static function parseInt(text:String, base:Int, bitSize:Int):Result<NativeInt64>;
}

@:goNative
class Main {
	static var calls = 0;

	static function next():Int {
		calls++;
		return calls;
	}

	/** The SQL NULL idiom: Go nil for an absent text, a Go string otherwise. */
	static function bind(text:Null<String>):NativeAny {
		return text == null ? NativeAny.nil() : text;
	}

	static function describe(value:NativeAny):String {
		return NativeFmt.sprintf("%T(%v)", value, value);
	}

	static function main():Void {
		final absent:Null<String> = Sys.args().length > 99 ? "unused" : null;
		Sys.println("nil=" + NativeFmt.sprintf("%T(%v)", NativeAny.nil(), NativeAny.nil()));
		Sys.println("bound-null=" + describe(bind(absent)));
		Sys.println("bound-text=" + describe(bind("open")));
		Sys.println("null-string=" + describe(absent));
		Sys.println("string=" + NativeFmt.sprintf("%T(%q)", "title", "title"));

		final widest = NativeStrconv.parseInt("9223372036854775807", 10, 64).unwrap();
		final beyondFloat = NativeStrconv.parseInt("-9007199254740993", 10, 64).unwrap();
		Sys.println("int64=" + NativeFmt.sprintf("%T(%d) %T(%d)", widest, widest, beyondFloat, beyondFloat));
		Sys.println("scalars=" + NativeFmt.sprintf("%T %T %T", 7, 2.5, true));

		final count = NativePointer.of(0);
		final word = NativePointer.of("");
		final flag = NativePointer.of(false);
		NativeFmt.sscan("42 answer true", count, word, flag);
		Sys.println("pointer-types=" + NativeFmt.sprintf("%T %T %T", count, word, flag));
		Sys.println("pointer-writes=" + count.get() + " " + word.get() + " " + flag.get());

		Sys.println("order=" + NativeFmt.sprint(next(), "-", next()) + " calls=" + calls);
		Sys.println("empty=[" + NativeFmt.sprint() + "]");

		final values:Array<NativeAny> = [NativeAny.nil(), "spread", 3];
		Sys.println("spread=" + NativeFmt.sprintf("%T %T %T", ...values));
	}
}
