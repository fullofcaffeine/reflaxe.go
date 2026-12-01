import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

/** An inline wrapper's parameter is a variable: the address is evaluated before the system call. */
@:goNative class Main {
	static inline function read(address:NativeUintptr):Void {
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, zero, address, zero);
	}

	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		read(NativeUintptr.syscallAddress(buffer));
	}
}
