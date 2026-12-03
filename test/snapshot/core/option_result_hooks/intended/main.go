package main

import "snapshot/hxrt"

type Maybe struct {
	tag    int
	params []any
}

func (self *Maybe) HxEnumValue() (string, []any) {
	return [2]string{"None", "Some"}[self.tag], self.params
}

var Maybe_None *Maybe = &Maybe{tag: 0}

func Maybe_Some(value any) *Maybe {
	enumValue := &Maybe{tag: 1}
	enumValue.params = []any{value}
	return enumValue
}

type Res struct {
	tag    int
	params []any
}

func (self *Res) HxEnumValue() (string, []any) {
	return [2]string{"Ok", "Err"}[self.tag], self.params
}

func Res_Ok(value any) *Res {
	enumValue := &Res{tag: 0}
	enumValue.params = []any{value}
	return enumValue
}

func Res_Err(error any) *Res {
	enumValue := &Res{tag: 1}
	enumValue.params = []any{error}
	return enumValue
}

func main() {
	defer hxrt.ReportUncaughtException()
	var v any = any(unwrapOr(Maybe_Some(7), 0))
	hxrt.Println(v)
	var v_1 any = any(unwrapOr(Maybe_None, 5))
	hxrt.Println(v_1)
	var v_2 any = any(render(Res_Ok(9)))
	hxrt.Println(v_2)
	var v_3 any = any(render(Res_Err(hxrt.StringFromLiteral("bad"))))
	hxrt.Println(v_3)
}

func render(res *Res) *string {
	var hx_switch_1 *string
	switch res.tag {
	case 0:
		_g := res.params[0].(int)
		v := _g
		hx_switch_1 = hxrt.StdString(v)
	case 1:
		_g_1 := func(hx_value_2 any) *string {
			if hx_value_2 == nil {
				var hx_zero_3 *string
				return hx_zero_3
			}
			return hx_value_2.(*string)
		}(res.params[0])
		e := _g_1
		hx_switch_1 = e
	}
	return hx_switch_1
}

func unwrapOr(value *Maybe, fallback int) int {
	var hx_switch_4 int
	switch value.tag {
	case 0:
		hx_switch_4 = fallback
	case 1:
		_g := value.params[0].(int)
		v := _g
		hx_switch_4 = v
	}
	return hx_switch_4
}
