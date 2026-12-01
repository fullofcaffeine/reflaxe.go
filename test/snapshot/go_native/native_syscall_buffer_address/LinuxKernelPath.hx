import KernelPath;
import go.NativeUintptr;

/**
	Asks Linux for the current directory with the raw getcwd(2) system call.

	The kernel writes the NUL-terminated path into the buffer whose address is
	the first argument. This port uses the statement form: the call's results
	are discarded, and the buffer shows whether the kernel wrote the path.
	Parentheses around the address keep it a whole argument.
**/
@:goBuildConstraint("linux")
@:keep
final class LinuxKernelPath implements KernelPathPort {
	static final installed:Bool = KernelPath.install(new LinuxKernelPath());

	public function new() {}

	public function workingDirectory():Null<String> {
		final buffer = KernelPath.zeroBuffer(4096);
		final nul = buffer[0];
		NativeSyscall.rawSyscall(NativeSyscall.sysGetcwd, (NativeUintptr.syscallAddress(buffer)), NativeUintptr.fromInt(buffer.length),
			NativeUintptr.fromInt(0));
		return KernelPath.textBeforeNul(buffer, nul);
	}
}
