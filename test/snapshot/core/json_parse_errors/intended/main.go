package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	text := hxrt.StringFromLiteral("{\"\"\"a\": 1}")
	hxrt.TryCatch(func() {
		var value any = hxrt.JsonParse(text)
		var v any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value)))
		hxrt.Println(v)
	}, func(hx_caught_1 any) {
		hx_exception_2 := haxe__Exception_caught(hx_caught_1)
		hx_payload_3 := haxe__Exception_catchValue(hx_caught_1)
		_ = hx_exception_2
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_3) {
			var error_local *string = func(hx_value_4 any) *string {
				if hx_value_4 == nil {
					var hx_zero_5 *string
					return hx_zero_5
				}
				return hx_value_4.(*string)
			}(hx_payload_3)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text, hxrt.StringFromLiteral(" => ")), error_local)))
		} else {
			hxrt.Throw(hx_caught_1)
		}
	})
	text_1 := hxrt.StringFromLiteral("[1,")
	hxrt.TryCatch(func() {
		var value_1 any = hxrt.JsonParse(text_1)
		var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_1, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_1)))
		hxrt.Println(v_1)
	}, func(hx_caught_6 any) {
		hx_exception_7 := haxe__Exception_caught(hx_caught_6)
		hx_payload_8 := haxe__Exception_catchValue(hx_caught_6)
		_ = hx_exception_7
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_8) {
			var error_local_1 *string = func(hx_value_9 any) *string {
				if hx_value_9 == nil {
					var hx_zero_10 *string
					return hx_zero_10
				}
				return hx_value_9.(*string)
			}(hx_payload_8)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_1, hxrt.StringFromLiteral(" => ")), error_local_1)))
		} else {
			hxrt.Throw(hx_caught_6)
		}
	})
	text_2 := hxrt.StringFromLiteral("1 2")
	hxrt.TryCatch(func() {
		var value_2 any = hxrt.JsonParse(text_2)
		var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_2, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_2)))
		hxrt.Println(v_2)
	}, func(hx_caught_11 any) {
		hx_exception_12 := haxe__Exception_caught(hx_caught_11)
		hx_payload_13 := haxe__Exception_catchValue(hx_caught_11)
		_ = hx_exception_12
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_13) {
			var error_local_2 *string = func(hx_value_14 any) *string {
				if hx_value_14 == nil {
					var hx_zero_15 *string
					return hx_zero_15
				}
				return hx_value_14.(*string)
			}(hx_payload_13)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_2, hxrt.StringFromLiteral(" => ")), error_local_2)))
		} else {
			hxrt.Throw(hx_caught_11)
		}
	})
	text_3 := hxrt.StringFromLiteral("")
	hxrt.TryCatch(func() {
		var value_3 any = hxrt.JsonParse(text_3)
		var v_3 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_3, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_3)))
		hxrt.Println(v_3)
	}, func(hx_caught_16 any) {
		hx_exception_17 := haxe__Exception_caught(hx_caught_16)
		hx_payload_18 := haxe__Exception_catchValue(hx_caught_16)
		_ = hx_exception_17
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_18) {
			var error_local_3 *string = func(hx_value_19 any) *string {
				if hx_value_19 == nil {
					var hx_zero_20 *string
					return hx_zero_20
				}
				return hx_value_19.(*string)
			}(hx_payload_18)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_3, hxrt.StringFromLiteral(" => ")), error_local_3)))
		} else {
			hxrt.Throw(hx_caught_16)
		}
	})
	text_4 := hxrt.StringFromLiteral("01")
	hxrt.TryCatch(func() {
		var value_4 any = hxrt.JsonParse(text_4)
		var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_4, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_4)))
		hxrt.Println(v_4)
	}, func(hx_caught_21 any) {
		hx_exception_22 := haxe__Exception_caught(hx_caught_21)
		hx_payload_23 := haxe__Exception_catchValue(hx_caught_21)
		_ = hx_exception_22
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_23) {
			var error_local_4 *string = func(hx_value_24 any) *string {
				if hx_value_24 == nil {
					var hx_zero_25 *string
					return hx_zero_25
				}
				return hx_value_24.(*string)
			}(hx_payload_23)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_4, hxrt.StringFromLiteral(" => ")), error_local_4)))
		} else {
			hxrt.Throw(hx_caught_21)
		}
	})
	text_5 := hxrt.StringFromLiteral("\"abc")
	hxrt.TryCatch(func() {
		var value_5 any = hxrt.JsonParse(text_5)
		var v_5 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_5, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_5)))
		hxrt.Println(v_5)
	}, func(hx_caught_26 any) {
		hx_exception_27 := haxe__Exception_caught(hx_caught_26)
		hx_payload_28 := haxe__Exception_catchValue(hx_caught_26)
		_ = hx_exception_27
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_28) {
			var error_local_5 *string = func(hx_value_29 any) *string {
				if hx_value_29 == nil {
					var hx_zero_30 *string
					return hx_zero_30
				}
				return hx_value_29.(*string)
			}(hx_payload_28)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_5, hxrt.StringFromLiteral(" => ")), error_local_5)))
		} else {
			hxrt.Throw(hx_caught_26)
		}
	})
	text_6 := hxrt.StringFromLiteral("\"a\\x\"")
	hxrt.TryCatch(func() {
		var value_6 any = hxrt.JsonParse(text_6)
		var v_6 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_6, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_6)))
		hxrt.Println(v_6)
	}, func(hx_caught_31 any) {
		hx_exception_32 := haxe__Exception_caught(hx_caught_31)
		hx_payload_33 := haxe__Exception_catchValue(hx_caught_31)
		_ = hx_exception_32
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_33) {
			var error_local_6 *string = func(hx_value_34 any) *string {
				if hx_value_34 == nil {
					var hx_zero_35 *string
					return hx_zero_35
				}
				return hx_value_34.(*string)
			}(hx_payload_33)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_6, hxrt.StringFromLiteral(" => ")), error_local_6)))
		} else {
			hxrt.Throw(hx_caught_31)
		}
	})
	text_7 := hxrt.StringFromLiteral("[\"é\", x]")
	hxrt.TryCatch(func() {
		var value_7 any = hxrt.JsonParse(text_7)
		var v_7 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_7, hxrt.StringFromLiteral(" => ")), hxrt.StdString(value_7)))
		hxrt.Println(v_7)
	}, func(hx_caught_36 any) {
		hx_exception_37 := haxe__Exception_caught(hx_caught_36)
		hx_payload_38 := haxe__Exception_catchValue(hx_caught_36)
		_ = hx_exception_37
		if func(hx_value any) bool {
			switch hx_value.(type) {
			case *string:
				return true
			default:
				return false
			}
		}(hx_payload_38) {
			var error_local_7 *string = func(hx_value_39 any) *string {
				if hx_value_39 == nil {
					var hx_zero_40 *string
					return hx_zero_40
				}
				return hx_value_39.(*string)
			}(hx_payload_38)
			hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(text_7, hxrt.StringFromLiteral(" => ")), error_local_7)))
		} else {
			hxrt.Throw(hx_caught_36)
		}
	})
	hxrt.TryCatch(func() {
		hxrt.JsonParse(hxrt.StringFromLiteral("{\"\"\"a\": 1}"))
	}, func(hx_caught_41 any) {
		hx_exception_42 := haxe__Exception_caught(hx_caught_41)
		hx_payload_43 := haxe__Exception_catchValue(hx_caught_41)
		_ = hx_exception_42
		var error_local_8 any = hx_payload_43
		var v_8 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("Dynamic: "), hxrt.StdString(error_local_8)))
		hxrt.Println(v_8)
	})
	hxrt.TryCatch(func() {
		hxrt.JsonParse(hxrt.StringFromLiteral("{\"a\":1,}"))
	}, func(hx_caught_44 any) {
		hx_exception_45 := haxe__Exception_caught(hx_caught_44)
		hx_payload_46 := haxe__Exception_catchValue(hx_caught_44)
		_ = hx_payload_46
		var error_local_9 *haxe__Exception = hx_recover_class_haxe__Exception(hx_exception_45)
		var v_9 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("haxe.Exception: "), error_local_9.__hx_this.get_message()))
		hxrt.Println(v_9)
	})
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
