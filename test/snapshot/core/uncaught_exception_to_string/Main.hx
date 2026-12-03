/**
	An uncaught instance of an ordinary class reports `Std.string` of the
	instance, which calls its `toString()`, as `haxe --interp` does.
**/
class Failure {
	final code:Int;

	public function new(code:Int) {
		this.code = code;
	}

	public function toString():String {
		return "Failure(" + code + ")";
	}
}

class Main {
	static function main():Void {
		Sys.println("before-throw");
		throw new Failure(42);
	}
}
