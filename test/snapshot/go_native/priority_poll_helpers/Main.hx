import go.Chan;
import go.Go;
import go.PriorityPoll;

@:goNative
class Main {
	static function main() {
		var gate:Chan<Int> = Go.newChan(1);
		var sendFirst = switch (PriorityPoll.send(gate, 7)) {
			case Sent:
				"sent";
			case Defaulted:
				"default";
		}
		var sendSecond = switch (PriorityPoll.send(gate, 8)) {
			case Sent:
				"sent";
			case Defaulted:
				"default";
		}
		var recvFirst = switch (PriorityPoll.recv(gate)) {
			case Received(value):
				"recv:" + value;
			case Defaulted:
				"empty";
		}
		var recvSecond = switch (PriorityPoll.recv(gate)) {
			case Received(value):
				"recv:" + value;
			case Defaulted:
				"empty";
		}
		Sys.println(sendFirst);
		Sys.println(sendSecond);
		Sys.println(recvFirst);
		Sys.println(recvSecond);

		var left:Chan<String> = Go.newChan(1);
		var right:Chan<String> = Go.newChan(1);
		left.send("alpha");
		right.send("beta");
		// Deterministic priority polling always picks `first` when both are ready.
		var recvPriority = switch (PriorityPoll.recv2(left, right)) {
			case First(value):
				"left:" + value;
			case Second(value):
				"right:" + value;
			case Defaulted:
				"none";
		}
		var recvFallback = switch (PriorityPoll.recv2(left, right)) {
			case First(value):
				"left:" + value;
			case Second(value):
				"right:" + value;
			case Defaulted:
				"none";
		}
		Sys.println(recvPriority);
		Sys.println(recvFallback);

		var sendTwoA:Chan<Int> = Go.newChan(1);
		var sendTwoB:Chan<Int> = Go.newChan(1);
		var sendTwo = switch (PriorityPoll.send2(sendTwoA, 11, sendTwoB, 22)) {
			case FirstSent:
				"a";
			case SecondSent:
				"b";
			case Defaulted:
				"none";
		}
		Sys.println(sendTwo + ":" + sendTwoA.recvOr(-1) + "," + sendTwoB.recvOr(-1));
	}
}
