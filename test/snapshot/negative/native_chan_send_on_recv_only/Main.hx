import go.NativeChan;
import go.NativeRecvChan;
import go.Select;

@:goNative
class Main {
	static function main() {
		final ch:NativeChan<Int> = NativeChan.make(1);
		final recvOnly:NativeRecvChan<Int> = ch;
		Select.run(send(recvOnly, 1, () -> {}));
	}
}
