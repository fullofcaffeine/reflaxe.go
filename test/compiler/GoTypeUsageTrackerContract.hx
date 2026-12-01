#if macro
import haxe.macro.Context;
import haxe.macro.Type;
import haxe.macro.TypedExprTools;
import reflaxe.compiler.TypeUsageTracker;
import reflaxe.compiler.TypeUsageTracker.TypeOrModuleType;
import reflaxe.compiler.TypeUsageTracker.TypeUsageMap;
import reflaxe.go.compiler.GoTypeUsageLedger;
import reflaxe.go.compiler.GoTypeUsageTracker;
import reflaxe.go.compiler.GoTypeUsageTracker.GoClassBodyObserver;
import reflaxe.go.compiler.GoTypeUsageTracker.GoClassReads;
import reflaxe.helpers.TypeHelper;

using reflaxe.helpers.ModuleTypeHelper;
#end

/**
	Contract for the compiler's type-usage tracker.

	Why
	`GoTypeUsageTracker` replaces Reflaxe's `TypeUsageTracker` as the source of
	the maps that the type-usage ledger reads, and it keeps the id of each enum,
	typedef, and abstract for the whole compilation. A map that differs from
	Reflaxe's in one entry, one level, or in which of two entries with one id it
	keeps would change the type-usage report and every registry and planner
	decision built on it.

	What
	For every module type of the two fixture modules and of a set of standard
	library modules, tracked by one tracker in both orders, proves that:
	- the map has the same levels as Reflaxe's map for that module type, and each
	  level has the same entries in the same order, with and without an observer.
	  An entry is compared by its id, its kind, and its ledger shape, so the two
	  fixture modules' type parameters `pick.V`, which print alike, are told
	  apart;
	- the observer gets every superclass and interface, every field, and every
	  expression of every field body once;
	- the ledger's `collect(...)`, which records the class bodies in the
	  tracker's walk and shares its class reads, writes the report of the plain
	  ledger walk (`collectPlain(...)`) fed with Reflaxe's map, and reads fewer
	  classes than the plain tracker and ledger together;
	- `readClassFields(...)` lists a class's constructor, instance fields, and
	  static fields with their bodies;
	- the fixture maps use every level;
	- the tracker kept ids only for enums, typedefs, and abstracts, and kept one
	  for each of the same-named private declarations of the two modules;
	- `GoClassReads` reads a reference object once until `clear()`, reads two
	  references to one class twice, keeps at most `LIMIT` reads, and gives each
	  `pick.V` its own class.

	How
	After the initialization macros, loads the modules and calls Reflaxe's
	`TypeUsageTracker.trackTypesInModuleType(...)` (the unchanged vendored
	tracker, which is the oracle) next to `GoTypeUsageTracker.track(...)` for
	each module type. The plain ledger reads every class with `ref.get()`.
**/
@:access(reflaxe.go.compiler.GoTypeUsageLedger)
@:access(reflaxe.go.compiler.GoTypeUsageTracker)
@:access(reflaxe.go.compiler.GoClassReads)
class GoTypeUsageTrackerContract {
	#if macro
	static final FIXTURE_MODULES = ["GoTypeUsageTrackerContractFixture", "GoTypeUsageTrackerContractOtherFixture"];

	static final STD_MODULES = [
		"Lambda",
		"StringTools",
		"haxe.EnumTools",
		"haxe.Int64",
		"haxe.ds.ArraySort",
		"haxe.ds.BalancedTree",
		"haxe.ds.List",
		"haxe.ds.Option",
		"haxe.ds.Vector",
		"haxe.format.JsonPrinter",
		"haxe.io.Bytes"
	];

	public static function check():Void {
		Context.onAfterInitMacros(run);
	}

	static function require(value:Bool, message:String):Void {
		if (!value)
			Context.fatalError("GoTypeUsageTrackerContract: " + message, Context.currentPos());
	}

	static function moduleTypes(module:String):Array<ModuleType> {
		final result:Array<ModuleType> = [];
		for (type in Context.getModule(module)) {
			final moduleType = TypeHelper.toModuleType(type);
			require(moduleType != null, "module type of " + Std.string(type));
			if (moduleType != null)
				result.push(moduleType);
		}
		return result;
	}

	/** The levels and entries of one map, in the map's own order. */
	static function render(usage:TypeUsageMap, shapes:GoTypeUsageLedger):String {
		final lines:Array<String> = [];
		for (level in usage.keys()) {
			lines.push("level " + Std.int(level));
			final entries = usage.get(level);
			if (entries != null)
				for (entry in entries)
					lines.push("  " + entryLabel(entry, shapes));
		}
		return lines.join("\n");
	}

	static function entryLabel(entry:TypeOrModuleType, shapes:GoTypeUsageLedger):String {
		return switch (entry) {
			case EModuleType(moduleType):
				"module "
				+ moduleType.getUniqueId()
				+ " "
				+ GoTypeUsageLedger.renderShapeJson(GoTypeUsageLedger.moduleTypeShape(moduleType));
			case EType(type):
				"type " + TypeHelper.getUniqueId(type) + " " + GoTypeUsageLedger.renderShapeJson(shapes.typeShape(type));
		};
	}

	/** The ids of the type parameter classes that print as `printed` in one map, with one reference for each. */
	static function parameterIds(usage:TypeUsageMap, printed:String, into:Map<String, Ref<ClassType>>):Void {
		for (level in usage.keys()) {
			final entries = usage.get(level);
			if (entries == null)
				continue;
			for (entry in entries)
				switch (entry) {
					case EModuleType(TClassDecl(classRef)) if (classRef.toString() == printed):
						into.set(TClassDecl(classRef).getUniqueId(), classRef);
					case _:
				}
		}
	}

	/** `readClassFields(...)` names every field of a class in Reflaxe's order with its body. */
	static function requireClassFields(moduleType:ModuleType):Void {
		switch (moduleType) {
			case TClassDecl(classRef):
				final classType = classRef.get();
				final expected:Array<ClassField> = classType.constructor == null ? [] : [classType.constructor.get()];
				for (field in classType.fields.get())
					expected.push(field);
				for (field in classType.statics.get())
					expected.push(field);
				final classFields = GoTypeUsageTracker.readClassFields(classType);
				require(classFields.length == expected.length, "class field count of " + moduleType.getPath());
				for (index in 0...expected.length) {
					final tracked = classFields[index];
					final name = moduleType.getPath() + "." + expected[index].name;
					require(tracked.field.name == expected[index].name, "class field " + index + ": " + name);
					final body = expected[index].expr();
					require((tracked.body == null) == (body == null), "body of " + name);
					if (body != null && tracked.body != null)
						require(haxe.macro.TypedExprTools.toString(tracked.body) == haxe.macro.TypedExprTools.toString(body), "body of " + name);
				}
			case _:
		}
	}

	/**
		The ledger's walk of a class before it recorded the class bodies in the
		tracker's walk, kept as the oracle for this contract: the evidence of
		`usage`, then the superclass and interfaces, and each field's declared type
		before every expression of its body. Do not optimize it.
	**/
	static function collectPlain(ledger:GoTypeUsageLedger, moduleType:ModuleType, usage:TypeUsageMap):Void {
		if (!GoTypeUsageLedger.isProjectOwner(moduleType))
			return;
		final entry = ledger.moduleEvidence(moduleType);
		ledger.collectTypeUsage(entry, usage);
		switch (moduleType) {
			case TClassDecl(classRef):
				final classType = classRef.get();
				if (classType.superClass != null)
					ledger.addTypeShape(entry, ExtendedFrom, TInst(classType.superClass.t, classType.superClass.params));
				for (implemented in classType.interfaces)
					ledger.addTypeShape(entry, ExtendedFrom, TInst(implemented.t, implemented.params));
				for (tracked in GoTypeUsageTracker.readClassFields(classType)) {
					ledger.recordFieldType(entry, tracked.field);
					final body = tracked.body;
					if (body != null) {
						function visit(expr:TypedExpr):Void {
							ledger.recordExpression(entry, expr);
							TypedExprTools.iter(expr, visit);
						}
						visit(body);
					}
				}
			case _:
		}
	}

	/** The number of parts a plain walk of a class body gives an observer, as `extended fields expressions`. */
	static function plainParts(moduleType:ModuleType):String {
		return switch (moduleType) {
			case TClassDecl(classRef):
				final classType = classRef.get();
				var expressions = 0;
				function count(expr:TypedExpr):Void {
					expressions++;
					TypedExprTools.iter(expr, count);
				}
				final fields = GoTypeUsageTracker.readClassFields(classType);
				for (tracked in fields) {
					final body = tracked.body;
					if (body != null)
						count(body);
				}
				(classType.superClass == null ? 0 : 1) + classType.interfaces.length + " " + fields.length + " " + expressions;
			case _:
				"0 0 0";
		};
	}

	/** `GoClassReads` keeps a read for one reference object only, and keeps a bounded number of them. */
	static function requireClassReads(pickRefs:Array<Ref<ClassType>>):Void {
		final reads = new CountingClassReads();
		final first = classRef("GoTypeUsageTrackerContractFixture.GoTypeUsageTrackerContractBase");
		final second = classRef("GoTypeUsageTrackerContractFixture.GoTypeUsageTrackerContractBase");
		require(first != second, "two encodings of one class give two reference objects");
		final read = reads.read(first);
		require(reads.read(first) == read && reads.reads == 1, "one reference object is read once");
		require(reads.read(second) != read && reads.reads == 2, "another reference to the same class is read again");
		reads.clear();
		require(reads.read(first) != read && reads.reads == 3, "clear() drops the reads");
		reads.clear();
		final many = [
			for (_ in 0...GoClassReads.LIMIT + 1) classRef("GoTypeUsageTrackerContractFixture.GoTypeUsageTrackerContractBase")
		];
		for (ref in many)
			reads.read(ref);
		require(reads.count <= GoClassReads.LIMIT, "at most LIMIT reads are kept (" + reads.count + ")");
		require(pickRefs.length == 2 && pickRefs[0].toString() == pickRefs[1].toString(), "two pick.V references print alike");
		reads.clear();
		final modules = [for (ref in pickRefs) reads.read(ref).module];
		require(modules[0] != modules[1], "each pick.V is read as its own class: " + modules);
	}

	static function classRef(path:String):Ref<ClassType> {
		return switch (Context.getType(path)) {
			case TInst(ref, _): ref;
			case _:
				Context.fatalError("GoTypeUsageTrackerContract: " + path + " is not a class", Context.currentPos());
		};
	}

	static function run():Void {
		final fixtureTypes:Array<ModuleType> = [];
		for (module in FIXTURE_MODULES)
			for (moduleType in moduleTypes(module))
				fixtureTypes.push(moduleType);
		final all = fixtureTypes.copy();
		for (module in STD_MODULES)
			for (moduleType in moduleTypes(module))
				all.push(moduleType);
		require(fixtureTypes.length >= 14, "fixture module types were loaded (" + fixtureTypes.length + ")");

		// The compiler tracks module types after Haxe has typed every field. Here
		// typing is still lazy: the first `field.expr()` of a field types it, and
		// only a later read of the field sees its typed signature. One discarded
		// pass puts every field into the compiler's state before the comparison.
		for (moduleType in all)
			TypeUsageTracker.trackTypesInModuleType(moduleType);

		// One tracker for every module type and both orders, so kept ids are reused.
		final tracker = new GoTypeUsageTracker();
		final shapes = new GoTypeUsageLedger();
		final plainReads = new PlainClassReads();
		final expectedLedger = new GoTypeUsageLedger(plainReads);
		final plainTracker = new GoTypeUsageTracker(plainReads);
		final sharedReads = new CountingClassReads();
		final actualLedger = new GoTypeUsageLedger(sharedReads);
		final levels = new Map<Int, Bool>();
		final pickIds = new Map<String, Ref<ClassType>>();
		var entries = 0;
		for (round in 0...2) {
			final ordered = round == 0 ? all : [for (index in 0...all.length) all[all.length - 1 - index]];
			for (index in 0...ordered.length) {
				final moduleType = ordered[index];
				final expected = TypeUsageTracker.trackTypesInModuleType(moduleType);
				final actual = tracker.track(moduleType);
				requireClassFields(moduleType);
				final expectedText = render(expected, shapes);
				final actualText = render(actual, shapes);
				require(actualText == expectedText, "map of " + moduleType.getPath() + ":\n" + actualText + "\ninstead of\n" + expectedText);
				var extended = 0;
				var fields = 0;
				var expressions = 0;
				final observer:GoClassBodyObserver = {
					extended: _ -> extended++,
					fieldType: _ -> fields++,
					expression: _ -> expressions++
				};
				final observedText = render(tracker.track(moduleType, observer), shapes);
				require(observedText == expectedText, "observed map of "
					+ moduleType.getPath()
					+ ":\n"
					+ observedText
					+ "\ninstead of\n"
					+ expectedText);
				final parts = extended + " " + fields + " " + expressions;
				require(parts == plainParts(moduleType), "observed parts of "
					+ moduleType.getPath()
					+ ": "
					+ parts
					+ " instead of "
					+ plainParts(moduleType));
				if (round == 0) {
					if (GoTypeUsageLedger.isProjectOwner(moduleType))
						plainTracker.track(moduleType);
					collectPlain(expectedLedger, moduleType, expected);
					actualLedger.collect(moduleType);
					if (index < fixtureTypes.length) {
						for (level in actual.keys()) {
							final values = actual.get(level);
							if (values != null && values.length > 0) {
								levels.set(Std.int(level), true);
								entries += values.length;
							}
						}
						parameterIds(actual, "pick.V", pickIds);
					}
				}
			}
		}
		require(entries > 100, "fixture maps have entries (" + entries + ")");
		for (index in 0...TypeUsageLevel.LevelCount())
			require(levels.exists(1 << index), "fixture maps use level " + (1 << index));
		require([for (id in pickIds.keys()) id].length == 2, "both modules' pick.V were tracked with their own ids");
		requireClassReads([for (ref in pickIds) ref]);

		final expectedReport = GoTypeUsageLedger.renderJson(expectedLedger.snapshot([], "hxrt"));
		final actualReport = GoTypeUsageLedger.renderJson(actualLedger.snapshot([], "hxrt"));
		require(expectedReport.indexOf('"module": "GoTypeUsageTrackerContractFixture"') != -1, "fixture owners reach the ledger");
		require(actualReport == expectedReport, "ledger report:\n" + actualReport + "\ninstead of\n" + expectedReport);
		// The plain tracker and ledger read each class reference on every use; the shared walk reads most of them once.
		require(sharedReads.reads > 0 && sharedReads.reads * 4 < plainReads.reads * 3,
			"the tracker and the ledger share class reads ("
			+ sharedReads.reads
			+ " instead of "
			+ plainReads.reads
			+ ")");

		// Ids are kept only for enums, typedefs, and abstracts, one per declaration.
		final keys = [for (key in tracker.declarationIds.keys()) key];
		require(keys.length > 10, "the tracker kept declaration ids (" + keys.length + ")");
		for (key in keys)
			require(["E", "T", "A"].indexOf(key.charAt(0)) != -1, "kept the id of " + key);
		for (name in ["THidden", "AScore", "EChoice"]) {
			final kind = name.charAt(0);
			final suffix = "." + name.substr(1);
			final matching = [
				for (key in keys)
					if (key.charAt(0) == kind && StringTools.endsWith(key, suffix)) tracker.declarationIds.get(key)
			];
			require(matching.length == 2 && matching[0] != matching[1], "private "
				+ name.substr(1)
				+ " of both modules kept apart: "
				+ matching);
		}

		Sys.println("type usage tracker contract passed");
	}
	#end
}

#if macro
/** Reads every class with `ref.get()` and keeps none: the reads before the tracker and the ledger shared them. */
private class PlainClassReads extends GoClassReads {
	public var reads = 0;

	override public function read(ref:Ref<ClassType>):ClassType {
		reads++;
		return ref.get();
	}
}

/** Counts the classes that `GoClassReads` reads. */
private class CountingClassReads extends GoClassReads {
	public var reads = 0;

	override function readClass(ref:Ref<ClassType>):ClassType {
		reads++;
		return ref.get();
	}
}
#end
