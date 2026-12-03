package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	utf8 := New_haxe__Utf8(0)
	utf8.__b = hxrt.StringConcatStringPtr(utf8.__b, haxe__Utf8_codePointToString(97))
	utf8.__b = hxrt.StringConcatStringPtr(utf8.__b, haxe__Utf8_codePointToString(128512))
	utf8.__b = hxrt.StringConcatStringPtr(utf8.__b, haxe__Utf8_codePointToString(233))
	value := utf8.__b
	sized := New_haxe__Utf8(4)
	sized.__b = hxrt.StringConcatStringPtr(sized.__b, haxe__Utf8_codePointToString(122))
	hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("string="), value)))
	var v any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("sized="), sized.__b))
	hxrt.Println(v)
	var v_1 any = any(hxrt.StringConcatAny(hxrt.StringFromLiteral("length="), haxe__io__Bytes_ofString(value, nil).length))
	hxrt.Println(v_1)
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("sub="), func() *string {
		unicode := value
		return _UnicodeString__UnicodeString_Impl__substr(unicode, 1, 2)
	}()))
	hxrt.Println(v_2)
	var v_3 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("encode="), haxe__Utf8_encode(hxrt.StringFromLiteral("é"))))
	hxrt.Println(v_3)
	var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("decode="), haxe__Utf8_decode(haxe__Utf8_encode(hxrt.StringFromLiteral("é")))))
	hxrt.Println(v_4)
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
