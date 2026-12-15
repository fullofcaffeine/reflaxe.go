import go.Chan;
import go.Go;
import go.Select;

@:goNative
class Main {
	static var evalCount = 0;

	static function pickChan(ch:Chan<Int>):Chan<Int> {
		evalCount++;
		return ch;
	}

	static function pickValue(v:Int):Int {
		evalCount++;
		return v;
	}

	static function selectWithReturn(ch:Chan<String>):String {
		Select.run(recv(ch, msg -> {
			return "returned:" + msg;
		}), onDefault(() -> {
			return "returned:default";
		}));
	}

	static function main() {
		// 1. Send + default + single-evaluation of channel and value expressions.
		var ch:Chan<Int> = Go.newChan(1);
		var sendStatus = "";
		Select.run(send(pickChan(ch), pickValue(42), () -> {
			sendStatus = "sent";
		}), onDefault(() -> {
			sendStatus = "full";
		}));
		Sys.println("send1=" + sendStatus + " evals=" + evalCount);

		var secondSend = "";
		Select.run(send(ch, 99, () -> {
			secondSend = "sent";
		}), onDefault(() -> {
			secondSend = "full";
		}));
		Sys.println("send2=" + secondSend);

		// 2. Receive + nil-channel disabled arm + recvOk on open and closed channels.
		var disabled:Chan<Int> = null;
		var got = -1;
		Select.run(recv(disabled, v -> {
			got = v;
		}), recvOk(ch, (v, ok) -> {
			got = ok ? v : -2;
		}));
		Sys.println("recvOpen=" + got);

		ch.close();
		var closedSummary = "";
		Select.run(recvOk(ch, (v, ok) -> {
			closedSummary = v + ":" + ok;
		}), onDefault(() -> {
			closedSummary = "default";
		}));
		Sys.println("recvClosed=" + closedSummary);

		// 3. Blocking select synchronized with Go.spawn + recvDiscard.
		var ready:Chan<String> = Go.newChan(0);
		var done:Chan<Int> = Go.newChan(0);
		Go.spawn(function() {
			ready.send("ping");
			done.send(1);
		});
		var blockingMsg = "";
		Select.run(recv(ready, m -> {
			blockingMsg = m;
		}));
		var discarded = false;
		Select.run(recvDiscard(done, () -> {
			discarded = true;
		}));
		Sys.println("blocking=" + blockingMsg + " discarded=" + discarded);

		// 4. Loop break inside select arm targets the enclosing Haxe loop.
		var stream:Chan<Int> = Go.newChan(3);
		stream.send(10);
		stream.send(20);
		stream.send(30);
		var sum = 0;
		while (true) {
			Select.run(recv(stream, n -> {
				sum += n;
				if (n == 20) {
					break;
				}
			}));
		}
		Sys.println("loopBreakSum=" + sum);

		// 5. Return from inside select arm + array-literal clause form + Int->Float send widening + discard/unused binders.
		var retCh:Chan<String> = Go.newChan(1);
		retCh.send("ok");
		Sys.println(selectWithReturn(retCh));

		var floatCh:Chan<Float> = Go.newChan(1);
		var intVal:Int = 7;
		Select.run(send(floatCh, intVal, () -> {}));
		var floatOk = false;
		Select.run(recvOk(floatCh, (_, ok) -> {
			floatOk = ok;
		}));
		var unusedCh:Chan<Int> = Go.newChan(1);
		unusedCh.send(5);
		var unusedRan = false;
		Select.run(recv(unusedCh, unusedVal -> {
			unusedRan = true;
		}));
		Sys.println("extra=" + floatOk + ":" + unusedRan);

		// 6. Simultaneous-ready channels must not be deterministically priority-biased.
		var a:Chan<Int> = Go.newChan(1);
		var b:Chan<Int> = Go.newChan(1);
		var pickedA = 0;
		var pickedB = 0;
		for (_ in 0...200) {
			a.send(1);
			b.send(2);
			Select.run([
				recv(a, _ -> {
					pickedA++;
					b.recv();
				}),
				recv(b, _ -> {
					pickedB++;
					a.recv();
				})
			]);
		}
		Sys.println("unbiased=" + (pickedA > 0 && pickedB > 0 && pickedA + pickedB == 200));
	}
}
