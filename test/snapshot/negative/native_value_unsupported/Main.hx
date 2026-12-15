import go.NativeChan;
import go.NativeValue;

@:goNative
class Main {
	static function main() {
		final bad:NativeChan<NativeValue<Int>> = NativeChan.make(1);
		Sys.println(bad == null);
	}
}
