import go.NativeSlice;
import haxe.Constraints.Function;
import hxrt.reflect.NativeReflect;
import hxrt.reflect.ReflectFieldLookup;
import reflaxe.go.internal.CompilerReflect;

/**
	What:
	- Implements the complete Haxe 4.3.7 `Reflect` API as staged source for
	  `haxe.go`.

	Why:
	- The mainstream Haxe stdlib implementation cannot be used unchanged on
	  `haxe.go` because it is an extern contract whose dynamic object operations
	  must be supplied by each target.
	- Lookup order, property access, copying, deletion, and var-args adaptation are
	  public Haxe policy. They do not belong in a monolithic compiler-generated Go
	  shim merely because two lookup steps consume compiler-known metadata.
	- `Dynamic` is intentional at this boundary because `Reflect` is Haxe's
	  explicitly untyped API. It is kept out of ordinary compiler and runtime
	  ownership everywhere else.

	How:
	- Ask the same-package `CompilerReflect` adapter only for closed-world facts:
	  class-token RTTI, generated lowercase fields and methods, and enum carriers.
	- Delegate erased Go map/struct/function inspection to the typed
	  `NativeReflect` runtime boundary.
	- Preserve lookup precedence explicitly as class-token metadata, native map or
	  exported struct field, Array or String member, generated Haxe field,
	  generated Haxe method, then exported native Go method. `hasField` skips the
	  Array and String members, which `--interp` does not report as fields.
**/
@:coreApi
class Reflect {
	public static function hasField(o:Dynamic, field:String):Bool {
		if (o == null)
			return false;
		if (CompilerReflect.hasTypeField(o, field))
			return true;
		if (NativeReflect.lookupField(o, field).found)
			return true;
		if (CompilerReflect.hasGeneratedField(o, field))
			return true;
		if (CompilerReflect.generatedMethod(o, field) != null)
			return true;
		return NativeReflect.lookupMethod(o, field).found;
	}

	/**
		What: Reads `field` of `o` in the lookup order of the class comment.

		Why `@:ifFeature`: the compiler lowers `o.f` on a `Dynamic` value, and a
		field of a `Dynamic` element (`d[0].f`), to a call of this member. Haxe's
		dead-code elimination runs before that lowering and cannot see the call, so
		`--dce full` removed the member when nothing named `Reflect` and the Go
		build failed with `undefined: Reflect_field`.

		How: Keep the member only when the elimination reports one of those
		accesses. It reports `o.f` as `dynamic_read`, also when `o.f` is the target
		of an assignment, and `d[0]` as `dynamic_array_read`; it reports the
		structural `.f` of `d[0].f` only as an anonymous read. Default dead-code
		elimination keeps the whole staged class, so this changes nothing there.
	**/
	@:ifFeature("dynamic_read", "dynamic_array_read")
	public static function field(o:Dynamic, field:String):Dynamic {
		if (o == null)
			return null;

		var typeValue = CompilerReflect.typeField(o, field);
		if (typeValue != null || CompilerReflect.hasTypeField(o, field))
			return typeValue;

		var nativeField:ReflectFieldLookup = NativeReflect.lookupField(o, field);
		if (nativeField.found)
			return nativeField.value;

		var builtinMember:ReflectFieldLookup = NativeReflect.lookupBuiltin(o, field);
		if (builtinMember.found)
			return builtinMember.value;

		var generatedField = CompilerReflect.generatedField(o, field);
		if (generatedField != null || CompilerReflect.hasGeneratedField(o, field))
			return generatedField;

		var generatedMethod = CompilerReflect.generatedMethod(o, field);
		if (generatedMethod != null)
			return generatedMethod;

		var nativeMethod = NativeReflect.lookupMethod(o, field);
		return nativeMethod.found ? nativeMethod.value : null;
	}

	/**
		What: Writes `field` of `o`; a null `o` raises `Null Access` as in `--interp`.

		Why `@:ifFeature`: the compiler lowers `o.f = v`, `o.f += v`, `o.f++` and
		the same updates of a field of a `Dynamic` element (`d[0].f = v`) to a call
		of this member after dead-code elimination has run (see `field`).

		How: Keep the member for a reported `dynamic_write`, and also for
		`dynamic_read` and `dynamic_array_read`: the elimination reports `o.f++`
		and `o.f--` only as a read of `o.f`, and `d[0].f = v` only as a read of
		`d[0]`. A program with dynamic reads and no writes therefore keeps this
		small member too.
	**/
	@:ifFeature("dynamic_write", "dynamic_read", "dynamic_array_read")
	public static function setField(o:Dynamic, field:String, value:Dynamic):Void {
		if (o == null)
			throw "Null Access";
		if (NativeReflect.setField(o, field, value))
			return;
		CompilerReflect.setGeneratedField(o, field, value);
	}

	public static function getProperty(o:Dynamic, field:String):Dynamic {
		var getter = Reflect.field(o, "get_" + field);
		return getter == null ? Reflect.field(o, field) : Reflect.callMethod(o, cast getter, []);
	}

	public static function setProperty(o:Dynamic, field:String, value:Dynamic):Void {
		var setter = Reflect.field(o, "set_" + field);
		if (setter == null) {
			Reflect.setField(o, field, value);
			return;
		}
		Reflect.callMethod(o, cast setter, [value]);
	}

	public static function callMethod(o:Dynamic, func:Function, args:Array<Dynamic>):Dynamic {
		return CompilerReflect.callMethod(func, NativeSlice.fromArray(args));
	}

	public static function fields(o:Dynamic):Array<String> {
		var generatedFields = CompilerReflect.generatedFields(o);
		if (generatedFields != null)
			return generatedFields;
		return NativeReflect.fields(o).toArray();
	}

	public static inline function isFunction(f:Dynamic):Bool {
		return NativeReflect.isFunction(f);
	}

	public static function compare<T>(a:T, b:T):Int {
		return NativeReflect.compare(a, b);
	}

	public static inline function compareMethods(f1:Dynamic, f2:Dynamic):Bool {
		return NativeReflect.compareMethods(f1, f2);
	}

	public static inline function isObject(v:Dynamic):Bool {
		return NativeReflect.isObject(v);
	}

	public static inline function isEnumValue(v:Dynamic):Bool {
		return CompilerReflect.isEnumValue(v);
	}

	public static inline function deleteField(o:Dynamic, field:String):Bool {
		return NativeReflect.deleteField(o, field);
	}

	/**
		Copy source fields shallowly into a new anonymous object. Generated classes
		hide their fields from Go reflection, so their compiler-provided field list
		is consumed here in staged Haxe; the runtime still handles native maps.
	**/
	public static function copy<T>(o:Null<T>):Null<T> {
		if (o == null)
			return null;
		final fields = CompilerReflect.generatedFields(o);
		if (fields == null)
			return cast NativeReflect.copy(o);
		final result = {};
		for (field in fields)
			Reflect.setField(result, field, Reflect.field(o, field));
		return cast result;
	}

	@:overload(function(f:Array<Dynamic>->Void):Dynamic {})
	public static function makeVarArgs(f:Array<Dynamic>->Dynamic):Dynamic {
		return NativeReflect.makeVarArgs(f);
	}
}
