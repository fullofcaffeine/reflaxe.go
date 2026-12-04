package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	report := New_Report()
	sub(report, hxrt.StringFromLiteral("negative pos"), hxrt.StringFromLiteral("abcdef"), -2, nil)
	sub(report, hxrt.StringFromLiteral("negative pos len"), hxrt.StringFromLiteral("abcdef"), -4, 2)
	sub(report, hxrt.StringFromLiteral("pos before start"), hxrt.StringFromLiteral("abcdef"), -100, 2)
	sub(report, hxrt.StringFromLiteral("len past end"), hxrt.StringFromLiteral("abcdef"), 4, 100)
	sub(report, hxrt.StringFromLiteral("pos past end len"), hxrt.StringFromLiteral("abcdef"), 10, 2)
	sub(report, hxrt.StringFromLiteral("negative len"), hxrt.StringFromLiteral("abcdef"), 1, -2)
	sub(report, hxrt.StringFromLiteral("unicode negative pos"), hxrt.StringFromLiteral("a😀bé"), -3, 2)
	sub(report, hxrt.StringFromLiteral("unicode len past end"), hxrt.StringFromLiteral("a😀bé"), 2, 10)
	_this := report.out
	var x any = nil
	hxrt.StringBufAdd(_this.b, hxrt.StdString(x))
	_this_1 := report.out
	hxrt.StringBufAddChar(_this_1.b, 128512)
	_this_2 := report.out
	var len_local any = nil
	hxrt.StringBufAdd(_this_2.b, func() *string {
		var hx_if_1 *string
		if len_local == nil {
			hx_if_1 = hxrt.StringSubstrStringPtr(hxrt.StringFromLiteral("xyz"), 1, 0, false)
		} else {
			hx_if_1 = hxrt.StringSubstrStringPtr(hxrt.StringFromLiteral("xyz"), 1, len_local.(int), true)
		}
		return hx_if_1
	}())
	var v any = any(func() *string {
		_this_3 := report.out
		return hxrt.StdString(hxrt.StringBufToString(_this_3.b))
	}())
	hxrt.Println(v)
	var v_1 any = any(func() int {
		_this_4 := report.out
		return hxrt.StringBufLength(_this_4.b)
	}())
	hxrt.Println(v_1)
	var big_b *hxrt.StringBufCell
	big_b = hxrt.StringBufNew()
	_g := 0
	for _g < 300000 {
		hx_post_2 := _g
		_g = int(int32((_g + 1)))
		i := hx_post_2
		_ = i
		hxrt.StringBufAdd(big_b, hxrt.StringFromLiteral("ab"))
		hxrt.StringBufAddChar(big_b, 233)
	}
	text := hxrt.StdString(hxrt.StringBufToString(big_b))
	hxrt.StringBufAdd(big_b, hxrt.StringFromLiteral("!"))
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatAny(hxrt.StringBufLength(big_b), hxrt.StringFromLiteral(" ")), hxrt.StringLengthStringPtr(text)), hxrt.StringFromLiteral(" ")), hxrt.StringSubstrStringPtr(text, 0, 6, true)), hxrt.StringFromLiteral(" ")), hxrt.StringSubstrStringPtr(hxrt.StdString(hxrt.StringBufToString(big_b)), -4, 0, false)))
	hxrt.Println(v_2)
}

func sub(report *Report, label *string, text *string, pos int, len_local any) {
	var buf_b *hxrt.StringBufCell
	buf_b = hxrt.StringBufNew()
	hxrt.StringBufAdd(buf_b, func() *string {
		var hx_if_3 *string
		if len_local == nil {
			hx_if_3 = hxrt.StringSubstrStringPtr(text, pos, 0, false)
		} else {
			hx_if_3 = hxrt.StringSubstrStringPtr(text, pos, len_local.(int), true)
		}
		return hx_if_3
	}())
	var hx_if_4 *string
	if len_local == nil {
		hx_if_4 = hxrt.StringSubstrStringPtr(text, pos, 0, false)
	} else {
		hx_if_4 = hxrt.StringSubstrStringPtr(text, pos, len_local.(int), true)
	}
	viaSubstr := hx_if_4
	report.line(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(label, hxrt.StringFromLiteral(" <")), hxrt.StdString(hxrt.StringBufToString(buf_b))), hxrt.StringFromLiteral("> [")), hxrt.StringBufLength(buf_b)), hxrt.StringFromLiteral("] same=")), hxrt.StdString(hxrt.StringEqualStringPtr(hxrt.StdString(hxrt.StringBufToString(buf_b)), viaSubstr))))
}

type I_Report interface {
	line(text *string)
}

type Report struct {
	__hx_this I_Report
	out       *StringBuf
}

func (self *Report) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Report() *Report {
	return hx_init_Report(hx_alloc_Report(nil))
}

func hx_alloc_Report(owner any) *Report {
	self := &Report{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Report)
	}
	return self
}

func hx_init_Report(self *Report) *Report {
	self.out = New_StringBuf()
	return self
}

func (self *Report) line(text *string) {
	_this := self.out
	hxrt.StringBufAdd(_this.b, hxrt.StdString(text))
	_this_1 := self.out
	hxrt.StringBufAddChar(_this_1.b, 10)
}

func (self *Report) HxClassName() string {
	return "Report"
}
