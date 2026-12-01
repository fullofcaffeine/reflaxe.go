import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

/** Only the whole argument is admitted; a choice between two addresses is an expression first. */
@:goNative class Main {
	static function main():Void {
		final first:NativeSlice<NativeByte> = null;
		final second:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, Sys.args().length > 0 ? NativeUintptr.syscallAddress(first) : NativeUintptr.syscallAddress(second), zero, zero);
	}
}
