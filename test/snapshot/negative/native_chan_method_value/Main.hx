import go.NativeChan;

@:goNative
class Main {
	static function main() {
		final fn = NativeChan.make;
		Sys.println(fn == null);
	}
}
