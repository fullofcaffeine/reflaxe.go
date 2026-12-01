import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("Syscall") public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
}

/** Pointer arithmetic through Int is a larger expression: the conversion is no longer the whole argument. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final zero = NativeUintptr.fromInt(0);
		NativeSyscall.syscall(zero, NativeUintptr.fromInt(NativeUintptr.toInt(NativeUintptr.syscallAddress(buffer)) + 1), zero, zero);
	}
}
