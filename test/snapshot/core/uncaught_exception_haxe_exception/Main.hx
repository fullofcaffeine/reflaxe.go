/**
	An uncaught `haxe.Exception` reports its message, as `haxe --interp` does.
**/
class Main {
	static function main():Void {
		Sys.println("before-throw");
		throw new haxe.Exception("exception-message");
	}
}
