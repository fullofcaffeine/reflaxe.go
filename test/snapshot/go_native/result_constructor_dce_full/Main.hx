import go.Chan;
import go.Go;
import go.Result;

@:go.import("strconv")
extern class StrconvPkg {
	@:go.name("Atoi")
	@:go.valueError
	static function atoi(value:String):Result<Int>;
}

@:go.import("errors")
extern class ErrorsPkg {
	@:go.name("New")
	static function newError(message:String):go.Error;
}

/**
	Generated Go constructs `go.Result` and `go.Error` for `Chan.tryRecv` and
	for extern results, but this Haxe program never constructs them and never
	reads their fields. With `--dce full` the constructors must stay for those
	generated calls.
**/
class Main {
	static function main() {
		var ch:Chan<Int> = Go.newChan(1);
		Sys.println(ch.tryRecv() != null);
		Sys.println(StrconvPkg.atoi("42") != null);
		Sys.println(ErrorsPkg.newError("broken") != null);
	}
}
