package main

import "snapshot/hxrt"

type DefaultedValue interface {
	get(value any) int
	label(value *string) *string
}

type I_DefaultedValueBase interface {
	get(value any) int
}

type DefaultedValueBase struct {
	__hx_this I_DefaultedValueBase
}

func (self *DefaultedValueBase) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_DefaultedValueBase() *DefaultedValueBase {
	return hx_init_DefaultedValueBase(hx_alloc_DefaultedValueBase(nil))
}

func hx_alloc_DefaultedValueBase(owner any) *DefaultedValueBase {
	self := &DefaultedValueBase{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_DefaultedValueBase)
	}
	return self
}

func hx_init_DefaultedValueBase(self *DefaultedValueBase) *DefaultedValueBase {
	return self
}

func (self *DefaultedValueBase) get(value any) int {
	if value == nil {
		value = 7
	}
	return value.(int)
}

func (self *DefaultedValueBase) HxClassName() string {
	return "DefaultedValueBase"
}

type I_DefaultedValueImpl interface {
	get(value any) int
	label(value *string) *string
}

type DefaultedValueImpl struct {
	*DefaultedValueBase
	__hx_this I_DefaultedValueImpl
}

func (self *DefaultedValueImpl) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_DefaultedValueImpl() *DefaultedValueImpl {
	return hx_init_DefaultedValueImpl(hx_alloc_DefaultedValueImpl(nil))
}

func hx_alloc_DefaultedValueImpl(owner any) *DefaultedValueImpl {
	self := &DefaultedValueImpl{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_DefaultedValueImpl)
	}
	self.DefaultedValueBase = hx_alloc_DefaultedValueBase(self.__hx_this)
	return self
}

func hx_init_DefaultedValueImpl(self *DefaultedValueImpl) *DefaultedValueImpl {
	hx_init_DefaultedValueBase(self.DefaultedValueBase)
	return self
}

func (self *DefaultedValueImpl) label(value *string) *string {
	if value == nil {
		value = hxrt.StringFromLiteral("implementation")
	}
	return value
}

func (self *DefaultedValueImpl) HxClassName() string {
	return "DefaultedValueImpl"
}

func main() {
	defer hxrt.ReportUncaughtException()
	var value DefaultedValue = New_DefaultedValueImpl()
	var v any = any(value.get(nil))
	hxrt.Println(v)
	var v_1 any = any(value.get(9))
	hxrt.Println(v_1)
	var v_2 any = any(value.label(nil))
	hxrt.Println(v_2)
	var v_3 any = any(value.label(hxrt.StringFromLiteral("explicit")))
	hxrt.Println(v_3)
}
