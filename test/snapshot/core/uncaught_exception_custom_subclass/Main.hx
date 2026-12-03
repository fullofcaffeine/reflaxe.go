/**
	An uncaught custom `haxe.Exception` subclass reports `Std.string` of the
	exception. Its `toString()` override wins over the plain message, as on
	`haxe --interp`.
**/
class CustomError extends haxe.Exception {
	final code:Int;

	public function new(code:Int) {
		super("custom failure");
		this.code = code;
	}

	override public function toString():String {
		return "CustomError(" + code + "): " + message;
	}
}

class Main {
	static function main():Void {
		Sys.println("before-throw");
		throw new CustomError(7);
	}
}
