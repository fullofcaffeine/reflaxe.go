import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

@:go.import("runtime")
@:go.package("runtime")
@:go.name("Func")
extern class NativeFunc {}

/** runtime.FuncForPC takes a uintptr, but Go does not keep a converted pointer alive for it. */
@:go.import("runtime")
@:go.package("runtime")
extern class NativeRuntime {
	@:go.name("FuncForPC") public static function funcForPC(pc:NativeUintptr):Null<NativeFunc>;
}

@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		Sys.println(NativeRuntime.funcForPC(NativeUintptr.syscallAddress(buffer)) == null);
	}
}
