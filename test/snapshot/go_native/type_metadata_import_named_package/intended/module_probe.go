package main

import (
	"os"
	"snapshot/hxrt"
)

func Probe_isSet(name *string) bool {
	return func() *bindings__os__LookupResult {
		hx_tuple_1, hx_tuple_2 := os.LookupEnv(*hxrt.StdString(name))
		return New_bindings__os__LookupResult(hxrt.StdString(hx_tuple_1), hx_tuple_2)
	}().found
}
