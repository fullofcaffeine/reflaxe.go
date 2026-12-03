package main

import "snapshot/hxrt"

type Color struct {
	tag    int
	params []any
}

func (self *Color) HxEnumValue() (string, []any) {
	return [2]string{"Red", "RGB"}[self.tag], self.params
}

var Color_Red *Color = &Color{tag: 0}

func Color_RGB(r int, g int, b int) *Color {
	enumValue := &Color{tag: 1}
	enumValue.params = []any{r, g, b}
	return enumValue
}

func isSome(value *Color) int {
	if value == nil {
		return 0
	}
	return 1
}

func main() {
	defer hxrt.ReportUncaughtException()
	red := Color_Red
	rgb := Color_RGB(1, 2, 3)
	var v any = any(isSome(red))
	hxrt.Println(v)
	var v_1 any = any(isSome(rgb))
	hxrt.Println(v_1)
}
