package go;

/**
	What: A typed native Go bidirectional channel (`chan T`) at an explicit Go
	interop boundary.

	Why: Go standard-library APIs such as `os/signal.Notify`, `os/signal.Stop`,
	and `time.Ticker.C` require real native Go channel types (`chan T`, `chan<- T`,
	`<-chan T`) rather than the boxed `go.Chan<T>` facade class.

	How: The compiler maps `go.NativeChan<T>` directly to `chan T` (or `chan E`
	when wrapped in `go.NativeValue<E>`). `NativeChan.make` lowers to structured
	`make(chan T)` / `make(chan T, buffer)`, `send`/`recv`/`close` lower directly
	to Go channel statements/expressions, implicit conversions produce
	`go.NativeSendChan<T>` / `go.NativeRecvChan<T>`, and `go.Select.run(...)`
	accepts `NativeChan<T>` directly without runtime boxing. Call all methods
	directly; method values are not supported.
**/
extern class NativeChan<T> {
	/** Allocates a native Go channel (`make(chan T)` or `make(chan T, buffer)`). Call directly; method values are not supported. */
	public static function make<T>(?buffer:Int):NativeChan<T>;

	/** Sends `value` on this native channel (`ch <- value`). Call directly; method values are not supported. */
	public function send(value:T):Void;

	/** Receives one value from this native channel (`<-ch`). Call directly; method values are not supported. */
	public function recv():T;

	/** Closes this native channel (`close(ch)`). Call directly; method values are not supported. */
	public function close():Void;

	/** Views this bidirectional channel as a send-only channel (`chan<- T`). */
	public function asSendOnly():NativeSendChan<T>;

	/** Views this bidirectional channel as a receive-only channel (`<-chan T`). */
	public function asRecvOnly():NativeRecvChan<T>;
}
