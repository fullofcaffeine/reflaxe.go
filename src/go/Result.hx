package go;

class Result<T> {
	public var value(default, null):Null<T>;
	public var errorValue(default, null):Null<Error>;

	/**
		What: Creates a result from a value and an optional error.
		Why `@:ifFeature`: generated Go also constructs results that no Haxe code
		constructs: the `Chan.tryRecv` helpers and extern `@:go.valueError` results
		call `New_go___Result`. Dead-code elimination runs before that lowering, so
		`--dce full` removed this constructor when no Haxe code called it or read a
		result field, and the Go build failed with `undefined: New_go___Result`.
		How: Keep the constructor whenever the class stays (`go.Result.*`). The
		compiler constructs a result only where the `go.Result` type reaches the
		program, and that keeps the class. Default dead-code elimination keeps the
		whole class, so this changes nothing there.
	**/
	@:ifFeature("go.Result.*")
	public function new(value:Null<T>, errorValue:Null<Error>) {
		this.value = value;
		this.errorValue = errorValue;
	}

	public static function ok<T>(value:T):Result<T> {
		return new Result(value, null);
	}

	public static function failure<T>(message:String):Result<T> {
		return new Result(null, new Error(message));
	}

	public function isOk():Bool {
		return errorValue == null;
	}

	public function isErr():Bool {
		return errorValue != null;
	}

	public function unwrap():T {
		if (errorValue != null) {
			throw errorValue.toString();
		}
		return cast value;
	}

	public function error():Null<String> {
		if (errorValue == null) {
			return null;
		}
		return errorValue.toString();
	}
}
