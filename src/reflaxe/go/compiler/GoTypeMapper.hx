package reflaxe.go.compiler;

#if macro
import haxe.macro.Context;
import haxe.macro.Type;
import haxe.macro.TypeTools;
import reflaxe.go.ast.GoChannelDirection;
import reflaxe.go.naming.GoNaming;

typedef GoClassTypeNamer = ClassType->String;
typedef GoEnumTypeNamer = EnumType->String;

enum GoNativeChanValueKind {
	Ordinary;
	NativeValueString;
	NativeValueExtern;
}

typedef GoNativeChanInfo = {
	final direction:GoChannelDirection;
	final elementType:Type;
	final valueKind:GoNativeChanValueKind;
}

class GoTypeMapper {
	/**
		What: Reads the dotted path of a referenced class, abstract, typedef, or
		enum (`pack.Name`, or `Name` in the root package) without decoding it.

		Why: Most type queries only ask "is this `Null`, `Int`, `haxe.ds.Vector`,
		...?", and the compiler asks them hundreds of thousands of times in a large
		program. `Ref.get()` rebuilds the whole declaration as fresh macro values on
		every call: every field, operator, and metadata entry. For `haxe.Int32` or
		`haxe.Int64` one call costs a fraction of a millisecond, and those calls
		dominated declaration lowering time.

		How: The macro `Ref.toString()` prints exactly this path and nothing else,
		so comparing it gives the same answer as comparing `pack` and `name`. That
		includes type parameter classes, whose path is built the same way.
		`GoTypeMapperContract` pins this. Use `Ref.get()` only for checks that need
		more than the path.
	**/
	public static inline function declarationPath<T>(ref:Ref<T>):String {
		return ref.toString();
	}

	/**
		What: Reads the name of a referenced class field without decoding it.
		Why: Decoding a field rebuilds its type, metadata, and expression access.
		How: A field reference's `toString()` prints exactly the field name.
		`GoTypeMapperContract` pins this.
	**/
	public static inline function referencedFieldName(ref:Ref<ClassField>):String {
		return ref.toString();
	}

	/**
		What: Returns a path that names exactly one class declaration in this
		compilation, or null when the class has none.

		Why: Per-compilation caches of facts about a class (for example "does it
		declare instance fields?") need a key that can never mix two declarations
		up. The compiler otherwise decodes the class's whole field list for each
		question.

		How: Module-level classes (ordinary, generic, generic instance, abstract
		implementation, and module-fields classes) have unique type paths: Haxe
		rejects two types with one path, and private types get module-qualified
		paths. Type parameter and constant-expression classes are not module types,
		and their paths repeat (every method `map<S>` owns a `map.S`), so they get
		no key and callers must not cache them.
	**/
	public static function uniqueClassPath(classType:ClassType):Null<String> {
		return switch (classType.kind) {
			case KNormal | KGeneric | KGenericInstance(_, _) | KAbstractImpl(_) | KModuleFields(_):
				classType.pack.length == 0 ? classType.name : classType.pack.join(".") + "." + classType.name;
			case _:
				null;
		};
	}

	/**
		What: Remembers each abstract declaration this compilation has decoded,
		keyed by its path.

		Why: Choosing the Go carrier of an abstract reads its declaration (backing
		type, implementation class, metadata), and `Ref.get()` rebuilds all of it on
		every call. Lowering asks about `haxe.Int32`, `haxe.Int64`, and `Map`
		thousands of times, and their declarations carry many operator fields.

		How: A path names exactly one abstract in a compilation: Haxe rejects two
		types with the same path, private types get a module-qualified path, and
		type parameters are classes, never abstracts. Every caller (type mapping and
		the profile contract analyzer) runs after typing, when declarations no
		longer change. Haxe resets macro statics for every compilation (this map is
		not `@:persistent`), so a compilation server never sees an old entry.
		Callers only read the returned declaration.
	**/
	static final abstractDeclarations = new Map<String, AbstractType>();

	public static function abstractDeclaration(ref:Ref<AbstractType>):AbstractType {
		final path = declarationPath(ref);
		final cached = abstractDeclarations.get(path);
		if (cached != null) {
			return cached;
		}
		final declaration = ref.get();
		abstractDeclarations.set(path, declaration);
		return declaration;
	}

	/**
		What: Maps one array-like element to its actual Go storage type.
		Why: `Null<Int>`, `Null<Float>`, and `Null<Bool>` must retain Go `nil`
		inside arrays instead of being unwrapped to non-nullable scalar storage.
		How: Keep the existing scalar mapping for ordinary elements and use `any`
		only for nullable primitives, matching local/value storage policy.
	**/
	static function arrayElementStorageGoType(elementType:Type, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		return isNullablePrimitiveType(elementType) ? "any" : scalarGoType(elementType, classTypeName, enumTypeName);
	}

	public static function typeToGoType(type:Type, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		rejectNullableNativeScalarCarrier(type);
		if (isBytesDataType(type)) {
			return "[]int";
		}
		var nativePointerElement = nativePointerElementType(type);
		if (nativePointerElement != null) {
			var nativeElement = nativePointerElementGoType(nativePointerElement);
			if (nativeElement == null)
				Context.fatalError(NATIVE_POINTER_ELEMENT_ERROR, Context.currentPos());
			return "*" + nativeElement;
		}
		if (isNativeStringSliceType(type)) {
			return "[]string";
		}
		if (isNativeAnyMapType(type)) {
			return "map[string]any";
		}
		var nativeChanInfo = nativeChanTypeInfo(type);
		if (nativeChanInfo != null) {
			return nativeChanGoType(nativeChanInfo, classTypeName, enumTypeName);
		}
		var nativeSliceElement = nativeSliceElementType(type);
		if (nativeSliceElement != null) {
			return "[]" + arrayElementStorageGoType(nativeSliceElement, classTypeName, enumTypeName);
		}
		var restElement = restElementType(type);
		if (restElement != null) {
			return "[]" + arrayElementStorageGoType(restElement, classTypeName, enumTypeName);
		}
		var vectorElement = vectorElementType(type);
		if (vectorElement != null) {
			return "[]" + arrayElementStorageGoType(vectorElement, classTypeName, enumTypeName);
		}
		var readOnlyElement = readOnlyArrayElementType(type);
		if (readOnlyElement != null) {
			return "*hxrt.Array";
		}

		var followed = Context.follow(type);
		return switch (followed) {
			case TFun(args, returnType):
				"*hxrt.Function[" + goFunctionType(args, returnType, classTypeName, enumTypeName) + "]";
			case TInst(classRef, params):
				var classType = classRef.get();
				final carrierGoType = nativeScalarCarrierClassGoType(classType);
				if (carrierGoType != null) {
					carrierGoType;
				} else if (isTypeParameterClass(classType)) {
					typeParameterGoType(classType, classTypeName, enumTypeName);
				} else if (classType.isInterface) {
					classTypeName(classType);
				} else if (classType.pack.length == 0 && classType.name == "String") {
					"*string";
				} else if (classType.pack.length == 0 && classType.name == "Array" && params.length == 1) {
					"*hxrt.Array";
				} else {
					"*" + classTypeName(classType);
				}
			case TEnum(enumRef, _):
				"*" + enumTypeName(enumRef.get());
			case TAnonymous(_):
				"hxrt.Anonymous";
			case TAbstract(abstractRef, params):
				var abstractType = abstractDeclaration(abstractRef);
				var mapped = abstractGoType(abstractType, params, classTypeName, enumTypeName);
				mapped == null ? "any" : mapped;
			case _:
				"any";
		};
	}

	public static function isStringType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, _): declarationPath(classRef) == "String";
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "String";
			case _:
				false;
		};
	}

	/**
		What: Detects switch subjects whose runtime carrier is a Haxe string.
		Why: User-defined string abstracts retain their nominal type in the typed AST,
		so `isStringType` alone would emit a Go switch over string pointers or `any`.
		How: Follow only abstract backing types, with applied type parameters and a
		cycle guard, until the chain reaches the ordinary Haxe `String` type.
	**/
	public static function isStringSwitchType(type:Type):Bool {
		return isStringSwitchTypeInner(type, new Map<String, Bool>());
	}

	static function isStringSwitchTypeInner(type:Type, seen:Map<String, Bool>):Bool {
		if (isStringType(type)) {
			return true;
		}
		return switch (Context.follow(type)) {
			case TAbstract(abstractRef, params):
				var abstractType = abstractDeclaration(abstractRef);
				var identity = abstractType.pack.concat([abstractType.name]).join(".");
				if (seen.exists(identity)) {
					false;
				} else {
					seen.set(identity, true);
					var backingType = TypeTools.applyTypeParameters(abstractType.type, abstractType.params, params);
					isStringSwitchTypeInner(backingType, seen);
				}
			case _:
				false;
		};
	}

	public static function isInterfaceType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, _):
				classRef.get().isInterface;
			case _:
				false;
		};
	}

	/**
		What: Whether a value of `type` is a Haxe Bool at run time: Bool, or an
		abstract whose underlying types lead to Bool (`abstract Flag(Bool)`, an
		enum abstract over Bool). `Null<T>` is followed, so callers that care
		about null ask `isNullablePrimitiveType` first.
		Why: Haxe stores an abstract's value as its underlying type, and such an
		abstract is stored as a Go `bool` (see `abstractGoType`), so every
		conversion, condition and operator treats it as a Bool.
		How: See `abstractScalarPath`.
	**/
	public static function isBoolType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Bool" || abstractScalarPath(followed, 0) == "Bool";
			case _:
				false;
		};
	}

	/**
		What: Whether a value of `type` is a Haxe Int at run time: Int, UInt, or an
		abstract whose underlying types lead to Int, such as `abstract Count(Int)`,
		an enum abstract over Int or `haxe.Int32`. `Null<T>` is followed, so
		callers that care about null ask `isNullablePrimitiveType` first.
		Why: Haxe stores an abstract's value as its underlying type and adds no
		conversion when the value enters an Int slot through `to Int`, or when a
		forwarded `@:op` (one without a body) applies Int arithmetic to it. Such
		an abstract is stored as a Go `int` (see `abstractGoType`), so every
		conversion and operator, including the 32-bit wrap of Int arithmetic,
		treats it as an Int (haxe_go-5yxq).
		How: See `abstractScalarPath`.
	**/
	public static function isIntType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): var path = declarationPath(abstractRef); path == "Int" || path == "UInt" || abstractScalarPath(followed,
					0) == "Int";
			case _:
				false;
		};
	}

	public static function isNullableIntType(type:Type):Bool {
		return switch (type) {
			case TAbstract(abstractRef, params): declarationPath(abstractRef) == "Null" && params.length == 1 && isIntType(params[0]);
			case TMono(ref): var resolved = ref.get(); resolved != null && isNullableIntType(resolved);
			case TType(_, _): isNullableIntType(TypeTools.follow(type, true));
			case TLazy(f):
				isNullableIntType(f());
			case _:
				false;
		};
	}

	public static function isNullableFloatType(type:Type):Bool {
		return switch (type) {
			case TAbstract(abstractRef, params): declarationPath(abstractRef) == "Null" && params.length == 1 && isFloatType(params[0]);
			case TMono(ref): var resolved = ref.get(); resolved != null && isNullableFloatType(resolved);
			case TType(_, _): isNullableFloatType(TypeTools.follow(type, true));
			case TLazy(f):
				isNullableFloatType(f());
			case _:
				false;
		};
	}

	public static function isNullableBoolType(type:Type):Bool {
		return switch (type) {
			case TAbstract(abstractRef, params): declarationPath(abstractRef) == "Null" && params.length == 1 && isBoolType(params[0]);
			case TMono(ref): var resolved = ref.get(); resolved != null && isNullableBoolType(resolved);
			case TType(_, _): isNullableBoolType(TypeTools.follow(type, true));
			case TLazy(f):
				isNullableBoolType(f());
			case _:
				false;
		};
	}

	public static function isNullablePrimitiveType(type:Type):Bool {
		return switch (type) {
			case TAbstract(abstractRef, params): declarationPath(abstractRef) == "Null" && params.length == 1 && isPrimitiveValueType(params[0]);
			case TMono(ref): var resolved = ref.get(); resolved != null && isNullablePrimitiveType(resolved);
			case TType(_, _): isNullablePrimitiveType(TypeTools.follow(type, true));
			case TLazy(f):
				isNullablePrimitiveType(f());
			case _:
				false;
		};
	}

	/**
		What: The exact Go scalar type that one opaque `go.Native*` carrier class lowers to.
		Why: Haxe `Int` lowers to Go `int`, and Go never converts implicitly between
		integer types, so each exact Go width needs its own carrier. One table keeps
		the type lowering, the `null` rejections and the explicit `toInt`/`fromInt`
		conversions of every carrier in agreement.
		How: Takes the class name inside package `go`, such as `NativeUint32`, and
		returns its Go type, or null when the class is not a scalar carrier.
	**/
	public static function nativeScalarCarrierGoType(className:String):Null<String> {
		return switch (className) {
			case "NativeInt64": "int64";
			case "NativeByte": "byte";
			case "NativeUintptr": "uintptr";
			case "NativeUint32": "uint32";
			case "NativeUint16": "uint16";
			case "NativeUint": "uint";
			case _: null;
		};
	}

	/**
		What: True when a Go function, declared with `argumentCount` parameters, is
		a raw system call whose argument list may hold
		`go.NativeUintptr.syscallAddress(buffer)`.
		Why: Rule 4 of Go's `unsafe.Pointer` rules lets a call keep a buffer alive
		through `uintptr(unsafe.Pointer(p))` only when that conversion is written
		in the argument list of a function that Go's compiler marks for it: an
		assembly body or `//go:uintptrkeepalive`. Checked in the gc toolchain
		go1.26.11 and golang.org/x/sys v0.49.0: the `syscall` functions below are
		assembly on darwin (`syscall_darwin.go`, `asm_darwin_*.s`) and
		`//go:uintptrkeepalive` on Linux (`syscall_linux.go`); the
		`golang.org/x/sys/unix` ones are body-less assembly trampolines
		(`syscall_unix_gc.go`). The promise holds for gc only: gccgo's
		`x/sys/unix/gccgo.go` gives them ordinary bodies. An ordinary Go function
		gets no such promise, so it must never receive the address.
		How: Compare the exact import path, Go name and the Unix argument count:
		4 for `Syscall` and `RawSyscall`, 7 for `Syscall6` and `RawSyscall6`.
		Windows declares `Syscall(trap, nargs, a1, a2, a3)` and
		`Syscall6(trap, nargs, a1, ..., a6)` (5 and 8 arguments, `dll_windows.go`)
		and has no `RawSyscall`, so a Windows declaration is refused. `Syscall9`,
		the `...NoError` variants and Windows `SyscallN` are left out until a
		consumer needs one; adding one needs a test that runs it.
	**/
	public static function isRawSyscallFunction(importPath:String, goName:String, argumentCount:Int):Bool {
		if (importPath != "syscall" && importPath != "golang.org/x/sys/unix")
			return false;
		return switch (goName) {
			case "Syscall" | "RawSyscall": argumentCount == 4;
			case "Syscall6" | "RawSyscall6": argumentCount == 7;
			case _: false;
		};
	}

	/** The carrier class name of a `go.Native*` scalar type, such as `NativeUint32`, or null. */
	public static function nativeScalarCarrierName(type:Type):Null<String> {
		return switch (Context.follow(type)) {
			case TInst(ref, _):
				final classType = ref.get();
				nativeScalarCarrierClassGoType(classType) == null ? null : classType.name;
			case _: null;
		};
	}

	/** The Go type of a `go.Native*` scalar carrier class, or null for any other class. */
	public static function nativeScalarCarrierClassGoType(classType:ClassType):Null<String> {
		return classType.pack.length == 1 && classType.pack[0] == "go" ? nativeScalarCarrierGoType(classType.name) : null;
	}

	/** A native scalar carrier is a Go value without nil; `Null<T>` of it needs a separate carrier. */
	static function nullableNativeScalarCarrierName(type:Type):Null<String> {
		return switch (type) {
			case TAbstract(ref, params): declarationPath(ref) == "Null" && params.length == 1 ? nativeScalarCarrierName(params[0]) : null;
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : nullableNativeScalarCarrierName(resolved);
			case TType(_, _): nullableNativeScalarCarrierName(TypeTools.follow(type, true));
			case TLazy(f): nullableNativeScalarCarrierName(f());
			case _: null;
		};
	}

	static function rejectNullableNativeScalarCarrier(type:Type):Void {
		final carrier = nullableNativeScalarCarrierName(type);
		if (carrier != null) {
			Context.fatalError("Null<go." + carrier + "> has no native Go " + nativeScalarCarrierGoType(carrier)
				+ " representation; use a typed optional boundary",
				Context.currentPos());
		}
	}

	public static function isHaxeInt32Type(type:Type):Bool {
		return switch (type) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "haxe.Int32";
			case TMono(ref): var resolved = ref.get(); resolved != null && isHaxeInt32Type(resolved);
			case TType(_, _):
				isHaxeInt32Type(Context.follow(type));
			case _:
				false;
		};
	}

	public static function isInt32SemanticType(type:Type):Bool {
		return isIntType(type) || isHaxeInt32Type(type);
	}

	/**
		What: Whether a value of `type` is a Haxe Float at run time: Float, or an
		abstract whose underlying types lead to Float, such as
		`abstract Meters(Float) from Int`. `Null<T>` is followed, so callers that
		care about null ask `isNullablePrimitiveType` first.
		Why: Such an abstract is stored as a Go `float64` (see `abstractGoType`).
		An Int that enters it (through `from Int`, or through `from Float`, which
		Int unifies with) is not converted by Haxe, so the Int-to-Float widening
		converts it when it is written.
		How: See `abstractScalarPath`.
	**/
	public static function isFloatType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Float" || abstractScalarPath(followed, 0) == "Float";
			case _:
				false;
		};
	}

	/**
		What: Returns "Int", "Float" or "Bool" when `type` is Haxe's Int, Float or
		Bool, or an abstract whose underlying types lead to one of them, and null
		otherwise.
		Why: `isIntType`, `isFloatType`, `isBoolType` and `abstractGoType` share
		this walk, so the storage of such an abstract and every conversion of its
		values agree. The compiler asks at nearly every value, so the answer for
		an abstract without type parameters is remembered by its path (see
		`abstractDeclarations` for why a path is a safe key).
		How: Follow each abstract to its underlying type with the applied type
		parameters (typedefs and monomorphs are followed too, `Null<T>` is kept).
		The walk stops at a `@:coreType` abstract other than Int, Float and Bool,
		at a `Null<T>` inside an abstract (such a value can be null, so it keeps
		nil-capable storage), and after a fixed depth in case of a cycle. Callers
		pass a type already followed with `Context.follow`.
	**/
	static function abstractScalarPath(type:Type, depth:Int):Null<String> {
		return switch (type) {
			case TAbstract(abstractRef, params):
				var path = declarationPath(abstractRef);
				if (path == "Int" || path == "Float" || path == "Bool") {
					return path;
				}
				var cached = abstractScalarPaths.get(path);
				if (cached != null) {
					return cached == "" ? null : cached;
				}
				var abstractType = abstractDeclaration(abstractRef);
				var found:Null<String> = null;
				if (!abstractType.meta.has(":coreType") && depth < 16) {
					var underlying = TypeTools.applyTypeParameters(abstractType.type, abstractType.params, params);
					found = abstractScalarPath(followKeepingNull(underlying), depth + 1);
				}
				if (abstractType.params.length == 0 || !underlyingDependsOnParams(abstractType.type)) {
					abstractScalarPaths.set(path, found == null ? "" : found);
				}
				found;
			case _:
				null;
		};
	}

	/** Follows monomorphs, lazy types and typedefs, but keeps a `Null<T>` wrapper. */
	static function followKeepingNull(type:Type):Type {
		return switch (type) {
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? type : followKeepingNull(resolved);
			case TLazy(resolve):
				followKeepingNull(resolve());
			case TType(typeRef, params):
				var typedefType = typeRef.get();
				followKeepingNull(TypeTools.applyTypeParameters(typedefType.type, typedefType.params, params));
			case _:
				type;
		};
	}

	public static function isStdClassMetaType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Class";
			case _:
				false;
		};
	}

	public static function isStdEnumMetaType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Enum";
			case _:
				false;
		};
	}

	public static function isDefinitelyNonNullableType(type:Type):Bool {
		if (isNullablePrimitiveType(type)) {
			return false;
		}
		return isBoolType(type) || isIntType(type) || isFloatType(type);
	}

	/** Remembered `abstractScalarPath` answers by abstract path; "" means none. */
	static final abstractScalarPaths = new Map<String, String>();

	/**
		What: Whether the scalar answer for an abstract with type parameters can
		change with the applied parameters.
		Why: `isIntType` and its siblings ask about `Map<K, V>`, `Null<T>` and
		other generic abstracts at nearly every value. Without a remembered
		answer, each question applied the type parameters to the underlying type
		again.
		How: An underlying class instance (other than a type parameter), enum,
		structure, function or `Dynamic` is never a scalar, whatever the
		parameters are, so its answer is remembered. A type parameter or another
		abstract may lead to a scalar for some parameters, so it is asked again.
	**/
	static function underlyingDependsOnParams(underlying:Type):Bool {
		return switch (followKeepingNull(underlying)) {
			case TInst(classRef, _): isTypeParameterClass(classRef.get());
			case TEnum(_, _) | TAnonymous(_) | TFun(_, _) | TDynamic(_): false;
			case _: true;
		};
	}

	/**
		What: Whether `type` is an abstract over Int, Float or Bool other than the
		core scalars themselves (Int, UInt, Float, Bool), such as
		`abstract Count(Int)`, an enum abstract over Int, or `haxe.Int32`.
		Why: Such a value is stored like its underlying scalar, but the typer
		still writes a `cast` node where an Int enters it. Callers that read a
		constant through that node (an enum abstract constant is `cast 3`) need to
		tell the abstract from the scalar.
		How: Follow `type` like `Context.follow`, reject the core scalar paths, and
		ask `abstractScalarPath` for the rest.
	**/
	public static function isScalarAbstractType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _):
				switch (declarationPath(abstractRef)) {
					case "Int" | "UInt" | "Float" | "Bool": false;
					case _: abstractScalarPath(followed, 0) != null;
				}
			case _:
				false;
		};
	}

	static function isPrimitiveValueType(type:Type):Bool {
		return isBoolType(type) || isIntType(type) || isHaxeInt32Type(type) || isFloatType(type);
	}

	/** Merge only fully structural constraint sets; nominal constraints keep their owner. */
	static function anonymousConstraintFields(constraints:Array<Type>):Null<Array<ClassField>> {
		if (constraints == null || constraints.length == 0)
			return null;
		var fields = new Array<ClassField>();
		var names = new Map<String, Bool>();
		for (constraint in constraints) {
			var current = switch (Context.follow(constraint)) {
				case TAnonymous(ref): ref.get().fields;
				case _: null;
			};
			if (current == null)
				return null;
			for (field in current)
				if (!names.exists(field.name)) {
					names.set(field.name, true);
					fields.push(field);
				}
		}
		// An empty constraint admits nominal objects; it promises no structural slots.
		return fields.length == 0 ? null : fields;
	}

	/**
		What: Reports whether a type uses the structural (anonymous object) storage
		contract. Concrete structures and structural type constraints share it.
		Why: Callers ask this for many values and only need yes or no. Reading a
		structure's fields would rebuild every field declaration on each call.
		How: Every structure qualifies, whatever its fields. A type parameter
		qualifies only when all its constraints are structural and together promise
		at least one field.
	**/
	public static function isAnonymousObjectType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TAnonymous(_): true;
			case TInst(ref, _): switch (ref.get().kind) {
					case KTypeParameter(constraints): anonymousConstraintFields(constraints) != null;
					case _: false;
				}
			case _: false;
		};
	}

	public static function isArrayType(type:Type):Bool {
		if (isBytesDataType(type)) {
			return true;
		}
		if (nativeSliceElementType(type) != null) {
			return true;
		}
		if (isNativeStringSliceType(type)) {
			return true;
		}
		if (restElementType(type) != null) {
			return true;
		}
		if (vectorElementType(type) != null) {
			return true;
		}
		if (readOnlyArrayElementType(type) != null) {
			return true;
		}

		return isHaxeArrayType(type);
	}

	/**
		What: Recognizes types that retain Haxe Array identity in generated Go.
		Why: Root `Array<T>` owns shared identity and sparse growth, while
		`ReadOnlyArray<T>` is an aliasing read-only view of that same object. `Rest`,
		`Vector`, and explicit `go.NativeSlice` values remain native slice-shaped
		boundaries instead.
		How: Admit the root nominal Array and the standard ReadOnlyArray abstract, but
		do not generalize this to every indexable or array-like type.
	**/
	public static function isHaxeArrayType(type:Type):Bool {
		if (isBytesDataType(type)) {
			return false;
		}
		if (readOnlyArrayElementType(type) != null) {
			return true;
		}
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, _): declarationPath(classRef) == "Array";
			case _:
				false;
		};
	}

	public static function arrayElementGoType(type:Type, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		if (isNativeStringSliceType(type)) {
			return "string";
		}
		var nativeSliceElement = nativeSliceElementType(type);
		if (nativeSliceElement != null) {
			return arrayElementStorageGoType(nativeSliceElement, classTypeName, enumTypeName);
		}
		var restElement = restElementType(type);
		if (restElement != null) {
			return arrayElementStorageGoType(restElement, classTypeName, enumTypeName);
		}
		var vectorElement = vectorElementType(type);
		if (vectorElement != null) {
			return arrayElementStorageGoType(vectorElement, classTypeName, enumTypeName);
		}
		var readOnlyElement = readOnlyArrayElementType(type);
		if (readOnlyElement != null) {
			return arrayElementStorageGoType(readOnlyElement, classTypeName, enumTypeName);
		}

		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (classType.pack.length == 0 && classType.name == "Array" && params.length == 1) {
					arrayElementStorageGoType(params[0], classTypeName, enumTypeName);
				} else {
					"any";
				}
			case _:
				"any";
		};
	}

	public static function scalarGoType(type:Type, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		rejectNullableNativeScalarCarrier(type);
		if (isBytesDataType(type)) {
			return "[]int";
		}
		var nativePointerElement = nativePointerElementType(type);
		if (nativePointerElement != null) {
			var nativeElement = nativePointerElementGoType(nativePointerElement);
			if (nativeElement == null)
				Context.fatalError(NATIVE_POINTER_ELEMENT_ERROR, Context.currentPos());
			return "*" + nativeElement;
		}
		if (isNativeStringSliceType(type)) {
			return "[]string";
		}
		if (isNativeAnyMapType(type)) {
			return "map[string]any";
		}
		var nativeChanInfo = nativeChanTypeInfo(type);
		if (nativeChanInfo != null) {
			return nativeChanGoType(nativeChanInfo, classTypeName, enumTypeName);
		}
		var nativeSliceElement = nativeSliceElementType(type);
		if (nativeSliceElement != null) {
			return "[]" + arrayElementStorageGoType(nativeSliceElement, classTypeName, enumTypeName);
		}
		var restElement = restElementType(type);
		if (restElement != null) {
			return "[]" + arrayElementStorageGoType(restElement, classTypeName, enumTypeName);
		}
		var vectorElement = vectorElementType(type);
		if (vectorElement != null) {
			return "[]" + arrayElementStorageGoType(vectorElement, classTypeName, enumTypeName);
		}
		var readOnlyElement = readOnlyArrayElementType(type);
		if (readOnlyElement != null) {
			return "*hxrt.Array";
		}

		var followed = Context.follow(type);
		return switch (followed) {
			case TFun(args, returnType):
				"*hxrt.Function[" + goFunctionType(args, returnType, classTypeName, enumTypeName) + "]";
			case TInst(classRef, params):
				var classType = classRef.get();
				final carrierGoType = nativeScalarCarrierClassGoType(classType);
				if (carrierGoType != null) {
					carrierGoType;
				} else if (isTypeParameterClass(classType)) {
					typeParameterGoType(classType, classTypeName, enumTypeName);
				} else if (classType.isInterface) {
					classTypeName(classType);
				} else if (classType.pack.length == 0 && classType.name == "String") {
					"*string";
				} else if (classType.pack.length == 0 && classType.name == "Array" && params.length == 1) {
					"*hxrt.Array";
				} else {
					"*" + classTypeName(classType);
				}
			case TEnum(enumRef, _):
				"*" + enumTypeName(enumRef.get());
			case TAnonymous(_):
				"hxrt.Anonymous";
			case TAbstract(abstractRef, params):
				var abstractType = abstractDeclaration(abstractRef);
				var mapped = abstractGoType(abstractType, params, classTypeName, enumTypeName);
				mapped == null ? "any" : mapped;
			case _:
				"any";
		};
	}

	static function abstractGoType(abstractType:AbstractType, params:Array<Type>, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):Null<String> {
		var externCarrier = externBackedAbstractGoType(abstractType, classTypeName, new Map<String, Bool>());
		if (externCarrier != null) {
			return externCarrier;
		}
		if (abstractType.pack.length == 0 && abstractType.name == "Int") {
			return "int";
		}
		if (abstractType.pack.length == 0 && abstractType.name == "UInt") {
			return "int";
		}
		if (isHaxeMapAbstract(abstractType)) {
			return mapAbstractGoType(params);
		}
		if (abstractType.pack.length == 0 && abstractType.name == "Float") {
			return "float64";
		}
		if (abstractType.pack.length == 0 && abstractType.name == "Bool") {
			return "bool";
		}
		if (abstractType.pack.length == 0 && abstractType.name == "String") {
			return "*string";
		}
		if (abstractType.pack.join(".") == "haxe" && abstractType.name == "Int32") {
			return "int";
		}
		if (abstractType.pack.join(".") == "haxe" && abstractType.name == "Int64") {
			return "*haxe___Int64_____Int64";
		}
		if (abstractType.pack.join(".") == "haxe" && abstractType.name == "EnumFlags") {
			return "int";
		}
		if (abstractType.pack.join(".") == "haxe.io"
			&& (abstractType.name == "ArrayBufferView"
				|| abstractType.name == "UInt8Array"
				|| abstractType.name == "UInt16Array"
				|| abstractType.name == "UInt32Array"
				|| abstractType.name == "Int32Array"
				|| abstractType.name == "Float32Array"
				|| abstractType.name == "Float64Array")) {
			return "*haxe__io__ArrayBufferViewImpl";
		}
		if (abstractType.meta.has(":coreType")) {
			return null;
		}
		var backingType = TypeTools.applyTypeParameters(abstractType.type, abstractType.params, params);
		if (hasOrdinaryStringBacking(backingType, new Map<String, Bool>())) {
			return "*string";
		}
		return switch (abstractScalarPath(followKeepingNull(backingType), 1)) {
			case "Int": "int";
			case "Float": "float64";
			case "Bool": "bool";
			case _: null;
		};
	}

	/**
		What: Proves that an abstract stores a Haxe string.

		Why: Haxe stores an abstract's value as its underlying type, so an
		abstract over String must share String's pointer carrier in every
		position (parameters, returns, locals, fields, Array elements, Map
		values). The callers that convert values between String and the abstract
		assume that carrier. When the abstract fell back to `any`, a function
		like `function f(n:Name):String return n;` produced Go that did not
		compile. Only `@:coreType` abstracts choose their own carrier.

		The implementation class's `isExtern` flag does not mark a native
		boundary. Haxe's dead code elimination sets it on every implementation
		class that has no fields left (for example
		`abstract Name(String) from String to String {}`) and on every enum
		abstract whose fields are all enum values. It runs even with `-dce no`.
		An `extern abstract` is also only an abstract whose implementation class
		is not generated; its values are still values of the underlying type.
		A typed Go-native carrier comes from `externBackedAbstractGoType`.

		How: Substitute applied parameters along abstract chains, stopping at
		`@:coreType` abstracts and repeated applied types. Abstracts over Int,
		Float, Bool, Dynamic or an unapplied type parameter are not String-backed
		and keep their storage.
	**/
	static function hasOrdinaryStringBacking(type:Type, seen:Map<String, Bool>):Bool {
		return switch (type) {
			case TInst(classRef, _): declarationPath(classRef) == "String";
			case TType(typeRef, params):
				var typedefType = typeRef.get();
				hasOrdinaryStringBacking(TypeTools.applyTypeParameters(typedefType.type, typedefType.params, params), seen);
			case TMono(ref): var resolved = ref.get(); resolved != null && hasOrdinaryStringBacking(resolved, seen);
			case TLazy(resolve):
				hasOrdinaryStringBacking(resolve(), seen);
			case TAbstract(abstractRef, params):
				var abstractType = abstractDeclaration(abstractRef);
				var identity = TypeTools.toString(type);
				if (abstractType.pack.length == 0 && abstractType.name == "String") {
					true;
				} else if (seen.exists(identity)) {
					false;
				} else if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					seen.set(identity, true);
					hasOrdinaryStringBacking(params[0], seen);
				} else if (abstractType.meta.has(":coreType")) {
					false;
				} else {
					seen.set(identity, true);
					var backingType = TypeTools.applyTypeParameters(abstractType.type, abstractType.params, params);
					hasOrdinaryStringBacking(backingType, seen);
				}
			case _:
				false;
		};
	}

	/**
		What
		- Preserves the native Go type of an abstract backed by typed extern metadata.

		Why
		- Falling every non-primitive abstract back to `any` discards a source-declared
		  opaque carrier and forces generated boxing and type assertions even when the
		  backend already has exact type authority.

		How
		- Follow chains of abstracts until they reach an extern class with
		  `@:go.import`, then render that class through the normal extern type mapper.
		  Cycles and abstracts without typed native authority keep the existing fallback.
	**/
	static function externBackedAbstractGoType(abstractType:AbstractType, classTypeName:GoClassTypeNamer, seen:Map<String, Bool>):Null<String> {
		var qualifiedName = abstractType.pack.concat([abstractType.name]).join(".");
		if (seen.exists(qualifiedName)) {
			return null;
		}
		seen.set(qualifiedName, true);

		return switch (Context.follow(abstractType.type)) {
			case TInst(classRef, _): var classType = classRef.get(); classType.isExtern && hasGoImportMetadata(classType) ? "*" + classTypeName(classType) : null;
			case TAbstract(innerRef, _):
				externBackedAbstractGoType(abstractDeclaration(innerRef), classTypeName, seen);
			case _:
				null;
		};
	}

	static function hasGoImportMetadata(classType:ClassType):Bool {
		for (entry in classType.meta.get()) {
			if (GoMetadataName.GoImport.matches(entry.name)) {
				return true;
			}
		}
		return false;
	}

	public static function goFunctionType(args:Array<{name:String, opt:Bool, t:Type}>, returnType:Type, classTypeName:GoClassTypeNamer,
			enumTypeName:GoEnumTypeNamer):String {
		var params = [
			for (arg in args)
				functionParameterStorageGoType(arg, classTypeName, enumTypeName)
		].join(", ");
		if (isVoidType(returnType)) {
			return "func(" + params + ")";
		}
		return "func(" + params + ") " + functionResultStorageGoType(returnType, classTypeName, enumTypeName);
	}

	/**
		What: Selects the result storage shared by declarations and callable carriers.
		Why: Scalar mapping erases Null, but callable results must retain its nil state.
		How: Preserve nullable primitives in the runtime boundary's nil-capable storage.
	**/
	public static function functionResultStorageGoType(type:Type, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		return isNullablePrimitiveType(type) ? "any" : scalarGoType(type, classTypeName, enumTypeName);
	}

	/**
		What: Maps a declared Haxe function parameter to its callable Go storage type.

		Why: Haxe marks both `?timeout:Int` and `timeout:Int = 10` as optional.
		The generated function literal and every variable or field carrying it must
		therefore share one signature. Mapping only the carrier as `func(any)` makes a
		non-null-default implementation such as `func(int)` fail Go type checking.

		How: Keep pointer/nil-capable mappings unchanged and widen nullable primitives
		and optional scalar values to `any`. `lowerFunctionParams` uses the same rule
		and asserts the scalar type when the function body reads the parameter.
	**/
	public static function functionParameterStorageGoType(arg:{name:String, opt:Bool, t:Type}, classTypeName:GoClassTypeNamer,
			enumTypeName:GoEnumTypeNamer):String {
		return isNullablePrimitiveType(arg.t)
			|| (arg.opt && isPrimitiveValueType(arg.t)) ? "any" : scalarGoType(arg.t, classTypeName, enumTypeName);
	}

	/** Resolves the element type of the explicit `go.NativeSlice<T>` boundary. */
	public static function nativeSliceElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				if (declarationPath(classRef) == "go.NativeSlice" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case _:
				null;
		};
	}

	/**
		What: Resolves the element of an explicit native pointer carrier.
		Why: The Go ABI must use the declared element type at every type position,
			not infer a destination from the expression passed to a variadic call.
		How: Admit only go.NativePointer with one type parameter; other types do
			not participate in this pointer mapping.
	**/
	public static function nativePointerElementType(type:Type):Null<Type> {
		return switch (Context.follow(type)) {
			case TInst(classRef, params): declarationPath(classRef) == "go.NativePointer" && params.length == 1 ? params[0] : null;
			case _:
				null;
		};
	}

	/** The diagnostic for a `go.NativePointer` element outside the admitted set. */
	public static final NATIVE_POINTER_ELEMENT_ERROR = "go.NativePointer supports only Int, String, Bool, and go.NativeAnyMap";

	/** The diagnostic for a `go.NativeValue` element outside the admitted set. */
	public static final NATIVE_VALUE_ELEMENT_ERROR = "go.NativeValue supports only String and @:go.struct/@:go.valueType extern classes";

	/** Resolves the inner type of `go.NativeValue<T>` before alias following strips the abstract. */
	public static function nativeValueInnerType(type:Type):Null<Type> {
		var current = type;
		while (true) {
			switch (current) {
				case TMono(ref):
					var resolved = ref.get();
					if (resolved == null) {
						return null;
					}
					current = resolved;
				case TLazy(resolve):
					current = resolve();
				case TType(_, _):
					current = Context.follow(current, true);
				case TAbstract(abstractRef, params) if (declarationPath(abstractRef) == "go.NativeValue" && params.length == 1):
					return params[0];
				case _:
					return null;
			}
		}
	}

	/**
		What: Resolves explicit native Go channel carriers (`go.NativeChan<T>`,
		`go.NativeRecvChan<T>`, `go.NativeSendChan<T>`) together with their
		channel direction and optional `go.NativeValue<T>` element wrapper.

		Why: Go standard-library APIs use directional native channels (`chan T`,
		`<-chan T`, `chan<- T`) and value-element channels such as `<-chan time.Time`.

		How: Follow type aliases, monomorphs, and `Null<...>` (channels are
		natively nil-capable) while keeping the `NativeRecvChan`/`NativeSendChan`
		abstracts intact, then validate any `go.NativeValue<T>` element wrapper.
	**/
	public static function nativeChanTypeInfo(type:Type):Null<GoNativeChanInfo> {
		var current = type;
		while (true) {
			switch (current) {
				case TMono(ref):
					var resolved = ref.get();
					if (resolved == null) {
						return null;
					}
					current = resolved;
				case TLazy(resolve):
					current = resolve();
				case TType(typeRef, params) if (declarationPath(typeRef) == "Null" && params.length == 1):
					current = params[0];
				case TType(_, _):
					current = Context.follow(current, true);
				case TAbstract(abstractRef, params) if (declarationPath(abstractRef) == "Null" && params.length == 1):
					current = params[0];
				case TInst(classRef, params) if (declarationPath(classRef) == "go.NativeChan" && params.length == 1):
					return buildNativeChanInfo(GoChannelDirection.Bidirectional, params[0]);
				case TAbstract(abstractRef, params) if (declarationPath(abstractRef) == "go.NativeRecvChan" && params.length == 1):
					return buildNativeChanInfo(GoChannelDirection.ReceiveOnly, params[0]);
				case TInst(classRef, params) if (declarationPath(classRef) == "go._NativeRecvChan.NativeRecvChanHandle"
					&& params.length == 1):
					return buildNativeChanInfo(GoChannelDirection.ReceiveOnly, params[0]);
				case TAbstract(abstractRef, params) if (declarationPath(abstractRef) == "go.NativeSendChan" && params.length == 1):
					return buildNativeChanInfo(GoChannelDirection.SendOnly, params[0]);
				case TInst(classRef, params) if (declarationPath(classRef) == "go._NativeSendChan.NativeSendChanHandle"
					&& params.length == 1):
					return buildNativeChanInfo(GoChannelDirection.SendOnly, params[0]);
				case _:
					return null;
			}
		}
	}

	static function buildNativeChanInfo(direction:GoChannelDirection, rawElement:Type):GoNativeChanInfo {
		var valueInner = nativeValueInnerType(rawElement);
		if (valueInner == null) {
			return {
				direction: direction,
				elementType: rawElement,
				valueKind: GoNativeChanValueKind.Ordinary
			};
		}
		if (isNullablePrimitiveType(valueInner)) {
			Context.fatalError(NATIVE_VALUE_ELEMENT_ERROR, Context.currentPos());
		}
		return switch (Context.follow(valueInner)) {
			case TInst(classRef, _) if (declarationPath(classRef) == "String"):
				{
					direction: direction,
					elementType: valueInner,
					valueKind: GoNativeChanValueKind.NativeValueString
				};
			case TInst(classRef, _) if (isNativeGoValueExternClass(classRef.get())):
				{
					direction: direction,
					elementType: valueInner,
					valueKind: GoNativeChanValueKind.NativeValueExtern
				};
			case _:
				Context.fatalError(NATIVE_VALUE_ELEMENT_ERROR, Context.currentPos());
				{
					direction: direction,
					elementType: valueInner,
					valueKind: GoNativeChanValueKind.Ordinary
				};
		};
	}

	static function isNativeGoValueExternClass(classType:ClassType):Bool {
		return classType.isExtern
			&& (classType.meta.has(":go.struct") || classType.meta.has("go.struct") || classType.meta.has(":go.valueType")
				|| classType.meta.has("go.valueType"));
	}

	/** Maps a resolved native Go channel carrier's element type to Go syntax. */
	public static function nativeChanElementGoType(info:GoNativeChanInfo, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		return switch (info.valueKind) {
			case NativeValueString:
				"string";
			case NativeValueExtern:
				switch (Context.follow(info.elementType)) {
					case TInst(classRef, _):
						classTypeName(classRef.get());
					case _:
						"any";
				};
			case Ordinary:
				arrayElementStorageGoType(info.elementType, classTypeName, enumTypeName);
		};
	}

	/** Maps a resolved native Go channel carrier to `chan T`, `<-chan T`, or `chan<- T`. */
	public static function nativeChanGoType(info:GoNativeChanInfo, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		var elem = nativeChanElementGoType(info, classTypeName, enumTypeName);
		return switch (info.direction) {
			case Bidirectional: "chan " + elem;
			case ReceiveOnly: "<-chan " + elem;
			case SendOnly: "chan<- " + elem;
		};
	}

	/**
		What: Maps the admitted `go.NativePointer` elements to native Go element
		types: `Int`, `String` and `Bool` to `int`, `string` and `bool`, and
		`go.NativeAnyMap` to `map[string]any`.
		Why: A broader mapping could silently produce the wrong pointer destination
			for a Go API that writes through its exact ABI. Go decoders such as
			`json.Unmarshal` fill a `*map[string]any`, so the native map is the one
			admitted element that is not a scalar.
		How: Reject nullable scalars and every other element before Go type
			emission. A native map is already nullable (a nil Go map), so
			`Null<go.NativeAnyMap>` maps like the map itself.
	**/
	public static function nativePointerElementGoType(type:Type):Null<String> {
		if (isNullablePrimitiveType(type))
			return null;
		if (isNativeAnyMapType(type))
			return "map[string]any";
		return switch (Context.follow(type)) {
			case TAbstract(abstractRef, _):
				switch (declarationPath(abstractRef)) {
					case "Int": "int";
					case "Bool": "bool";
					case _: null;
				};
			case TInst(classRef, _): declarationPath(classRef) == "String" ? "string" : null;
			case _:
				null;
		};
	}

	/** True only for the explicit native Go `[]string` boundary. */
	public static function isNativeStringSliceType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TInst(classRef, _): declarationPath(classRef) == "go.NativeStringSlice";
			case _:
				false;
		};
	}

	/** True only for the explicit native Go `map[string]any` boundary, `go.NativeAnyMap`. */
	public static function isNativeAnyMapType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TInst(classRef, _): declarationPath(classRef) == "go.NativeAnyMap";
			case _:
				false;
		};
	}

	/**
		What: Recognizes the upstream byte-storage alias before ordinary alias
		following turns it into root `Array<Int>`.
		Why: The compiler-owned Bytes carrier currently stores a native `[]int`, and
		`BytesData` must remain an aliasing view of that storage rather than a copied
		portable Array.
		How: Match only the declared `haxe.io.BytesData` typedef and preserve it as an
		explicit raw array-like boundary until Bytes ownership migrates separately.
	**/
	public static function isBytesDataType(type:Type):Bool {
		return switch (type) {
			case TType(typeRef, _): declarationPath(typeRef) == "haxe.io.BytesData";
			case TMono(ref): var resolved = ref.get(); resolved != null && isBytesDataType(resolved);
			case TLazy(resolve):
				isBytesDataType(resolve());
			case _:
				false;
		};
	}

	public static function restElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, params):
				if (declarationPath(abstractRef) == "haxe.Rest" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case TType(typeRef, params):
				if (declarationPath(typeRef) == "haxe._Rest.NativeRest" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case _:
				null;
		};
	}

	public static function vectorElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, params):
				if (declarationPath(abstractRef) == "haxe.ds.Vector" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case _:
				null;
		};
	}

	public static function readOnlyArrayElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, params):
				if (declarationPath(abstractRef) == "haxe.ds.ReadOnlyArray" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case _:
				null;
		};
	}

	public static function isVoidType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Void";
			case _:
				false;
		};
	}

	static function mapAbstractGoType(params:Array<Type>):String {
		if (params.length != 2) {
			return "any";
		}

		var keyType = Context.follow(params[0]);
		return switch (keyType) {
			case TEnum(_, _):
				"*haxe__ds__EnumValueMap";
			case _:
				if (isStringType(params[0])) {
					"*haxe__ds__StringMap";
				} else if (isIntType(params[0])) {
					"*haxe__ds__IntMap";
				} else {
					"*haxe__ds__ObjectMap";
				}
		};
	}

	static function isHaxeMapAbstract(abstractType:AbstractType):Bool {
		return abstractType.name == "Map" && (abstractType.pack.length == 0 || abstractType.pack.join(".") == "haxe.ds");
	}

	public static function isDynamicCatchType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TDynamic(_):
				true;
			case TAbstract(abstractRef, _): declarationPath(abstractRef) == "Dynamic";
			case _:
				false;
		};
	}

	public static function isTypeParameterClass(classType:ClassType):Bool {
		return switch (classType.kind) {
			case KTypeParameter(_):
				true;
			case _:
				false;
		};
	}

	/**
		What: Map structural type constraints to the shared anonymous boundary.
		Why: A constraint admits both generated methods and map-backed callbacks;
		a Go method interface cannot represent both without losing source semantics.
		How: Recognize fully anonymous constraint sets and keep other erasure intact.
	**/
	static function typeParameterGoType(classType:ClassType, classTypeName:GoClassTypeNamer, enumTypeName:GoEnumTypeNamer):String {
		return switch (classType.kind) {
			case KTypeParameter(constraints): anonymousConstraintFields(constraints) == null ? "any" : "hxrt.Anonymous";
			case _: "any";
		};
	}

	public static function isHaxeExceptionClass(classType:ClassType):Bool {
		return switch (classType.pack.join(".") + "." + classType.name) {
			case "haxe.Exception":
				true;
			case _:
				false;
		};
	}

	public static function isHaxeExceptionType(type:Type):Bool {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, _):
				isHaxeExceptionClass(classRef.get());
			case _:
				false;
		};
	}
}
#end
