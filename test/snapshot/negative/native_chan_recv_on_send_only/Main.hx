import go.NativeChan;
import go.NativeSendChan;
import go.Select;

@:goNative
class Main {
	static function main() {
		final ch:NativeChan<Int> = NativeChan.make(1);
		final sendOnly:NativeSendChan<Int> = ch;
		Select.run(recv(sendOnly, v -> {
			Sys.println(v);
		}));
	}
}
