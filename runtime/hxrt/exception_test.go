package hxrt

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

const uncaughtMainProbeEnv = "HAXE_GO_UNCAUGHT_MAIN_PROBE"

// testToStringValue stands in for a generated class with toString(): such a
// class implements fmt.Stringer, so StdString prints its toString() result.
type testToStringValue struct{ text string }

func (value *testToStringValue) String() string { return value.text }

// testThrowingToStringValue models a toString() that throws a Haxe value.
type testThrowingToStringValue struct{}

func (value *testThrowingToStringValue) String() string {
	Throw(StringFromLiteral("toString failed"))
	return ""
}

func TestTryCatchCatchesOnlyHaxeExceptions(t *testing.T) {
	marker := &struct{ name string }{name: "haxe"}
	var caught any
	TryCatch(func() {
		Throw(marker)
	}, func(value any) {
		caught = value
	})
	if caught != marker {
		t.Fatalf("caught value = %v, want explicit Haxe throw carrier", caught)
	}
}

func TestTryCatchRepanicsForeignPanics(t *testing.T) {
	marker := &struct{ name string }{name: "native"}
	catchCalled := false
	var recovered any
	func() {
		defer func() {
			recovered = recover()
		}()
		TryCatch(func() {
			panic(marker)
		}, func(any) {
			catchCalled = true
		})
	}()

	if catchCalled {
		t.Fatal("Haxe catch handled a foreign Go panic")
	}
	if recovered != marker {
		t.Fatalf("recovered panic = %v, want original foreign panic", recovered)
	}
}

func TestPortableRuntimeFailuresUseHaxeExceptionCarrier(t *testing.T) {
	for _, probe := range []struct {
		name      string
		value     any
		wantError string
	}{
		{name: "null", value: nil, wantError: "Invalid operation: null"},
		{name: "non-int", value: struct{}{}, wantError: "Invalid operation: expected Int-compatible value"},
	} {
		t.Run(probe.name, func(t *testing.T) {
			var caught any
			TryCatch(func() {
				IntFromNullableAny(probe.value)
			}, func(value any) {
				caught = value
			})
			if caught == nil {
				t.Fatal("portable runtime failure escaped the Haxe exception boundary")
			}
			if got := *StdString(caught); got != probe.wantError {
				t.Fatalf("caught runtime failure = %q, want %q", got, probe.wantError)
			}
		})
	}
}

func TestHaxeExceptionErrorIsTheHaxeStringOfTheThrownValue(t *testing.T) {
	for _, probe := range []struct {
		name  string
		value any
		want  string
	}{
		{name: "String", value: StringFromLiteral("boom"), want: "boom"},
		{name: "Int", value: 42, want: "42"},
		{name: "null", value: nil, want: "null"},
		{name: "toString", value: &testToStringValue{text: "Failure(42)"}, want: "Failure(42)"},
		{name: "throwing toString", value: &testThrowingToStringValue{}, want: "(message unavailable)"},
	} {
		t.Run(probe.name, func(t *testing.T) {
			var err error = HaxeException{Value: probe.value}
			if got := err.Error(); got != probe.want {
				t.Fatalf("Error() = %q, want %q", got, probe.want)
			}
			var pointer error = &HaxeException{Value: probe.value}
			if got := pointer.Error(); got != probe.want {
				t.Fatalf("(*HaxeException).Error() = %q, want %q", got, probe.want)
			}
		})
	}
}

func TestHaxeExceptionErrorKeepsForeignPanicsFromToString(t *testing.T) {
	marker := &struct{ name string }{name: "native"}
	var recovered any
	func() {
		defer func() {
			recovered = recover()
		}()
		_ = HaxeException{Value: testPanickingStringer{marker: marker}}.Error()
	}()
	if recovered != marker {
		t.Fatalf("recovered panic = %v, want the foreign panic from toString", recovered)
	}
}

type testPanickingStringer struct{ marker any }

func (value testPanickingStringer) String() string {
	panic(value.marker)
}

// TestReportUncaughtExceptionProcessContract runs each probe in a child
// process, because ReportUncaughtException ends the process.
func TestReportUncaughtExceptionProcessContract(t *testing.T) {
	switch os.Getenv(uncaughtMainProbeEnv) {
	case "haxe":
		func() {
			defer ReportUncaughtException()
			fmt.Fprintln(os.Stdout, "before-throw")
			Throw(StringFromLiteral("main-failure"))
		}()
		os.Exit(0)
	case "unformattable":
		func() {
			defer ReportUncaughtException()
			Throw(&testThrowingToStringValue{})
		}()
		os.Exit(0)
	case "native":
		// A fresh goroutine keeps the testing framework's own recover out of
		// the unwind, as in a generated main.
		go func() {
			defer ReportUncaughtException()
			panic("native-main-panic")
		}()
		time.Sleep(5 * time.Second)
		os.Exit(0)
	case "return":
		func() {
			defer ReportUncaughtException()
			fmt.Fprintln(os.Stdout, "returned")
		}()
		fmt.Fprintln(os.Stdout, "after-return")
		os.Exit(0)
	}

	for _, probe := range []struct {
		name         string
		wantExit     int
		wantStdout   string
		wantStderr   string
		exactStderr  bool
		rejectStderr string
	}{
		{
			name:        "haxe",
			wantExit:    1,
			wantStdout:  "before-throw\n",
			wantStderr:  "Uncaught exception main-failure\n",
			exactStderr: true,
		},
		{
			name:        "unformattable",
			wantExit:    1,
			wantStderr:  "Uncaught exception (message unavailable)\n",
			exactStderr: true,
		},
		{
			name:         "native",
			wantExit:     2,
			wantStderr:   "panic: native-main-panic",
			rejectStderr: "Uncaught exception",
		},
		{
			name:        "return",
			wantExit:    0,
			wantStdout:  "returned\nafter-return\n",
			exactStderr: true,
		},
	} {
		t.Run(probe.name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, os.Args[0], "-test.run=^TestReportUncaughtExceptionProcessContract$")
			cmd.Env = append(os.Environ(), uncaughtMainProbeEnv+"="+probe.name)
			var stdout bytes.Buffer
			var stderr bytes.Buffer
			cmd.Stdout = &stdout
			cmd.Stderr = &stderr
			_ = cmd.Run()
			if ctx.Err() != nil {
				t.Fatalf("uncaught exception probe timed out: %v", ctx.Err())
			}
			if got := cmd.ProcessState.ExitCode(); got != probe.wantExit {
				t.Fatalf("exit code = %d, want %d\nstderr:\n%s", got, probe.wantExit, stderr.String())
			}
			if stdout.String() != probe.wantStdout {
				t.Fatalf("stdout = %q, want %q", stdout.String(), probe.wantStdout)
			}
			if probe.exactStderr && stderr.String() != probe.wantStderr {
				t.Fatalf("stderr = %q, want %q", stderr.String(), probe.wantStderr)
			}
			if !strings.Contains(stderr.String(), probe.wantStderr) {
				t.Fatalf("stderr = %q, want substring %q", stderr.String(), probe.wantStderr)
			}
			if probe.rejectStderr != "" && strings.Contains(stderr.String(), probe.rejectStderr) {
				t.Fatalf("stderr = %q, reject substring %q", stderr.String(), probe.rejectStderr)
			}
		})
	}
}
