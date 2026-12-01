//go:build linux

package main

import (
	"syscall"
	"unsafe"
)

type I_LinuxKernelPath interface {
	workingDirectory() *string
}

type LinuxKernelPath struct {
	__hx_this I_LinuxKernelPath
}

func (self *LinuxKernelPath) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_LinuxKernelPath() *LinuxKernelPath {
	return hx_init_LinuxKernelPath(hx_alloc_LinuxKernelPath(nil))
}

func hx_alloc_LinuxKernelPath(owner any) *LinuxKernelPath {
	self := &LinuxKernelPath{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_LinuxKernelPath)
	}
	return self
}

func hx_init_LinuxKernelPath(self *LinuxKernelPath) *LinuxKernelPath {
	return self
}

func (self *LinuxKernelPath) workingDirectory() *string {
	buffer := KernelPath_zeroBuffer(4096)
	nul := buffer[0]
	syscall.RawSyscall(uintptr(syscall.SYS_GETCWD), uintptr(unsafe.Pointer(unsafe.SliceData(buffer))), uintptr(len(buffer)), uintptr(0))
	return KernelPath_textBeforeNul(buffer, nul)
}

func (self *LinuxKernelPath) HxClassName() string {
	return "LinuxKernelPath"
}

var LinuxKernelPath_installed bool = KernelPath_install(New_LinuxKernelPath())
