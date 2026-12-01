import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A returned address leaves the system call's argument list. */
@:goNative class Main {
	static function addressOf(buffer:NativeSlice<NativeByte>):NativeUintptr {
		return NativeUintptr.syscallAddress(buffer);
	}

	static function main():Void {
		Sys.println(NativeUintptr.toInt(addressOf(null)));
	}
}
