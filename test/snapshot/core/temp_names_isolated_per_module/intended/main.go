package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	Earlier_value(true)
	Stable_value(false)
}
