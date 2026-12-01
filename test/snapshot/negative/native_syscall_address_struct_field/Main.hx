import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** A structure field stores the address. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final holder = {address: NativeUintptr.syscallAddress(buffer)};
		Sys.println(NativeUintptr.toInt(holder.address));
	}
}
