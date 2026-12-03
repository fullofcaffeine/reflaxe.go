package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	nested()
}

func nested() {
	stack := haxe___CallStack__CallStack_Impl__callStack()
	var v any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("call.nonEmpty="), hxrt.StdString((stack.Len() > 0))))
	hxrt.Println(v)
	rendered := haxe___CallStack__CallStack_Impl__toString(stack)
	var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("call.renderedNonEmpty="), hxrt.StdString(!hxrt.StringEqualStringPtr(rendered, hxrt.StringFromLiteral("")))))
	hxrt.Println(v_1)
	var native any = haxe__NativeStackTrace_callStack()
	nativeHaxe := haxe__NativeStackTrace_toHaxe(native, 0)
	skipped := haxe__NativeStackTrace_toHaxe(native, 1)
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("native.nonEmpty="), hxrt.StdString((nativeHaxe.Len() > 0))))
	hxrt.Println(v_2)
	var v_3 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("native.skipOk="), hxrt.StdString((skipped.Len() <= nativeHaxe.Len()))))
	hxrt.Println(v_3)
	var v_4 any = any(hxrt.StringConcatAny(hxrt.StringFromLiteral("native.bogus.len="), haxe__NativeStackTrace_toHaxe(hxrt.StringFromLiteral("not a stack"), 0).Len()))
	hxrt.Println(v_4)
}

func hx_recover_class_haxe__Exception(value any) *haxe__Exception {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *haxe__ValueException:
		return source.haxe__Exception
	case *haxe__Exception:
		return source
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
	case *haxe__ValueException:
		return (source != nil)
	case *haxe__Exception:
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
