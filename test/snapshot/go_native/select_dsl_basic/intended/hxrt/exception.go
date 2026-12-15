package hxrt

import (
	"fmt"
	"os"
)

func unwrapHaxeException(recovered any) (any, bool) {
	switch v := recovered.(type) {
	case HaxeException:
		return v.Value, true
	case *HaxeException:
		return v.Value, true
	default:
		return nil, false
	}
}

// UnwrapException converts only the carrier created by Throw. A foreign Go
// panic is a backend/native failure, not a Haxe value, so it resumes unwinding
// unchanged instead of entering a Haxe catch clause.
func UnwrapException(recovered any) any {
	value, ok := unwrapHaxeException(recovered)
	if !ok {
		panic(recovered)
	}
	return value
}

func TryCatch(tryFn func(), catchFn func(any)) {
	defer func() {
		if recovered := recover(); recovered != nil {
			catchFn(UnwrapException(recovered))
		}
	}()
	tryFn()
}

// Error returns the message of the thrown Haxe value.
//
// What: the text is `Std.string` of the thrown value, so a class with
// toString() reports its toString() result. If toString() itself throws a
// Haxe value, the text is "(message unavailable)".
// Why: Go prints Error() when a panic is not recovered, so a Haxe exception
// that escapes through a `go.Go.spawn` goroutine or a caller-bridge entry
// point shows its message instead of a carrier address.
// How: StdString formats the value. A nested Haxe throw is recovered here,
// as in the staged portable-thread reporter, but a foreign Go panic resumes
// unwinding unchanged. The method lives with the exception helpers because
// the core-only runtime has no StdString.
func (exception HaxeException) Error() (message string) {
	defer func() {
		if recovered := recover(); recovered != nil {
			if _, ok := unwrapHaxeException(recovered); !ok {
				panic(recovered)
			}
			message = "(message unavailable)"
		}
	}()
	return *StdString(exception.Value)
}

// ReportUncaughtException ends the program after an uncaught Haxe exception.
//
// What: the compiler defers this call in the generated Go `main`. After a
// normal return it does nothing. When `main` unwinds with a Haxe exception, it
// writes `Uncaught exception <message>` to stderr and exits with status 1. A
// foreign Go panic resumes unwinding and stays a fatal native failure.
// Why: without it, Go prints a carrier address and a goroutine trace and exits
// with status 2. Haxe 4.3.7 `--interp` prints the message and exits with
// status 1, and portable worker threads already use the same text.
// How: `recover` stops a panic only when the deferred function itself calls
// it, so this function must be the deferred call. It exits at once without
// draining portable worker threads, as `--interp` does.
func ReportUncaughtException() {
	recovered := recover()
	if recovered == nil {
		return
	}
	value, ok := unwrapHaxeException(recovered)
	if !ok {
		panic(recovered)
	}
	fmt.Fprintf(os.Stderr, "Uncaught exception %s\n", HaxeException{Value: value}.Error())
	os.Exit(1)
}
