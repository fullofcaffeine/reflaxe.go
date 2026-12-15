package main

import (
	"sync"
	"testing"

	"snapshot/hxrt"
)

func TestGoSelectDslMainNoRace(t *testing.T) {
	evalCount = 0
	main()
	if evalCount != 2 {
		t.Fatalf("evalCount after main() = %d, want 2", evalCount)
	}
}

func TestGoSelectDslConcurrentReturnAndDefault(t *testing.T) {
	const workers = 16
	const rounds = 64

	var wg sync.WaitGroup
	wg.Add(workers)
	for worker := 0; worker < workers; worker++ {
		go func() {
			defer wg.Done()
			for round := 0; round < rounds; round++ {
				ch := go__concurrency_newChan___string_f613ccd0(1)
				if got := selectWithReturn(ch); got == nil || *got != "returned:default" {
					t.Errorf("empty selectWithReturn = %v, want returned:default", got)
					return
				}
				go__concurrency_send___string_f613ccd0(ch.__hx_native, hxrt.StringFromLiteral("hi"))
				if got := selectWithReturn(ch); got == nil || *got != "returned:hi" {
					t.Errorf("ready selectWithReturn = %v, want returned:hi", got)
					return
				}
				go__concurrency_close___string_f613ccd0(ch.__hx_native)
				if got := selectWithReturn(ch); got == nil {
					t.Errorf("closed selectWithReturn returned nil")
					return
				}
			}
		}()
	}
	wg.Wait()
}
