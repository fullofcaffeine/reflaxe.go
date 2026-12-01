import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** The raw `syscall` call and constant this case uses; write(2) exists on Linux and darwin. */
@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	@:go.name("SYS_WRITE") public static var sysWrite(default, never):NativeUintptr;

	/** Go: `func Syscall(trap, a1, a2, a3 uintptr) (r1, r2 uintptr, err Errno)`. */
	@:go.name("Syscall")
	@:go.tupleReturn
	@:go.tupleValueResults("2")
	public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):SyscallResult;
}

/** `syscall.Errno` is the named Go type `type Errno uintptr`. */
@:go.import("syscall")
@:go.package("syscall")
@:go.name("Errno")
@:go.valueType
extern class NativeErrno {}

/** The three results of `syscall.Syscall`, in Go order. */
final class SyscallResult {
	public final r1:NativeUintptr;
	public final r2:NativeUintptr;
	public final err:NativeErrno;

	public function new(r1:NativeUintptr, r2:NativeUintptr, err:NativeErrno) {
		this.r1 = r1;
		this.r2 = r2;
		this.err = err;
	}
}

@:go.import("bytes")
@:go.package("bytes")
@:go.name("Buffer")
@:go.struct
extern class NativeBuffer {
	@:go.name("Bytes") public function bytes():NativeSlice<NativeByte>;
}

@:go.import("bytes")
@:go.package("bytes")
extern class NativeBytes {
	@:go.name("NewBufferString") public static function newBufferString(text:String):NativeBuffer;
}

/**
	A Haxe local or parameter named `unsafe` must not hide Go's `unsafe` package.

	`go.NativeUintptr.syscallAddress` lowers to `unsafe.Pointer(...)` in the
	same Go function, so the compiler renames such a local, as it does for Go's
	predeclared identifiers. Each write(2) reads the buffer the address names.
**/
@:goNative
class Main {
	/** A parameter named `unsafe`. */
	static function write(unsafe:NativeSlice<NativeByte>):Int {
		final result = NativeSyscall.syscall(NativeSyscall.sysWrite, NativeUintptr.fromInt(1), NativeUintptr.syscallAddress(unsafe),
			NativeUintptr.fromInt(unsafe.length));
		return NativeUintptr.toInt(result.r1);
	}

	static function main():Void {
		final fromParameter = write(NativeBytes.newBufferString("parameter:ok\n").bytes());
		final unsafe = 4;
		final text = NativeBytes.newBufferString("local:ok\n").bytes();
		final result = NativeSyscall.syscall(NativeSyscall.sysWrite, NativeUintptr.fromInt(1), NativeUintptr.syscallAddress(text),
			NativeUintptr.fromInt(text.length));
		Sys.println("written=" + fromParameter + "," + NativeUintptr.toInt(result.r1) + " unsafe=" + unsafe);
	}
}
