package main

import (
	"os"
	"sync"
	"syscall"
	"testing"
	"time"
)

func TestNativeChanSignalTickerMainNoRace(t *testing.T) {
	main()
}

func TestNativeChanConcurrentSelectSignalAndTicker(t *testing.T) {
	const workers = 8
	const rounds = 16

	var wg sync.WaitGroup
	wg.Add(workers)
	for worker := 0; worker < workers; worker++ {
		go func() {
			defer wg.Done()
			for round := 0; round < rounds; round++ {
				sigs := make(chan os.Signal, 1)
				ticker := time.NewTicker(time.Hour)
				sigs <- syscall.SIGTERM
				if got := waitTickOrStop(sigs, ticker); got == nil || *got != "signal:true" {
					ticker.Stop()
					t.Errorf("waitTickOrStop(signal) = %v, want signal:true", got)
					return
				}
				sigs <- os.Interrupt
				if !waitDiscardOrStop(sigs, ticker) {
					ticker.Stop()
					t.Errorf("waitDiscardOrStop(signal) = false, want true")
					return
				}
				ticker.Stop()
			}
		}()
	}
	wg.Wait()
}
