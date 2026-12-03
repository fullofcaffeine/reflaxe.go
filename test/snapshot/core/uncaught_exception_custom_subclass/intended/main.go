package main

import "snapshot/hxrt"

type I_CustomError interface {
	get_message() *string
	get_stack() any
	get_previous() *haxe__Exception
	get_native() any
	unwrap() any
	toString() *string
	details() *string
}

type CustomError struct {
	*haxe__Exception
	__hx_this I_CustomError
	code      int
}

func (self *CustomError) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_CustomError(code int) *CustomError {
	return hx_init_CustomError(hx_alloc_CustomError(nil), code)
}

func hx_alloc_CustomError(owner any) *CustomError {
	self := &CustomError{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_CustomError)
	}
	self.haxe__Exception = hx_alloc_haxe__Exception(self.__hx_this)
	return self
}

func hx_init_CustomError(self *CustomError, code int) *CustomError {
	hx_init_haxe__Exception(self.haxe__Exception, hxrt.StringFromLiteral("custom failure"), nil, nil)
	self.code = code
	return self
}

func (self *CustomError) toString() *string {
	return hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("CustomError("), self.code), hxrt.StringFromLiteral("): ")), self.get_message())
}

func (self *CustomError) String() string {
	return *self.toString()
}

func main() {
	defer hxrt.ReportUncaughtException()
	hxrt.Println(any(hxrt.StringFromLiteral("before-throw")))
	hxrt.Throw(haxe__Exception_thrown(New_CustomError(7)))
}

func hx_recover_class_haxe__Exception(value any) *haxe__Exception {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *CustomError:
		return source.haxe__Exception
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
	case *CustomError:
		return (source != nil)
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
