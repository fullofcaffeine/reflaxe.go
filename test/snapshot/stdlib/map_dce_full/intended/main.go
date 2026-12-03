package main

import "snapshot/hxrt"

func main() {
	defer hxrt.ReportUncaughtException()
	scores := New_haxe__ds__StringMap()
	scores.__hx_this.set(hxrt.StringFromLiteral("ada"), 3)
	var v any = any(func(hx_value_1 any) any {
		if hx_value_1 == nil {
			return nil
		}
		return hx_value_1.(int)
	}(scores.__hx_this.get(hxrt.StringFromLiteral("ada"))))
	hxrt.Println(v)
	var v_1 any = any(func(hx_value_2 any) bool {
		if hx_value_2 == nil {
			var hx_zero_3 bool
			return hx_zero_3
		}
		return hx_value_2.(bool)
	}(scores.__hx_this.exists(hxrt.StringFromLiteral("bob"))))
	hxrt.Println(v_1)
	_g := scores.__hx_this.keyValueIterator()
	for func() bool {
		var hx_callable_4 *hxrt.Function[func() bool] = hx_recover_callable_cf6928b1(hxrt.AnonymousGet(_g, "hasNext"))
		return hxrt.FunctionCall(hx_callable_4)()
	}() {
		_g_1 := func() hxrt.Anonymous {
			var hx_callable_5 *hxrt.Function[func() hxrt.Anonymous] = hx_recover_callable_7838dc94(hxrt.AnonymousGet(_g, "next"))
			return hxrt.FunctionCall(hx_callable_5)()
		}()
		name := func(hx_value_6 any) *string {
			if hx_value_6 == nil {
				var hx_zero_7 *string
				return hx_zero_7
			}
			return hx_value_6.(*string)
		}(hxrt.AnonymousGet(_g_1, "key"))
		score := func(hx_value_8 any) int {
			if hx_value_8 == nil {
				var hx_zero_9 int
				return hx_zero_9
			}
			return hx_value_8.(int)
		}(hxrt.AnonymousGet(_g_1, "value"))
		hxrt.Println(any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(name, hxrt.StringFromLiteral("=")), score)))
	}
	labels := New_haxe__ds__IntMap()
	labels.__hx_this.set(4, hxrt.StringFromLiteral("four"))
	key := labels.__hx_this.keys()
	for func() bool {
		var hx_callable_10 *hxrt.Function[func() bool] = hx_recover_callable_cf6928b1(hxrt.AnonymousGet(key, "hasNext"))
		return hxrt.FunctionCall(hx_callable_10)()
	}() {
		key_1 := func() int {
			var hx_callable_11 *hxrt.Function[func() int] = hx_recover_callable_e273723c(hxrt.AnonymousGet(key, "next"))
			return hxrt.FunctionCall(hx_callable_11)()
		}()
		var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(key_1, hxrt.StringFromLiteral(":")), func(hx_value_12 any) *string {
			if hx_value_12 == nil {
				var hx_zero_13 *string
				return hx_zero_13
			}
			return hx_value_12.(*string)
		}(labels.__hx_this.get(key_1))))
		hxrt.Println(v_2)
	}
}

func hx_structural_recover(value any) hxrt.Anonymous {
	switch source := value.(type) {
	case *haxe__ds__StringMap:
		return func(hx_structural_source_1 *haxe__ds__StringMap) hxrt.Anonymous {
			return hxrt.NewAnonymousView(hx_structural_source_1, func(name string) hxrt.AnonymousField {
				switch name {
				case "h":
					return hxrt.AnonymousField{Value: hx_structural_source_1.h, Found: true}
				case "set":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(*string, any)] {
						hx_receiver_4 := hx_structural_source_1
						return hxrt.BoundFunction(func(key *string, value any) {
							hx_receiver_4.__hx_this.set(key, value)
						}, func() any {
							return hx_receiver_4.__hx_this
						}, "set")
					}(), Found: true}
				case "get":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(*string) any] {
						hx_receiver_5 := hx_structural_source_1
						return hxrt.BoundFunction(func(key *string) any {
							return hx_receiver_5.__hx_this.get(key)
						}, func() any {
							return hx_receiver_5.__hx_this
						}, "get")
					}(), Found: true}
				case "exists":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(*string) bool] {
						hx_receiver_6 := hx_structural_source_1
						return hxrt.BoundFunction(func(key *string) bool {
							return hx_receiver_6.__hx_this.exists(key)
						}, func() any {
							return hx_receiver_6.__hx_this
						}, "exists")
					}(), Found: true}
				case "remove":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(*string) bool] {
						hx_receiver_7 := hx_structural_source_1
						return hxrt.BoundFunction(func(key *string) bool {
							return hx_receiver_7.__hx_this.remove(key)
						}, func() any {
							return hx_receiver_7.__hx_this
						}, "remove")
					}(), Found: true}
				case "keys":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() hxrt.Anonymous] {
						hx_receiver_8 := hx_structural_source_1
						return hxrt.BoundFunction(func() hxrt.Anonymous {
							return hx_receiver_8.__hx_this.keys()
						}, func() any {
							return hx_receiver_8.__hx_this
						}, "keys")
					}(), Found: true}
				case "keyValueIterator":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() hxrt.Anonymous] {
						hx_receiver_9 := hx_structural_source_1
						return hxrt.BoundFunction(func() hxrt.Anonymous {
							return hx_receiver_9.__hx_this.keyValueIterator()
						}, func() any {
							return hx_receiver_9.__hx_this
						}, "keyValueIterator")
					}(), Found: true}
				case "getIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) any] {
						hx_receiver_10 := hx_structural_source_1
						return hxrt.BoundFunction(func(key any) any {
							return hx_receiver_10.__hx_this.getIMap(key)
						}, func() any {
							return hx_receiver_10.__hx_this
						}, "getIMap")
					}(), Found: true}
				case "setIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any, any)] {
						hx_receiver_11 := hx_structural_source_1
						return hxrt.BoundFunction(func(key any, value any) {
							hx_receiver_11.__hx_this.setIMap(key, value)
						}, func() any {
							return hx_receiver_11.__hx_this
						}, "setIMap")
					}(), Found: true}
				case "existsIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) bool] {
						hx_receiver_12 := hx_structural_source_1
						return hxrt.BoundFunction(func(key any) bool {
							return hx_receiver_12.__hx_this.existsIMap(key)
						}, func() any {
							return hx_receiver_12.__hx_this
						}, "existsIMap")
					}(), Found: true}
				case "removeIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) bool] {
						hx_receiver_13 := hx_structural_source_1
						return hxrt.BoundFunction(func(key any) bool {
							return hx_receiver_13.__hx_this.removeIMap(key)
						}, func() any {
							return hx_receiver_13.__hx_this
						}, "removeIMap")
					}(), Found: true}
				case "copyIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() haxe__IMap] {
						hx_receiver_14 := hx_structural_source_1
						return hxrt.BoundFunction(func() haxe__IMap {
							return hx_receiver_14.__hx_this.copyIMap()
						}, func() any {
							return hx_receiver_14.__hx_this
						}, "copyIMap")
					}(), Found: true}
				case "copy":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() *haxe__ds__StringMap] {
						hx_receiver_15 := hx_structural_source_1
						return hxrt.BoundFunction(func() *haxe__ds__StringMap {
							return hx_receiver_15.__hx_this.copy()
						}, func() any {
							return hx_receiver_15.__hx_this
						}, "copy")
					}(), Found: true}
				}
				return hxrt.AnonymousField{}
			}, func(name string, incoming any) bool {
				switch name {
				case "h":
					hx_structural_source_1.h = func(hx_value_2 any) *hxrt.StringMapCell {
						if hx_value_2 == nil {
							var hx_zero_3 *hxrt.StringMapCell
							return hx_zero_3
						}
						return hx_value_2.(*hxrt.StringMapCell)
					}(incoming)
					return true
				}
				return false
			})
		}(source)
	case *haxe__ds__IntMap:
		return func(hx_structural_source_16 *haxe__ds__IntMap) hxrt.Anonymous {
			return hxrt.NewAnonymousView(hx_structural_source_16, func(name string) hxrt.AnonymousField {
				switch name {
				case "h":
					return hxrt.AnonymousField{Value: hx_structural_source_16.h, Found: true}
				case "set":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(int, any)] {
						hx_receiver_19 := hx_structural_source_16
						return hxrt.BoundFunction(func(key int, value any) {
							hx_receiver_19.__hx_this.set(key, value)
						}, func() any {
							return hx_receiver_19.__hx_this
						}, "set")
					}(), Found: true}
				case "get":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(int) any] {
						hx_receiver_20 := hx_structural_source_16
						return hxrt.BoundFunction(func(key int) any {
							return hx_receiver_20.__hx_this.get(key)
						}, func() any {
							return hx_receiver_20.__hx_this
						}, "get")
					}(), Found: true}
				case "exists":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(int) bool] {
						hx_receiver_21 := hx_structural_source_16
						return hxrt.BoundFunction(func(key int) bool {
							return hx_receiver_21.__hx_this.exists(key)
						}, func() any {
							return hx_receiver_21.__hx_this
						}, "exists")
					}(), Found: true}
				case "remove":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(int) bool] {
						hx_receiver_22 := hx_structural_source_16
						return hxrt.BoundFunction(func(key int) bool {
							return hx_receiver_22.__hx_this.remove(key)
						}, func() any {
							return hx_receiver_22.__hx_this
						}, "remove")
					}(), Found: true}
				case "keys":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() hxrt.Anonymous] {
						hx_receiver_23 := hx_structural_source_16
						return hxrt.BoundFunction(func() hxrt.Anonymous {
							return hx_receiver_23.__hx_this.keys()
						}, func() any {
							return hx_receiver_23.__hx_this
						}, "keys")
					}(), Found: true}
				case "getIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) any] {
						hx_receiver_24 := hx_structural_source_16
						return hxrt.BoundFunction(func(key any) any {
							return hx_receiver_24.__hx_this.getIMap(key)
						}, func() any {
							return hx_receiver_24.__hx_this
						}, "getIMap")
					}(), Found: true}
				case "setIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any, any)] {
						hx_receiver_25 := hx_structural_source_16
						return hxrt.BoundFunction(func(key any, value any) {
							hx_receiver_25.__hx_this.setIMap(key, value)
						}, func() any {
							return hx_receiver_25.__hx_this
						}, "setIMap")
					}(), Found: true}
				case "existsIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) bool] {
						hx_receiver_26 := hx_structural_source_16
						return hxrt.BoundFunction(func(key any) bool {
							return hx_receiver_26.__hx_this.existsIMap(key)
						}, func() any {
							return hx_receiver_26.__hx_this
						}, "existsIMap")
					}(), Found: true}
				case "removeIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func(any) bool] {
						hx_receiver_27 := hx_structural_source_16
						return hxrt.BoundFunction(func(key any) bool {
							return hx_receiver_27.__hx_this.removeIMap(key)
						}, func() any {
							return hx_receiver_27.__hx_this
						}, "removeIMap")
					}(), Found: true}
				case "copyIMap":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() haxe__IMap] {
						hx_receiver_28 := hx_structural_source_16
						return hxrt.BoundFunction(func() haxe__IMap {
							return hx_receiver_28.__hx_this.copyIMap()
						}, func() any {
							return hx_receiver_28.__hx_this
						}, "copyIMap")
					}(), Found: true}
				case "copy":
					return hxrt.AnonymousField{Value: func() *hxrt.Function[func() *haxe__ds__IntMap] {
						hx_receiver_29 := hx_structural_source_16
						return hxrt.BoundFunction(func() *haxe__ds__IntMap {
							return hx_receiver_29.__hx_this.copy()
						}, func() any {
							return hx_receiver_29.__hx_this
						}, "copy")
					}(), Found: true}
				}
				return hxrt.AnonymousField{}
			}, func(name string, incoming any) bool {
				switch name {
				case "h":
					hx_structural_source_16.h = func(hx_value_17 any) *hxrt.IntMapCell {
						if hx_value_17 == nil {
							var hx_zero_18 *hxrt.IntMapCell
							return hx_zero_18
						}
						return hx_value_17.(*hxrt.IntMapCell)
					}(incoming)
					return true
				}
				return false
			})
		}(source)
	default:
		return hxrt.AnonymousFromValue(value)
	}
}

func hx_recover_callable_7838dc94(value any) *hxrt.Function[func() hxrt.Anonymous] {
	if value == nil {
		return nil
	}
	switch exact := value.(type) {
	case *hxrt.Function[func() hxrt.Anonymous]:
		return exact
	}
	origin := hxrt.FunctionOrigin(value)
	if origin == nil {
		return nil
	}
	switch source := origin.(type) {
	case *hxrt.Function[func() bool]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *string]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() hxrt.Anonymous]:
		return source
	case *hxrt.Function[func() int]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() haxe__IMap]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__StringMap]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__IntMap]:
		return hxrt.ProjectFunction(source, func() hxrt.Anonymous {
			return hx_structural_recover(hxrt.FunctionCall(source)())
		})
	default:
		hxrt.Throw(hxrt.StringFromLiteral("Invalid function value"))
		return nil
	}
}

func hx_recover_callable_b9d17ba0(value any) *hxrt.Function[func() *string] {
	if value == nil {
		return nil
	}
	switch exact := value.(type) {
	case *hxrt.Function[func() *string]:
		return exact
	}
	origin := hxrt.FunctionOrigin(value)
	if origin == nil {
		return nil
	}
	switch source := origin.(type) {
	case *hxrt.Function[func() bool]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_1 any) *string {
				if hx_value_1 == nil {
					var hx_zero_2 *string
					return hx_zero_2
				}
				return hx_value_1.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *string]:
		return source
	case *hxrt.Function[func() hxrt.Anonymous]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_3 any) *string {
				if hx_value_3 == nil {
					var hx_zero_4 *string
					return hx_zero_4
				}
				return hx_value_3.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() int]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_5 any) *string {
				if hx_value_5 == nil {
					var hx_zero_6 *string
					return hx_zero_6
				}
				return hx_value_5.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() haxe__IMap]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_7 any) *string {
				if hx_value_7 == nil {
					var hx_zero_8 *string
					return hx_zero_8
				}
				return hx_value_7.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__StringMap]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_9 any) *string {
				if hx_value_9 == nil {
					var hx_zero_10 *string
					return hx_zero_10
				}
				return hx_value_9.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__IntMap]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_11 any) *string {
				if hx_value_11 == nil {
					var hx_zero_12 *string
					return hx_zero_12
				}
				return hx_value_11.(*string)
			}(hxrt.FunctionCall(source)())
		})
	default:
		hxrt.Throw(hxrt.StringFromLiteral("Invalid function value"))
		return nil
	}
}

func hx_recover_callable_cf6928b1(value any) *hxrt.Function[func() bool] {
	if value == nil {
		return nil
	}
	switch exact := value.(type) {
	case *hxrt.Function[func() bool]:
		return exact
	}
	origin := hxrt.FunctionOrigin(value)
	if origin == nil {
		return nil
	}
	switch source := origin.(type) {
	case *hxrt.Function[func() bool]:
		return source
	case *hxrt.Function[func() *string]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_1 any) bool {
				if hx_value_1 == nil {
					var hx_zero_2 bool
					return hx_zero_2
				}
				return hx_value_1.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() hxrt.Anonymous]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_3 any) bool {
				if hx_value_3 == nil {
					var hx_zero_4 bool
					return hx_zero_4
				}
				return hx_value_3.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() int]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_5 any) bool {
				if hx_value_5 == nil {
					var hx_zero_6 bool
					return hx_zero_6
				}
				return hx_value_5.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() haxe__IMap]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_7 any) bool {
				if hx_value_7 == nil {
					var hx_zero_8 bool
					return hx_zero_8
				}
				return hx_value_7.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__StringMap]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_9 any) bool {
				if hx_value_9 == nil {
					var hx_zero_10 bool
					return hx_zero_10
				}
				return hx_value_9.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__IntMap]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_11 any) bool {
				if hx_value_11 == nil {
					var hx_zero_12 bool
					return hx_zero_12
				}
				return hx_value_11.(bool)
			}(hxrt.FunctionCall(source)())
		})
	default:
		hxrt.Throw(hxrt.StringFromLiteral("Invalid function value"))
		return nil
	}
}

func hx_recover_callable_e273723c(value any) *hxrt.Function[func() int] {
	if value == nil {
		return nil
	}
	switch exact := value.(type) {
	case *hxrt.Function[func() int]:
		return exact
	}
	origin := hxrt.FunctionOrigin(value)
	if origin == nil {
		return nil
	}
	switch source := origin.(type) {
	case *hxrt.Function[func() bool]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_1 any) int {
				if hx_value_1 == nil {
					var hx_zero_2 int
					return hx_zero_2
				}
				return hx_value_1.(int)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *string]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_3 any) int {
				if hx_value_3 == nil {
					var hx_zero_4 int
					return hx_zero_4
				}
				return hx_value_3.(int)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() hxrt.Anonymous]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_5 any) int {
				if hx_value_5 == nil {
					var hx_zero_6 int
					return hx_zero_6
				}
				return hx_value_5.(int)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() int]:
		return source
	case *hxrt.Function[func() haxe__IMap]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_7 any) int {
				if hx_value_7 == nil {
					var hx_zero_8 int
					return hx_zero_8
				}
				return hx_value_7.(int)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__StringMap]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_9 any) int {
				if hx_value_9 == nil {
					var hx_zero_10 int
					return hx_zero_10
				}
				return hx_value_9.(int)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *haxe__ds__IntMap]:
		return hxrt.ProjectFunction(source, func() int {
			return func(hx_value_11 any) int {
				if hx_value_11 == nil {
					var hx_zero_12 int
					return hx_zero_12
				}
				return hx_value_11.(int)
			}(hxrt.FunctionCall(source)())
		})
	default:
		hxrt.Throw(hxrt.StringFromLiteral("Invalid function value"))
		return nil
	}
}

func hx_recover_class_haxe__ds__IntMap(value any) *haxe__ds__IntMap {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *haxe__ds__IntMap:
		return source
	default:
		return value.(*haxe__ds__IntMap)
	}
}

func hx_recover_class_haxe__ds__StringMap(value any) *haxe__ds__StringMap {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *haxe__ds__StringMap:
		return source
	default:
		return value.(*haxe__ds__StringMap)
	}
}
