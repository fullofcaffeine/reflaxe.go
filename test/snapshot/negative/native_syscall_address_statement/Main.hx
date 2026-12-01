import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A bare statement computes an address that no system call receives. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		NativeUintptr.syscallAddress(buffer);
	}
}
