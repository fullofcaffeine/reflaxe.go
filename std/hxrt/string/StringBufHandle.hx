package hxrt.string;

/**
	What
	- Typed opaque binding for the growable storage of one `StringBuf`.

	Why
	- Go's `strings.Builder` storage cannot be represented as portable Haxe data,
	  and exposing it as `Dynamic` would erase the ownership boundary.

	How
	- Map directly to `hxrt.StringBufCell`; only `NativeStringBuf` operations
	  consume the handle while staged `StringBuf` owns the public API.
**/
@:go.import("hxrt")
@:go.package("hxrt")
@:go.name("StringBufCell")
extern class StringBufHandle {}
