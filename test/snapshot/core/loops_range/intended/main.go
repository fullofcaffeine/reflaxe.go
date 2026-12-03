package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	sum := 0
	sum = sum
	sum = int((hxrt.Int32Wrap(sum) + hxrt.Int32Wrap(1)))
	sum = int((hxrt.Int32Wrap(sum) + hxrt.Int32Wrap(2)))
	sum = int((hxrt.Int32Wrap(sum) + hxrt.Int32Wrap(3)))
	hxrt.Println(any(sum))
}
