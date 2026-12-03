/**
	An uncaught String throw on the main thread reports its text on stderr
	and ends the program with exit status 1, as `haxe --interp` does.
**/
class Main {
	static function main():Void {
		Sys.println("before-throw");
		throw "boom";
	}
}
