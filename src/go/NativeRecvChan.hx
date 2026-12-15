package go;

/**
	What: A typed native Go receive-only channel (`<-chan T`) at an explicit Go
	interop boundary.

	Why: Go APIs such as `time.Ticker.C` (`<-chan time.Time`) and `context.Context.Done()`
	expose receive-only native channels whose Go ABI is `<-chan T`.

	How: The compiler maps `go.NativeRecvChan<T>` directly to `<-chan T` (or
	`<-chan E` for `go.NativeValue<E>`). Bidirectional `go.NativeChan<T>` converts
	implicitly via `@:from` with zero runtime overhead, and `go.Select.run(...)`
	accepts `NativeRecvChan<T>` in `recv`, `recvOk`, and `recvDiscard` clauses
	while rejecting `send` clauses at compile time. Call `recv` directly; method
	values are not supported.
**/
abstract NativeRecvChan<T>(NativeRecvChanHandle<T>) {
	/** Converts a bidirectional `go.NativeChan<T>` to `<-chan T` with zero overhead. */
	@:from public static extern function fromNativeChan<T>(channel:NativeChan<T>):NativeRecvChan<T>;

	/** Receives one value from this receive-only native channel (`<-ch`). Call directly; method values are not supported. */
	public extern function recv():T;
}

@:noCompletion
private extern class NativeRecvChanHandle<T> {}
