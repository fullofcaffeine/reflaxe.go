import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A function-typed variable named Syscall is a Go value, not the assembly function: a call through it gets no keep-alive. */
@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static var syscall:(NativeUintptr, NativeUintptr, NativeUintptr, NativeUintptr) -> Void;
}

@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, NativeUintptr.syscallAddress(buffer), zero, zero);
	}
}
