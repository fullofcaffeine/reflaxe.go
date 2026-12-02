import bindings.os.Env;

/** The only module that calls Go's `os` package, so only its Go file imports `os`. */
class Probe {
	public static function isSet(name:String):Bool {
		return Env.lookupEnv(name).found;
	}
}
