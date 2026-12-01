package main

import (
	"fmt"
	"snapshot/hxrt"
	"strconv"
)

func bind(text *string) any {
	var hx_if_1 any
	if hxrt.StringEqualStringPtr(text, nil) {
		hx_if_1 = nil
	} else {
		hx_if_1 = *hxrt.StdString(text)
	}
	return hx_if_1
}

var calls int = 0

func describe(value any) *string {
	return hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T(%v)")), []any{value, value}...))
}

func main() {
	var hx_if_2 *string
	if Sys_args().Len() > 99 {
		hx_if_2 = hxrt.StringFromLiteral("unused")
	} else {
		hx_if_2 = nil
	}
	absent := hx_if_2
	var v any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("nil="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T(%v)")), []any{nil, nil}...))))
	hxrt.Println(v)
	var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("bound-null="), describe(bind(absent))))
	hxrt.Println(v_1)
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("bound-text="), describe(bind(hxrt.StringFromLiteral("open")))))
	hxrt.Println(v_2)
	var v_3 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("null-string="), describe(*hxrt.StdString(absent))))
	hxrt.Println(v_3)
	var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("string="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T(%q)")), []any{"title", "title"}...))))
	hxrt.Println(v_4)
	widest := func(hx_value_3 any) int64 {
		if hx_value_3 == nil {
			var hx_zero_4 int64
			return hx_zero_4
		}
		return hx_value_3.(int64)
	}(go__result_fromValueError(strconv.ParseInt(*hxrt.StdString(hxrt.StringFromLiteral("9223372036854775807")), 10, 64)).unwrap())
	beyondFloat := func(hx_value_5 any) int64 {
		if hx_value_5 == nil {
			var hx_zero_6 int64
			return hx_zero_6
		}
		return hx_value_5.(int64)
	}(go__result_fromValueError(strconv.ParseInt(*hxrt.StdString(hxrt.StringFromLiteral("-9007199254740993")), 10, 64)).unwrap())
	var v_5 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("int64="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T(%d) %T(%d)")), []any{widest, widest, beyondFloat, beyondFloat}...))))
	hxrt.Println(v_5)
	var v_6 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("scalars="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T %T %T")), []any{7, 2.5, true}...))))
	hxrt.Println(v_6)
	count := func(hx_native_pointer_value_7 int) *int {
		return &hx_native_pointer_value_7
	}(0)
	word := func(hx_native_pointer_value_8 string) *string {
		return &hx_native_pointer_value_8
	}(*hxrt.StdString(hxrt.StringFromLiteral("")))
	flag := func(hx_native_pointer_value_9 bool) *bool {
		return &hx_native_pointer_value_9
	}(false)
	fmt.Sscan(*hxrt.StdString(hxrt.StringFromLiteral("42 answer true")), []any{count, word, flag}...)
	var v_7 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("pointer-types="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T %T %T")), []any{count, word, flag}...))))
	hxrt.Println(v_7)
	var v_8 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("pointer-writes="), *count), hxrt.StringFromLiteral(" ")), hxrt.StringFromLiteral(*word)), hxrt.StringFromLiteral(" ")), hxrt.StdString(*flag)))
	hxrt.Println(v_8)
	var v_9 any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("order="), hxrt.StdString(fmt.Sprint([]any{next(), "-", next()}...))), hxrt.StringFromLiteral(" calls=")), calls))
	hxrt.Println(v_9)
	var v_10 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("empty=["), hxrt.StdString(fmt.Sprint([]any{}...))), hxrt.StringFromLiteral("]")))
	hxrt.Println(v_10)
	values := hxrt.NewArray(nil, "spread", 3)
	var v_11 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("spread="), hxrt.StdString(fmt.Sprintf(*hxrt.StdString(hxrt.StringFromLiteral("%T %T %T")), func() []any {
		var this1 *hxrt.Array
		this1 = values
		return this1.ValuesCopy()
	}()...))))
	hxrt.Println(v_11)
}

func next() int {
	calls = int(int32((calls + 1)))
	return calls
}

func go__result_fromValueError(value any, err error) *go___Result {
	if err != nil {
		return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral(err.Error())))
	}
	return New_go___Result(value, nil)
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
