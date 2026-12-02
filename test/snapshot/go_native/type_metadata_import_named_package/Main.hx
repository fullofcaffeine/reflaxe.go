/**
	What: Uses `Type.enumConstructor` in a program whose only Go `os` call lives
	in another module, `Probe`.

	Why: `Type.enumConstructor` makes the compiler write the Type metadata tables
	into the main Go file. Those tables quote every Haxe class name, here
	`"bindings.os.LookupResult"`. The import filter once read the `os.` inside that
	quoted name as a use of the Go package `os`. It then kept an unused `"os"`
	import in the main Go file, and `go build` failed with
	`"os" imported and not used`.

	How: The main Go file must not import `os`. Only Probe's file uses it.
**/
enum Color {
	Red;
}

class Main {
	static function main():Void {
		Sys.println(Type.enumConstructor(Red));
		Sys.println(Probe.isSet("") ? "set" : "unset");
	}
}
