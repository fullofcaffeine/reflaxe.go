package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	hxrt.Println(any(hxrt.StringFromLiteral("nested-hxml-long-define-ok")))
}
