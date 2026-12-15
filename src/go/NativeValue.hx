package go;

/**
	What: Marks a native Go value-element representation inside explicit native
	Go carriers such as `go.NativeChan<NativeValue<T>>`,
	`go.NativeRecvChan<NativeValue<T>>`, and `go.NativeSendChan<NativeValue<T>>`.

	Why: In Haxe, `@:go.struct` / `@:go.valueType` extern classes (such as
	`time.Time`) and `String` are pointer-backed (`*time.Time`, `*string`), while
	Go standard-library channels such as `time.Ticker.C` have value element types
	(`<-chan time.Time`, `chan string`). An explicit type marker keeps pointer
	channels (`chan *sql.DB`) distinct from value channels (`<-chan time.Time`)
	without guessing.

	How: `NativeValue<T>` is transparent to Haxe callers (`from T to T`), while
	`GoTypeMapper` and `GoCompiler` recognize it before alias following and lower
	it to the unstarred Go value type (`time.Time`, `string`) with automatic
	address/dereference or string-copy adaptation on send and receive. Only
	`String` and `@:go.struct`/`@:go.valueType` imported Go extern classes are
	admitted.
**/
abstract NativeValue<T>(T) from T to T {}
