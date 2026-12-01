import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

class Holder {
	public var address:NativeUintptr;

	public function new() {
		address = NativeUintptr.fromInt(0);
	}
}

/** A field that holds the address outlives the guarantee of the system call. */
@:goNative class Main {
	static function main():Void {
		final buffer:NativeSlice<NativeByte> = null;
		final holder = new Holder();
		holder.address = NativeUintptr.syscallAddress(buffer);
		Sys.println(NativeUintptr.toInt(holder.address));
	}
}
