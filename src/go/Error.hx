package go;

class Error {
	public var message(default, null):String;

	/**
		What: Creates an error that carries `message`.
		Why `@:ifFeature`: generated Go also constructs errors that no Haxe code
		constructs: a native error that an extern returns, the error of an extern
		`@:go.valueError` result, and the `"empty"` and `"closed"` errors of the
		`Chan.tryRecv` helpers call `New_go___Error`. Dead-code elimination runs
		before that lowering. Until now only a side effect kept this constructor:
		the kept `toString` reads `message`, and Haxe keeps a constructor when it
		keeps an instance variable.
		How: Keep the constructor whenever the class stays (`go.Error.*`), so the
		generated calls do not depend on that side effect.
	**/
	@:ifFeature("go.Error.*")
	public function new(message:String) {
		this.message = message;
	}

	/**
		What: Returns the message; generated Go exposes this method as `String()`.
		Why: The compiler passes a go.Error to a native Go `error` parameter through
		that `String()` method (see `hxrt.ExportLegacyError`). Haxe dead-code
		elimination cannot see that use in generated Go. Without `@:keep`,
		`-dce full` removes the method when no Haxe code calls it, and the Go build
		fails.
		How: `@:keep` retains the method even when no Haxe code calls it.
	**/
	@:keep
	public function toString():String {
		return message;
	}
}
