package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	var v any = any(a_b__Util_name())
	hxrt.Println(v)
	var v_1 any = any(a__b__Util_name())
	hxrt.Println(v_1)
	var v_2 any = any(a__b__Util_1_name())
	hxrt.Println(v_2)
	var v_3 any = any(m__n__Util_name())
	hxrt.Println(v_3)
	var v_4 any = any(m_n__Util_name())
	hxrt.Println(v_4)
	var v_5 any = any(m_n__Util_1_name())
	hxrt.Println(v_5)
	var v_6 any = any(tools__Linux_name())
	hxrt.Println(v_6)
	var v_7 any = any(tools__Linux_hx_name())
	hxrt.Println(v_7)
	var v_8 any = any(tools__Linux_hx_1_name())
	hxrt.Println(v_8)
}
