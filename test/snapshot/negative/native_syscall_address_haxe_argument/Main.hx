import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A Haxe parameter is a variable: the address would be stored before any system call. */
@:goNative class Main {
	static function consume(address:NativeUintptr):Int {
		return NativeUintptr.toInt(address);
	}

	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		Sys.println(consume(NativeUintptr.syscallAddress(buffer)));
	}
}
