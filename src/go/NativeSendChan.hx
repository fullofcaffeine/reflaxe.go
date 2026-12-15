package go;

/**
	What: A typed native Go send-only channel (`chan<- T`) at an explicit Go
	interop boundary.

	Why: Go APIs such as `os/signal.Notify(c chan<- os.Signal, ...)` and
	`os/signal.Stop(c chan<- os.Signal)` accept send-only native channels whose
	Go ABI is `chan<- T`.

	How: The compiler maps `go.NativeSendChan<T>` directly to `chan<- T` (or
	`chan<- E` for `go.NativeValue<E>`). Bidirectional `go.NativeChan<T>` converts
	implicitly via `@:from` with zero runtime overhead, and `go.Select.run(...)`
	accepts `NativeSendChan<T>` in `send` clauses while rejecting receive clauses
	at compile time. Call `send` and `close` directly; method values are not
	supported.
**/
abstract NativeSendChan<T>(NativeSendChanHandle<T>) {
	/** Converts a bidirectional `go.NativeChan<T>` to `chan<- T` with zero overhead. */
	@:from public static extern function fromNativeChan<T>(channel:NativeChan<T>):NativeSendChan<T>;

	/** Sends `value` on this send-only native channel (`ch <- value`). Call directly; method values are not supported. */
	public extern function send(value:T):Void;

	/** Closes this send-only native channel (`close(ch)`). Call directly; method values are not supported. */
	public extern function close():Void;
}

@:noCompletion
private extern class NativeSendChanHandle<T> {}
