import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** Windows declares Syscall(trap, nargs, a1, a2, a3): only the Unix argument lists are admitted. */
@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static function syscall(trap:NativeUintptr, nargs:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, NativeUintptr.fromInt(1), NativeUintptr.syscallAddress(buffer), zero, zero);
	}
}
