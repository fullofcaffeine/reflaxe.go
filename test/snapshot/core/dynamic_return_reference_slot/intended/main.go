package main

import "snapshot/hxrt"

type I_Box interface {
}

type Box struct {
	__hx_this I_Box
	n         int
}

func (self *Box) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Box(n int) *Box {
	return hx_init_Box(hx_alloc_Box(nil), n)
}

func hx_alloc_Box(owner any) *Box {
	self := &Box{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Box)
	}
	return self
}

func hx_init_Box(self *Box, n int) *Box {
	self.n = n
	return self
}

func (self *Box) HxClassName() string {
	return "Box"
}

func box(value any) *Box {
	return hx_recover_class_Box(value)
}

func main() {
	defer hxrt.ReportUncaughtException()
	var v any = any(rows().Len())
	hxrt.Println(v)
	var v_1 any = any(box(New_Box(2)).n)
	hxrt.Println(v_1)
	later := hxrt.NewArray()
	later = func(hx_value_1 any) *hxrt.Array {
		if hx_value_1 == nil {
			var hx_zero_2 *hxrt.Array
			return hx_zero_2
		}
		return hx_value_1.(*hxrt.Array)
	}(hxrt.JsonParse(hxrt.StringFromLiteral("[1, 2, 3]")))
	var v_2 any = any(later.Len())
	hxrt.Println(v_2)
}

func rows() *hxrt.Array {
	return func(hx_value_3 any) *hxrt.Array {
		if hx_value_3 == nil {
			var hx_zero_4 *hxrt.Array
			return hx_zero_4
		}
		return hx_value_3.(*hxrt.Array)
	}(hxrt.JsonParse(hxrt.StringFromLiteral("[{\"n\":1}]")))
}

func hx_recover_class_Box(value any) *Box {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *Box:
		return source
	default:
		return value.(*Box)
	}
}
