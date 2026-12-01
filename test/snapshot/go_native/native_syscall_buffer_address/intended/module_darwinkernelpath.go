//go:build darwin

package main

import (
	"os"
	"snapshot/hxrt"
	"syscall"
	"unsafe"
)

type I_DarwinKernelPath interface {
	workingDirectory() *string
}

type DarwinKernelPath struct {
	__hx_this I_DarwinKernelPath
}

func (self *DarwinKernelPath) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_DarwinKernelPath() *DarwinKernelPath {
	return hx_init_DarwinKernelPath(hx_alloc_DarwinKernelPath(nil))
}

func hx_alloc_DarwinKernelPath(owner any) *DarwinKernelPath {
	self := &DarwinKernelPath{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_DarwinKernelPath)
	}
	return self
}

func hx_init_DarwinKernelPath(self *DarwinKernelPath) *DarwinKernelPath {
	return self
}

func (self *DarwinKernelPath) workingDirectory() *string {
	opened := func() *OpenResult {
		hx_tuple_1, hx_tuple_2 := os.Open(*hxrt.StdString(hxrt.StringFromLiteral(".")))
		return New_OpenResult(hx_tuple_1, hxrt.ImportNativeError(hx_tuple_2))
	}()
	if opened.err != nil {
		return nil
	}
	buffer := KernelPath_zeroBuffer(1024)
	nul := buffer[0]
	result := func() *SyscallResult {
		hx_tuple_3, hx_tuple_4, hx_tuple_5 := syscall.Syscall(uintptr(syscall.SYS_FCNTL), opened.file.Fd(), uintptr(syscall.F_GETPATH), uintptr(unsafe.Pointer(unsafe.SliceData(buffer))))
		return New_SyscallResult(hx_tuple_3, hx_tuple_4, &hx_tuple_5)
	}()
	closed := hxrt.ImportNativeError(opened.file.Close())
	var hx_if_6 *string
	if (int(result.r1) == 0) && (closed == nil) {
		hx_if_6 = KernelPath_textBeforeNul(buffer, nul)
	} else {
		hx_if_6 = nil
	}
	return hx_if_6
}

func (self *DarwinKernelPath) HxClassName() string {
	return "DarwinKernelPath"
}

var DarwinKernelPath_installed bool = KernelPath_install(New_DarwinKernelPath())
