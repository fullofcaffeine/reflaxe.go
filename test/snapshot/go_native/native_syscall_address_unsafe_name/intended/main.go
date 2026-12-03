package main

import (
	"bytes"
	"snapshot/hxrt"
	"syscall"
	"unsafe"
)

func main() {
	defer hxrt.ReportUncaughtException()
	fromParameter := write(bytes.NewBufferString(*hxrt.StdString(hxrt.StringFromLiteral("parameter:ok\n"))).Bytes())
	unsafe_local := 4
	text := bytes.NewBufferString(*hxrt.StdString(hxrt.StringFromLiteral("local:ok\n"))).Bytes()
	result := func() *SyscallResult {
		hx_tuple_1, hx_tuple_2, hx_tuple_3 := syscall.Syscall(uintptr(syscall.SYS_WRITE), uintptr(1), uintptr(unsafe.Pointer(unsafe.SliceData(text))), uintptr(len(text)))
		return New_SyscallResult(hx_tuple_1, hx_tuple_2, &hx_tuple_3)
	}()
	var v any = any(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringConcatStringPtr(hxrt.StringConcatAny(hxrt.StringFromLiteral("written="), fromParameter), hxrt.StringFromLiteral(",")), int(result.r1)), hxrt.StringFromLiteral(" unsafe=")), unsafe_local))
	hxrt.Println(v)
}

func write(unsafe_local []byte) int {
	result := func() *SyscallResult {
		hx_tuple_4, hx_tuple_5, hx_tuple_6 := syscall.Syscall(uintptr(syscall.SYS_WRITE), uintptr(1), uintptr(unsafe.Pointer(unsafe.SliceData(unsafe_local))), uintptr(len(unsafe_local)))
		return New_SyscallResult(hx_tuple_4, hx_tuple_5, &hx_tuple_6)
	}()
	return int(result.r1)
}

type I_SyscallResult interface {
}

type SyscallResult struct {
	__hx_this I_SyscallResult
	r1        uintptr
	r2        uintptr
	err       *syscall.Errno
}

func (self *SyscallResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_SyscallResult(r1 uintptr, r2 uintptr, err *syscall.Errno) *SyscallResult {
	return hx_init_SyscallResult(hx_alloc_SyscallResult(nil), r1, r2, err)
}

func hx_alloc_SyscallResult(owner any) *SyscallResult {
	self := &SyscallResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_SyscallResult)
	}
	return self
}

func hx_init_SyscallResult(self *SyscallResult, r1 uintptr, r2 uintptr, err *syscall.Errno) *SyscallResult {
	self.r1 = r1
	self.r2 = r2
	self.err = err
	return self
}

func (self *SyscallResult) HxClassName() string {
	return "SyscallResult"
}
