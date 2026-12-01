import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A function value would return the address to its caller, outside any system call. */
@:goNative class Main {
	static function main():Void {
		final address:NativeSlice<NativeByte>->NativeUintptr = NativeUintptr.syscallAddress;
		Sys.println(NativeUintptr.toInt(address(null)));
	}
}
