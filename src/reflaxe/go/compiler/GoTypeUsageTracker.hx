package reflaxe.go.compiler;

#if (macro || reflaxe_runtime)
import haxe.macro.Context;
import haxe.macro.Type;
import haxe.macro.TypedExprTools;
import reflaxe.compiler.TypeUsageTracker.TypeOrModuleType;
import reflaxe.compiler.TypeUsageTracker.TypeUsageLevel;
import reflaxe.compiler.TypeUsageTracker.TypeUsageMap;
import reflaxe.helpers.TypeHelper;

using reflaxe.helpers.BaseTypeHelper;
using reflaxe.helpers.ModuleTypeHelper;

/**
	One type that a module type uses, with every level seen for it so far.

	Why / What / How
	- The map keeps the first value seen for an id, so later values with the
	  same id only add levels.
	- `levels` is a bit set of `TypeUsageLevel` values.
**/
private typedef GoTypeUsageEntry = {
	final usage:TypeOrModuleType;
	var levels:Int;
}

/**
	One field of a class with its decoded body.

	Why
	The tracker and the type-usage ledger both walk every field body of a
	project class. `ClassField.expr()` builds the whole typed body again as new
	macro values on every call, so decoding it once for both halves that cost.

	What
	`field` as `ClassType.constructor`, `fields`, or `statics` returned it, and
	`body`, the value of `field.expr()`.

	How
	`GoTypeUsageTracker.readClassFields(...)` reads them. The tracker walks them
	and hands each part to a `GoClassBodyObserver`, so the ledger records the
	same bodies in the same walk.
**/
typedef GoTrackedClassField = {
	final field:ClassField;
	final body:Null<TypedExpr>;
}

/**
	Receives the parts of a class body while `GoTypeUsageTracker` records them.

	Why
	The type-usage ledger converts the type of every expression of a class into
	a shape, and reads the same classes that the tracker has just read for their
	ids. When the ledger records each part right after the tracker, both can use
	one read of each class (see `GoClassReads`).

	What
	- `extended`: a superclass or an implemented interface, as
	  `TInst(ref, parameters)`;
	- `fieldType`: a field, after its body, for its declared type;
	- `expression`: one expression, before its subexpressions.

	How
	`GoTypeUsageTracker.track(...)` calls them in its own order, after it has
	recorded the same part.
**/
typedef GoClassBodyObserver = {
	final extended:(type:Type) -> Void;
	final fieldType:(field:ClassField) -> Void;
	final expression:(expr:TypedExpr) -> Void;
}

/**
	The classes read while one part of a class body is recorded, kept by
	reference.

	Why
	The type-usage tracker reads every class in an expression's type to find its
	id, and the type-usage ledger reads the same classes again to convert the
	type into a shape. `Ref.get()` builds the whole class declaration again on
	every call: on the BeadsHX bootstrap compile the tracker read about 117,000
	classes and the ledger about 145,000. Classes cannot be kept by path, because
	type parameter classes print alike (see `GoTypeUsageTracker`). Keeping every
	read of a class body until the ledger walked it was exact, but it kept about
	100,000 declarations alive, so the garbage collector copied them out of its
	young generation and the compile got no faster (haxe_go-88um). Sharing the
	reads of each part leaves about 150,000 reads, and the collector copies no
	more than before.

	What
	`read(ref)` returns `ref.get()`. It reads the class only the first time it
	gets this reference object after the last `clear()`.

	How
	The macro interpreter builds a new reference object each time it converts a
	type, so one reference object names one class, also when two type parameter
	classes print alike. `==` compares the objects themselves. A class's package,
	module, name, kind, parameters, and metadata do not change after typing, so a
	kept read is the value a new read would give. The tracker clears the reads at
	each part it records, so a declaration lives only while the tracker and the
	ledger record one expression or field type, and the collector can drop it
	young. At most `LIMIT` reads are kept between two clears.
**/
class GoClassReads {
	static inline final LIMIT = 16;

	final refs:Array<Null<Ref<ClassType>>> = [];
	final classes:Array<Null<ClassType>> = [];
	var count = 0;

	public function new() {}

	/** `ref.get()`, read once for each reference object between two clears. */
	public function read(ref:Ref<ClassType>):ClassType {
		for (index in 0...count) {
			if (refs[index] == ref) {
				final kept = classes[index];
				if (kept != null)
					return kept;
			}
		}
		if (count == LIMIT)
			clear();
		final classType = readClass(ref);
		refs[count] = ref;
		classes[count] = classType;
		count++;
		return classType;
	}

	/** Read one class with `ref.get()`; contracts override it to count the reads. */
	function readClass(ref:Ref<ClassType>):ClassType {
		return ref.get();
	}

	/** Drop every kept read. */
	public function clear():Void {
		for (index in 0...count) {
			refs[index] = null;
			classes[index] = null;
		}
		count = 0;
	}
}

/**
	Builds Reflaxe's `TypeUsageMap` of a module type, reading each enum, typedef,
	and abstract declaration only once per compilation.

	Why
	Reflaxe's `TypeUsageTracker` names every type it records by an id from
	`ModuleTypeHelper.getUniqueId(...)`, which reads the declaration with
	`Ref.get()`. It does this for every expression node and every type argument,
	and reading an abstract builds its whole declaration again (fields,
	operators, casts, metadata). On the BeadsHX bootstrap compile that was
	213,862 reads and about 3.3 s, of which abstracts took 2.2 s, although the
	program has only 667 distinct enums, typedefs, and abstracts.

	What
	`track(moduleType)` returns the map that Reflaxe's
	`TypeUsageTracker.trackTypesInModuleType(moduleType)` returns: the same
	levels and, in each level, the same entries in the same order.
	`GoTypeUsageTrackerContract` compares the two. The rules are Reflaxe's:
	- every expression records its type at `Expression`, except `new`
	  (`Constructed`) and variable declarations (`VariableType`); a static field
	  access also records its class at `StaticAccess`;
	- a variable field records its type at `VariableDeclaration`; a method and
	  an enum constructor record their argument and return types at
	  `FunctionDeclaration`; a superclass, interface, typedef target, or followed
	  abstract records at `ExtendedFrom`;
	- recording a type records its declaration, and then, at the same level,
	  each function argument and return type, each anonymous field type, and
	  each type argument. A function or anonymous type is also an entry itself,
	  named by its printed form;
	- an abstract seen for the first time at a level also records its followed
	  underlying type at that level.
	Reflaxe adds `haxe.Function` for function types only after
	`TypeUsageTracker.init()`, which neither Reflaxe nor haxe.go calls, so
	neither tracker adds it.

	How
	A declaration id depends only on the declaration's package, module, and
	name, which never change after Haxe creates it. Haxe gives each enum,
	typedef, and abstract of a compilation its own type path, and private ones a
	module-specific path (`pack._Module.Name`), so the path that
	`GoTypeMapper.declarationPath(...)` reads without decoding names one
	declaration. `declarationIds` keeps those ids by kind and path. Classes are
	read for every part of a body: type parameter classes print alike (each local
	`pick<V>` owns a `pick.V`, and BeadsHX has two different `append.T`), so a
	class path does not name one declaration. The reads go through `reads`, which
	the type-usage ledger shares, so the ledger uses them when it records the same
	part (`track(moduleType, observer)`). The compiler creates a new tracker for
	every compilation, so no id survives into the next compilation on a
	compilation server.
**/
class GoTypeUsageTracker {
	/** Ids of enums (`E`), typedefs (`T`), and abstracts (`A`), by kind letter and declaration path. */
	final declarationIds:Map<String, String> = [];

	/** Entries of the module type being tracked, by id. */
	var entries:Map<String, GoTypeUsageEntry> = [];

	/** The classes read for the part being recorded; cleared at each part. */
	final reads:GoClassReads;

	/** Receives each part of the class body being tracked, or null. */
	var observer:Null<GoClassBodyObserver> = null;

	/** `reads` is shared with the type-usage ledger that records the same parts; by default the tracker has its own. */
	public function new(?reads:GoClassReads) {
		this.reads = reads == null ? new GoClassReads() : reads;
	}

	/**
		Read the constructor, instance fields, and static fields of a class, in
		that order, with each body decoded once.
	**/
	public static function readClassFields(classType:ClassType):Array<GoTrackedClassField> {
		final result:Array<GoTrackedClassField> = [];
		if (classType.constructor != null)
			result.push(trackedField(classType.constructor.get()));
		for (field in classType.fields.get())
			result.push(trackedField(field));
		for (field in classType.statics.get())
			result.push(trackedField(field));
		return result;
	}

	static function trackedField(field:ClassField):GoTrackedClassField {
		return {field: field, body: field.expr()};
	}

	/**
		Build the type-usage map of one module type.

		Why / What / How
		- The map is the same with or without `observer`.
		- For a class, `observer` gets each superclass and interface, each
		  expression of each field body, and each field, right after the tracker
		  recorded that part, while `reads` still holds the classes the tracker
		  read for it.
	**/
	public function track(moduleType:ModuleType, ?observer:GoClassBodyObserver):TypeUsageMap {
		entries = [];
		this.observer = observer;
		switch (moduleType) {
			case TClassDecl(classRef):
				final classType = classRef.get();
				if (classType.superClass != null)
					recordExtended(classType.superClass.t, classType.superClass.params);
				for (implemented in classType.interfaces)
					recordExtended(implemented.t, implemented.params);
				for (tracked in readClassFields(classType))
					recordField(tracked);
			case TEnumDecl(enumRef):
				final enumType = enumRef.get();
				// Visit constructors in the map's own key order, as Reflaxe does.
				for (name in enumType.constructs.keys()) {
					final construct = enumType.constructs.get(name);
					if (construct != null)
						recordSignature(construct.type);
				}
			case TTypeDecl(typeRef):
				recordType(typeRef.get().type, TypeUsageLevel.ExtendedFrom);
			case TAbstract(_):
				recordType(Context.followWithAbstracts(TypeHelper.fromModuleType(moduleType)), TypeUsageLevel.ExtendedFrom);
		}
		this.observer = null;
		reads.clear();
		return usageMap();
	}

	function recordExtended(classRef:Ref<ClassType>, parameters:Array<Type>):Void {
		reads.clear();
		recordModuleType(TClassDecl(classRef), TypeUsageLevel.ExtendedFrom);
		for (parameter in parameters)
			recordType(parameter, TypeUsageLevel.ExtendedFrom);
		final current = observer;
		if (current != null)
			current.extended(TInst(classRef, parameters));
	}

	/** Record a field's body first, then its declared type. */
	function recordField(tracked:GoTrackedClassField):Void {
		final field = tracked.field;
		final body = tracked.body;
		if (body != null)
			recordExpression(body);
		reads.clear();
		switch (field.kind) {
			case FVar(_, _):
				recordType(field.type, TypeUsageLevel.VariableDeclaration);
			case FMethod(_):
				recordSignature(field.type);
		}
		final current = observer;
		if (current != null)
			current.fieldType(field);
	}

	/** Record the argument and return types of a function type, but not the function type itself. */
	function recordSignature(type:Type):Void {
		switch (type) {
			case TFun(arguments, returnType):
				for (argument in arguments)
					recordType(argument.t, TypeUsageLevel.FunctionDeclaration);
				recordType(returnType, TypeUsageLevel.FunctionDeclaration);
			case _:
		}
	}

	/**
		Record one expression, hand it to the observer, then record its
		subexpressions in `TypedExprTools.iter(...)` order.
	**/
	function recordExpression(expr:TypedExpr):Void {
		reads.clear();
		switch (expr.expr) {
			case TField(_, FStatic(classRef, _)):
				// `TypeHelper.fromModuleType(TClassDecl(classRef))`, with the class read through `reads`.
				final parameters = [for (parameter in reads.read(classRef).params) parameter.t];
				recordType(TInst(classRef, parameters), TypeUsageLevel.StaticAccess);
			case _:
		}
		switch (expr.expr) {
			case TNew(classRef, parameters, _):
				recordType(TInst(classRef, parameters), TypeUsageLevel.Constructed);
			case TVar(variable, _):
				recordType(variable.t, TypeUsageLevel.VariableType);
			case _:
				recordType(expr.t, TypeUsageLevel.Expression);
		}
		final current = observer;
		if (current != null)
			current.expression(expr);
		TypedExprTools.iter(expr, recordExpression);
	}

	/**
		Record a type's declaration, the type itself when it is a function or an
		anonymous structure, its function arguments and return type or its
		anonymous fields, and its type arguments, all at `level`.
	**/
	function recordType(type:Null<Type>, level:TypeUsageLevel):Void {
		if (type == null)
			return;
		final declaration = TypeHelper.toModuleType(type);
		if (declaration != null)
			recordModuleType(declaration, level);
		switch (type) {
			case TFun(arguments, returnType):
				record(TypeHelper.getUniqueId(type), EType(type), level);
				for (argument in arguments)
					recordType(argument.t, level);
				recordType(returnType, level);
			case TAnonymous(anonymousRef):
				record(TypeHelper.getUniqueId(type), EType(type), level);
				for (field in anonymousRef.get().fields)
					recordType(field.type, level);
			case _:
		}
		final parameters = TypeHelper.getParams(type);
		if (parameters != null)
			for (parameter in parameters)
				recordType(parameter, level);
	}

	/** Record a declaration; an abstract new at this level also records its followed type. */
	function recordModuleType(moduleType:ModuleType, level:TypeUsageLevel):Void {
		if (!record(declarationId(moduleType), EModuleType(moduleType), level))
			return;
		switch (moduleType) {
			case TAbstract(_):
				recordType(Context.followWithAbstracts(TypeHelper.fromModuleType(moduleType)), level);
			case _:
		}
	}

	/** Add `level` to the entry `id`, creating it with `usage`; true when the entry or the level is new. */
	function record(id:String, usage:TypeOrModuleType, level:Int):Bool {
		final entry = entries.get(id);
		if (entry == null) {
			entries.set(id, {usage: usage, levels: level});
			return true;
		}
		if ((entry.levels & level) != 0)
			return false;
		entry.levels |= level;
		return true;
	}

	/**
		`ModuleTypeHelper.getUniqueId(moduleType)`, read once per enum, typedef,
		or abstract declaration, and for a class once per reference in the part
		being recorded (see the class notes).
	**/
	function declarationId(moduleType:ModuleType):String {
		final key = switch (moduleType) {
			case TClassDecl(_): null;
			case TEnumDecl(enumRef): "E" + GoTypeMapper.declarationPath(enumRef);
			case TTypeDecl(typeRef): "T" + GoTypeMapper.declarationPath(typeRef);
			case TAbstract(abstractRef): "A" + GoTypeMapper.declarationPath(abstractRef);
		};
		if (key == null)
			return switch (moduleType) {
				case TClassDecl(classRef):
					// The expression of `ModuleTypeHelper.getUniqueId(...)`, on the class read through `reads`.
					final classType = reads.read(classRef);
					"C|" + classType.pack.join("_") + classType.globalName(false);
				case _:
					moduleType.getUniqueId();
			};
		var id = declarationIds.get(key);
		if (id == null) {
			id = moduleType.getUniqueId();
			declarationIds.set(key, id);
		}
		return id;
	}

	/**
		Every level, in increasing order, each with its entries in the key order of
		`entries`. Reflaxe builds its map the same way from a map with the same ids
		added in the same order, so both maps list the entries in the same order.
	**/
	function usageMap():TypeUsageMap {
		final usage:TypeUsageMap = [];
		for (index in 0...TypeUsageLevel.LevelCount())
			usage.set(1 << index, []);
		for (id in entries.keys()) {
			final entry = entries.get(id);
			if (entry == null)
				continue;
			for (index in 0...TypeUsageLevel.LevelCount()) {
				final level = 1 << index;
				final values = usage.get(level);
				if ((entry.levels & level) != 0 && values != null)
					values.push(entry.usage);
			}
		}
		return usage;
	}
}
#end
