package main

import "snapshot/hxrt"

func Reflect_compare(a any, b any) int {
	return hxrt.ReflectCompare(a, b)
}

func Reflect_field(o any, field *string) any {
	if hxrt.AnyEqualsNull(o) {
		return nil
	}
	var typeValue any = reflaxe__go___internal__CompilerReflect_typeField(o, field)
	if !hxrt.AnyEqualsNull(typeValue) || reflaxe__go___internal__CompilerReflect_hasTypeField(o, field) {
		return typeValue
	}
	nativeField := hxrt.ReflectLookupField(o, field)
	if nativeField.Found {
		return nativeField.Value
	}
	builtinMember := hxrt.ReflectLookupBuiltin(o, field)
	if builtinMember.Found {
		return builtinMember.Value
	}
	var generatedField any = reflaxe__go___internal__CompilerReflect_generatedField(o, field)
	if !hxrt.AnyEqualsNull(generatedField) || reflaxe__go___internal__CompilerReflect_hasGeneratedField(o, field) {
		return generatedField
	}
	var generatedMethod any = reflaxe__go___internal__CompilerReflect_generatedMethod(o, field)
	if !hxrt.AnyEqualsNull(generatedMethod) {
		return generatedMethod
	}
	nativeMethod := hxrt.ReflectLookupMethod(o, field)
	var hx_if_1 any
	if nativeMethod.Found {
		hx_if_1 = nativeMethod.Value
	} else {
		hx_if_1 = nil
	}
	return hx_if_1
}

func Reflect_setField(o any, field *string, value any) {
	if hxrt.AnyEqualsNull(o) {
		hxrt.Throw(haxe__Exception_thrown(hxrt.StringFromLiteral("Null Access")))
	}
	if hxrt.ReflectSetField(o, field, value) {
		return
	}
	reflaxe__go___internal__CompilerReflect_setGeneratedField(o, field, value)
}
