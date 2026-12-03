package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	var v any = any(_Helper__Helper_Fields__plain())
	hxrt.Println(v)
	var v_1 any = any(Tools_plain())
	hxrt.Println(v_1)
}
