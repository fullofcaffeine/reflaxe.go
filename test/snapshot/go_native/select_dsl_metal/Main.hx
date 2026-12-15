import go.Chan;
import go.Go;
import go.Select;

@:goNative
class Main {
	static function main() {
		var nums:Chan<Int> = Go.newChan(1);
		var labels:Chan<String> = Go.newChan(1);

		var sent = false;
		Select.run(send(nums, 17, () -> {
			sent = true;
		}), onDefault(() -> {
			sent = false;
		}));

		var gotNum = 0;
		Select.run(recv(nums, v -> {
			gotNum = v;
		}), onDefault(() -> {
			gotNum = -1;
		}));

		labels.send("metal");
		var labelInfo = "";
		Select.run(recvOk(labels, (s, ok) -> {
			labelInfo = s + ":" + ok;
		}));
		labels.close();
		var closedInfo = "";
		Select.run(recvOk(labels, (s, ok) -> {
			closedInfo = (s == null ? "nil" : s) + ":" + ok;
		}));

		Sys.println("sent=" + sent + " num=" + gotNum + " label=" + labelInfo + " closed=" + closedInfo);
	}
}
