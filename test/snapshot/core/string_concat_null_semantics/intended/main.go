package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	var left *string = nil
	right := hxrt.StringFromLiteral("value")
	a := hxrt.StringConcatStringPtr(left, hxrt.StringFromLiteral("x"))
	b := hxrt.StringConcatStringPtr(right, nil)
	c := hxrt.StringFromLiteral("p12")
	hxrt.Println(any(a))
	hxrt.Println(any(b))
	hxrt.Println(any(c))
}
