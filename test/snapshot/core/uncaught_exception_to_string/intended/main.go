package main

import "snapshot/hxrt"

type I_Failure interface {
	toString() *string
}

type Failure struct {
	__hx_this I_Failure
	code      int
}

func (self *Failure) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_Failure(code int) *Failure {
	return hx_init_Failure(hx_alloc_Failure(nil), code)
}

func hx_alloc_Failure(owner any) *Failure {
	self := &Failure{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_Failure)
	}
	return self
}

func hx_init_Failure(self *Failure, code int) *Failure {
	self.code = code
	return self
}

func (self *Failure) toString() *string {
	return hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("Failure("), self.code), hxrt.StringFromLiteral(")"))
}

func (self *Failure) String() string {
	return *self.toString()
}

func main() {
	defer hxrt.ReportUncaughtException()
	hxrt.Println(any(hxrt.StringFromLiteral("before-throw")))
	hxrt.Throw(haxe__Exception_thrown(New_Failure(42)))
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
