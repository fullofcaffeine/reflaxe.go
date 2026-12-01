package go;

/**
	What: One exact Go `uintptr` at a typed native boundary.

	Why: Haxe `Int` lowers to Go `int`, and Go has no implicit conversion between
	`int` and `uintptr`. APIs such as `(*os.File).Fd`, `os.NewFile`,
	`runtime.Caller` and `runtime.FuncForPC` therefore cannot be declared with
	`Int`. `@:go.valueType` cannot name the builtin type either.

	How: The compiler lowers this opaque extern marker to Go `uintptr`. Obtain a
	value through a precise native extern, store it in locals, parameters, fields
	and tuple carriers, and pass it back to Go unchanged. It has no constructor,
	arithmetic, implicit numeric conversion or nullable representation. The two
	static conversions are the only bridge to Haxe `Int`; call them directly.
**/
extern class NativeUintptr {
	/**
		Converts with Go `int(value)`, as in `term.GetSize(int(os.Stdout.Fd()))`.

		A value above the Go `int` range wraps, as in Go. The result is not reduced
		to 32 bits. Call directly; method values are not supported.
	**/
	public static function toInt(value:NativeUintptr):Int;

	/**
		Converts with Go `uintptr(value)`. A negative `Int` wraps, as in Go.
		Call directly; method values are not supported.
	**/
	public static function fromInt(value:Int):NativeUintptr;

	/**
		What: The address of a native byte buffer, as one argument of a raw system
		call that reads or writes the buffer.

		Why: Some kernel calls have no typed Go wrapper. Upstream Beads asks darwin
		for a path with
		`unix.Syscall(unix.SYS_FCNTL, fd, unix.F_GETPATH, uintptr(unsafe.Pointer(&buf[0])))`.
		Rule 4 of Go's `unsafe.Pointer` rules keeps `buf` alive during the call only
		when the conversion is written in that call's argument list. A `uintptr`
		stored first is a plain number: the garbage collector can free the buffer
		before the kernel writes into it.

		How: Write the call as a whole argument of an ordinary static extern method
		bound to `Syscall` or `RawSyscall` (4 parameters) or `Syscall6` or
		`RawSyscall6` (7 parameters) of package `syscall` or
		`golang.org/x/sys/unix`, called directly. The Windows `Syscall`, which takes
		`nargs` too, is refused, and the promise holds for the gc toolchain only.
		The compiler emits `uintptr(unsafe.Pointer(unsafe.SliceData(buffer)))` in
		place. A nil buffer passes address 0; an empty buffer that is not nil passes
		a non-zero address, so pass length 0 with it. Any other use is a compile
		error: a local, a field, a return value, an argument of another function, a
		part of a larger argument expression, a call through a function value, or
		a method value. The kernel may write at most `buffer.length` bytes; pass
		that length when the call takes one. See docs/goextern.md.
	**/
	public static function syscallAddress(buffer:NativeSlice<NativeByte>):NativeUintptr;
}
