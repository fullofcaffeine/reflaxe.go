package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	//line Entry.hx:2
	hxrt.Println(any(hxrt.StringFromLiteral("root-entry")))
	Distractor_main()
}
