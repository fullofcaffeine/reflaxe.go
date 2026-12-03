package main

import "snapshot/hxrt"

func hex(text *string) *string {
	return haxe__io__Bytes_ofString(text, nil).__hx_this.toHex()
}

func hexAll(parts *hxrt.Array) *string {
	return hxrt.StringJoinAny(func() *hxrt.Array {
		_g := hxrt.NewArray()
		_g1 := 0
		for _g1 < parts.Len() {
			part := func(hx_value_1 any) *string {
				if hx_value_1 == nil {
					var hx_zero_2 *string
					return hx_zero_2
				}
				return hx_value_1.(*string)
			}(parts.Get(_g1))
			_g1 = int(int32((_g1 + 1)))
			_g.Push(hex(part))
		}
		return _g
	}().Values(), hxrt.StringFromLiteral(","))
}

func main() {
	defer hxrt.ReportUncaughtException()
	s := haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("61ff62")).__hx_this.toString()
	var v any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("bytes="), hex(s)), hxrt.StringFromLiteral(" length=")), hxrt.StringLengthStringPtr(s)))
	hxrt.Println(v)
	var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("charAt="), hex(hxrt.StringCharAtStringPtr(s, 1))), hxrt.StringFromLiteral(" substr=")), hex(hxrt.StringSubstrStringPtr(s, 1, 1, true))), hxrt.StringFromLiteral(" substring=")), hex(hxrt.StringSubstringStringPtr(s, 1, 2))))
	hxrt.Println(v_1)
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("charAt.equals.substr="), hxrt.StdString(hxrt.StringEqualStringPtr(hxrt.StringCharAtStringPtr(s, 1), hxrt.StringSubstrStringPtr(s, 1, 1, true)))))
	hxrt.Println(v_2)
	var v_3 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("charCodeAt="), hxrt.StringCharCodeAtAnyStringPtr(s, 0)), hxrt.StringFromLiteral(",")), hxrt.StringCharCodeAtAnyStringPtr(s, 1)), hxrt.StringFromLiteral(",")), hxrt.StringCharCodeAtAnyStringPtr(s, 2)))
	hxrt.Println(v_3)
	var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("split.empty="), hexAll(hxrt.ArrayFromValues(func(hx_sort_src_4 []*string) []any {
		hx_sort_out_6 := make([]any, 0, len(hx_sort_src_4))
		for _, hx_sort_item_5 := range hx_sort_src_4 {
			hx_sort_out_6 = append(hx_sort_out_6, hx_sort_item_5)
		}
		return hx_sort_out_6
	}(hxrt.StringSplitStringPtr(s, hxrt.StringFromLiteral("")))))), hxrt.StringFromLiteral(" join=")), hex(hxrt.StringJoinAny(hxrt.ArrayFromValues(func(hx_sort_src_7 []*string) []any {
		hx_sort_out_9 := make([]any, 0, len(hx_sort_src_7))
		for _, hx_sort_item_8 := range hx_sort_src_7 {
			hx_sort_out_9 = append(hx_sort_out_9, hx_sort_item_8)
		}
		return hx_sort_out_9
	}(hxrt.StringSplitStringPtr(s, hxrt.StringFromLiteral("")))).Values(), hxrt.StringFromLiteral("")))))
	hxrt.Println(v_4)
	var v_5 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("split.byte="), hexAll(hxrt.ArrayFromValues(func(hx_sort_src_10 []*string) []any {
		hx_sort_out_12 := make([]any, 0, len(hx_sort_src_10))
		for _, hx_sort_item_11 := range hx_sort_src_10 {
			hx_sort_out_12 = append(hx_sort_out_12, hx_sort_item_11)
		}
		return hx_sort_out_12
	}(hxrt.StringSplitStringPtr(s, hxrt.StringCharAtStringPtr(s, 1)))))), hxrt.StringFromLiteral(" split.b=")), hexAll(hxrt.ArrayFromValues(func(hx_sort_src_13 []*string) []any {
		hx_sort_out_15 := make([]any, 0, len(hx_sort_src_13))
		for _, hx_sort_item_14 := range hx_sort_src_13 {
			hx_sort_out_15 = append(hx_sort_out_15, hx_sort_item_14)
		}
		return hx_sort_out_15
	}(hxrt.StringSplitStringPtr(s, hxrt.StringFromLiteral("b")))))))
	hxrt.Println(v_5)
	var v_6 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("indexOf="), hxrt.StringIndexOfStringPtr(s, hxrt.StringFromLiteral("b"), 0, false)), hxrt.StringFromLiteral(",")), hxrt.StringIndexOfStringPtr(s, hxrt.StringCharAtStringPtr(s, 1), 0, false)), hxrt.StringFromLiteral(",")), hxrt.StringIndexOfStringPtr(s, hxrt.StringFromLiteral("�"), 0, false)), hxrt.StringFromLiteral(" lastIndexOf=")), hxrt.StringLastIndexOfStringPtr(s, hxrt.StringCharAtStringPtr(s, 1), 0, false)))
	hxrt.Println(v_6)
	var v_7 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("upper="), hex(hxrt.StringToUpperCaseStringPtr(s))), hxrt.StringFromLiteral(" lower=")), hex(hxrt.StringToLowerCaseStringPtr(haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("41ff42")).__hx_this.toString()))))
	hxrt.Println(v_7)
	cut := haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("c3a9e282e282ac")).__hx_this.toString()
	var v_8 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("cut.length="), hxrt.StringLengthStringPtr(cut)), hxrt.StringFromLiteral(" chars=")), hexAll(func() *hxrt.Array {
		_g := hxrt.NewArray()
		_g1 := 0
		_g2 := hxrt.StringLengthStringPtr(cut)
		for _g1 < _g2 {
			hx_post_16 := _g1
			_g1 = int(int32((_g1 + 1)))
			index := hx_post_16
			_g.Push(hxrt.StringCharAtStringPtr(cut, index))
		}
		return _g
	}())))
	hxrt.Println(v_8)
	var v_9 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("cut.split="), hexAll(hxrt.ArrayFromValues(func(hx_sort_src_18 []*string) []any {
		hx_sort_out_20 := make([]any, 0, len(hx_sort_src_18))
		for _, hx_sort_item_19 := range hx_sort_src_18 {
			hx_sort_out_20 = append(hx_sort_out_20, hx_sort_item_19)
		}
		return hx_sort_out_20
	}(hxrt.StringSplitStringPtr(cut, hxrt.StringFromLiteral("")))))), hxrt.StringFromLiteral(" codes=")), hxrt.StringJoinAny(func() *hxrt.Array {
		_g_1 := hxrt.NewArray()
		_g1_1 := 0
		_g2_1 := hxrt.StringLengthStringPtr(cut)
		for _g1_1 < _g2_1 {
			hx_post_21 := _g1_1
			_g1_1 = int(int32((_g1_1 + 1)))
			index_1 := hx_post_21
			_g_1.Push(hxrt.StringCharCodeAtAnyStringPtr(cut, index_1))
		}
		return _g_1
	}().Values(), hxrt.StringFromLiteral(","))))
	hxrt.Println(v_9)
	var v_10 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("cut.upper="), hex(hxrt.StringToUpperCaseStringPtr(cut))))
	hxrt.Println(v_10)
	var v_11 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("cut.split.byte="), hexAll(hxrt.ArrayFromValues(func(hx_sort_src_23 []*string) []any {
		hx_sort_out_25 := make([]any, 0, len(hx_sort_src_23))
		for _, hx_sort_item_24 := range hx_sort_src_23 {
			hx_sort_out_25 = append(hx_sort_out_25, hx_sort_item_24)
		}
		return hx_sort_out_25
	}(hxrt.StringSplitStringPtr(cut, haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("82")).__hx_this.toString()))))), hxrt.StringFromLiteral(" indexOf=")), hxrt.StringIndexOfStringPtr(cut, haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("82")).__hx_this.toString(), 0, false)))
	hxrt.Println(v_11)
	var v_12 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("trim="), hex(StringTools_trim(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral(" "), s), hxrt.StringFromLiteral(" "))))), hxrt.StringFromLiteral(" replace=")), hex(StringTools_replace(s, hxrt.StringFromLiteral("b"), hxrt.StringFromLiteral("c")))))
	hxrt.Println(v_12)
	var v_13 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("urlDecode="), hex(StringTools_urlDecode(hxrt.StringConcatStringPtr(s, hxrt.StringFromLiteral("%41"))))), hxrt.StringFromLiteral(" fastCodeAt=")), func() int {
		var c any = hxrt.StringCharCodeAtAnyStringPtr(s, 1)
		var hx_if_26 int
		if c == nil {
			hx_if_26 = -1
		} else {
			hx_if_26 = c.(int)
		}
		return hx_if_26
	}()))
	hxrt.Println(v_13)
	unicode := s
	var v_14 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("unicode.charAt="), hex(_UnicodeString__UnicodeString_Impl__charAt(unicode, 1))), hxrt.StringFromLiteral(" substr=")), hex(_UnicodeString__UnicodeString_Impl__substr(unicode, 1, 1))))
	hxrt.Println(v_14)
	var v_15 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("unicode.indexOf="), _UnicodeString__UnicodeString_Impl__indexOf(unicode, hxrt.StringCharAtStringPtr(s, 1), nil)), hxrt.StringFromLiteral(",")), _UnicodeString__UnicodeString_Impl__indexOf(unicode, hxrt.StringFromLiteral("�"), nil)), hxrt.StringFromLiteral(" lastIndexOf=")), _UnicodeString__UnicodeString_Impl__lastIndexOf(unicode, hxrt.StringFromLiteral("�"), nil)))
	hxrt.Println(v_15)
	fe := haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("fe")).__hx_this.toString()
	ff := haxe__io__Bytes_ofHex(hxrt.StringFromLiteral("ff")).__hx_this.toString()
	var v_16 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("unicode.order="), hxrt.StdString(_UnicodeString__UnicodeString_Impl__lessThan(fe, ff))), hxrt.StringFromLiteral(",")), hxrt.StdString(_UnicodeString__UnicodeString_Impl__greaterThan(ff, fe))), hxrt.StringFromLiteral(",")), hxrt.StdString(_UnicodeString__UnicodeString_Impl__lessThanOrEqual(fe, ff))), hxrt.StringFromLiteral(",")), hxrt.StdString(hxrt.StringEqualStringPtr(fe, ff))))
	hxrt.Println(v_16)
}

func hx_recover_class_haxe__Exception(value any) *haxe__Exception {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *haxe__Exception:
		return source
	case *haxe__ValueException:
		return source.haxe__Exception
	default:
		return value.(*haxe__Exception)
	}
}

func hx_recover_class_haxe__ValueException(value any) *haxe__ValueException {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *haxe__ValueException:
		return source
	default:
		return value.(*haxe__ValueException)
	}
}

func hx_is_nominal_haxe__Exception(value any) bool {
	value = hxrt.ObjectSource(value)
	switch source := value.(type) {
	case *haxe__Exception:
		return (source != nil)
	case *haxe__ValueException:
		return (source != nil)
	default:
		return false
	}
}

func hx_is_nominal_haxe__ValueException(value any) bool {
	value = hxrt.ObjectSource(value)
	switch source := value.(type) {
	case *haxe__ValueException:
		return (source != nil)
	default:
		return false
	}
}
