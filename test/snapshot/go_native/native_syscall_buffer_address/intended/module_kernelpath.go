package main

import (
	"bytes"
	"encoding/hex"
	"os"
	"path/filepath"
	"snapshot/hxrt"
	"strings"
	"syscall"
)

type I_BytesResult interface {
}

type BytesResult struct {
	__hx_this I_BytesResult
	value     []byte
	err       *hxrt.NativeErrorValue
}

func (self *BytesResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_BytesResult(value []byte, err *hxrt.NativeErrorValue) *BytesResult {
	return hx_init_BytesResult(hx_alloc_BytesResult(nil), value, err)
}

func hx_alloc_BytesResult(owner any) *BytesResult {
	self := &BytesResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_BytesResult)
	}
	return self
}

func hx_init_BytesResult(self *BytesResult, value []byte, err *hxrt.NativeErrorValue) *BytesResult {
	self.value = value
	self.err = err
	return self
}

func (self *BytesResult) HxClassName() string {
	return "BytesResult"
}

func KernelPath_expected() *string {
	cwd := func() *TextResult {
		hx_tuple_1, hx_tuple_2 := os.Getwd()
		return New_TextResult(hxrt.StdString(hx_tuple_1), hxrt.ImportNativeError(hx_tuple_2))
	}()
	if cwd.err != nil {
		return nil
	}
	resolved := func() *TextResult {
		hx_tuple_3, hx_tuple_4 := filepath.EvalSymlinks(*hxrt.StdString(cwd.text))
		return New_TextResult(hxrt.StdString(hx_tuple_3), hxrt.ImportNativeError(hx_tuple_4))
	}()
	var hx_if_5 *string
	if resolved.err == nil {
		hx_if_5 = resolved.text
	} else {
		hx_if_5 = nil
	}
	return hx_if_5
}

func KernelPath_install(value KernelPathPort) bool {
	KernelPath_port = value
	return true
}

var KernelPath_port KernelPathPort = nil

func KernelPath_query() *string {
	var selected KernelPathPort = KernelPath_port
	var hx_if_6 *string
	if selected == nil {
		hx_if_6 = nil
	} else {
		hx_if_6 = selected.workingDirectory()
	}
	return hx_if_6
}

func KernelPath_textBeforeNul(buffer []byte, nul byte) *string {
	length := bytes.IndexByte(buffer, nul)
	if length <= 0 {
		return nil
	}
	text := bytes.NewBuffer(buffer)
	text.Truncate(length)
	return hxrt.StdString(text.String())
}

func KernelPath_zeroBuffer(size int) []byte {
	decoded := func() *BytesResult {
		hx_tuple_7, hx_tuple_8 := hex.DecodeString(*hxrt.StdString(hxrt.StdString(strings.Repeat(*hxrt.StdString(hxrt.StringFromLiteral("00")), size))))
		return New_BytesResult(hx_tuple_7, hxrt.ImportNativeError(hx_tuple_8))
	}()
	if decoded.err != nil {
		hxrt.Throw(haxe__Exception_thrown(hxrt.StringFromLiteral("zero buffer")))
	}
	return decoded.value
}

type KernelPathPort interface {
	workingDirectory() *string
}

type I_OpenResult interface {
}

type OpenResult struct {
	__hx_this I_OpenResult
	file      *os.File
	err       *hxrt.NativeErrorValue
}

func (self *OpenResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_OpenResult(file *os.File, err *hxrt.NativeErrorValue) *OpenResult {
	return hx_init_OpenResult(hx_alloc_OpenResult(nil), file, err)
}

func hx_alloc_OpenResult(owner any) *OpenResult {
	self := &OpenResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_OpenResult)
	}
	return self
}

func hx_init_OpenResult(self *OpenResult, file *os.File, err *hxrt.NativeErrorValue) *OpenResult {
	self.file = file
	self.err = err
	return self
}

func (self *OpenResult) HxClassName() string {
	return "OpenResult"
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

type I_TextResult interface {
}

type TextResult struct {
	__hx_this I_TextResult
	text      *string
	err       *hxrt.NativeErrorValue
}

func (self *TextResult) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_TextResult(text *string, err *hxrt.NativeErrorValue) *TextResult {
	return hx_init_TextResult(hx_alloc_TextResult(nil), text, err)
}

func hx_alloc_TextResult(owner any) *TextResult {
	self := &TextResult{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_TextResult)
	}
	return self
}

func hx_init_TextResult(self *TextResult, text *string, err *hxrt.NativeErrorValue) *TextResult {
	self.text = text
	self.err = err
	return self
}

func (self *TextResult) HxClassName() string {
	return "TextResult"
}
