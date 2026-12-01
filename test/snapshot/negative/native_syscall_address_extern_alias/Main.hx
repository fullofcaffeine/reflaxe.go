import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

/** A local alias of the extern function is a function value: the call through it gets no keep-alive. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		final call = NativeSyscall.syscall;
		call(zero, NativeUintptr.syscallAddress(buffer), zero, zero);
	}
}
