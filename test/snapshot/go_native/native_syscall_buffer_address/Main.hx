import DarwinKernelPath;
import KernelPath;
import LinuxKernelPath;

/**
	Passes a native byte buffer's address to a raw system call that writes into it.

	`go.NativeUintptr.syscallAddress(buffer)` lowers to
	`uintptr(unsafe.Pointer(unsafe.SliceData(buffer)))` written in the argument
	list of `syscall.Syscall` itself, so Go keeps the buffer alive during the
	call (rule 4 of unsafe.Pointer). Linux runs getcwd(2) as a statement through
	`syscall.RawSyscall`; darwin runs fcntl(F_GETPATH) through `syscall.Syscall`
	with a tuple result, as upstream Beads does. Both results must equal Go's own
	working directory.
**/
@:goNative
class Main {
	static function main():Void {
		final kernel = KernelPath.query();
		final expected = KernelPath.expected();
		if (kernel == null || expected == null || kernel != expected)
			throw "kernel path " + kernel + " is not " + expected;
		Sys.println("kernel-path:ok");
	}
}
