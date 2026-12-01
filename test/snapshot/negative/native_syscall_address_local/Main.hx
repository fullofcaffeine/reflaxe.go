import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A stored address outlives the guarantee: Go keeps the buffer alive only during the system call. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final address = NativeUintptr.syscallAddress(buffer);
		Sys.println(NativeUintptr.toInt(address));
	}
}
