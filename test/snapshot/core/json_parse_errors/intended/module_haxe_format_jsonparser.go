package main

import "snapshot/hxrt"

type I_haxe__format__JsonParser interface {
	doParse(fileName *string) any
	parseRec() any
	doParseRec() any
}

type haxe__format__JsonParser struct {
	__hx_this I_haxe__format__JsonParser
	str       *string
	pos       int
}

func (self *haxe__format__JsonParser) HxFunctionReceiver() any {
	return self.__hx_this
}

func New_haxe__format__JsonParser(str *string) *haxe__format__JsonParser {
	return hx_init_haxe__format__JsonParser(hx_alloc_haxe__format__JsonParser(nil), str)
}

func hx_alloc_haxe__format__JsonParser(owner any) *haxe__format__JsonParser {
	self := &haxe__format__JsonParser{}
	if owner == nil {
		self.__hx_this = self
	} else {
		self.__hx_this = owner.(I_haxe__format__JsonParser)
	}
	return self
}

func hx_init_haxe__format__JsonParser(self *haxe__format__JsonParser, str *string) *haxe__format__JsonParser {
	self.str = str
	self.pos = 0
	return self
}

func (self *haxe__format__JsonParser) doParse(fileName *string) any {
	text := self.str
	return hxrt.JsonParse(text)
}

func (self *haxe__format__JsonParser) parseRec() any {
	return self.doParse(nil)
}

func (self *haxe__format__JsonParser) doParseRec() any {
	return self.doParse(nil)
}

func (self *haxe__format__JsonParser) HxClassName() string {
	return "haxe.format.JsonParser"
}

func haxe__format__JsonParser_parse(str *string) any {
	return hxrt.JsonParse(str)
}
