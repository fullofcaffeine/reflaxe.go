import go.Chan;
import go.Go;
import go.Select;

@:goNative
class Main {
	static function main() {
		var ch:Chan<Int> = Go.newChan(1);
		Select.run(recv(ch, _ -> {}), onDefault(() -> {}), onDefault(() -> {}));
	}
}
