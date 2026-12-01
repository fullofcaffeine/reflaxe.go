import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** An array element stores the address. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final addresses = [NativeUintptr.syscallAddress(buffer)];
		Sys.println(addresses.length);
	}
}
