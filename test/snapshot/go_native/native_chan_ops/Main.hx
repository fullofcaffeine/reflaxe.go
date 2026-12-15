import go.Go;
import go.NativeChan;
import go.NativeRecvChan;
import go.NativeSendChan;
import go.NativeValue;
import go.Select;

@:goNative
class Main {
	static function sendOne(ch:NativeSendChan<Int>, value:Int):Void {
		ch.send(value);
	}

	static function recvOne(ch:NativeRecvChan<Int>):Int {
		return ch.recv();
	}

	static function main() {
		// Bidirectional native chan + implicit directional conversions.
		final nums:NativeChan<Int> = NativeChan.make(2);
		sendOne(nums, 10);
		final sendView:NativeSendChan<Int> = nums.asSendOnly();
		Select.run(send(sendView, 20, () -> {}));
		final recvView:NativeRecvChan<Int> = nums.asRecvOnly();
		final first = recvOne(nums);
		var second:Int;
		Select.run(recv(recvView, v -> {
			second = v;
		}));
		sendView.close();
		var closedInfo:String;
		Select.run(recvOk(recvView, (v, ok) -> {
			closedInfo = v + ":" + ok;
		}));

		// Native Go `chan string` via NativeValue<String> + unbuffered goroutine handshake.
		final words:NativeChan<NativeValue<String>> = NativeChan.make();
		Go.spawn(function() {
			words.send("hello");
			words.close();
		});
		var word:String;
		var wordOk:Bool;
		Select.run(recvOk(words, (w, ok) -> {
			word = w;
			wordOk = ok;
		}));
		var closedWord:String;
		Select.run(recvOk(words, (w, ok) -> {
			closedWord = w + ":" + ok;
		}));

		// Nil native channel stays disabled in select.
		final nilCh:NativeRecvChan<Int> = null;
		var nilHit:String;
		Select.run(recv(nilCh, _ -> {
			nilHit = "never";
		}), onDefault(() -> {
			nilHit = "default";
		}));

		Sys.println("nums=" + first + "," + second + " closed=" + closedInfo);
		Sys.println("words=" + word + ":" + wordOk + " closedWord=" + closedWord + " nil=" + nilHit);
	}
}
