import go.Chan;
import go.Go;
import go.Select;

@:goNative
class Main {
	static function main() {
		var nums:Chan<Int> = Go.newChan(1);
		Select.run(send(nums, 23));

		var got = -1;
		Select.run(recvOk(nums, (v, ok) -> {
			got = ok ? v : -2;
		}));
		nums.close();
		var closedSummary = "";
		Select.run(recvOk(nums, (v, ok) -> {
			closedSummary = v + ":" + ok;
		}));
		var closedSingle = -1;
		Select.run(recv(nums, v -> {
			closedSingle = v;
		}));
		Sys.println("got=" + got + " closed=" + closedSummary + " single=" + closedSingle);
	}
}
