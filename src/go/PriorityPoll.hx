package go;

/**
	Result of a deterministic non-blocking single-channel receive poll.

	Why
	`PriorityPoll.recv` performs a single non-blocking `tryRecv()` check rather
	than a native Go `select` statement.

	What
	Returns `Received(value)` when the channel had a buffered or ready value, or
	`Defaulted` when the channel was empty or closed and drained.

	How
	Backed by `go.Chan.tryRecv()` with `@:generic` monomorphization so typed
	channel specialization applies under `portable_fast` and `metal`.
**/
enum PriorityPollRecv<T> {
	Received(value:T);
	Defaulted;
}

/**
	Result of a deterministic two-channel receive poll checked strictly in
	argument order (`first`, then `second`).
**/
enum PriorityPollRecv2<A, B> {
	First(value:A);
	Second(value:B);
	Defaulted;
}

/**
	Result of a deterministic non-blocking single-channel send poll.
**/
enum PriorityPollSend {
	Sent;
	Defaulted;
}

/**
	Result of a deterministic two-channel send poll checked strictly in
	argument order (`first`, then `second`).
**/
enum PriorityPollSend2 {
	FirstSent;
	SecondSent;
	Defaulted;
}

/**
	Deterministic, branch-priority non-blocking polling helpers over `go.Chan<T>`.

	Why
	Go's native `select` statement chooses pseudo-randomly among simultaneously
	ready cases and supports blocking waits. Some deterministic pipelines and
	tests intentionally want strict first-then-second non-blocking polling
	instead of Go `select` semantics.

	What
	Provides `recv`, `recv2`, `send`, and `send2` helpers that poll channels
	sequentially in argument order and return typed enum outcomes (`Defaulted`
	when no channel is immediately ready).

	How
	Each helper delegates to `Chan.tryRecv()` / `Chan.trySend()` and uses
	`@:generic` so concrete element types stay specialized without collapsing to
	`any`. For true native Go `select` semantics (blocking waits, unbiased
	simultaneous-ready selection, send/receive/comma-ok/default clauses), use
	`go.Select.run(...)` instead.
**/
class PriorityPoll {
	/** Polls `channel` once without blocking. */
	@:generic
	public static function recv<T>(channel:Chan<T>):PriorityPollRecv<T> {
		var received = channel.tryRecv();
		if (received.isOk()) {
			return Received(received.unwrap());
		}
		return Defaulted;
	}

	/** Polls `first` and then `second` sequentially in deterministic priority order. */
	@:generic
	public static function recv2<A, B>(first:Chan<A>, second:Chan<B>):PriorityPollRecv2<A, B> {
		var firstRecv = first.tryRecv();
		if (firstRecv.isOk()) {
			return First(firstRecv.unwrap());
		}

		var secondRecv = second.tryRecv();
		if (secondRecv.isOk()) {
			return Second(secondRecv.unwrap());
		}

		return Defaulted;
	}

	/** Attempts one non-blocking send to `channel`. */
	@:generic
	public static function send<T>(channel:Chan<T>, value:T):PriorityPollSend {
		if (channel.trySend(value)) {
			return Sent;
		}
		return Defaulted;
	}

	/** Attempts non-blocking send on `first`, falling back to `second` in deterministic priority order. */
	@:generic
	public static function send2<A, B>(first:Chan<A>, firstValue:A, second:Chan<B>, secondValue:B):PriorityPollSend2 {
		if (first.trySend(firstValue)) {
			return FirstSent;
		}
		if (second.trySend(secondValue)) {
			return SecondSent;
		}
		return Defaulted;
	}
}
