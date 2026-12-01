import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A dynamic function can be replaced at run time, so a call through it is a function-value call. */
@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static dynamic function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, NativeUintptr.syscallAddress(buffer), zero, zero);
	}
}
