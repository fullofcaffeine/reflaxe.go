package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
}
