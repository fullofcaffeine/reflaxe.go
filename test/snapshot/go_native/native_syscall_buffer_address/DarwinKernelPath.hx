import KernelPath;
import go.NativeUintptr;

/**
	Asks darwin for the path of the current directory with fcntl(F_GETPATH).

	This is upstream Beads' macOS path-case fast path: open the directory, then
	`unix.Syscall(unix.SYS_FCNTL, fd, unix.F_GETPATH, address of buf)`. The
	kernel writes a NUL-terminated path of up to MAXPATHLEN (1024) bytes and
	returns 0.
**/
@:goBuildConstraint("darwin")
@:keep
final class DarwinKernelPath implements KernelPathPort {
	static final installed:Bool = KernelPath.install(new DarwinKernelPath());

	public function new() {}

	public function workingDirectory():Null<String> {
		final opened = NativeOs.open(".");
		if (opened.err != null)
			return null;
		final buffer = KernelPath.zeroBuffer(1024);
		final nul = buffer[0];
		final result = NativeSyscall.syscall(NativeSyscall.sysFcntl, opened.file.fd(), NativeSyscall.fGetpath, NativeUintptr.syscallAddress(buffer));
		final closed = opened.file.close();
		return NativeUintptr.toInt(result.r1) == 0 && closed == null ? KernelPath.textBeforeNul(buffer, nul) : null;
	}
}
