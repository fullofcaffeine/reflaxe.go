/*
 * Copyright (C)2005-2019 Haxe Foundation
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 */

import hxrt.string.NativeStringBuf;
import hxrt.string.StringBufHandle;

/**
	A String buffer is an efficient way to build a big string by appending small
	elements together.

	Unlike String, an instance of StringBuf is not immutable in the sense that
	it can be passed as argument to functions which modify it by appending more
	values.

	What:
	- Implements the standard `StringBuf` API over a growable runtime buffer.

	Why:
	- The mainstream Haxe stdlib implementation cannot be used unchanged on
	  `haxe.go`: it stores a `String` and appends with `b += x`. A Go string is
	  immutable, so every add copied the whole content, and building a long
	  string took quadratic time (haxe_go-n4ck).

	How:
	- `NativeStringBuf` appends to a Go `strings.Builder`, which grows by
	  doubling, so each add costs amortized constant time. Haxe source keeps the
	  library rules of the generic class: `add` converts with `Std.string`, so
	  null appends `"null"`; `addSub` appends `String.substr`, including its
	  handling of ranges outside the string; `addChar` appends what
	  `String.fromCharCode` returns.
	- Every member stays `inline`, as in the generic class, so Haxe can still
	  replace a buffer that does not escape with a local handle.
	- `@:dce` lets Haxe drop the members, and the class, that a program never
	  reaches. Haxe's default `--dce std` trims only files under Haxe's own
	  standard-library directory, so without it this staged override counted as
	  user code: every program that inlined a buffer also emitted an unused
	  `StringBuf` class with all its methods.
	- `@:coreApi` checks the public API against the core declaration.
**/
@:coreApi
@:dce
class StringBuf {
	var b:StringBufHandle;

	/**
		The length of `this` StringBuf in characters.
	**/
	public var length(get, never):Int;

	/**
		Creates a new StringBuf instance.

		This may involve initialization of the internal buffer.
	**/
	public inline function new():Void {
		b = NativeStringBuf.create();
	}

	inline function get_length():Int {
		return NativeStringBuf.length(b);
	}

	/**
		Appends the representation of `x` to `this` StringBuf.

		The exact representation of `x` may vary per platform. To get more
		consistent behavior, this function should be called with
		Std.string(x).

		If `x` is null, the String "null" is appended.
	**/
	public inline function add<T>(x:T):Void {
		NativeStringBuf.add(b, Std.string(x));
	}

	/**
		Appends the character identified by `c` to `this` StringBuf.

		If `c` is negative or has another invalid value, the result is
		unspecified.
	**/
	public inline function addChar(c:Int):Void {
		NativeStringBuf.addChar(b, c);
	}

	/**
		Appends a substring of `s` to `this` StringBuf.

		This function expects `pos` and `len` to describe a valid substring of
		`s`, or else the result is unspecified. To get more robust behavior,
		`this.add(s.substr(pos,len))` can be used instead.

		If `s` or `pos` are null, the result is unspecified.

		If `len` is omitted or null, the substring ranges from `pos` to the end
		of `s`.
	**/
	public inline function addSub(s:String, pos:Int, ?len:Int):Void {
		NativeStringBuf.add(b, len == null ? s.substr(pos) : s.substr(pos, len));
	}

	/**
		Returns the content of `this` StringBuf as String.

		The buffer is not emptied by this operation.
	**/
	public inline function toString():String {
		return NativeStringBuf.toString(b);
	}
}
