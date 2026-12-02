package bindings.os;

/** The two values of `os.LookupEnv`. A Haxe-owned class, so the Type metadata tables list its quoted name. */
class LookupResult {
	public var value(default, null):String;
	public var found(default, null):Bool;

	public function new(value:String, found:Bool) {
		this.value = value;
		this.found = found;
	}
}
