package main

import "snapshot/hxrt"

type I_Base interface {
}

type Base struct {
	__hx_this I_Base
}

func (self *Base) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Base() *Base {
	return hx_init_Base(hx_alloc_Base(nil))
}

func hx_alloc_Base(owner any) *Base {
	self := &Base{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Base)
	}
	return self
}

func hx_init_Base(self *Base) *Base {
	return self
}

func (self *Base) HxClassName() string {
	return "Base"
}

type I_Child interface {
}

type Child struct {
	*Base
	__hx_this I_Child
}

func (self *Child) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Child() *Child {
	return hx_init_Child(hx_alloc_Child(nil))
}

func hx_alloc_Child(owner any) *Child {
	self := &Child{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Child)
	}
	self.Base = hx_alloc_Base(self.__hx_this)
	return self
}

func hx_init_Child(self *Child) *Child {
	hx_init_Base(self.Base)
	return self
}

func (self *Child) HxClassName() string {
	return "Child"
}

func main() {
	defer hxrt.ReportUncaughtException()
	child := func(hx_value *Child) *Base {
		if hx_value == nil {
			return nil
		}
		return hx_value.Base
	}(New_Child())
	base := New_Base()
	var v any = any(hx_is_nominal_Child(child))
	hxrt.Println(v)
	var v_1 any = any(hx_is_nominal_Base(child))
	hxrt.Println(v_1)
	var v_2 any = any(hx_is_nominal_Child(base))
	hxrt.Println(v_2)
	var v_3 any = any(hx_is_nominal_Child(nil))
	hxrt.Println(v_3)
	var v_4 any = any(true)
	hxrt.Println(v_4)
	var v_5 any = any(true)
	hxrt.Println(v_5)
	var v_6 any = any(hxrt.FloatIsInt(1.5))
	hxrt.Println(v_6)
	var v_7 any = any((hxrt.StringFromLiteral("x") != nil))
	hxrt.Println(v_7)
	var v_8 any = any(true)
	hxrt.Println(v_8)
	var v_9 any = any(false)
	hxrt.Println(v_9)
}

func hx_is_nominal_Base(value any) bool {
	value = hxrt.ObjectSource(value)
	switch source := value.(type) {
	case *Base:
		return (source != nil)
	case *Child:
		return (source != nil)
	default:
		return false
	}
}

func hx_is_nominal_Child(value any) bool {
	value = hxrt.ObjectSource(value)
	switch source := value.(type) {
	case *Child:
		return (source != nil)
	default:
		return false
	}
}
