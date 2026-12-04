# goextern (Go -> Haxe extern generator)

`tools/goextern` is a deterministic generator that inspects a Go package using
`go/packages` + `go/types` and emits Haxe externs compatible with `reflaxe.go`.

## Why

- Reduces manual extern authoring for Go interop surfaces.
- Keeps extern generation reproducible (sorted symbols, stable file layout).
- Establishes the foundation for fixture-based drift checks in CI.

## Quick Usage

Generate externs for a Go package:

```bash
npm run dev:goextern -- --package fmt
```

Custom output root and Haxe package prefix:

```bash
npm run dev:goextern -- --package context --out gen/goextern --haxe-package goextern
```

Resolve a package from another Go module without changing that module:

```bash
npm run dev:goextern -- --package example.com/app/api --dir ../app
```

Pass one exact Go import path. Relative and wildcard package patterns are not
accepted because the import path is part of the generated ownership identity.

Print generated files without writing to disk:

```bash
npm run dev:goextern -- --package time --stdout
```

Write a report that explains every `Dynamic` fallback:

```bash
npm run dev:goextern -- --package fmt --dynamic-report test/.test-cache/goextern-fmt-dynamic.json
```

## Native error identity

The default `--error-representation legacy` maps Go errors to `go.Error`.
This type captures the error message when the native call returns.
Its constructor, `message` field, and `toString()` method keep their existing behavior.
A `go.Error` passed to a native call becomes a new Go error with the same text.
This includes each value of a variadic `...error` parameter, such as `errors.Join`.
A null `go.Error` becomes a nil interface, so `errors.Join` skips it.
Because each crossing makes a copy, `errors.Is` cannot match a `go.Error` value.

For bindings that need native error types or wrapped causes, select the native representation:

```bash
npm run dev:goextern -- --package context --error-representation native --out gen/native-context
```

This option maps Go errors to `go.NativeError`, including error results inside tuples.
The compiler retains the original native error and returns that same value to native calls.
Transport does not call `Error()`, `Unwrap()`, `Is()`, or `As()`.
The `text()` method calls the original `Error()` method explicitly.

A nil Go error interface becomes Haxe `null`.
A non-nil interface that contains a nil pointer remains a non-null `NativeError`.
This distinction survives storage in Haxe generic fields.
Two Haxe carriers can contain the same native error, so carrier equality does not establish native identity.
Use precise externs for native matching operations, such as `errors.Is`.

The generator does not emit package-level variables.
An authored extern can bind a Go error variable, such as `io.EOF`, as a static var of type `NativeError`:

```haxe
@:go.import("io")
extern class IoVars {
	@:go.name("EOF") public static var eof(default, never):go.NativeError;
}
```

A read of the variable keeps the original value, so `errors.Is(error, io.EOF)` matches.
A write gives Go the original value again.
A static var that binds a Go package variable of a named value type, such as `image.ZP`, uses `@:go.valueField`.

The ownership manifest records the selected representation.
Older manifests retain the legacy representation.
Regeneration rejects a representation change for an existing output tree.
For a different representation, select a fresh output directory and migrate the consuming declarations explicitly.

The generator reports unsupported error collections and pointers as explicit fallback boundaries.
For example, a native `[]error` cannot use the same storage as `NativeSlice<NativeError>`.
Callback declaration generation retains its existing fallback report.
Precise authored callback externs can use `NativeError` at their argument and result boundaries.
Native error transport retains the Go 1.22 minimum; `errors.AsType` requires Go 1.26.

## Output Layout

By default, the Haxe package `goextern` is written under:

```text
gen/goextern/<sanitized Go import path>/
```

Examples:

- `fmt` -> `gen/goextern/fmt/*.hx`
- `context` -> `gen/goextern/context/*.hx`
- `github.com/foo/bar` -> `gen/goextern/github_com/foo/bar/*.hx`

The output path matches the declared Haxe package. The `@:go.import` metadata
keeps the original Go import path without changes. Add `gen` to the Haxe class
path when you use the default output and package prefix.

## What It Emits

- One extern class per supported exported named type in the root package.
- One Haxe `typedef` per supported exported Go alias.
- Externs for supported named dependency types that the root API reaches.
- Exported fields on named structs when their types preserve the exact Go ABI.
- One package static extern class (`<PkgName>Pkg`) for exported package-level functions.
- Metadata for compiler lowering:
  - `@:go.import("<path>")`
  - `@:go.package("<name>")`
  - `@:go.name("<symbol>")`
  - `@:go.struct` (on concrete Go structs with zero-value construction)
  - `@:go.valueType` (on named Go scalar types represented by extern classes)
  - `@:go.valueField` (a native named value stored in a struct field)
  - `@:go.valueArgs("0,2")` (zero-based parameters passed as named Go values)
  - `@:go.valueReturn` (one named Go value returned through a pointer-backed Haxe extern)
  - `@:go.tupleValueResults("0")` (tuple results returned as named Go values)
  - `@:go.valueError` (when the extern returns Go `(T,error)` and the Haxe return type is `go.Result<T>`)

Haxe keeps extern classes pointer-backed. This lets code mutate concrete Go
struct fields and gives named Go scalar types one precise carrier. The value-ABI
metadata entries are generated implementation details: the compiler dereferences
only the named value parameters and takes the address of only the named single
or tuple results. A marked field write copies the named value from its non-null
Haxe carrier. A marked field read evaluates its receiver once and returns an
independent copy, so later field writes do not change the earlier result.
Unmarked pointer fields retain their aliases. Do not add value metadata to
pointer fields, pointer parameters or pointer results. A nullable or unrelated
field type cannot use `@:go.valueField`; the compiler rejects that declaration.
As with named value arguments, callers must supply a non-null carrier for a
native value field. A null carrier is not a native zero value.

## Determinism Contract

- The generator uses the exact Go import path and declaration name as identity.
- The root emits all exported types and package functions.
- A dependency emits only reachable exported types and their supported methods.
- A dependency package function requires a separate root invocation.
- Recursive named types terminate and use stable references.
- Symbols, methods, files, diagnostics, and manifests use stable sort keys.
- The same invocation produces the same bytes when its Go package graph is unchanged.

Each root owns its files through `.goextern/roots/<root-key>.json`. Two roots can
own the same file only when its bytes are equal. The generator does not change
an unowned file or a modified owned file. It removes a stale file only after
the final owner releases that file.

Run one generator process at a time for an output tree. The ownership manifest
does not coordinate concurrent writers.

A successful write reports its precision:

```text
generated 17 files across 4 packages; precision=exact; fallbacks=0; out=gen/goextern
```

The value is `precision=partial` when the fallback report is not empty.

The generator stops before a write for these graph and ownership errors:

- `package_load_failed`: Go did not load the selected root package.
- `haxe_package_collision`: two Go paths map to the same Haxe package.
- `output_path_collision`: two declarations map to the same output path.
- `go_import_alias_required`: two Go packages require the same Go qualifier.
- `owned_output_conflict`: two roots plan different bytes for one owned path.
- `owned_output_modified`: a person or another tool changed an owned file.
- `unowned_output_conflict`: an unowned file already uses the planned path.
- `invalid_ownership_manifest`: an existing ownership record is malformed.
- `unsafe_output_path`: a path escapes the root or crosses a symbolic link.

## Implementation Note

The tool imports `golang.org/x/tools/go/packages` and `go/types`.
For deterministic/offline bootstrap, this repository currently vendors a minimal
`go/packages` compatibility implementation under:

`tools/goextern/third_party/golang.org/x/tools/go/packages`

The compatibility layer asks the selected Go toolchain for read-only export data.
It honors the caller's module directory, so local module packages and their typed
dependencies can be inspected without editing `go.mod` or creating `go.sum`.

## Current Type-Mapping Scope

The generator intentionally starts conservative:

- `bool` -> `Bool`
- `int64` -> `go.NativeInt64`, `byte` (`uint8`) -> `go.NativeByte`, `uintptr` -> `go.NativeUintptr`, `uint32` -> `go.NativeUint32`, `uint16` -> `go.NativeUint16`, `uint` -> `go.NativeUint` (see [Exact native scalar carriers](#exact-native-scalar-carriers))
- other integer scalars -> `Int`
- floating scalars -> `Float`
- `string` -> `String`
- slices -> `go.NativeSlice<T>`
- fixed-size Go arrays -> `Dynamic` (`fixed_array`) until their length-bearing ABI has a typed facade
- map with string keys -> `haxe.DynamicAccess<T>`
- exported fields on named structs -> writable Haxe fields with exact `@:go.name` selectors
- supported multi-return signatures -> generated tuple carrier classes
- supported external named types -> fully qualified Haxe types and reachable dependency externs
- unsupported/complex boundaries -> `Dynamic`

Generated named structs have a zero-argument constructor. `haxe.go` lowers it
to an addressed Go composite literal such as `&image.Point{}`. This creates the
ordinary Go zero value; it does not call or invent a package constructor.

The generator emits an exported, non-embedded field only when its complete Go
ABI has an exact Haxe type. The exact set includes `bool`, `int`, `int64`,
`byte`, `uintptr`, `uint32`, `uint16`, `uint`, `float64`, `string`, safe native
slices, named interfaces, and pointers to supported named values. These named types can belong to the root or a dependency package.

Unexported fields stay private to Go. The generator omits unsupported fields
and records each omission in the fallback report. Examples include embedded
fields, maps, width-changing scalars, and pointers without a named carrier.

Generated tuple carrier pattern:

- Go can return multiple values, for example `time.Time.Zone() (name string, offset int)`.
- Haxe functions return one value, so `goextern` generates a small carrier class such as `TimeZoneResult`.
- The extern method is marked with `@:go.tupleReturn`.
- `haxe.go` lowers the call into the carrier and converts common native Go values, such as Go `string` and Go `error`, into the Haxe-facing representation.
- Tuple carriers are generated when every result value maps without `Dynamic`.
- Exact results include scalars, slices, `error`, and supported named dependency types.
- If any result value cannot be typed honestly yet, the method still returns `Dynamic`.

First-class `(T,error)` interop pattern:

- Declare extern methods with return type `go.Result<T>`.
- Add `@:go.valueError` to the method metadata.
- Compiler lowering wraps the Go multi-return call into `go.Result<T>` automatically.
- See `examples/interop_smoke` and `test/semantic_diff/go_value_error_result_contract`.

Native pointer destinations:

- Use `go.NativePointer<Int>`, `go.NativePointer<String>`, or
  `go.NativePointer<Bool>` when a Go API writes through `*int`, `*string`, or
  `*bool`. For example, `fmt.Sscan` accepts destinations through `...any`.
- Use `go.NativePointer<go.NativeAnyMap>` (Go `*map[string]any`) when a Go
  decoder such as `json.Unmarshal` fills a map through its address. See
  [Reading native `any` data](#reading-native-any-data).
- `NativePointer.of(value)` copies the value into its own addressable Go storage;
  `pointer.get()` reads the value after the native call. It does not change the
  Haxe local that supplied the initial value. A String read is a detached
  snapshot. A native map is a Go reference, so the storage holds the same map:
  a decoder that adds entries to a non-nil map adds them to that map, and one
  that replaces the map, for example with nil for JSON `null`, changes only the
  storage. Read the decoded map with `get()`.
- Call `of` and `get` directly. Their method values, other element types, and
  nullable scalar elements are not supported.
- Declare the `...any` parameter that receives the destinations as
  `haxe.Rest<go.NativeAny>`, as the next part describes.

Typed `...any` parameters:

Go code passes SQL arguments and scan destinations through `...any`, as in
`db.Exec(query, nil, title, int64(n))` and `rows.Scan(&count, &title)`. An
extern parameter typed `haxe.Rest<Dynamic>` accepts any Haxe value, and each
value keeps its Haxe form: a null String arrives as the text `"null"`, so a
write cannot bind SQL `NULL`. Declare the parameter as
`haxe.Rest<go.NativeAny>` instead. Each argument then converts through a
`go.NativeAny` constructor, and Go receives the value that Go code passes:

| Haxe argument | Go value |
| --- | --- |
| `NativeAny.nil()` | `nil` |
| `String` | `string`; a null String is `"null"` |
| `Int`, `Float`, `Bool` | `int`, `float64`, `bool` |
| `go.NativeInt64` | the exact `int64` |
| `go.NativePointer<Int>`, `<String>`, `<Bool>`, `<go.NativeAnyMap>` | the same `*int`, `*string`, `*bool` or `*map[string]any` |
| `NativeAny.ofValue(t)` | the Go value of a precise extern value type, such as `time.Time` |
| `go.NativeAnyMap`, `go.NativeSlice<go.NativeAny>`, `go.NativeStringSlice` | `map[string]any`, `[]any`, `[]string` |

```haxe
import go.NativeAny;
import go.NativePointer;

@:go.import("fmt")
extern class NativeFmt {
	// func Sprintf(format string, a ...any) string
	@:go.name("Sprintf") static function sprintf(format:String, values:haxe.Rest<NativeAny>):String;

	// func Sscan(str string, a ...any) (n int, err error)
	@:go.name("Sscan") static function sscan(input:String, destinations:haxe.Rest<NativeAny>):Void;
}

static function bind(text:Null<String>):NativeAny {
	return text == null ? NativeAny.nil() : text;  // Go nil, or a Go string
}

NativeFmt.sprintf("%T %T", bind(null), bind("open"));  // "<nil> string"
final count = NativePointer.of(0);
final word = NativePointer.of("");
NativeFmt.sscan("42 answer", count, word);              // Go writes through *int and *string
count.get();                                            // 42
```

- Use `NativeAny.nil()` for Go `nil`, such as SQL `NULL`. A null String is
  the text `"null"`, as at every Go `string` parameter.
- The generated Go passes one `[]any{...}` literal, in argument order, as
  `fmt.Sscan(input, []any{count, word}...)`. A spread `...values` of an
  `Array<go.NativeAny>` passes a copy of its values.
- The compiler refuses three arguments that no constructor converts, because
  Go would receive their Haxe form: a `Dynamic` value (a String in a `Dynamic`
  is a `*string`), an `Any` value, and a value cast to `go.NativeAny` from
  another type (`cast item` passes the Haxe class pointer). It also refuses a
  spread of a `Dynamic` value, which failed only at run time before. Haxe
  typing refuses every other type that has no constructor, such as
  `haxe.Int64` or a Haxe class.
- The check covers each argument expression written at the extern call. A
  `Dynamic` value inside a conditional branch, or one that became a
  `go.NativeAny` earlier, for example at a `go.NativeAny` parameter of a Haxe
  function, still keeps its Haxe form; convert typed values instead.
- `goextern` still generates `haxe.Rest<Dynamic>` for a Go `...any`
  parameter. Write the precise extern yourself to use `go.NativeAny`.
- Evidence: `test/snapshot/go_native/native_any_rest` and the
  `test/snapshot/negative/native_any_rest_*` cases.

Strings at `any` parameters:

- A Haxe `String`, or a value of an abstract over `String`, passed to an
  imported extern parameter typed `Dynamic` or `Any` (Go `any`) arrives as a Go
  `string`, as it does through `...any`. A null String arrives as `"null"`, as
  it does at a Go `string` parameter. For Go `nil`, type the parameter
  `go.NativeAny` or `haxe.Rest<go.NativeAny>` and pass `NativeAny.nil()`.
- The conversion follows the argument's static type. A string held in a
  `Dynamic` value, or inside an Array or anonymous object, keeps its Haxe
  carrier (`*string`). Build such data with `go.NativeAnyMap` instead.
- `@:go.import` and `@:go.name` on an `extern abstract` over `String` do not
  name a Go type; its values are Haxe strings. Declare a named Go type such as
  `json.Number` as a `@:go.valueType extern class`.

Native `any` data:

Go APIs such as `text/template` and `encoding/json` read their data through
reflection. Haxe values keep their Haxe carriers inside `Dynamic`: a String
field of an anonymous object is a `*string`, and a Haxe class has no exported Go
fields. Use `go.NativeAnyMap` (Go `map[string]any`) and `go.NativeAny` (one Go
value in an `any`) to build the data that Go code would build:

```haxe
import go.NativeAnyMap;
import go.NativeStringSlice;

final issue = new NativeAnyMap();
issue.set("Title", title);                                   // Go string
issue.set("Priority", priority);                             // Go int
issue.set("Labels", NativeStringSlice.fromArray(labels));    // Go []string
final data = new NativeAnyMap();
data.set("IssueID", issueId);
data.set("Issue", issue);                                    // nested map
template.execute(writer, data);  // extern parameter typed go.NativeAny
```

- `set(key, value)` stores the key as a Go `string`. The value is a
  `go.NativeAny`, and its implicit casts store a Go `string`, `int`, `float64`,
  `bool`, exact `int64` (`go.NativeInt64`), the pointer of a
  `go.NativePointer<T>`, `map[string]any` (`NativeAnyMap`), `[]any`
  (`go.NativeSlice<go.NativeAny>`) or `[]string` (`go.NativeStringSlice`).
  `NativeAny.ofFloat(2)` stores `float64`, and `NativeAny.nil()` stores Go
  `nil`.
- A template reads `.Issue.Title` from key `"Title"` of the map stored under
  `"Issue"`; `printf`, `eq`, `range`, `index`, `len`, `%T` and missing keys
  behave as for Go data. `%T` of a map is `map[string]interface {}`, so a value
  that Go code stores as a first-party named or struct type, such as
  `*types.Issue`, prints a different `%T`.
- `NativeAny.ofValue(value)` stores the Go value of a precise extern value
  type: a `@:go.struct` extern such as `time.Time`, or a `@:go.valueType`
  extern such as `time.Duration` or a named Go string type. These externs are
  pointer-backed in Haxe, and a `Dynamic` value keeps the pointer, so `%T`
  printed `*time.Time` and `eq` failed on a named string. `ofValue` lowers to
  the Go dereference (`*t`), so the `any` holds a copy with the Go type and
  its methods:

  ```haxe
  final created = TimePkg.unix(seconds, 0).utc();  // GoTime, a @:go.struct extern
  issue.set("CreatedAt", NativeAny.ofValue(created));
  // {{.CreatedAt.Year}} prints 2026, {{printf "%T" .CreatedAt}} prints time.Time,
  // and encoding/json writes "2026-11-25T12:00:00Z".
  ```

  The argument's static type must be the extern class itself; the compiler
  rejects other types, including `Null<T>`. A null carrier is not a Go zero
  value and fails with Go's nil pointer dereference. `ofValue` is an explicit
  call, not an implicit cast.
- Call the constructors and the `NativeAnyMap` methods directly; method values
  are not supported.

#### Reading native `any` data

Go decoders such as `encoding/json` and `gopkg.in/yaml.v3` fill a
`map[string]interface{}`, and Go code reads it with a comma-ok index and a
comma-ok type assertion. `go.NativeAnyMap` and `go.NativeAny` have the same
reads, with typed results:

| Go | Haxe | Result |
| --- | --- | --- |
| `var root map[string]interface{}` and `&root` | `NativePointer.of((null : NativeAnyMap))` | `go.NativePointer<go.NativeAnyMap>` (`*map[string]any`) |
| `_, ok := m[key]` | `m.exists(key)` | `Bool`; true also for a stored nil |
| `m[key]` | `m.get(key)` | `go.NativeAny`; Go nil for an absent key |
| `s, ok := val.(string)` | `val.asString()` | `Null<String>`; null unless the value is a Go `string` |
| `n, ok := val.(map[string]interface{})` | `val.asMap()` | `Null<go.NativeAnyMap>`; the stored map itself, not a copy |
| `val == nil` | `val == null` | `Bool` |

This port of a Go function that decodes JSON and reads one key has no
`Dynamic` or `Any`:

```haxe
@:go.import("encoding/json") @:go.package("json")
extern class JsonPkg {
	// json.Unmarshal(data []byte, v any) error; Go accepts the map's address as v.
	@:go.name("Unmarshal")
	static function unmarshal(data:NativeSlice<NativeByte>, target:NativePointer<NativeAnyMap>):Null<NativeError>;
}

@:go.import("fmt") @:go.package("fmt")
extern class FmtPkg {
	// fmt.Sprint with one operand formats it with %v.
	@:go.name("Sprint") static function sprint(value:NativeAny):String;
}

static function value(data:NativeSlice<NativeByte>, key:String):String {
	final root = NativePointer.of((null : NativeAnyMap)); // var root map[string]interface{}
	if (JsonPkg.unmarshal(data, root) != null)            // json.Unmarshal(data, &root)
		return "";
	final map = root.get();
	if (!map.exists(key))                                 // val, ok := root[key]; if !ok
		return "";
	final found = map.get(key);
	final text = found.asString();                        // if s, ok := val.(string); ok
	return text != null ? text : FmtPkg.sprint(found);    // fmt.Sprintf("%v", val)
}
```

- `exists` and `get` read a null (nil) map as an empty map, as Go does.
  `set` on a nil map fails as in Go.
- `get` gives the same Go nil for an absent key and for a stored nil, such as
  JSON `null`; only `exists` tells them apart.
- `asString` matches only the Go type `string`, as Go's assertion does. A
  named string type such as `json.Number` gives null; format it, or bind its
  Go methods through a precise extern.
- `asMap` matches only `map[string]any`. `encoding/json` and `yaml.v3` store
  nested objects with that type; a decoder that stores
  `map[interface{}]interface{}` (such as `yaml.v2`) gives null.
- A value of another Go type, such as `float64`, `bool` or `[]any`, has no
  typed read yet. Format it with a Go API that takes a `go.NativeAny`, such as
  `fmt.Sprint`, which prints `%v`.
- See `test/snapshot/go_native/native_any_map_reads` for the full contract.

### Exact native scalar carriers

Haxe `Int` lowers to Go `int`. Go does not convert implicitly between `int` and
the other integer types, so an `Int` declaration for one of them builds only
while every caller passes a Go constant: `unix.Open(path, mode, 0)` builds, but
a `perm` variable gives `cannot use perm (variable of type int) as uint32
value`. Opaque extern types in the `go` package carry the exact Go type instead:

| Go type | Haxe carrier | Typical API |
| --- | --- | --- |
| `int64` | `go.NativeInt64` | `strconv.ParseInt`, `strconv.FormatInt` |
| `byte` (`uint8`) | `go.NativeByte` | `bytes.IndexByte`; `go.NativeSlice<go.NativeByte>` is `[]byte` |
| `uintptr` | `go.NativeUintptr` | `(*os.File).Fd`, `os.NewFile`, `runtime.Caller`, `runtime.FuncForPC` |
| `uint32` | `go.NativeUint32` | `unix.Open` and `syscall.Open` `perm`, `windows.LockFileEx`, `bits.OnesCount32` |
| `uint16` | `go.NativeUint16` | `bits.ReverseBytes16`, `netip.AddrPortFrom`, `zip.FileHeader.Method` |
| `uint` | `go.NativeUint` | `bits.Len`, `bits.OnesCount` |

The rules are the same for all carriers:

- The compiler lowers the carrier to the exact Go type wherever the Haxe type
  appears: locals, parameters, returns, class fields, tuple-carrier fields,
  extern struct fields and `go.NativeSlice<T>` elements.
- The carrier has no constructor, no arithmetic and no implicit conversion to
  or from `Int`. Get a value from a precise extern and pass it back to Go.
- The carrier is not nullable. The compiler rejects `null`, `Null<T>` of the
  carrier, optional arguments and optional structure fields of the carrier.
- An extern static variable of a carrier type can name a Go untyped constant,
  such as `math.MaxUint32`. The compiler converts each read to the carrier's Go
  type, as in `uint32(math.MaxUint32)`, so a local that stores it keeps that
  type and does not become a Go `int`.
- `goextern` maps the Go type, and a true alias of it, to the carrier. A named
  Go type such as `type Handle uintptr` or `type FileMode uint32` stays a
  separate `@:go.valueType` extern. A pointer such as `*uint32` stays `Dynamic`,
  with the reason code `native_int64_pointer_abi`, `native_byte_pointer_abi`,
  `native_uintptr_pointer_abi`, `native_uint32_pointer_abi`,
  `native_uint16_pointer_abi` or `native_uint_pointer_abi`.

`go.NativeUintptr`, `go.NativeUint32`, `go.NativeUint16` and `go.NativeUint`
also have two explicit conversions. Call them directly; method values are not
supported.

- `toInt(x)` lowers to Go `int(x)`. Use it for an API that takes `int`. A value
  above the Go `int` range wraps, as in Go. The result is not reduced to 32
  bits, so `NativeUint32.toInt` of `0xFFFFFFFF` is `4294967295` on a 64-bit
  target.
- `fromInt(n)` lowers to the Go conversion, such as `uint32(n)`. A negative or
  too-wide `Int` wraps, as in Go: `NativeUint32.fromInt(-1)` is `0xFFFFFFFF`
  and `NativeUint16.fromInt(0x12345)` is `0x2345`. Go rejects that conversion
  of a constant, so the compiler wraps an integer literal itself: it emits
  `^uint32(0)` for `NativeUint32.fromInt(-1)`, and the same value for
  `NativeUint32.fromInt(0xFFFFFFFF)`, because Haxe types that literal as the
  `Int` `-1`.
- `==` and `!=` on two values of the same carrier compare the Go values.

To get a named Go type such as `fs.FileMode` from a carrier, declare the Go
type conversion as an extern function with `@:go.valueReturn`, as in
`@:go.valueReturn @:go.name("FileMode") static function fileMode(bits:go.NativeUint32):FileMode;`
in an extern class for `io/fs`. Go lowers the call `fs.FileMode(bits)` as an
explicit conversion.

For example, upstream Go code that reads the terminal width with
`term.GetSize(int(os.Stdout.Fd()))` uses these externs:

```haxe
@:go.import("os") @:go.package("os") @:go.name("File")
extern class File {
	@:go.name("Fd") function fd():go.NativeUintptr;
}

@:go.import("os") @:go.package("os")
extern class OsPkg {
	@:go.name("Stdout") static var stdout(default, never):File;
}

@:go.import("golang.org/x/term") @:go.package("term")
extern class TermPkg {
	// Go: func GetSize(fd int) (width, height int, err error)
	@:go.name("GetSize") @:go.tupleReturn static function getSize(fd:Int):TermSize;
}

class TermSize {
	public final width:Int;
	public final height:Int;
	public final err:Null<go.Error>;

	public function new(width:Int, height:Int, err:Null<go.Error>) {
		this.width = width;
		this.height = height;
		this.err = err;
	}
}

// Haxe: TermPkg.getSize(go.NativeUintptr.toInt(OsPkg.stdout.fd()))
// Go:   term.GetSize(int(os.Stdout.Fd()))
```

A shared lock on Windows passes `uint32` flags and byte counts. With exact
declarations, the values can be variables:

```haxe
@:go.import("golang.org/x/sys/windows") @:go.package("windows")
extern class WindowsPkg {
	@:go.name("LOCKFILE_FAIL_IMMEDIATELY") static var lockfileFailImmediately(default, never):go.NativeUint32;

	// Go: func LockFileEx(file Handle, flags uint32, reserved uint32, bytesLow uint32, bytesHigh uint32, overlapped *Overlapped) (err error)
	@:go.valueArgs("0") @:go.name("LockFileEx")
	static function lockFileEx(file:Handle, flags:go.NativeUint32, reserved:go.NativeUint32, bytesLow:go.NativeUint32,
		bytesHigh:go.NativeUint32, overlapped:Overlapped):Null<go.NativeError>;
}

// Haxe: final whole = go.NativeUint32.fromInt(-1);
//       WindowsPkg.lockFileEx(handle, WindowsPkg.lockfileFailImmediately, go.NativeUint32.fromInt(0), whole, whole, new Overlapped());
// Go:   whole := ^uint32(0)
//       windows.LockFileEx(*handle, uint32(windows.LOCKFILE_FAIL_IMMEDIATELY), uint32(0), whole, whole, &windows.Overlapped{})
```

Evidence: `test/snapshot/go_native/native_int64_boundary`,
`test/snapshot/go_native/native_byte_slice_boundary`,
`test/snapshot/go_native/native_uintptr_boundary`,
`test/snapshot/go_native/native_unsigned_boundary` and the
`test/snapshot/negative/native_uintptr_*`, `native_uint32_*`, `native_uint16_*`
and `native_uint_*` cases.

Generated files are not an edit surface. Put stronger user-owned externs or
typed adapters in a separate Haxe path. The ownership manifest rejects any
unowned file at a generated path, even when its bytes already match. This rule
prevents the generator from claiming and later deleting a user-owned file.

### A byte buffer's address in a raw system call

Some kernel calls have no typed Go wrapper. Go code then passes the address of
a byte buffer as a `uintptr` argument of a raw system call. Upstream Beads asks
darwin for the true path of a file this way:

```go
buf := make([]byte, unix.PathMax)
unix.Syscall(unix.SYS_FCNTL, uintptr(fd), uintptr(unix.F_GETPATH), uintptr(unsafe.Pointer(&buf[0])))
```

`go.NativeUintptr.syscallAddress(buffer)` is the Haxe form of that last
argument. The buffer is a `go.NativeSlice<go.NativeByte>` (Go `[]byte`).

```haxe
@:go.import("golang.org/x/sys/unix") @:go.package("unix")
extern class UnixPkg {
	@:go.name("SYS_FCNTL") static var sysFcntl(default, never):go.NativeUintptr;
	@:go.name("F_GETPATH") static var fGetpath(default, never):go.NativeUintptr;

	// Go: func Syscall(trap, a1, a2, a3 uintptr) (r1, r2 uintptr, err syscall.Errno)
	@:go.name("Syscall") @:go.tupleReturn @:go.tupleValueResults("2")
	static function syscall(trap:go.NativeUintptr, a1:go.NativeUintptr, a2:go.NativeUintptr, a3:go.NativeUintptr):SyscallResult;
}

// SyscallResult has the fields r1 and r2 (go.NativeUintptr) and err, a
// @:go.valueType extern class for syscall.Errno.

// Haxe: UnixPkg.syscall(UnixPkg.sysFcntl, file.fd(), UnixPkg.fGetpath, go.NativeUintptr.syscallAddress(buffer))
// Go:   unix.Syscall(uintptr(unix.SYS_FCNTL), file.Fd(), uintptr(unix.F_GETPATH), uintptr(unsafe.Pointer(unsafe.SliceData(buffer))))
```

Why the position is fixed: rule 4 of Go's `unsafe.Pointer` rules keeps the
buffer alive during the call only when the conversion to `uintptr` is written
in the argument list of the system call. A `uintptr` stored first is a plain
number, so Go can free or move the buffer before the kernel uses the address.

The rules:

- Write `syscallAddress(buffer)` as a whole argument of an ordinary static
  extern method bound to `Syscall` or `RawSyscall` with 4 parameters, or to
  `Syscall6` or `RawSyscall6` with 7 parameters, of package `syscall` or
  `golang.org/x/sys/unix`, and call that method directly. The compiler reads
  the function from the extern's `@:go.import` and `@:go.name`. Parentheses
  around the argument are allowed.
- Why these functions: checked in the gc toolchain go1.26.11 and
  golang.org/x/sys v0.49.0, they are assembly on darwin
  (`syscall/syscall_darwin.go`, `syscall/asm_darwin_*.s`),
  `//go:uintptrkeepalive` on Linux (`syscall/syscall_linux.go`), and
  body-less assembly trampolines in `x/sys/unix` (`syscall_unix_gc.go`). So
  Go's compiler keeps a converted pointer alive for them. Recheck these files
  when the supported toolchain or the `x/sys` pin changes.
- The promise holds for the gc toolchain only. gccgo's `x/sys/unix/gccgo.go`
  gives these functions ordinary Go bodies, which keep nothing alive.
- Windows declares `syscall.Syscall(trap, nargs, a1, a2, a3)` and
  `syscall.Syscall6(trap, nargs, a1, ..., a6)` (5 and 8 parameters, in
  `syscall/dll_windows.go`) and has no `RawSyscall`. The compiler admits only
  the Unix parameter counts, so a Windows declaration is a compile error.
- The compiler writes `uintptr(unsafe.Pointer(unsafe.SliceData(buffer)))` in
  place and imports `unsafe`. A local or parameter named `unsafe` is renamed,
  so it cannot hide the package. Other arguments are unchanged. With
  `@:go.tupleReturn` the call is inside the usual result function, and the
  conversion is still in the call's own argument list.
- A nil buffer passes address 0. An empty buffer that is not nil passes a
  non-zero address that the kernel must not use, so pass length 0 with it.
- Any other use is a compile error: a local or field that stores the address,
  a return value, an argument of a Haxe function or of another Go function
  (such as `runtime.FuncForPC`), a part of a larger argument expression (such
  as a condition or `toInt`), an array or structure element, a bare
  statement, an argument of an `inline` wrapper, `bind`, and a method value.
  A call through a function value is refused too: a `static var` of function
  type, a `dynamic` function, or a local alias of the extern method. Go
  calls those through a variable, and the compiler copies their arguments
  into temporaries first.
- The compiler cannot check what the kernel writes. Allocate the size that the
  call needs (`MAXPATHLEN`, 1024 bytes, for `F_GETPATH`), and pass
  `buffer.length` when the call takes a length.
- `go.*` has no `make([]byte, n)`. One way to get `n` zero bytes is
  `hex.DecodeString(strings.Repeat("00", n))` through precise externs.
- `syscall.Errno` is a named Go type: declare it as a `@:go.valueType` extern
  and list its result in `@:go.tupleValueResults`. Haxe has no typed
  `errno == 0` comparison for it yet. Check `r1` or the buffer instead, as
  upstream's `bytes.IndexByte(buf, 0)` check does.
- `Syscall9`, the `...NoError` variants and Windows `SyscallN` are not
  admitted. Each needs a test that runs it before it joins the list in
  `GoTypeMapper.isRawSyscallFunction`.

This is an experimental `unsafe` boundary. No shipped example uses it, so
generated example output keeps the zero-`unsafe` baseline of the
[compiler debt ratchet](compiler-debt-ratchet.md).

Evidence: `test/snapshot/go_native/native_syscall_buffer_address` calls
getcwd(2) through `syscall.RawSyscall` on Linux and fcntl(`F_GETPATH`) through
`syscall.Syscall` on darwin, and compares each path with
`filepath.EvalSymlinks(os.Getwd())` (run it with
`python3 test/run-snapshots.py --case go_native/native_syscall_buffer_address --runtime`).
`test/snapshot/go_native/native_syscall_address_unsafe_name` writes from the
buffer with write(2) in a function with a local or parameter named `unsafe`.
The `test/snapshot/negative/native_syscall_address_*` cases prove each refused
form, and `npm run test:type-mapper` proves the list of admitted functions and
parameter counts.

## Advanced Signature Boundary Policy

Most Go APIs fit into one of three interop paths.

Terms:

- **Ordinary typed extern metadata** means `@:go.import`, `@:go.name`, and
  optionally `@:go.receiver`. Use this when a Go function has zero or one return
  value that maps cleanly to a Haxe type.
- A **single `(T,error)`** signature means a Go function returns one value plus an `error`,
  such as `strconv.Atoi(s) (int, error)`.
- **Typed facade wrapper** means a small Go-facing Haxe extern or helper that
  presents a simpler shape to application code. Use this when the raw Go
  signature is too complex for the generator to type honestly.
- **Tuple carrier** means a generated Haxe class with one field per Go return
  value. For example, a Go `(name string, offset int)` return can become a
  `TimeZoneResult` value with `name` and `offset` fields.

| Go signature shape | What `goextern` does today | Recommended user path |
| --- | --- | --- |
| `func Name()` or `func Name(T) U` | Emits ordinary typed extern metadata when the types map cleanly. | Use the generated extern directly. |
| `func Name(T) (U, error)` | Can be represented as `go.Result<U>` when the extern is explicitly authored with `@:go.valueError`. | Prefer a typed extern or facade that returns `go.Result<U>`. See `examples/interop_smoke` and `test/semantic_diff/go_value_error_result_contract`. |
| `func Name(...) (A, B)` where both values map cleanly | Emits a generated tuple carrier such as `NameResult`, plus `@:go.tupleReturn`. | Use the generated carrier directly. Example evidence: `test/snapshot/go_native/extern_tuple_return`. |
| `func Name(...) (A, B, C...)` where every value maps cleanly | Emits a generated tuple carrier with one field per Go result value. | Use the generated carrier directly, or write a smaller facade if a domain-specific name is clearer. |
| any multi-return signature containing unsupported result types | Emits `Dynamic` for that method. | Add a typed facade wrapper. Do not pretend the generated `Dynamic` value is portable or fully typed. |
| supported named types from another package | Emits a fully qualified Haxe type and the reachable dependency declaration. | Use the generated extern directly. Generate a separate root for dependency package functions. |
| callbacks, channels, generics, unsafe pointers, or unsupported container shapes | Emits `Dynamic` or omits an unsupported field. | Use a precise user extern or a narrow typed adapter for that boundary. |

Generated tuple carriers are intentionally simple. They are good when the Go
result names are already meaningful, such as `name` and `offset`. A hand-written
typed facade is still better when the raw Go shape needs domain-specific names,
validation, retries, or conversion into a higher-level Haxe API.

## Dynamic Fallback Report

`Dynamic` means "the generator could not honestly describe this Go value with a
specific Haxe type yet." It is usable, but it is not the ideal authoring
surface: you lose compile-time type checking at that boundary.

Use `--dynamic-report <path>` when generating externs to see exactly where this
happened:

```bash
npm run dev:goextern -- --package fmt --dynamic-report test/.test-cache/goextern-fmt-dynamic.json
```

The report is deterministic JSON:

```json
{
	"schemaVersion": 1,
	"fallbacks": [
		{
			"package": "fmt",
			"symbol": "Fprint",
			"position": "param:a",
			"goType": "[]any",
			"reason": "empty_interface"
		}
	]
}
```

Field meanings:

- `package`: the Go package being generated.
- `symbol`: the Go function, method, or struct field that contains the fallback.
- `position`: where the fallback happened, such as `param:w`, `result:1`, or `field:Created`.
- `goType`: the original Go type at that boundary.
- `reason`: why `goextern` could not preserve an exact typed boundary. For
  callable signatures this usually means `Dynamic`; unsupported struct fields
  are omitted instead.

Common reason codes:

- `callback_signature`: the boundary is a Go function value, such as `func(rune) bool`.
- `generic_named_type`: the named type has type parameters or type arguments.
- `unexported_named_type`: the Go package does not export the named type.
- `alias_target_unsupported`: the exported alias target does not have an exact mapping.
- `unsupported_map_key`: the Go map key is not a `string`, so it does not map to `haxe.DynamicAccess<T>`.
- `struct`: the boundary is an anonymous Go struct.
- `empty_interface`: the boundary is `any` / `interface{}`.
- `non_empty_interface`: the boundary is an interface with methods.
- `channel`: the boundary is a Go channel.
- `type_parameter`: the boundary uses a Go generic type parameter.
- `unsafe_pointer`: the boundary uses `unsafe.Pointer`.
- `embedded_field`: the exported field is embedded and is not emitted as a direct writable selector.
- `scalar_field_abi`: the scalar width or signedness does not match the Haxe carrier.
- `pointer_field_abi`: the pointer does not have a matching named Haxe carrier.
- `native_int64_pointer_abi`, `native_byte_pointer_abi`, `native_uintptr_pointer_abi`, `native_uint32_pointer_abi`, `native_uint16_pointer_abi`, `native_uint_pointer_abi`: a pointer to an exact scalar carrier type, such as `*uint32`, is not the carrier value.
- `slice_element_abi`: the native slice element would change representation.
- `map_field_abi`: no exact native map field carrier is available yet.
- `named_value_field_abi`: a named Go value would be pointer-backed as a Haxe extern class.

How to use this report:

1. Generate the externs and the report.
2. Find fallbacks in the APIs your app actually calls.
3. For important APIs, write a precise user extern or a narrow typed adapter.
4. Leave low-value or truly dynamic boundaries as `Dynamic`.

App code and examples must not use raw `__go__` to bypass these boundaries. Raw
injection is reserved for controlled framework/runtime layers; see
`docs/profiles.md` and `docs/stdlib-shim-rationale.md`.

The current boundary is locked by:

- `tools/goextern/main_test.go`, especially the `fmt` multi-return boundary test.
- `npm run test:goextern`
- `npm run test:goextern:fixtures`

If this policy changes, update the generator, fixtures, and this section in the
same change.

## Validation

Run generator unit/integration tests:

```bash
npm run test:goextern
```

Run deterministic fixture drift checks (used in CI):

```bash
npm run test:goextern:fixtures
```

## Fixture Pinning

`goextern` fixtures are checked in so CI can detect accidental generator drift.
Those committed fixtures are pinned to one Go release because the Go standard
library surface can change between releases. The default pinned release is Go
`1.23`, controlled by `GOEXTERN_FIXTURE_GO_VERSION` in `test/run-ci.py`.
This non-production compatibility fixture does not establish security support.
The supported build lines are governed separately by
[`toolchain-policy.json`](toolchain-policy.json).

Full CI still runs `goextern` confidence checks on other local Go versions:

- `npm run test:goextern` runs the generator unit tests and the cross-package
  Haxe-to-Go runtime tracer.
- If the current Go release matches the fixture pin, CI runs the committed
  fixture drift check.
- If the current Go release differs from the fixture pin, CI runs a
  current-toolchain smoke generation into `test/.test-cache` without comparing
  that output to the pinned committed fixtures.

Use `python3 test/run-goextern-fixtures.py --update` only when intentionally
refreshing the committed pinned fixtures under the pinned Go release.
