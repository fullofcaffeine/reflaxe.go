package go;

#if macro
import haxe.macro.Expr;
#end

enum SelectRecv<T> {
	Received(value:T);
	Defaulted;
}

enum SelectRecv2<A, B> {
	First(value:A);
	Second(value:B);
	Defaulted;
}

enum SelectSend {
	Sent;
	Defaulted;
}

enum SelectSend2 {
	FirstSent;
	SecondSent;
	Defaulted;
}

/**
	Typed Go-native `select` DSL and compatibility priority-polling helpers.

	Why
	Go's `select` statement multiplexes channel sends and receives with blocking
	waits and pseudo-random selection among simultaneously ready cases. Haxe has
	no built-in `select` statement syntax, so `Select.run(...)` provides a narrow,
	type-checked macro DSL that lowers directly to structured `GoStmt.GoSelect`
	AST (never raw `__go__` or `reflect.Select`).

	What
	- `Select.run(clauses...)` supports:
	  - `recv(ch, v -> ...)` — receive and bind value (`case v := <-ch:`)
	  - `recvOk(ch, (v, ok) -> ...)` — two-value receive (`case v, ok := <-ch:`)
	  - `recvDiscard(ch, () -> ...)` or `recvDiscard(ch)` — receive without binding (`case <-ch:`)
	  - `send(ch, value, () -> ...)` or `send(ch, value)` — send case (`case ch <- value:`)
	  - `onDefault(() -> ...)` — optional non-blocking `default:` case (at most one)
	- Legacy deterministic sequential helpers (`Select.recv`, `Select.recv2`,
	  `Select.send`, `Select.send2`) remain as compatibility wrappers; migrate
	  explicit deterministic priority polling to `go.PriorityPoll` and native
	  blocking/unbiased selection to `go.Select.run(...)`.

	How
	`Select.run` expands via `reflaxe.go.macros.GoSelectMacro` into a typed
	marker block checked by Haxe's typer, then lowered directly to Go `select`
	in `GoCompiler`. Null `go.Chan<T>` values lower to nil Go channels (which
	disable that case arm as in Go).
**/
class Select {
	/**
		Lowers a typed list of Go `select` clauses directly to a native Go
		`select` statement.

		Accepts either varargs (`Select.run(recv(a, v -> ...), onDefault(() -> ...))`)
		or a single array literal (`Select.run([recv(a, v -> ...), onDefault(() -> ...)])`).
	**/
	macro public static function run(clauses:Array<Expr>):Expr {
		return reflaxe.go.macros.GoSelectMacro.build(clauses);
	}

	#if !macro
	/**
		Compatibility alias for deterministic non-blocking single-channel polling.
		Prefer `go.PriorityPoll.recv` for deterministic polling or `go.Select.run(...)`
		for native Go `select`.

		`@:generic` forces per-type specialization so `go.Chan<T>` operations stay typed at call sites.
		This helps metal output keep typed channel shim paths instead of collapsing into broader `any` fallback lanes.
	**/
	@:generic
	public static function recv<T>(channel:Chan<T>):SelectRecv<T> {
		var received = channel.tryRecv();
		if (received.isOk()) {
			return Received(received.unwrap());
		}
		return Defaulted;
	}

	/**
		Compatibility alias for deterministic priority-ordered polling (`first`, then `second`).
		Prefer `go.PriorityPoll.recv2` for deterministic polling or `go.Select.run(...)`
		for unbiased native Go `select`.
	**/
	@:generic
	public static function recv2<A, B>(first:Chan<A>, second:Chan<B>):SelectRecv2<A, B> {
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

	/**
		Compatibility alias for deterministic non-blocking single-channel send polling.
		Prefer `go.PriorityPoll.send` for deterministic polling or `go.Select.run(...)`
		for native Go `select`.
	**/
	@:generic
	public static function send<T>(channel:Chan<T>, value:T):SelectSend {
		if (channel.trySend(value)) {
			return Sent;
		}
		return Defaulted;
	}

	/**
		Compatibility alias for deterministic priority-ordered send polling (`first`, then `second`).
		Prefer `go.PriorityPoll.send2` for deterministic polling or `go.Select.run(...)`
		for unbiased native Go `select`.
	**/
	@:generic
	public static function send2<A, B>(first:Chan<A>, firstValue:A, second:Chan<B>, secondValue:B):SelectSend2 {
		if (first.trySend(firstValue)) {
			return FirstSent;
		}
		if (second.trySend(secondValue)) {
			return SecondSent;
		}
		return Defaulted;
	}
	#end
}

#if !macro
/**
	Internal compiler-lowered markers emitted by `GoSelectMacro`.

	Why
	An `extern class` emits zero Go code into `module_go_select.go` while letting
	Haxe's typer validate channel element types, send values, and arm scopes
	before `GoCompiler` lowers the block into `GoStmt.GoSelect`.
**/
@:noCompletion
@:dox(hide)
extern class __SelectIntrinsics {
	public static function __selectBegin():Void;
	public static function __selectEnd():Void;

	@:overload(function<T>(channel:NativeRecvChan<T>):Bool {})
	@:overload(function<T>(channel:NativeChan<T>):Bool {})
	public static function __armRecv<T>(channel:Chan<T>):Bool;

	@:overload(function<T>(channel:NativeRecvChan<T>):Bool {})
	@:overload(function<T>(channel:NativeChan<T>):Bool {})
	public static function __armRecvOk<T>(channel:Chan<T>):Bool;

	@:overload(function<T>(channel:NativeRecvChan<T>):Bool {})
	@:overload(function<T>(channel:NativeChan<T>):Bool {})
	public static function __armRecvDiscard<T>(channel:Chan<T>):Bool;

	@:overload(function<T>(channel:NativeSendChan<NativeValue<T>>, value:T):Bool {})
	@:overload(function<T>(channel:NativeChan<NativeValue<T>>, value:T):Bool {})
	@:overload(function<T>(channel:NativeSendChan<T>, value:T):Bool {})
	@:overload(function<T>(channel:NativeChan<T>, value:T):Bool {})
	public static function __armSend<T>(channel:Chan<T>, value:T):Bool;

	public static function __armDefault():Bool;

	@:overload(function<T>(channel:NativeRecvChan<NativeValue<T>>):T {})
	@:overload(function<T>(channel:NativeChan<NativeValue<T>>):T {})
	@:overload(function<T>(channel:NativeRecvChan<T>):T {})
	@:overload(function<T>(channel:NativeChan<T>):T {})
	public static function __recvValue<T>(channel:Chan<T>):T;

	public static function __recvOkFlag():Bool;
}
#end
