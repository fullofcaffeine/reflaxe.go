package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"snapshot/hxrt"
)

var DOCUMENT *string = hxrt.StringFromLiteral("{\"name\":\"beads\",\"empty\":\"\",\"count\":3,\"ratio\":0.5,\"large\":1e21,\"flag\":true,\"none\":null,\"list\":[1,\"a\"],\"nested\":{\"prefix\":\"bd\",\"depth\":{\"level\":2}}}")

func Main_bytes(text *string) []byte {
	return bytes.NewBufferString(*hxrt.StdString(text)).Bytes()
}

func dotted(data []byte, key *string) *string {
	root := func(hx_native_pointer_value_1 map[string]any) *map[string]any {
		return &hx_native_pointer_value_1
	}(map[string]any{})
	if hxrt.ImportNativeError(json.Unmarshal(data, root)) != nil {
		return hxrt.StringFromLiteral("")
	}
	node := *root
	parts := hxrt.ArrayFromValues(func(hx_sort_src_2 []*string) []any {
		hx_sort_out_4 := make([]any, 0, len(hx_sort_src_2))
		for _, hx_sort_item_3 := range hx_sort_src_2 {
			hx_sort_out_4 = append(hx_sort_out_4, hx_sort_item_3)
		}
		return hx_sort_out_4
	}(hxrt.StringSplitStringPtr(key, hxrt.StringFromLiteral("."))))
	last := func() *string {
		return func(hx_value_6 any) *string {
			if hx_value_6 == nil {
				var hx_zero_7 *string
				return hx_zero_7
			}
			return hx_value_6.(*string)
		}(parts.Pop())
	}()
	_g := 0
	for _g < parts.Len() {
		part := func(hx_value_8 any) *string {
			if hx_value_8 == nil {
				var hx_zero_9 *string
				return hx_zero_9
			}
			return hx_value_8.(*string)
		}(parts.Get(_g))
		_g = int(int32((_g + 1)))
		if !func(hx_native_map_10 map[string]any, hx_native_key_11 string) bool {
			_, hx_native_found_12 := hx_native_map_10[hx_native_key_11]
			return hx_native_found_12
		}(node, *hxrt.StdString(part)) {
			return hxrt.StringFromLiteral("")
		}
		nested := func(hx_native_any_13 any) map[string]any {
			hx_native_map_14, _ := hx_native_any_13.(map[string]any)
			return hx_native_map_14
		}(node[*hxrt.StdString(part)])
		if nested == nil {
			return hxrt.StringFromLiteral("")
		}
		node = nested
	}
	if !func(hx_native_map_15 map[string]any, hx_native_key_16 string) bool {
		_, hx_native_found_17 := hx_native_map_15[hx_native_key_16]
		return hx_native_found_17
	}(node, *hxrt.StdString(last)) {
		return hxrt.StringFromLiteral("")
	}
	var found any = node[*hxrt.StdString(last)]
	text := func(hx_native_any_18 any) *string {
		hx_native_string_19, hx_native_ok_20 := hx_native_any_18.(string)
		if !hx_native_ok_20 {
			return nil
		}
		return &hx_native_string_19
	}(found)
	var hx_if_21 *string
	if !hxrt.StringEqualStringPtr(text, nil) {
		hx_if_21 = text
	} else {
		hx_if_21 = hxrt.StdString(fmt.Sprint(found))
	}
	return hx_if_21
}

func keyFrom(label *string, key *string) *string {
	hx_arr_22 := log
	hx_arr_22.Push(label)
	return key
}

var log *hxrt.Array = hxrt.NewArray()

func main() {
	defer hxrt.ReportUncaughtException()
	data := Main_bytes(DOCUMENT)
	key := hxrt.StringFromLiteral("name")
	var v any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key, hxrt.StringFromLiteral("=")), value(data, key)))
	hxrt.Println(v)
	key_1 := hxrt.StringFromLiteral("empty")
	var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_1, hxrt.StringFromLiteral("=")), value(data, key_1)))
	hxrt.Println(v_1)
	key_2 := hxrt.StringFromLiteral("count")
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_2, hxrt.StringFromLiteral("=")), value(data, key_2)))
	hxrt.Println(v_2)
	key_3 := hxrt.StringFromLiteral("ratio")
	var v_3 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_3, hxrt.StringFromLiteral("=")), value(data, key_3)))
	hxrt.Println(v_3)
	key_4 := hxrt.StringFromLiteral("large")
	var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_4, hxrt.StringFromLiteral("=")), value(data, key_4)))
	hxrt.Println(v_4)
	key_5 := hxrt.StringFromLiteral("flag")
	var v_5 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_5, hxrt.StringFromLiteral("=")), value(data, key_5)))
	hxrt.Println(v_5)
	key_6 := hxrt.StringFromLiteral("none")
	var v_6 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_6, hxrt.StringFromLiteral("=")), value(data, key_6)))
	hxrt.Println(v_6)
	key_7 := hxrt.StringFromLiteral("list")
	var v_7 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_7, hxrt.StringFromLiteral("=")), value(data, key_7)))
	hxrt.Println(v_7)
	key_8 := hxrt.StringFromLiteral("nested")
	var v_8 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_8, hxrt.StringFromLiteral("=")), value(data, key_8)))
	hxrt.Println(v_8)
	key_9 := hxrt.StringFromLiteral("missing")
	var v_9 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_9, hxrt.StringFromLiteral("=")), value(data, key_9)))
	hxrt.Println(v_9)
	var v_10 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("invalid="), value(Main_bytes(hxrt.StringFromLiteral("{")), hxrt.StringFromLiteral("name"))))
	hxrt.Println(v_10)
	var v_11 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("array="), value(Main_bytes(hxrt.StringFromLiteral("[1]")), hxrt.StringFromLiteral("name"))))
	hxrt.Println(v_11)
	var v_12 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("null-document="), value(Main_bytes(hxrt.StringFromLiteral("null")), hxrt.StringFromLiteral("name"))))
	hxrt.Println(v_12)
	key_10 := hxrt.StringFromLiteral("nested.prefix")
	var v_13 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_10, hxrt.StringFromLiteral("=")), dotted(data, key_10)))
	hxrt.Println(v_13)
	key_11 := hxrt.StringFromLiteral("nested.depth.level")
	var v_14 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_11, hxrt.StringFromLiteral("=")), dotted(data, key_11)))
	hxrt.Println(v_14)
	key_12 := hxrt.StringFromLiteral("nested.depth")
	var v_15 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_12, hxrt.StringFromLiteral("=")), dotted(data, key_12)))
	hxrt.Println(v_15)
	key_13 := hxrt.StringFromLiteral("nested.missing")
	var v_16 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_13, hxrt.StringFromLiteral("=")), dotted(data, key_13)))
	hxrt.Println(v_16)
	key_14 := hxrt.StringFromLiteral("name.prefix")
	var v_17 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_14, hxrt.StringFromLiteral("=")), dotted(data, key_14)))
	hxrt.Println(v_17)
	key_15 := hxrt.StringFromLiteral("missing.prefix")
	var v_18 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_15, hxrt.StringFromLiteral("=")), dotted(data, key_15)))
	hxrt.Println(v_18)
	key_16 := hxrt.StringFromLiteral("nested.prefix.more")
	var v_19 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(key_16, hxrt.StringFromLiteral("=")), dotted(data, key_16)))
	hxrt.Println(v_19)
	root := func(hx_native_pointer_value_23 map[string]any) *map[string]any {
		return &hx_native_pointer_value_23
	}(nil)
	var v_20 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("decoded="), hxrt.StdString((hxrt.ImportNativeError(json.Unmarshal(data, root)) == nil))))
	hxrt.Println(v_20)
	map_ := *root
	var none any = map_["none"]
	var absent any = map_["missing"]
	var v_21 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("stored-nil="), hxrt.StdString((((func(hx_native_map_24 map[string]any, hx_native_key_25 string) bool {
		_, hx_native_found_26 := hx_native_map_24[hx_native_key_25]
		return hx_native_found_26
	}(map_, "none") && hxrt.AnyEqualsNull(none)) && hxrt.StringEqualStringPtr(func(hx_native_any_27 any) *string {
		hx_native_string_28, hx_native_ok_29 := hx_native_any_27.(string)
		if !hx_native_ok_29 {
			return nil
		}
		return &hx_native_string_28
	}(none), nil)) && (func(hx_native_any_30 any) map[string]any {
		hx_native_map_31, _ := hx_native_any_30.(map[string]any)
		return hx_native_map_31
	}(none) == nil)))))
	hxrt.Println(v_21)
	var v_22 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("absent="), hxrt.StdString(((!func(hx_native_map_32 map[string]any, hx_native_key_33 string) bool {
		_, hx_native_found_34 := hx_native_map_32[hx_native_key_33]
		return hx_native_found_34
	}(map_, "missing") && hxrt.AnyEqualsNull(absent)) && hxrt.StringEqualStringPtr(hxrt.StdString(fmt.Sprint(absent)), hxrt.StringFromLiteral("<nil>"))))))
	hxrt.Println(v_22)
	var v_23 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("narrow="), hxrt.StdString(((hxrt.StringEqualStringPtr(func(hx_native_any_35 any) *string {
		hx_native_string_36, hx_native_ok_37 := hx_native_any_35.(string)
		if !hx_native_ok_37 {
			return nil
		}
		return &hx_native_string_36
	}(map_["count"]), nil) && (func(hx_native_any_38 any) map[string]any {
		hx_native_map_39, _ := hx_native_any_38.(map[string]any)
		return hx_native_map_39
	}(map_["name"]) == nil)) && hxrt.StringEqualStringPtr(func(hx_native_any_40 any) *string {
		hx_native_string_41, hx_native_ok_42 := hx_native_any_40.(string)
		if !hx_native_ok_42 {
			return nil
		}
		return &hx_native_string_41
	}(map_["empty"]), hxrt.StringFromLiteral(""))))))
	hxrt.Println(v_23)
	var _e any = map_["name"]
	readName := hxrt.NewFunction(func() *string {
		return func(hx_native_any_43 any) *string {
			hx_native_string_44, hx_native_ok_45 := hx_native_any_43.(string)
			if !hx_native_ok_45 {
				return nil
			}
			return &hx_native_string_44
		}(_e)
	})
	var v_24 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("method-value="), func() *string {
		var hx_callable_46 *hxrt.Function[func() *string] = readName
		return hxrt.FunctionCall(hx_callable_46)()
	}()))
	hxrt.Println(v_24)
	nested := func(hx_native_any_47 any) map[string]any {
		hx_native_map_48, _ := hx_native_any_47.(map[string]any)
		return hx_native_map_48
	}(map_["nested"])
	nested["added"] = true
	var v_25 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("identity="), hxrt.StdString(func(hx_native_map_51 map[string]any, hx_native_key_52 string) bool {
		_, hx_native_found_53 := hx_native_map_51[hx_native_key_52]
		return hx_native_found_53
	}(func(hx_native_any_49 any) map[string]any {
		hx_native_map_50, _ := hx_native_any_49.(map[string]any)
		return hx_native_map_50
	}(map_["nested"]), "added"))))
	hxrt.Println(v_25)
	existing := map[string]any{}
	existing["kept"] = 1
	target := func(hx_native_pointer_value_54 map[string]any) *map[string]any {
		return &hx_native_pointer_value_54
	}(existing)
	merged := (hxrt.ImportNativeError(json.Unmarshal(Main_bytes(hxrt.StringFromLiteral("{\"added\":2}")), target)) == nil)
	var v_26 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("reuse="), hxrt.StdString((((merged && func(hx_native_map_55 map[string]any, hx_native_key_56 string) bool {
		_, hx_native_found_57 := hx_native_map_55[hx_native_key_56]
		return hx_native_found_57
	}(existing, "kept")) && func(hx_native_map_58 map[string]any, hx_native_key_59 string) bool {
		_, hx_native_found_60 := hx_native_map_58[hx_native_key_59]
		return hx_native_found_60
	}(existing, "added")) && func(hx_native_map_61 map[string]any, hx_native_key_62 string) bool {
		_, hx_native_found_63 := hx_native_map_61[hx_native_key_62]
		return hx_native_found_63
	}(*target, "kept")))))
	hxrt.Println(v_26)
	empty := func(hx_native_pointer_value_64 map[string]any) *map[string]any {
		return &hx_native_pointer_value_64
	}(map[string]any{})
	cleared := (hxrt.ImportNativeError(json.Unmarshal(Main_bytes(hxrt.StringFromLiteral("null")), empty)) == nil)
	var v_27 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("nil-map="), hxrt.StdString((((cleared && (*empty == nil)) && !func(hx_native_map_65 map[string]any, hx_native_key_66 string) bool {
		_, hx_native_found_67 := hx_native_map_65[hx_native_key_66]
		return hx_native_found_67
	}(*empty, "name")) && hxrt.AnyEqualsNull((*empty)["name"])))))
	hxrt.Println(v_27)
	present := func(hx_native_map_68 map[string]any, hx_native_key_69 string) bool {
		_, hx_native_found_70 := hx_native_map_68[hx_native_key_69]
		return hx_native_found_70
	}(mapFrom(hxrt.StringFromLiteral("exists-map"), map_), *hxrt.StdString(keyFrom(hxrt.StringFromLiteral("exists-key"), hxrt.StringFromLiteral("name"))))
	count := hxrt.StdString(fmt.Sprint(mapFrom(hxrt.StringFromLiteral("get-map"), map_)[*hxrt.StdString(keyFrom(hxrt.StringFromLiteral("get-key"), hxrt.StringFromLiteral("count")))]))
	blockPresent := func() bool {
		hx_native_map_72 := mapFrom(hxrt.StringFromLiteral("block-exists-map"), map_)
		hx_arr_71 := log
		hx_arr_71.Push(hxrt.StringFromLiteral("block-exists-key"))
		return func(hx_native_map_73 map[string]any, hx_native_key_74 string) bool {
			_, hx_native_found_75 := hx_native_map_73[hx_native_key_74]
			return hx_native_found_75
		}(hx_native_map_72, "flag")
	}()
	blockFlag := hxrt.StdString(fmt.Sprint(func() any {
		hx_native_map_77 := mapFrom(hxrt.StringFromLiteral("block-get-map"), map_)
		hx_arr_76 := log
		hx_arr_76.Push(hxrt.StringFromLiteral("block-get-key"))
		return hx_native_map_77["flag"]
	}()))
	_ = map_[*hxrt.StdString(keyFrom(hxrt.StringFromLiteral("statement-get-key"), hxrt.StringFromLiteral("name")))]
	func(hx_native_map_78 map[string]any, hx_native_key_79 string) bool {
		_, hx_native_found_80 := hx_native_map_78[hx_native_key_79]
		return hx_native_found_80
	}(map_, *hxrt.StdString(keyFrom(hxrt.StringFromLiteral("statement-exists-key"), hxrt.StringFromLiteral("name"))))
	var v_28 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("order="), hxrt.StdString((((present && hxrt.StringEqualStringPtr(count, hxrt.StringFromLiteral("3"))) && blockPresent) && hxrt.StringEqualStringPtr(blockFlag, hxrt.StringFromLiteral("true"))))), hxrt.StringFromLiteral(" ")), hxrt.StringJoinAny(log.Values(), hxrt.StringFromLiteral(","))))
	hxrt.Println(v_28)
}

func mapFrom(label *string, map_ map[string]any) map[string]any {
	hx_arr_81 := log
	hx_arr_81.Push(label)
	return map_
}

func value(data []byte, key *string) *string {
	root := func(hx_native_pointer_value_82 map[string]any) *map[string]any {
		return &hx_native_pointer_value_82
	}(nil)
	if hxrt.ImportNativeError(json.Unmarshal(data, root)) != nil {
		return hxrt.StringFromLiteral("")
	}
	map_ := *root
	if !func(hx_native_map_83 map[string]any, hx_native_key_84 string) bool {
		_, hx_native_found_85 := hx_native_map_83[hx_native_key_84]
		return hx_native_found_85
	}(map_, *hxrt.StdString(key)) {
		return hxrt.StringFromLiteral("")
	}
	var found any = map_[*hxrt.StdString(key)]
	text := func(hx_native_any_86 any) *string {
		hx_native_string_87, hx_native_ok_88 := hx_native_any_86.(string)
		if !hx_native_ok_88 {
			return nil
		}
		return &hx_native_string_87
	}(found)
	if !hxrt.StringEqualStringPtr(text, nil) {
		return text
	}
	return hxrt.StdString(fmt.Sprint(found))
}
