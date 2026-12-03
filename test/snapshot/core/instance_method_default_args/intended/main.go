package main

import "snapshot/hxrt"

type I_Greeter interface {
	greet(name *string, punct *string) *string
	wrap(prefix *string, suffix *string) *string
}

type Greeter struct {
	__hx_this I_Greeter
}

func (self *Greeter) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Greeter() *Greeter {
	return hx_init_Greeter(hx_alloc_Greeter(nil))
}

func hx_alloc_Greeter(owner any) *Greeter {
	self := &Greeter{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Greeter)
	}
	return self
}

func hx_init_Greeter(self *Greeter) *Greeter {
	return self
}

func (self *Greeter) greet(name *string, punct *string) *string {
	if name == nil {
		name = hxrt.StringFromLiteral("world")
	}
	if punct == nil {
		punct = hxrt.StringFromLiteral("!")
	}
	return hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("hello "), name), punct)
}

func (self *Greeter) wrap(prefix *string, suffix *string) *string {
	if prefix == nil {
		prefix = hxrt.StringFromLiteral("[")
	}
	if suffix == nil {
		suffix = hxrt.StringFromLiteral("]")
	}
	return hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(prefix, hxrt.StringFromLiteral("go")), suffix)
}

func (self *Greeter) HxClassName() string {
	return "Greeter"
}

func main() {
	defer hxrt.ReportUncaughtException()
	greeter := New_Greeter()
	var v any = any(greeter.greet(hxrt.StringFromLiteral("world"), hxrt.StringFromLiteral("!")))
	hxrt.Println(v)
	var v_1 any = any(greeter.greet(hxrt.StringFromLiteral("Go"), hxrt.StringFromLiteral("!")))
	hxrt.Println(v_1)
	var v_2 any = any(greeter.greet(hxrt.StringFromLiteral("Go"), hxrt.StringFromLiteral("?")))
	hxrt.Println(v_2)
	var v_3 any = any(greeter.wrap(hxrt.StringFromLiteral("["), hxrt.StringFromLiteral("]")))
	hxrt.Println(v_3)
	var v_4 any = any(greeter.wrap(hxrt.StringFromLiteral("<"), hxrt.StringFromLiteral("]")))
	hxrt.Println(v_4)
	var v_5 any = any(greeter.wrap(hxrt.StringFromLiteral("<"), hxrt.StringFromLiteral(">")))
	hxrt.Println(v_5)
}
