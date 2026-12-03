import sys.thread.Thread;

/**
	An uncaught throw on the main thread ends the program at once. It does not
	wait for portable worker threads, as on `haxe --interp`, so the worker
	never prints.
**/
class Main {
	static function main():Void {
		Thread.create(() -> {
			Sys.sleep(2);
			Sys.println("worker-finished");
		});
		Sys.println("main-throwing");
		throw "main-failure";
	}
}
