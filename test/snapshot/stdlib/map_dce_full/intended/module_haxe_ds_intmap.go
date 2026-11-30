package main

import "snapshot/hxrt"

type I_haxe__ds__IntMap interface {
	set(key int, value any)
	get(key int) any
	exists(key int) bool
	remove(key int) bool
	keys() hxrt.Anonymous
	getIMap(key any) any
	setIMap(key any, value any)
	existsIMap(key any) bool
	removeIMap(key any) bool
	copyIMap() haxe__IMap
	copy() *haxe__ds__IntMap
}

type haxe__ds__IntMap struct {
	__hx_this I_haxe__ds__IntMap
	h         *hxrt.IntMapCell
}

func (self *haxe__ds__IntMap) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_haxe__ds__IntMap() *haxe__ds__IntMap {
	return hx_init_haxe__ds__IntMap(hx_alloc_haxe__ds__IntMap(nil))
}

func hx_alloc_haxe__ds__IntMap(owner any) *haxe__ds__IntMap {
	self := &haxe__ds__IntMap{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_haxe__ds__IntMap)
	}
	return self
}

func hx_init_haxe__ds__IntMap(self *haxe__ds__IntMap) *haxe__ds__IntMap {
	self.h = hxrt.IntMapNew()
	return self
}

func (self *haxe__ds__IntMap) set(key int, value any) {
	hxrt.IntMapSet(self.h, key, value)
}

func (self *haxe__ds__IntMap) get(key int) any {
	return hxrt.IntMapGet(self.h, key)
}

func (self *haxe__ds__IntMap) exists(key int) bool {
	return hxrt.IntMapExists(self.h, key)
}

func (self *haxe__ds__IntMap) remove(key int) bool {
	return hxrt.IntMapRemove(self.h, key)
}

func (self *haxe__ds__IntMap) keys() hxrt.Anonymous {
	keys := hxrt.IntMapKeys(self.h)
	index := 0
	hx_obj_1 := map[string]any{}
	hx_obj_1["hasNext"] = hxrt.NewFunction(func() bool {
		return (index < len(keys))
	})
	hx_obj_1["next"] = hxrt.NewFunction(func() int {
		hx_post_2 := index
		index = int(int32((index + 1)))
		return keys[hx_post_2]
	})
	return hxrt.AnonymousFromMap(hx_obj_1)
}

func (self *haxe__ds__IntMap) getIMap(key any) any {
	return self.__hx_this.get(hxrt.IntFromNullableAny(key))
}

func (self *haxe__ds__IntMap) setIMap(key any, value any) {
	self.__hx_this.set(hxrt.IntFromNullableAny(key), value)
}

func (self *haxe__ds__IntMap) existsIMap(key any) bool {
	return func(hx_value_3 any) bool {
		if hx_value_3 == nil {
			var hx_zero_4 bool
			return hx_zero_4
		}
		return hx_value_3.(bool)
	}(self.__hx_this.exists(hxrt.IntFromNullableAny(key)))
}

func (self *haxe__ds__IntMap) removeIMap(key any) bool {
	return func(hx_value_5 any) bool {
		if hx_value_5 == nil {
			var hx_zero_6 bool
			return hx_zero_6
		}
		return hx_value_5.(bool)
	}(self.__hx_this.remove(hxrt.IntFromNullableAny(key)))
}

func (self *haxe__ds__IntMap) copyIMap() haxe__IMap {
	return hx_recover_class_haxe__ds__IntMap(self.__hx_this.copy())
}

func (self *haxe__ds__IntMap) copy() *haxe__ds__IntMap {
	copied := New_haxe__ds__IntMap()
	key := self.__hx_this.keys()
	for func() bool {
		var hx_callable_7 *hxrt.Function[func() bool] = hx_recover_callable_cf6928b1(hxrt.AnonymousGet(key, "hasNext"))
		return hxrt.FunctionCall(hx_callable_7)()
	}() {
		key_1 := func() int {
			var hx_callable_8 *hxrt.Function[func() int] = hx_recover_callable_e273723c(hxrt.AnonymousGet(key, "next"))
			return hxrt.FunctionCall(hx_callable_8)()
		}()
		copied.__hx_this.set(key_1, self.__hx_this.get(key_1))
	}
	return copied
}

func (self *haxe__ds__IntMap) HxClassName() string {
	return "haxe.ds.IntMap"
}
