import go.Chan;
import go.Go;

/**
	A channel program compiled with `--dce full` that never calls `tryRecv`.
	Dead-code elimination removes `go.Result`, which only `tryRecv` returns, so
	the generated Go must not contain the `tryRecv` helpers that construct it.
**/
class Main {
	static function main() {
		var ch:Chan<Int> = Go.newChan(2);
		ch.send(10);
		Sys.println(ch.trySend(20));
		Sys.println(ch.recv());
		Sys.println(ch.recv());
		Sys.println(ch.recvOr(-1));
		ch.close();
	}
}
