package main

import "snapshot/hxrt"

func StringTools_replace(s *string, sub *string, by *string) *string {
	if hxrt.StringLengthStringPtr(sub) == 0 {
		var every_b *hxrt.StringBufCell
		every_b = hxrt.StringBufNew()
		hxrt.StringBufAdd(every_b, hxrt.StdString(by))
		_g := 0
		_g1 := hxrt.StringLengthStringPtr(s)
		for _g < _g1 {
			hx_post_1 := _g
			_g = int(int32((_g + 1)))
			index := hx_post_1
			x := hxrt.StringSubstrStringPtr(s, index, 1, true)
			hxrt.StringBufAdd(every_b, hxrt.StdString(x))
			hxrt.StringBufAdd(every_b, hxrt.StdString(by))
		}
		return hxrt.StdString(hxrt.StringBufToString(every_b))
	}
	var out_b *hxrt.StringBufCell
	out_b = hxrt.StringBufNew()
	index_1 := 0
	for index_1 < hxrt.StringLengthStringPtr(s) {
		if (int((hxrt.Int32Wrap(index_1) + hxrt.Int32Wrap(hxrt.StringLengthStringPtr(sub)))) <= hxrt.StringLengthStringPtr(s)) && hxrt.StringEqualStringPtr(hxrt.StringSubstrStringPtr(s, index_1, hxrt.StringLengthStringPtr(sub), true), sub) {
			hxrt.StringBufAdd(out_b, hxrt.StdString(by))
			index_1 = int((hxrt.Int32Wrap(index_1) + hxrt.Int32Wrap(hxrt.StringLengthStringPtr(sub))))
		} else {
			x_1 := hxrt.StringSubstrStringPtr(s, index_1, 1, true)
			hxrt.StringBufAdd(out_b, hxrt.StdString(x_1))
			index_1 = int(int32((index_1 + 1)))
		}
	}
	return hxrt.StdString(hxrt.StringBufToString(out_b))
}
