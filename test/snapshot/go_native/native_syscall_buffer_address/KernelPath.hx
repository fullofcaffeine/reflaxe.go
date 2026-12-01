import go.NativeByte;
import go.NativeSlice;
import go.NativeUintptr;

/** The raw `syscall` calls and constants that the platform modules use. */
@:go.import("syscall")
@:go.package("syscall")
extern class NativeSyscall {
	/** Linux only: the getcwd(2) system call number. */
	@:go.name("SYS_GETCWD") public static var sysGetcwd(default, never):NativeUintptr;

	@:go.name("SYS_FCNTL") public static var sysFcntl(default, never):NativeUintptr;

	/** Darwin only: the fcntl(2) command that writes a descriptor's path. */
	@:go.name("F_GETPATH") public static var fGetpath(default, never):NativeUintptr;

	/** Go: `func Syscall(trap, a1, a2, a3 uintptr) (r1, r2 uintptr, err Errno)`. */
	@:go.name("Syscall")
	@:go.tupleReturn
	@:go.tupleValueResults("2")
	public static function syscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):SyscallResult;

	/** Go: `func RawSyscall(trap, a1, a2, a3 uintptr) (r1, r2 uintptr, err Errno)`; this declaration discards the results. */
	@:go.name("RawSyscall")
	public static function rawSyscall(trap:NativeUintptr, a1:NativeUintptr, a2:NativeUintptr, a3:NativeUintptr):Void;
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

@:go.import("os")
@:go.package("os")
@:go.name("File")
extern class NativeFile {
	@:go.name("Fd") public function fd():NativeUintptr;
	@:go.name("Close") public function close():Null<go.NativeError>;
}

@:go.import("os")
@:go.package("os")
extern class NativeOs {
	@:go.name("Open")
	@:go.tupleReturn
	public static function open(name:String):OpenResult;

	@:go.name("Getwd")
	@:go.tupleReturn
	public static function getwd():TextResult;
}

@:go.import("path/filepath")
@:go.package("filepath")
extern class NativeFilepath {
	@:go.name("EvalSymlinks")
	@:go.tupleReturn
	public static function evalSymlinks(path:String):TextResult;
}

@:go.import("strings")
@:go.package("strings")
extern class NativeStrings {
	@:go.name("Repeat") public static function repeat(text:String, count:Int):String;
}

@:go.import("encoding/hex")
@:go.package("hex")
extern class NativeHex {
	@:go.name("DecodeString")
	@:go.tupleReturn
	public static function decodeString(text:String):BytesResult;
}

@:go.import("bytes")
@:go.package("bytes")
@:go.name("Buffer")
@:go.struct
extern class NativeBuffer {
	@:go.name("Truncate") public function truncate(length:Int):Void;
	@:go.name("String") public function string():String;
}

@:go.import("bytes")
@:go.package("bytes")
extern class NativeBytes {
	@:go.name("IndexByte") public static function indexByte(value:NativeSlice<NativeByte>, needle:NativeByte):Int;
	@:go.name("NewBuffer") public static function newBuffer(value:NativeSlice<NativeByte>):NativeBuffer;
}

final class OpenResult {
	public final file:NativeFile;
	public final err:Null<go.NativeError>;

	public function new(file:NativeFile, err:Null<go.NativeError>) {
		this.file = file;
		this.err = err;
	}
}

final class TextResult {
	public final text:String;
	public final err:Null<go.NativeError>;

	public function new(text:String, err:Null<go.NativeError>) {
		this.text = text;
		this.err = err;
	}
}

final class BytesResult {
	public final value:NativeSlice<NativeByte>;
	public final err:Null<go.NativeError>;

	public function new(value:NativeSlice<NativeByte>, err:Null<go.NativeError>) {
		this.value = value;
		this.err = err;
	}
}

/** One system call that writes the current directory's path into a native byte buffer. */
interface KernelPathPort {
	/** The path the kernel wrote, or null when the call failed. */
	function workingDirectory():Null<String>;
}

/**
	Holds the port that a build-constrained module installs for its GOOS.

	Linux has getcwd(2) and darwin has fcntl(F_GETPATH), but neither system call
	number exists on the other system, so each lives in its own module (see
	LinuxKernelPath and DarwinKernelPath). This module names neither.
**/
final class KernelPath {
	static var port:Null<KernelPathPort> = null;

	public static function install(value:KernelPathPort):Bool {
		port = value;
		return true;
	}

	/** The kernel's answer, or null when no port is installed for this GOOS. */
	public static function query():Null<String> {
		final selected = port;
		return selected == null ? null : selected.workingDirectory();
	}

	/** What Go reports: `filepath.EvalSymlinks(os.Getwd())`. */
	public static function expected():Null<String> {
		final cwd = NativeOs.getwd();
		if (cwd.err != null)
			return null;
		final resolved = NativeFilepath.evalSymlinks(cwd.text);
		return resolved.err == null ? resolved.text : null;
	}

	/** `size` zero bytes, as Go `make([]byte, size)` gives. */
	public static function zeroBuffer(size:Int):NativeSlice<NativeByte> {
		final decoded = NativeHex.decodeString(NativeStrings.repeat("00", size));
		if (decoded.err != null)
			throw "zero buffer";
		return decoded.value;
	}

	/** The text before the first `nul` byte, as Go `string(buf[:bytes.IndexByte(buf, 0)])`. */
	public static function textBeforeNul(buffer:NativeSlice<NativeByte>, nul:NativeByte):Null<String> {
		final length = NativeBytes.indexByte(buffer, nul);
		if (length <= 0)
			return null;
		final text = NativeBytes.newBuffer(buffer);
		text.truncate(length);
		return text.string();
	}
}
