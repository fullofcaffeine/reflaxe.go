package main

type go___PriorityPollRecv struct {
	tag    int
	params []any
}

func (self *go___PriorityPollRecv) HxEnumValue() (string, []any) {
	return [2]string{"Received", "Defaulted"}[self.tag], self.params
}

func go___PriorityPollRecv_Received(value any) *go___PriorityPollRecv {
	enumValue := &go___PriorityPollRecv{tag: 0}
	enumValue.params = []any{value}
	return enumValue
}

var go___PriorityPollRecv_Defaulted *go___PriorityPollRecv = &go___PriorityPollRecv{tag: 1}

type go___PriorityPollRecv2 struct {
	tag    int
	params []any
}

func (self *go___PriorityPollRecv2) HxEnumValue() (string, []any) {
	return [3]string{"First", "Second", "Defaulted"}[self.tag], self.params
}

func go___PriorityPollRecv2_First(value any) *go___PriorityPollRecv2 {
	enumValue := &go___PriorityPollRecv2{tag: 0}
	enumValue.params = []any{value}
	return enumValue
}

func go___PriorityPollRecv2_Second(value any) *go___PriorityPollRecv2 {
	enumValue := &go___PriorityPollRecv2{tag: 1}
	enumValue.params = []any{value}
	return enumValue
}

var go___PriorityPollRecv2_Defaulted *go___PriorityPollRecv2 = &go___PriorityPollRecv2{tag: 2}

type go___PriorityPollSend struct {
	tag    int
	params []any
}

func (self *go___PriorityPollSend) HxEnumValue() (string, []any) {
	return [2]string{"Sent", "Defaulted"}[self.tag], self.params
}

var go___PriorityPollSend_Sent *go___PriorityPollSend = &go___PriorityPollSend{tag: 0}

var go___PriorityPollSend_Defaulted *go___PriorityPollSend = &go___PriorityPollSend{tag: 1}

type go___PriorityPollSend2 struct {
	tag    int
	params []any
}

func (self *go___PriorityPollSend2) HxEnumValue() (string, []any) {
	return [3]string{"FirstSent", "SecondSent", "Defaulted"}[self.tag], self.params
}

var go___PriorityPollSend2_FirstSent *go___PriorityPollSend2 = &go___PriorityPollSend2{tag: 0}

var go___PriorityPollSend2_SecondSent *go___PriorityPollSend2 = &go___PriorityPollSend2{tag: 1}

var go___PriorityPollSend2_Defaulted *go___PriorityPollSend2 = &go___PriorityPollSend2{tag: 2}

func go___PriorityPoll_recv2_String_String(first *go___Chan, second *go___Chan) *go___PriorityPollRecv2 {
	firstRecv := go__concurrency_tryRecv___string_f613ccd0(first.__hx_native)
	if func(hx_value_3 any) bool {
		if hx_value_3 == nil {
			var hx_zero_4 bool
			return hx_zero_4
		}
		return hx_value_3.(bool)
	}(firstRecv.isOk()) {
		return go___PriorityPollRecv2_First(func(hx_value_1 any) *string {
			if hx_value_1 == nil {
				var hx_zero_2 *string
				return hx_zero_2
			}
			return hx_value_1.(*string)
		}(firstRecv.unwrap()))
	}
	secondRecv := go__concurrency_tryRecv___string_f613ccd0(second.__hx_native)
	if func(hx_value_7 any) bool {
		if hx_value_7 == nil {
			var hx_zero_8 bool
			return hx_zero_8
		}
		return hx_value_7.(bool)
	}(secondRecv.isOk()) {
		return go___PriorityPollRecv2_Second(func(hx_value_5 any) *string {
			if hx_value_5 == nil {
				var hx_zero_6 *string
				return hx_zero_6
			}
			return hx_value_5.(*string)
		}(secondRecv.unwrap()))
	}
	return go___PriorityPollRecv2_Defaulted
}

func go___PriorityPoll_recv_Int(channel *go___Chan) *go___PriorityPollRecv {
	received := go__concurrency_tryRecv__int_95e97e5e(channel.__hx_native)
	if func(hx_value_11 any) bool {
		if hx_value_11 == nil {
			var hx_zero_12 bool
			return hx_zero_12
		}
		return hx_value_11.(bool)
	}(received.isOk()) {
		return go___PriorityPollRecv_Received(func(hx_value_9 any) int {
			if hx_value_9 == nil {
				var hx_zero_10 int
				return hx_zero_10
			}
			return hx_value_9.(int)
		}(received.unwrap()))
	}
	return go___PriorityPollRecv_Defaulted
}

func go___PriorityPoll_send2_Int_Int(first *go___Chan, firstValue int, second *go___Chan, secondValue int) *go___PriorityPollSend2 {
	if go__concurrency_trySend__int_95e97e5e(first.__hx_native, firstValue) {
		return go___PriorityPollSend2_FirstSent
	}
	if go__concurrency_trySend__int_95e97e5e(second.__hx_native, secondValue) {
		return go___PriorityPollSend2_SecondSent
	}
	return go___PriorityPollSend2_Defaulted
}

func go___PriorityPoll_send_Int(channel *go___Chan, value int) *go___PriorityPollSend {
	if go__concurrency_trySend__int_95e97e5e(channel.__hx_native, value) {
		return go___PriorityPollSend_Sent
	}
	return go___PriorityPollSend_Defaulted
}
