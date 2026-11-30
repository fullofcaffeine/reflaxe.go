import go.NativeAny;
import go.NativeAnyMap;

/** `go.NativeAnyMap.get` lowers to a Go map index expression, not a method. */
class Main {
	static function main():Void {
		final map = new NativeAnyMap();
		map.set("Title", "text");
		final read:String->NativeAny = map.get;
		Sys.println(read("Title").asString());
	}
}
