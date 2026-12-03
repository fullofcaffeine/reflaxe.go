package main

import (
	"snapshot/hxrt"
	"strconv"
	"time"
)

type I_AtoiResult interface {
}

type AtoiResult struct {
	__hx_this I_AtoiResult
	n         int
	err       *go___Error
}

func (self *AtoiResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_AtoiResult(n int, err *go___Error) *AtoiResult {
	return hx_init_AtoiResult(hx_alloc_AtoiResult(nil), n, err)
}

func hx_alloc_AtoiResult(owner any) *AtoiResult {
	self := &AtoiResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_AtoiResult)
	}
	return self
}

func hx_init_AtoiResult(self *AtoiResult, n int, err *go___Error) *AtoiResult {
	self.n = n
	self.err = err
	return self
}

func (self *AtoiResult) HxClassName() string {
	return "AtoiResult"
}

func main() {
	defer hxrt.ReportUncaughtException()
	ok := func() *AtoiResult {
		hx_tuple_1, hx_tuple_2 := strconv.Atoi(*hxrt.StdString(hxrt.StringFromLiteral("12")))
		return New_AtoiResult(hx_tuple_1, func(err interface{ Error() string }) *go___Error {
			if err == nil {
				return nil
			}
			return New_go___Error(hxrt.StringFromLiteral(err.Error()))
		}(hx_tuple_2))
	}()
	bad := func() *AtoiResult {
		hx_tuple_3, hx_tuple_4 := strconv.Atoi(*hxrt.StdString(hxrt.StringFromLiteral("nope")))
		return New_AtoiResult(hx_tuple_3, func(err interface{ Error() string }) *go___Error {
			if err == nil {
				return nil
			}
			return New_go___Error(hxrt.StringFromLiteral(err.Error()))
		}(hx_tuple_4))
	}()
	zone := func() *TimeZoneResult {
		hx_tuple_5, hx_tuple_6 := time.Now().Zone()
		return New_TimeZoneResult(hxrt.StdString(hx_tuple_5), hx_tuple_6)
	}()
	var v any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("atoi.ok="), ok.n), hxrt.StringFromLiteral(":")), hxrt.StdString((ok.err == nil))))
	hxrt.Println(v)
	var v_1 any = any(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("atoi.err="), hxrt.StdString((bad.err != nil))))
	hxrt.Println(v_1)
	var v_2 any = any(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringConcatStringPtr(hxrt.StringFromLiteral("zone.typed="), hxrt.StdString((hxrt.StringLengthStringPtr(zone.name) >= 0))), hxrt.StringFromLiteral(":")), hxrt.StdString((zone.offset >= -86400))))
	hxrt.Println(v_2)
}

type I_TimeZoneResult interface {
}

type TimeZoneResult struct {
	__hx_this I_TimeZoneResult
	name      *string
	offset    int
}

func (self *TimeZoneResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_TimeZoneResult(name *string, offset int) *TimeZoneResult {
	return hx_init_TimeZoneResult(hx_alloc_TimeZoneResult(nil), name, offset)
}

func hx_alloc_TimeZoneResult(owner any) *TimeZoneResult {
	self := &TimeZoneResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_TimeZoneResult)
	}
	return self
}

func hx_init_TimeZoneResult(self *TimeZoneResult, name *string, offset int) *TimeZoneResult {
	self.name = name
	self.offset = offset
	return self
}

func (self *TimeZoneResult) HxClassName() string {
	return "TimeZoneResult"
}
