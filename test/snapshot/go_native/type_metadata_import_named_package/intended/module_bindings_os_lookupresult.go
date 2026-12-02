package main

type I_bindings__os__LookupResult interface {
}

type bindings__os__LookupResult struct {
	__hx_this I_bindings__os__LookupResult
	value     *string
	found     bool
}

func (self *bindings__os__LookupResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_bindings__os__LookupResult(value *string, found bool) *bindings__os__LookupResult {
	return hx_init_bindings__os__LookupResult(hx_alloc_bindings__os__LookupResult(nil), value, found)
}

func hx_alloc_bindings__os__LookupResult(owner any) *bindings__os__LookupResult {
	self := &bindings__os__LookupResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_bindings__os__LookupResult)
	}
	return self
}

func hx_init_bindings__os__LookupResult(self *bindings__os__LookupResult, value *string, found bool) *bindings__os__LookupResult {
	self.value = value
	self.found = found
	return self
}

func (self *bindings__os__LookupResult) HxClassName() string {
	return "bindings.os.LookupResult"
}
