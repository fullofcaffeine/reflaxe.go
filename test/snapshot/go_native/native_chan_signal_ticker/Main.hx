import go.NativeChan;
import go.NativeRecvChan;
import go.NativeSendChan;
import go.NativeValue;
import go.Select;

@:go.import("os")
@:go.package("os")
@:go.name("Signal")
extern interface OsSignal {
	@:go.name("String")
	public function toString():String;
}

@:go.import("os")
@:go.package("os")
extern class OsPkg {
	@:go.name("Interrupt")
	public static var interrupt(default, never):OsSignal;
}

@:go.import("syscall")
@:go.package("syscall")
extern class SyscallPkg {
	@:go.name("SIGTERM")
	public static var sigterm(default, never):OsSignal;
}

@:go.import("os/signal")
@:go.package("signal")
extern class SignalPkg {
	@:go.name("Notify")
	public static function notify(c:NativeSendChan<OsSignal>, sig:haxe.extern.Rest<OsSignal>):Void;

	@:go.name("Stop")
	public static function stop(c:NativeSendChan<OsSignal>):Void;
}

@:go.import("time")
@:go.package("time")
@:go.name("Time")
@:go.struct
extern class GoTime {
	@:go.name("IsZero")
	public function isZero():Bool;
}

@:go.import("time")
@:go.package("time")
@:go.name("Duration")
@:go.valueType
extern class GoDuration {}

@:go.import("time")
@:go.package("time")
@:go.name("Ticker")
@:go.struct
extern class GoTicker {
	@:go.name("C")
	public final c:NativeRecvChan<NativeValue<GoTime>>;

	@:go.name("Stop")
	public function stop():Void;
}

@:go.import("time")
@:go.package("time")
extern class TimePkg {
	@:go.valueReturn
	@:go.name("Duration")
	public static function duration(nanos:Int):GoDuration;

	@:go.valueArgs("0")
	@:go.name("NewTicker")
	public static function newTicker(d:GoDuration):GoTicker;
}

@:goNative
class Main {
	static function waitTickOrStop(sigs:NativeChan<OsSignal>, ticker:GoTicker):String {
		var outcome:String;
		Select.run(recv(sigs, sig -> {
			outcome = "signal:" + (sig != null);
		}), recv(ticker.c, tick -> {
			outcome = "tick:" + (!tick.isZero());
		}));
		return outcome;
	}

	static function waitDiscardOrStop(sigs:NativeChan<OsSignal>, ticker:GoTicker):Bool {
		var stopped:Bool;
		Select.run(recvDiscard(sigs, () -> {
			stopped = true;
		}), recvDiscard(ticker.c, () -> {
			stopped = false;
		}));
		return stopped;
	}

	static function main() {
		// 1. Real time.NewTicker + os/signal.Notify with typed blocking select.
		final sigs:NativeChan<OsSignal> = NativeChan.make(1);
		SignalPkg.notify(sigs, OsPkg.interrupt, SyscallPkg.sigterm);
		final fastTicker = TimePkg.newTicker(TimePkg.duration(1000000));
		final firstOutcome = waitTickOrStop(sigs, fastTicker);
		final secondStopped = waitDiscardOrStop(sigs, fastTicker);
		fastTicker.stop();
		SignalPkg.stop(sigs);

		// 2. Signal branch fires immediately over a slow ticker.
		final stopSigs:NativeChan<OsSignal> = NativeChan.make(1);
		final slowTicker = TimePkg.newTicker(TimePkg.duration(1000000000));
		stopSigs.send(OsPkg.interrupt);
		final stopOutcome = waitTickOrStop(stopSigs, slowTicker);
		stopSigs.send(SyscallPkg.sigterm);
		final stopDiscard = waitDiscardOrStop(stopSigs, slowTicker);
		slowTicker.stop();

		Sys.println("first=" + firstOutcome + " secondStopped=" + secondStopped);
		Sys.println("stop=" + stopOutcome + " stopDiscard=" + stopDiscard);
	}
}
