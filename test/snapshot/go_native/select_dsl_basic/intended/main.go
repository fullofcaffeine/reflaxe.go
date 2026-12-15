package main

import (
	"reflect"
	"snapshot/hxrt"
)

var evalCount int = 0

func main() {
	defer hxrt.ReportUncaughtException()
	ch := go__concurrency_newChan__int_95e97e5e(1)
	sendStatus := hxrt.StringFromLiteral("")
	__hx_sel_ch_0 := pickChan(ch)
	__hx_sel_val_0 := pickValue(42)
	var hx_sel_ch_1 chan int
	if (__hx_sel_ch_0 != nil) && (__hx_sel_ch_0.__hx_native != nil) {
		hx_sel_ch_1 = __hx_sel_ch_0.__hx_native.(chan int)
	}
	select {
	case hx_sel_ch_1 <- __hx_sel_val_0:
		sendStatus = hxrt.StringFromLiteral("sent")
	default:
		sendStatus = hxrt.StringFromLiteral("full")
	}
	var v any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("send1="), sendStatus), hxrt.StringFromLiteral(" evals=")), evalCount))
	hxrt.Println(v)
	secondSend := hxrt.StringFromLiteral("")
	__hx_sel_ch_0_1 := ch
	__hx_sel_val_0_1 := 99
	var hx_sel_ch_2 chan int
	if (__hx_sel_ch_0_1 != nil) && (__hx_sel_ch_0_1.__hx_native != nil) {
		hx_sel_ch_2 = __hx_sel_ch_0_1.__hx_native.(chan int)
	}
	select {
	case hx_sel_ch_2 <- __hx_sel_val_0_1:
		secondSend = hxrt.StringFromLiteral("sent")
	default:
		secondSend = hxrt.StringFromLiteral("full")
	}
	hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("send2="), secondSend)))
	var disabled *go___Chan = nil
	got := -1
	__hx_sel_ch_0_2 := disabled
	__hx_sel_ch_1 := ch
	var hx_sel_ch_3 chan int
	if (__hx_sel_ch_0_2 != nil) && (__hx_sel_ch_0_2.__hx_native != nil) {
		hx_sel_ch_3 = __hx_sel_ch_0_2.__hx_native.(chan int)
	}
	var hx_sel_ch_4 chan int
	if (__hx_sel_ch_1 != nil) && (__hx_sel_ch_1.__hx_native != nil) {
		hx_sel_ch_4 = __hx_sel_ch_1.__hx_native.(chan int)
	}
	select {
	case v_1 := <-hx_sel_ch_3:
		got = v_1
	case v_2, ok := <-hx_sel_ch_4:
		var hx_if_5 int
		if ok {
			hx_if_5 = v_2
		} else {
			hx_if_5 = -2
		}
		got = hx_if_5
	}
	hxrt.Println(any(hxrt.StringConcatAny(hxrt.StringFromLiteral("recvOpen="), got)))
	go__concurrency_close__int_95e97e5e(ch.__hx_native)
	closedSummary := hxrt.StringFromLiteral("")
	__hx_sel_ch_0_3 := ch
	var hx_sel_ch_6 chan int
	if (__hx_sel_ch_0_3 != nil) && (__hx_sel_ch_0_3.__hx_native != nil) {
		hx_sel_ch_6 = __hx_sel_ch_0_3.__hx_native.(chan int)
	}
	select {
	case v_3, ok_1 := <-hx_sel_ch_6:
		closedSummary = hxrt.StringConcatStringPtr(hxrt.StringConcatAny(v_3, hxrt.StringFromLiteral(":")), hxrt.StdString(ok_1))
	default:
		closedSummary = hxrt.StringFromLiteral("default")
	}
	hxrt.Println(any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("recvClosed="), closedSummary)))
	ready := go__concurrency_newChan___string_f613ccd0(0)
	done := go__concurrency_newChan__int_95e97e5e(0)
	go___Go_spawn(hxrt.NewFunction(func() {
		go__concurrency_send___string_f613ccd0(ready.__hx_native, hxrt.StringFromLiteral("ping"))
		go__concurrency_send__int_95e97e5e(done.__hx_native, 1)
	}))
	blockingMsg := hxrt.StringFromLiteral("")
	__hx_sel_ch_0_4 := ready
	var hx_sel_ch_7 chan *string
	if (__hx_sel_ch_0_4 != nil) && (__hx_sel_ch_0_4.__hx_native != nil) {
		hx_sel_ch_7 = __hx_sel_ch_0_4.__hx_native.(chan *string)
	}
	select {
	case m := <-hx_sel_ch_7:
		blockingMsg = m
	}
	discarded := false
	__hx_sel_ch_0_5 := done
	var hx_sel_ch_8 chan int
	if (__hx_sel_ch_0_5 != nil) && (__hx_sel_ch_0_5.__hx_native != nil) {
		hx_sel_ch_8 = __hx_sel_ch_0_5.__hx_native.(chan int)
	}
	select {
	case <-hx_sel_ch_8:
		discarded = true
	}
	var v_4 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("blocking="), blockingMsg), hxrt.StringFromLiteral(" discarded=")), hxrt.StdString(discarded)))
	hxrt.Println(v_4)
	stream := go__concurrency_newChan__int_95e97e5e(3)
	go__concurrency_send__int_95e97e5e(stream.__hx_native, 10)
	go__concurrency_send__int_95e97e5e(stream.__hx_native, 20)
	go__concurrency_send__int_95e97e5e(stream.__hx_native, 30)
	sum := 0
hx_loop_10:
	for true {
		__hx_sel_ch_0_6 := stream
		var hx_sel_ch_9 chan int
		if (__hx_sel_ch_0_6 != nil) && (__hx_sel_ch_0_6.__hx_native != nil) {
			hx_sel_ch_9 = __hx_sel_ch_0_6.__hx_native.(chan int)
		}
		select {
		case n := <-hx_sel_ch_9:
			sum = int((hxrt.Int32Wrap(sum) + hxrt.Int32Wrap(n)))
			if n == 20 {
				break hx_loop_10
			}
		}
	}
	hxrt.Println(any(hxrt.StringConcatAny(hxrt.StringFromLiteral("loopBreakSum="), sum)))
	retCh := go__concurrency_newChan___string_f613ccd0(1)
	go__concurrency_send___string_f613ccd0(retCh.__hx_native, hxrt.StringFromLiteral("ok"))
	var v_5 any = any(selectWithReturn(retCh))
	hxrt.Println(v_5)
	floatCh := go__concurrency_newChan__float64_7c980e47(1)
	intVal := 7
	__hx_sel_ch_0_7 := floatCh
	__hx_sel_val_0_2 := intVal
	var hx_sel_ch_11 chan float64
	if (__hx_sel_ch_0_7 != nil) && (__hx_sel_ch_0_7.__hx_native != nil) {
		hx_sel_ch_11 = __hx_sel_ch_0_7.__hx_native.(chan float64)
	}
	select {
	case hx_sel_ch_11 <- float64(__hx_sel_val_0_2):
	}
	floatOk := false
	__hx_sel_ch_0_8 := floatCh
	var hx_sel_ch_12 chan float64
	if (__hx_sel_ch_0_8 != nil) && (__hx_sel_ch_0_8.__hx_native != nil) {
		hx_sel_ch_12 = __hx_sel_ch_0_8.__hx_native.(chan float64)
	}
	select {
	case _, ok_2 := <-hx_sel_ch_12:
		floatOk = ok_2
	}
	unusedCh := go__concurrency_newChan__int_95e97e5e(1)
	go__concurrency_send__int_95e97e5e(unusedCh.__hx_native, 5)
	unusedRan := false
	__hx_sel_ch_0_9 := unusedCh
	var hx_sel_ch_13 chan int
	if (__hx_sel_ch_0_9 != nil) && (__hx_sel_ch_0_9.__hx_native != nil) {
		hx_sel_ch_13 = __hx_sel_ch_0_9.__hx_native.(chan int)
	}
	select {
	case unusedVal := <-hx_sel_ch_13:
		_ = unusedVal
		unusedRan = true
	}
	var v_6 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("extra="), hxrt.StdString(floatOk)), hxrt.StringFromLiteral(":")), hxrt.StdString(unusedRan)))
	hxrt.Println(v_6)
	a := go__concurrency_newChan__int_95e97e5e(1)
	b := go__concurrency_newChan__int_95e97e5e(1)
	pickedA := 0
	pickedB := 0
	_g := 0
	for _g < 200 {
		hx_post_14 := _g
		_g = int(int32((_g + 1)))
		hx_tmp := hx_post_14
		_ = hx_tmp
		go__concurrency_send__int_95e97e5e(a.__hx_native, 1)
		go__concurrency_send__int_95e97e5e(b.__hx_native, 2)
		__hx_sel_ch_0_10 := a
		__hx_sel_ch_1_1 := b
		var hx_sel_ch_15 chan int
		if (__hx_sel_ch_0_10 != nil) && (__hx_sel_ch_0_10.__hx_native != nil) {
			hx_sel_ch_15 = __hx_sel_ch_0_10.__hx_native.(chan int)
		}
		var hx_sel_ch_16 chan int
		if (__hx_sel_ch_1_1 != nil) && (__hx_sel_ch_1_1.__hx_native != nil) {
			hx_sel_ch_16 = __hx_sel_ch_1_1.__hx_native.(chan int)
		}
		select {
		case <-hx_sel_ch_15:
			pickedA = int(int32((pickedA + 1)))
			go__concurrency_recv__int_95e97e5e(b.__hx_native)
		case <-hx_sel_ch_16:
			pickedB = int(int32((pickedB + 1)))
			go__concurrency_recv__int_95e97e5e(a.__hx_native)
		}
	}
	var v_7 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("unbiased="), hxrt.StdString((((pickedA > 0) && (pickedB > 0)) && (int((hxrt.Int32Wrap(pickedA) + hxrt.Int32Wrap(pickedB))) == 200)))))
	hxrt.Println(v_7)
}

func pickChan(ch *go___Chan) *go___Chan {
	evalCount = int(int32((evalCount + 1)))
	return ch
}

func pickValue(v int) int {
	evalCount = int(int32((evalCount + 1)))
	return v
}

func selectWithReturn(ch *go___Chan) *string {
	__hx_sel_ch_0 := ch
	var hx_sel_ch_17 chan *string
	if (__hx_sel_ch_0 != nil) && (__hx_sel_ch_0.__hx_native != nil) {
		hx_sel_ch_17 = __hx_sel_ch_0.__hx_native.(chan *string)
	}
	select {
	case msg := <-hx_sel_ch_17:
		return hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("returned:"), msg)
	default:
		return hxrt.StringFromLiteral("returned:default")
	}
}

func go__concurrency_makeChan(buffer int) any {
	if buffer > 0 {
		return make(chan any, buffer)
	}
	return make(chan any)
}

func go__concurrency_send(channel any, value any) {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return
	}
	sendValue := reflect.ValueOf(value)
	if !sendValue.IsValid() {
		sendValue = reflect.Zero(chanValue.Type().Elem())
	} else if !sendValue.Type().AssignableTo(chanValue.Type().Elem()) {
		if sendValue.Type().ConvertibleTo(chanValue.Type().Elem()) {
			sendValue = sendValue.Convert(chanValue.Type().Elem())
		} else {
			return
		}
	}
	chanValue.Send(sendValue)
}

func go__concurrency_trySend(channel any, value any) bool {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return false
	}
	sendValue := reflect.ValueOf(value)
	if !sendValue.IsValid() {
		sendValue = reflect.Zero(chanValue.Type().Elem())
	} else if !sendValue.Type().AssignableTo(chanValue.Type().Elem()) {
		if sendValue.Type().ConvertibleTo(chanValue.Type().Elem()) {
			sendValue = sendValue.Convert(chanValue.Type().Elem())
		} else {
			return false
		}
	}
	cases := []reflect.SelectCase{
		{Dir: reflect.SelectSend, Chan: chanValue, Send: sendValue},
		{Dir: reflect.SelectDefault},
	}
	chosen, _, _ := reflect.Select(cases)
	return chosen == 0
}

func go__concurrency_recv(channel any) any {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return nil
	}
	recvValue, _ := chanValue.Recv()
	if !recvValue.IsValid() {
		return nil
	}
	return recvValue.Interface()
}

func go__concurrency_recvOr(channel any, defaultValue any) any {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return defaultValue
	}
	cases := []reflect.SelectCase{
		{Dir: reflect.SelectRecv, Chan: chanValue},
		{Dir: reflect.SelectDefault},
	}
	chosen, recvValue, received := reflect.Select(cases)
	if chosen == 0 {
		if !received {
			return defaultValue
		}
		return recvValue.Interface()
	}
	return defaultValue
}

func go__concurrency_tryRecv(channel any) *go___Result {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("empty")))
	}
	cases := []reflect.SelectCase{
		{Dir: reflect.SelectRecv, Chan: chanValue},
		{Dir: reflect.SelectDefault},
	}
	chosen, recvValue, received := reflect.Select(cases)
	if chosen == 0 {
		if !received {
			return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("closed")))
		}
		return New_go___Result(recvValue.Interface(), nil)
	}
	return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("empty")))
}

func go__concurrency_close(channel any) {
	chanValue := reflect.ValueOf(channel)
	if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {
		return
	}
	chanValue.Close()
}

func go__concurrency_spawn(fn func()) {
	go fn()
}

func go__concurrency_makeChan___string_f613ccd0(buffer int) any {
	if buffer > 0 {
		return make(chan *string, buffer)
	}
	return make(chan *string)
}

func go__concurrency_setBuffer___string_f613ccd0(channel *go___Chan, buffer int) {
	if channel == nil {
		return
	}
	channel.__hx_native = go__concurrency_makeChan___string_f613ccd0(buffer)
}

func go__concurrency_newChan___string_f613ccd0(buffer int) *go___Chan {
	channel := New_go___Chan()
	go__concurrency_setBuffer___string_f613ccd0(channel, buffer)
	return channel
}

func go__concurrency_send___string_f613ccd0(channel any, value *string) {
	channel.(chan *string) <- value
}

func go__concurrency_trySend___string_f613ccd0(channel any, value *string) bool {
	select {
	case channel.(chan *string) <- value:
		return true
	default:
		return false
	}
}

func go__concurrency_recv___string_f613ccd0(channel any) *string {
	return <-channel.(chan *string)
}

func go__concurrency_recvOr___string_f613ccd0(channel any, defaultValue *string) *string {
	select {
	case value, received := <-channel.(chan *string):
		if !received {
			return defaultValue
		}
		return value
	default:
		return defaultValue
	}
}

func go__concurrency_tryRecv___string_f613ccd0(channel any) *go___Result {
	select {
	case value, received := <-channel.(chan *string):
		if !received {
			return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("closed")))
		}
		return New_go___Result(value, nil)
	default:
		return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("empty")))
	}
}

func go__concurrency_close___string_f613ccd0(channel any) {
	close(channel.(chan *string))
}

func go__concurrency_makeChan__float64_7c980e47(buffer int) any {
	if buffer > 0 {
		return make(chan float64, buffer)
	}
	return make(chan float64)
}

func go__concurrency_setBuffer__float64_7c980e47(channel *go___Chan, buffer int) {
	if channel == nil {
		return
	}
	channel.__hx_native = go__concurrency_makeChan__float64_7c980e47(buffer)
}

func go__concurrency_newChan__float64_7c980e47(buffer int) *go___Chan {
	channel := New_go___Chan()
	go__concurrency_setBuffer__float64_7c980e47(channel, buffer)
	return channel
}

func go__concurrency_send__float64_7c980e47(channel any, value float64) {
	channel.(chan float64) <- value
}

func go__concurrency_trySend__float64_7c980e47(channel any, value float64) bool {
	select {
	case channel.(chan float64) <- value:
		return true
	default:
		return false
	}
}

func go__concurrency_recv__float64_7c980e47(channel any) float64 {
	return <-channel.(chan float64)
}

func go__concurrency_recvOr__float64_7c980e47(channel any, defaultValue float64) float64 {
	select {
	case value, received := <-channel.(chan float64):
		if !received {
			return defaultValue
		}
		return value
	default:
		return defaultValue
	}
}

func go__concurrency_tryRecv__float64_7c980e47(channel any) *go___Result {
	select {
	case value, received := <-channel.(chan float64):
		if !received {
			return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("closed")))
		}
		return New_go___Result(value, nil)
	default:
		return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("empty")))
	}
}

func go__concurrency_close__float64_7c980e47(channel any) {
	close(channel.(chan float64))
}

func go__concurrency_makeChan__int_95e97e5e(buffer int) any {
	if buffer > 0 {
		return make(chan int, buffer)
	}
	return make(chan int)
}

func go__concurrency_setBuffer__int_95e97e5e(channel *go___Chan, buffer int) {
	if channel == nil {
		return
	}
	channel.__hx_native = go__concurrency_makeChan__int_95e97e5e(buffer)
}

func go__concurrency_newChan__int_95e97e5e(buffer int) *go___Chan {
	channel := New_go___Chan()
	go__concurrency_setBuffer__int_95e97e5e(channel, buffer)
	return channel
}

func go__concurrency_send__int_95e97e5e(channel any, value int) {
	channel.(chan int) <- value
}

func go__concurrency_trySend__int_95e97e5e(channel any, value int) bool {
	select {
	case channel.(chan int) <- value:
		return true
	default:
		return false
	}
}

func go__concurrency_recv__int_95e97e5e(channel any) int {
	return <-channel.(chan int)
}

func go__concurrency_recvOr__int_95e97e5e(channel any, defaultValue int) int {
	select {
	case value, received := <-channel.(chan int):
		if !received {
			return defaultValue
		}
		return value
	default:
		return defaultValue
	}
}

func go__concurrency_tryRecv__int_95e97e5e(channel any) *go___Result {
	select {
	case value, received := <-channel.(chan int):
		if !received {
			return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("closed")))
		}
		return New_go___Result(value, nil)
	default:
		return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral("empty")))
	}
}

func go__concurrency_close__int_95e97e5e(channel any) {
	close(channel.(chan int))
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
	case *hxrt.Function[func()]:
		return hxrt.ProjectFunction(source, func() *string {
			hxrt.FunctionCall(source)()
			return func(hx_value_1 any) *string {
				if hx_value_1 == nil {
					var hx_zero_2 *string
					return hx_zero_2
				}
				return hx_value_1.(*string)
			}(nil)
		})
	case *hxrt.Function[func() bool]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_3 any) *string {
				if hx_value_3 == nil {
					var hx_zero_4 *string
					return hx_zero_4
				}
				return hx_value_3.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() *string]:
		return source
	case *hxrt.Function[func() any]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_5 any) *string {
				if hx_value_5 == nil {
					var hx_zero_6 *string
					return hx_zero_6
				}
				return hx_value_5.(*string)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() hxrt.Anonymous]:
		return hxrt.ProjectFunction(source, func() *string {
			return func(hx_value_7 any) *string {
				if hx_value_7 == nil {
					var hx_zero_8 *string
					return hx_zero_8
				}
				return hx_value_7.(*string)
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
	case *hxrt.Function[func()]:
		return hxrt.ProjectFunction(source, func() bool {
			hxrt.FunctionCall(source)()
			return func(hx_value_1 any) bool {
				if hx_value_1 == nil {
					var hx_zero_2 bool
					return hx_zero_2
				}
				return hx_value_1.(bool)
			}(nil)
		})
	case *hxrt.Function[func() bool]:
		return source
	case *hxrt.Function[func() *string]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_3 any) bool {
				if hx_value_3 == nil {
					var hx_zero_4 bool
					return hx_zero_4
				}
				return hx_value_3.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() any]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_5 any) bool {
				if hx_value_5 == nil {
					var hx_zero_6 bool
					return hx_zero_6
				}
				return hx_value_5.(bool)
			}(hxrt.FunctionCall(source)())
		})
	case *hxrt.Function[func() hxrt.Anonymous]:
		return hxrt.ProjectFunction(source, func() bool {
			return func(hx_value_7 any) bool {
				if hx_value_7 == nil {
					var hx_zero_8 bool
					return hx_zero_8
				}
				return hx_value_7.(bool)
			}(hxrt.FunctionCall(source)())
		})
	default:
		hxrt.Throw(hxrt.StringFromLiteral("Invalid function value"))
		return nil
	}
}

func hx_recover_class_go___Result(value any) *go___Result {
	value = hxrt.ObjectSource(value)
	if value == nil {
		return nil
	}
	switch source := value.(type) {
	case *go___Result:
		return source
	default:
		return value.(*go___Result)
	}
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
