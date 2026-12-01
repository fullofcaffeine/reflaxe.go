package reflaxe.go.compiler;

#if (macro || reflaxe_runtime)
import haxe.macro.Context;
import haxe.macro.PositionTools;
import haxe.macro.Type;
import reflaxe.compiler.TypeUsageTracker.TypeOrModuleType;
import reflaxe.compiler.TypeUsageTracker.TypeUsageLevel;
import reflaxe.compiler.TypeUsageTracker.TypeUsageMap;
import reflaxe.go.compiler.GoHxrtFeatureAnalyzer.GoHxrtFeatureReason;
import reflaxe.go.compiler.GoTypeUsageTracker.GoClassReads;
import reflaxe.helpers.TypeHelper;

using reflaxe.helpers.BaseTypeHelper;
using reflaxe.helpers.ModuleTypeHelper;

/**
	Stable outward names for Reflaxe's typed usage levels.

	Why
	Reflaxe represents levels as bit values, which are correct inside the tracker
	but unsuitable as an unexplained public report contract.

	What
	Names every tracker level with one deterministic report spelling.

	How
	`fromReflaxe(...)` is the only conversion point from the upstream enum
	abstract; arbitrary strings cannot enter the compiler-side ledger.
**/
enum abstract GoTypeUsageLevelId(String) to String {
	var Expression = "expression";
	var VariableType = "variable_type";
	var StaticAccess = "static_access";
	var Constructed = "constructed";
	var FunctionDeclaration = "function_declaration";
	var VariableDeclaration = "variable_declaration";
	var ExtendedFrom = "extended_from";

	public static function fromReflaxe(level:TypeUsageLevel):GoTypeUsageLevelId {
		return switch (Std.int(level)) {
			case 1: Expression;
			case 2: VariableType;
			case 4: StaticAccess;
			case 8: Constructed;
			case 16: FunctionDeclaration;
			case 32: VariableDeclaration;
			case 64: ExtendedFrom;
			case _:
				Context.fatalError("Unknown Reflaxe type-usage level: " + Std.int(level), Context.currentPos());
				Expression;
		};
	}
}

/**
	Closed target categories used by the typed usage report.

	Why
	Downstream registry and planner code must distinguish nominal types from
	function and anonymous carriers without inspecting macro objects or `Dynamic`.

	What
	Classifies the stable target facts exposed by Reflaxe's usage map.

	How
	Module types map to their Haxe declaration category; non-nominal `Type`
	entries use the final two categories.
**/
enum abstract GoTypeUsageTargetKind(String) to String {
	var Class = "class";
	var Enum = "enum";
	var Typedef = "typedef";
	var Abstract = "abstract";
	var Function = "function";
	var Anonymous = "anonymous";
}

/**
	Closed member-observation categories recorded beside type usage.

	Why
	Reflaxe's usage map proves which types participate, while registry planning
	also needs to know whether source constructed a type, selected a field, or
	called a member.

	What
	Names the three typed expression shapes this ledger records.

	How
	The collector matches `TNew`, `TField`, and `TCall` nodes and never scans
	source text.
**/
enum abstract GoMemberUsageKind(String) to String {
	var Construct = "construct";
	var FieldAccess = "field_access";
	var Call = "call";
}

/**
	A closed reason for observing a native import.

	Why
	An open string would let tracker levels, member kinds, or spelling mistakes
	enter the public report without schema validation.

	What
	Combines the seven Reflaxe usage levels with the three member observations
	that can select an import.

	How
	The two conversion functions are the only entry points from the upstream
	tracker and the member walker.
**/
enum abstract GoNativeImportUsageKind(String) to String {
	var Expression = "expression";
	var VariableType = "variable_type";
	var StaticAccess = "static_access";
	var Constructed = "constructed";
	var FunctionDeclaration = "function_declaration";
	var VariableDeclaration = "variable_declaration";
	var ExtendedFrom = "extended_from";
	var Construct = "construct";
	var FieldAccess = "field_access";
	var Call = "call";

	public static function fromTypeUsage(level:GoTypeUsageLevelId):GoNativeImportUsageKind {
		return switch (level) {
			case GoTypeUsageLevelId.Expression: Expression;
			case GoTypeUsageLevelId.VariableType: VariableType;
			case GoTypeUsageLevelId.StaticAccess: StaticAccess;
			case GoTypeUsageLevelId.Constructed: Constructed;
			case GoTypeUsageLevelId.FunctionDeclaration: FunctionDeclaration;
			case GoTypeUsageLevelId.VariableDeclaration: VariableDeclaration;
			case GoTypeUsageLevelId.ExtendedFrom: ExtendedFrom;
		};
	}

	public static function fromMemberUsage(kind:GoMemberUsageKind):GoNativeImportUsageKind {
		return switch (kind) {
			case GoMemberUsageKind.Construct: Construct;
			case GoMemberUsageKind.FieldAccess: FieldAccess;
			case GoMemberUsageKind.Call: Call;
		};
	}
}

/**
	A deeply read-only ordered collection used at the compiler authority seam.

	Why
	`haxe.ds.ReadOnlyArray` is only an aliasing view: another holder can still
	mutate its underlying `Array`. Planner evidence must not change after it is
	published on `CompilationContext`.

	What
	Exposes only length, `at(index)` reads, and iteration.

	How
	`fromArray(...)` clones its input and the stored array remains private, so no
	mutable alias crosses the boundary.
**/
class GoImmutableList<T> {
	final values:Array<T>;

	public var length(get, never):Int;

	private function new(values:Array<T>) {
		this.values = values.copy();
	}

	public static function fromArray<T>(values:Array<T>):GoImmutableList<T> {
		return new GoImmutableList<T>(values == null ? [] : values);
	}

	inline function get_length():Int {
		return values.length;
	}

	public inline function at(index:Int):T {
		return values[index];
	}

	public function iterator():Iterator<T> {
		return values.iterator();
	}
}

/**
	Closed terminal markers for a shape that cannot expand further.

	Why
	Recursive macro types and unresolved monomorphs must terminate without
	letting arbitrary diagnostic strings enter registry authority.

	What
	Names the four deterministic non-shape outcomes.

	How
	`typeShape(...)` emits these only at explicit null, recursion, or depth
	guards.
**/
enum abstract GoUnknownTypeShapeReason(String) to String {
	var Missing = "missing";
	var DepthLimit = "depth_limit";
	var Monomorph = "monomorph";
	var Recursive = "recursive";
}

/**
	A macro-object-free algebra for the typed Haxe shapes observed by the ledger.

	Why
	Flattening `UsedBox<Int>` into unrelated `UsedBox` and `Int` facts, or every
	callable into `<function>`, loses the relationships a representation registry
	must prove.

	What
	Preserves nominal parameters, type parameters, function signatures, anonymous
	fields, dynamic inner types, and deterministic recursion/unknown markers.

	How
	The collector converts `haxe.macro.Type` values immediately and stores only
	strings, booleans, enum constructors, and `GoImmutableList` children.
**/
enum GoTypeShape {
	Nominal(kind:GoTypeUsageTargetKind, path:String, parameters:GoImmutableList<GoTypeShape>);
	TypeParameter(path:String);
	Function(arguments:GoImmutableList<GoFunctionArgumentShape>, returnType:GoTypeShape);
	Anonymous(fields:GoImmutableList<GoAnonymousFieldShape>);
	DynamicShape(inner:Null<GoTypeShape>);
	UnknownShape(reason:GoUnknownTypeShapeReason);
}

/**
	Why: Optional argument semantics and ordered parameter shape affect admission.
	What: One immutable function parameter inside `GoTypeShape.Function`.
	How: Preserve the typed name/optional flag and recursively converted shape.
**/
typedef GoFunctionArgumentShape = {
	final name:String;
	final optional:Bool;
	final shape:GoTypeShape;
}

/**
	Why: Anonymous structures are admitted by field contract, not by a fake name.
	What: One sorted immutable field inside `GoTypeShape.Anonymous`.
	How: Preserve name/optionality and recursively convert the declared field type.
**/
typedef GoAnonymousFieldShape = {
	final name:String;
	final optional:Bool;
	final shape:GoTypeShape;
}

/**
	Why: A shape has different meaning when constructed, declared, or only read.
	What: One immutable shape observation at a closed Reflaxe usage level.
	How: Pair the converted algebra with `GoTypeUsageLevelId`.
**/
typedef GoTypeUsageEvidence = {
	final level:GoTypeUsageLevelId;
	final shape:GoTypeShape;
}

/**
	Why: Registry diagnostics need the operation that made a target relevant.
	What: One immutable constructor, field-access, or call observation.
	How: Store only stable target/member names and a normalized `Module:line`.
**/
typedef GoMemberUsageEvidence = {
	final kind:GoMemberUsageKind;
	final target:String;
	final member:String;
	final location:String;
}

/**
	Why: `hxrt` metadata is a token, while generated Go imports a module path.
	What: One immutable native import observation with both spellings.
	How: Resolve the token at snapshot time and retain a closed usage reason.
**/
typedef GoNativeImportUsageEvidence = {
	final target:String;
	final metadataImportPath:String;
	final resolvedImportPath:String;
	final usageKind:GoNativeImportUsageKind;
	final location:String;
}

/**
	Why: Later planners need evidence grouped by its project-owned declaration.
	What: One immutable declaration owner and all sorted observations beneath it.
	How: Deep-copy each collection into `GoImmutableList` before publication.
**/
typedef GoTypeUsageModuleEvidence = {
	final module:String;
	final kind:GoTypeUsageTargetKind;
	final location:String;
	final typeUsages:GoImmutableList<GoTypeUsageEvidence>;
	final memberUsages:GoImmutableList<GoMemberUsageEvidence>;
	final nativeImports:GoImmutableList<GoNativeImportUsageEvidence>;
}

/**
	Why: Runtime consequences must remain attributable in the optional report.
	What: One immutable selected `hxrt` feature reason.
	How: Copy the existing typed runtime inference reason into stable strings.
**/
typedef GoCapabilityUsageEvidence = {
	final feature:String;
	final sourceKind:String;
	final source:String;
}

/**
	Why: Planner authority must not change after `CompilationContext` receives it.
	What: The complete deterministic, deeply read-only usage snapshot.
	How: Publish final scalars and `GoImmutableList` trees; post-lowering capability
	reporting uses a separate snapshot rather than mutating this one.
**/
typedef GoTypeUsageLedgerSnapshot = {
	final schemaVersion:Int;
	final source:String;
	final scannerFallback:String;
	final moduleCount:Int;
	final typeUsageCount:Int;
	final memberUsageCount:Int;
	final nativeImportCount:Int;
	final capabilityCount:Int;
	final modules:GoImmutableList<GoTypeUsageModuleEvidence>;
	final capabilities:GoImmutableList<GoCapabilityUsageEvidence>;
}

private typedef MutableModuleEvidence = {
	var module:String;
	var kind:GoTypeUsageTargetKind;
	var location:String;
	var typeUsages:Map<String, KeyedTypeUsageEvidence>;
	var memberUsages:Map<String, GoMemberUsageEvidence>;
	var nativeImports:Map<String, MutableNativeImportEvidence>;
}

/**
	Why: The canonical shape JSON is both the deduplication key and the sort key.
	Rebuilding it inside the sort comparator rendered every shape again on each
	comparison, which made the two ledger snapshots a large part of a big compile.
	What: One deduplicated type usage together with its shape JSON.
	How: `addTypeUsage(...)` renders the shape once when it records the usage, and
	`compareTypeUsage(...)` reads the stored string. The order stays (level, shape
	JSON), so the published snapshot is unchanged.
**/
private typedef KeyedTypeUsageEvidence = {
	final evidence:GoTypeUsageEvidence;
	final shapeJson:String;
}

private typedef MutableNativeImportEvidence = {
	final target:String;
	final metadataImportPath:String;
	final usageKind:GoNativeImportUsageKind;
	final location:String;
}

/**
	The path and native import of one declaration, read together.

	Why
	Naming a member's target read the declaration once for its path
	(`ModuleTypeHelper.getPath(...)`) and again for its `@:go.import`
	metadata. A large program records tens of thousands of member usages, and
	each read builds the whole declaration again.

	What
	`path` is `ModuleTypeHelper.getPath(...)` of the declaration. `importPath`
	is the trimmed string of its first `@:go.import` entry with one non-empty
	string argument, or null.

	How
	`GoTypeUsageLedger.readDeclarationTarget(...)` computes both from one read.
**/
private typedef DeclarationTarget = {
	final path:String;
	final importPath:Null<String>;
}

private typedef ResolvedMember = {
	final target:String;
	final member:String;
	final declaration:Null<DeclarationTarget>;
}

/**
	The two strings that `typeShape(...)` reads from one named declaration.

	Why
	Reading a declaration through its macro reference (`ref.get()`) builds a new
	interpreter object with all of the declaration's data every time. A large
	program reads the same few declarations, such as `Int` or `String`, many
	thousands of times while it converts types into shapes.

	What
	`path` is `ModuleTypeHelper.getPath(...)` and `trailId` is
	`TypeHelper.getUniqueId(...)` for that declaration. Both depend only on the
	declaration's package, module, and name, never on type arguments.

	How
	`GoTypeUsageLedger.declarationFacts(...)` computes them from one read of the
	declaration.
**/
private typedef DeclarationFacts = {
	final path:String;
	final trailId:String;
}

/**
	Collects Reflaxe type usage into a deterministic, path-safe compiler ledger.

	Why
	Runtime slicing and portable specialization cannot safely use source-text
	import scans as semantic authority. Reflaxe already observes the post-typing,
	post-DCE program, but haxe.go previously discarded that evidence.

	What
	Stores project-owner modules, their typed target usage, typed member/call
	observations, native import metadata, and later runtime-capability reasons.

	How
	The compile callbacks of Reflaxe's current module call `collect(...)`, which
	builds the module type's type-usage map with `GoTypeUsageTracker` and records
	the class bodies in the tracker's walk. This collector removes macro objects
	at the boundary, normalizes locations to `Module:line`, deduplicates by stable
	keys, and sorts every outward array. The immutable snapshot is placed in
	`CompilationContext` for later registry/planner consumption.
**/
class GoTypeUsageLedger {
	public static inline final SCHEMA_VERSION = 1;
	public static inline final SOURCE = "reflaxe_type_usage_tracker";
	public static inline final SCANNER_FALLBACK = "transitional_contract_diagnostics_only";

	final modules:Map<String, MutableModuleEvidence> = [];

	/**
		Declaration facts of enums, typedefs, and abstracts, kept for this ledger.

		Why
		Most shape conversion time went into reading the same declarations again
		(see `DeclarationFacts`).

		What
		Maps a kind letter plus the reference's type path to the facts of that one
		declaration. Classes are not kept here (see `typeShape(...)`).

		How
		The key is `GoTypeMapper.declarationPath(ref)`: the macro interpreter prints
		a reference as the declaration's dotted type path without building the
		declaration object (`GoTypeMapperContract` pins this).
		Haxe gives every enum, typedef, and abstract in one compilation its own
		type path, and it gives private ones a module-specific path (`pack._Module.Name`),
		so one key names one declaration. The facts read only that declaration's
		package, module, and name, which do not change after Haxe creates it, so a
		kept value is the value a new read would give. Type arguments, including any
		monomorphs in them, are not part of the facts and are converted again on
		every use. The ledger is created again for each compilation, so no entry
		survives into the next one on a compilation server.
	**/
	final declarationFactsByPath:Map<String, DeclarationFacts> = [];

	/**
		Paths and native imports of enums, typedefs, and abstracts, kept for this
		ledger.

		Why
		Member usages and type-usage entries name the same few enums and abstracts
		(`Int`, `Null`, `haxe.ds.Option`) many thousands of times, and each name
		read the declaration again (see `DeclarationTarget`).

		What
		Maps a kind letter plus the reference's type path to the target of that one
		declaration. Classes are never kept, because type parameter classes print
		alike (see `declarationFactsByPath`).

		How
		The key names one declaration for the reasons `declarationFactsByPath`
		gives. The path reads only the declaration's module and name. The import
		path reads its metadata, which the compiler never edits (it has no
		`meta.add` or `meta.remove`) and which Haxe has finished typing before the
		Reflaxe pass, the same rule `GoTypeMapper.abstractDeclaration(...)` relies
		on. So a kept value is the value a new read would give. The ledger is
		created again for each compilation.
	**/
	final declarationTargetsByPath:Map<String, DeclarationTarget> = [];

	/**
		JSON of every shape without children, by kind and path.

		Why
		Most shapes the ledger renders are leaves or are made of them: a named type
		without type arguments (`Int`, `String`, the owner class), a type
		parameter, or an unknown marker. Building the same string again for each
		of them took most of the render time of a large compile.

		What
		Maps `kind + "\u0000" + path` to the JSON of the leaf with that kind string
		and path.

		How
		`renderShapeJson(...)` builds a leaf's JSON from nothing but its kind
		string and path, and no kind string contains `"\u0000"`, so a kept string is
		exactly the string a new render builds. Haxe resets macro statics for every
		compilation (this map is not `@:persistent`).
	**/
	static final leafShapeJsonByKey:Map<String, String> = [];

	/** The classes read for the part of a class body being recorded, shared with `tracker` (see `GoClassReads`). */
	final reads:GoClassReads;

	/** Builds the type-usage map of each module type that `collect(...)` records. */
	final tracker:GoTypeUsageTracker;

	/** `reads` defaults to a new `GoClassReads`; contracts pass one that never keeps a read. */
	public function new(?reads:GoClassReads) {
		this.reads = reads == null ? new GoClassReads() : reads;
		tracker = new GoTypeUsageTracker(this.reads);
	}

	/**
		Record the evidence of one module type.

		Why
		The evidence of a class comes from its type-usage map and from the type of
		every expression of its field bodies. The tracker reads every class in an
		expression's type to build the map, and the ledger reads the same classes
		again to convert the type into a shape. `Ref.get()` builds the whole class
		again on every call.

		What
		The evidence of the module type's type-usage map (the map Reflaxe's
		`TypeUsageTracker.trackTypesInModuleType(...)` gives), and for a class the
		evidence of its superclass, interfaces, field types, and every expression of
		its field bodies. Nothing for a module type outside the project
		(`isProjectOwner(...)`).

		How
		`tracker` builds the map and hands this ledger each part of the class body
		right after it recorded that part. Both read classes through `reads`, so
		each class reference of a part is read once for both, and the read is
		dropped at the next part. The evidence does not depend on the order of the
		parts: every collection is keyed by its whole value and sorted in
		`snapshot(...)`.
	**/
	public function collect(moduleType:ModuleType):Void {
		if (!isProjectOwner(moduleType)) {
			return;
		}
		final entry = moduleEvidence(moduleType);
		final usage = tracker.track(moduleType, {
			extended: type -> addTypeShape(entry, GoTypeUsageLevelId.ExtendedFrom, type),
			fieldType: field -> recordFieldType(entry, field),
			expression: expr -> recordExpression(entry, expr)
		});
		collectTypeUsage(entry, usage);
	}

	/** The evidence of the module of `moduleType`, created empty the first time. */
	function moduleEvidence(moduleType:ModuleType):MutableModuleEvidence {
		var module = moduleName(moduleType);
		var entry = modules.get(module);
		if (entry == null) {
			entry = {
				module: module,
				kind: moduleKind(moduleType),
				location: locationLabel(module, modulePosition(moduleType)),
				typeUsages: [],
				memberUsages: [],
				nativeImports: []
			};
			modules.set(module, entry);
		}
		return entry;
	}

	public function snapshot(capabilityReasons:Array<GoHxrtFeatureReason>, runtimeImportPath:String):GoTypeUsageLedgerSnapshot {
		var moduleEntries = new Array<GoTypeUsageModuleEvidence>();
		var typeUsageCount = 0;
		var memberUsageCount = 0;
		var nativeImportCount = 0;
		var moduleNames = [for (name in modules.keys()) name];
		moduleNames.sort(compareStrings);

		for (name in moduleNames) {
			var mutable = modules.get(name);
			if (mutable == null) {
				continue;
			}
			var keyedTypeUsages = [for (value in mutable.typeUsages) value];
			keyedTypeUsages.sort(compareTypeUsage);
			var typeUsages = [for (value in keyedTypeUsages) value.evidence];
			var memberUsages = [for (value in mutable.memberUsages) value];
			memberUsages.sort(compareMemberUsage);
			var mutableNativeImports = [for (value in mutable.nativeImports) value];
			mutableNativeImports.sort(compareMutableNativeImport);
			var nativeImports = [
				for (value in mutableNativeImports)
					{
						target: value.target,
						metadataImportPath: value.metadataImportPath,
						resolvedImportPath: resolveImportPath(value.metadataImportPath, runtimeImportPath),
						usageKind: value.usageKind,
						location: value.location
					}
			];
			if (typeUsages.length == 0 && memberUsages.length == 0 && nativeImports.length == 0) {
				continue;
			}
			typeUsageCount += typeUsages.length;
			memberUsageCount += memberUsages.length;
			nativeImportCount += nativeImports.length;
			moduleEntries.push({
				module: mutable.module,
				kind: mutable.kind,
				location: mutable.location,
				typeUsages: GoImmutableList.fromArray(typeUsages),
				memberUsages: GoImmutableList.fromArray(memberUsages),
				nativeImports: GoImmutableList.fromArray(nativeImports)
			});
		}

		var capabilitiesByKey = new Map<String, GoCapabilityUsageEvidence>();
		for (reason in capabilityReasons) {
			if (reason == null) {
				continue;
			}
			var evidence:GoCapabilityUsageEvidence = {
				feature: reason.feature,
				sourceKind: reason.sourceKind,
				source: reason.source
			};
			capabilitiesByKey.set(capabilityKey(evidence), evidence);
		}
		var capabilities = [for (value in capabilitiesByKey) value];
		capabilities.sort(compareCapabilities);

		return {
			schemaVersion: SCHEMA_VERSION,
			source: SOURCE,
			scannerFallback: SCANNER_FALLBACK,
			moduleCount: moduleEntries.length,
			typeUsageCount: typeUsageCount,
			memberUsageCount: memberUsageCount,
			nativeImportCount: nativeImportCount,
			capabilityCount: capabilities.length,
			modules: GoImmutableList.fromArray(moduleEntries),
			capabilities: GoImmutableList.fromArray(capabilities)
		};
	}

	public static function emptySnapshot():GoTypeUsageLedgerSnapshot {
		return {
			schemaVersion: SCHEMA_VERSION,
			source: SOURCE,
			scannerFallback: SCANNER_FALLBACK,
			moduleCount: 0,
			typeUsageCount: 0,
			memberUsageCount: 0,
			nativeImportCount: 0,
			capabilityCount: 0,
			modules: GoImmutableList.fromArray([]),
			capabilities: GoImmutableList.fromArray([])
		};
	}

	public static function renderJson(snapshot:GoTypeUsageLedgerSnapshot):String {
		var lines = [
			"{",
			'\t"schemaVersion": ' + snapshot.schemaVersion + ",",
			'\t"source": "' + jsonEscape(snapshot.source) + '",',
			'\t"scannerFallback": "' + jsonEscape(snapshot.scannerFallback) + '",',
			'\t"moduleCount": ' + snapshot.moduleCount + ",",
			'\t"typeUsageCount": ' + snapshot.typeUsageCount + ",",
			'\t"memberUsageCount": ' + snapshot.memberUsageCount + ",",
			'\t"nativeImportCount": ' + snapshot.nativeImportCount + ",",
			'\t"capabilityCount": ' + snapshot.capabilityCount + ",",
			'\t"modules": ['
		];

		for (moduleIndex in 0...snapshot.modules.length) {
			var module = snapshot.modules.at(moduleIndex);
			lines.push("\t\t{");
			lines.push('\t\t\t"module": "' + jsonEscape(module.module) + '",');
			lines.push('\t\t\t"kind": "' + jsonEscape(module.kind) + '",');
			lines.push('\t\t\t"location": "' + jsonEscape(module.location) + '",');
			lines.push('\t\t\t"typeUsages": [');
			for (index in 0...module.typeUsages.length) {
				var usage = module.typeUsages.at(index);
				lines.push("\t\t\t\t{");
				lines.push('\t\t\t\t\t"level": "' + jsonEscape(usage.level) + '",');
				lines.push('\t\t\t\t\t"shape": ' + renderShapeJson(usage.shape));
				lines.push("\t\t\t\t}" + (index + 1 < module.typeUsages.length ? "," : ""));
			}
			lines.push("\t\t\t],");
			lines.push('\t\t\t"memberUsages": [');
			for (index in 0...module.memberUsages.length) {
				var usage = module.memberUsages.at(index);
				lines.push("\t\t\t\t{");
				lines.push('\t\t\t\t\t"kind": "' + jsonEscape(usage.kind) + '",');
				lines.push('\t\t\t\t\t"target": "' + jsonEscape(usage.target) + '",');
				lines.push('\t\t\t\t\t"member": "' + jsonEscape(usage.member) + '",');
				lines.push('\t\t\t\t\t"location": "' + jsonEscape(usage.location) + '"');
				lines.push("\t\t\t\t}" + (index + 1 < module.memberUsages.length ? "," : ""));
			}
			lines.push("\t\t\t],");
			lines.push('\t\t\t"nativeImports": [');
			for (index in 0...module.nativeImports.length) {
				var usage = module.nativeImports.at(index);
				lines.push("\t\t\t\t{");
				lines.push('\t\t\t\t\t"target": "' + jsonEscape(usage.target) + '",');
				lines.push('\t\t\t\t\t"metadataImportPath": "' + jsonEscape(usage.metadataImportPath) + '",');
				lines.push('\t\t\t\t\t"resolvedImportPath": "' + jsonEscape(usage.resolvedImportPath) + '",');
				lines.push('\t\t\t\t\t"usageKind": "' + jsonEscape(usage.usageKind) + '",');
				lines.push('\t\t\t\t\t"location": "' + jsonEscape(usage.location) + '"');
				lines.push("\t\t\t\t}" + (index + 1 < module.nativeImports.length ? "," : ""));
			}
			lines.push("\t\t\t]");
			lines.push("\t\t}" + (moduleIndex + 1 < snapshot.modules.length ? "," : ""));
		}
		lines.push("\t],");
		lines.push('\t"capabilities": [');
		for (index in 0...snapshot.capabilities.length) {
			var capability = snapshot.capabilities.at(index);
			lines.push("\t\t{");
			lines.push('\t\t\t"feature": "' + jsonEscape(capability.feature) + '",');
			lines.push('\t\t\t"sourceKind": "' + jsonEscape(capability.sourceKind) + '",');
			lines.push('\t\t\t"source": "' + jsonEscape(capability.source) + '"');
			lines.push("\t\t}" + (index + 1 < snapshot.capabilities.length ? "," : ""));
		}
		lines.push("\t]");
		lines.push("}");
		return lines.join("\n") + "\n";
	}

	/**
		Canonical JSON identity for one typed shape.

		Why / What / How
		- Registry and planner reports must identify the same used type without
		  maintaining independent encoders.
		- The result contains only the stable macro-object-free shape algebra.
		- A leaf's JSON is built once per compilation (see `leafShapeJsonByKey`).
	**/
	public static function renderShapeJson(shape:GoTypeShape):String {
		return switch (shape) {
			case Nominal(kind, path, parameters):
				parameters.length == 0 ? leafShapeJson(kind, path) : shapeObjectJson(kind, path, shapeListJson(parameters), "[]", "null", "[]");
			case TypeParameter(path):
				leafShapeJson("type_parameter", path);
			case Function(arguments, returnType):
				var argumentJson = new Array<String>();
				for (argument in arguments) {
					argumentJson.push('{"name":"' + jsonEscape(argument.name) + '","optional":' + argument.optional + ',"shape":'
						+ renderShapeJson(argument.shape) + "}");
				}
				shapeObjectJson("function", "", "[]", "[" + argumentJson.join(",") + "]", renderShapeJson(returnType), "[]");
			case Anonymous(fields):
				var fieldJson = new Array<String>();
				for (field in fields) {
					fieldJson.push('{"name":"'
						+ jsonEscape(field.name)
						+ '","optional":'
						+ field.optional
						+ ',"shape":'
						+ renderShapeJson(field.shape)
						+ "}");
				}
				shapeObjectJson("anonymous", "", "[]", "[]", "null", "[" + fieldJson.join(",") + "]");
			case DynamicShape(inner):
				shapeObjectJson("dynamic", "", "[]", "[]", inner == null ? "null" : renderShapeJson(inner), "[]");
			case UnknownShape(reason):
				leafShapeJson("unknown", reason);
		};
	}

	/** The JSON of a shape without children: `shapeObjectJson(kind, path, "[]", "[]", "null", "[]")`. */
	static function leafShapeJson(kind:String, path:String):String {
		final key = kind + "\u0000" + path;
		var json = leafShapeJsonByKey.get(key);
		if (json == null) {
			json = shapeObjectJson(kind, path, "[]", "[]", "null", "[]");
			leafShapeJsonByKey.set(key, json);
		}
		return json;
	}

	static function shapeObjectJson(kind:String, path:String, parameters:String, arguments:String, returnType:String, fields:String):String {
		return '{"kind":"' + jsonEscape(kind) + '","path":"' + jsonEscape(path) + '","parameters":' + parameters + ',"arguments":' + arguments
			+ ',"returnType":' + returnType + ',"fields":' + fields + "}";
	}

	static function shapeListJson(shapes:GoImmutableList<GoTypeShape>):String {
		var values = new Array<String>();
		for (shape in shapes) {
			values.push(renderShapeJson(shape));
		}
		return "[" + values.join(",") + "]";
	}

	public static function renderMarkdown(snapshot:GoTypeUsageLedgerSnapshot):String {
		var lines = [
			"# Typed Usage Ledger",
			"",
			"- Schema: `" + snapshot.schemaVersion + "`",
			"- Source: `" + snapshot.source + "`",
			"- Scanner fallback: `" + snapshot.scannerFallback + "`",
			"- Modules: `" + snapshot.moduleCount + "`",
			"- Type usages: `" + snapshot.typeUsageCount + "`",
			"- Member usages: `" + snapshot.memberUsageCount + "`",
			"- Native imports: `" + snapshot.nativeImportCount + "`",
			"- Runtime capability reasons: `" + snapshot.capabilityCount + "`",
			"",
			"## Modules",
			""
		];
		for (module in snapshot.modules) {
			lines.push("### `" + module.module + "`");
			lines.push("");
			lines.push("- Kind: `" + module.kind + "`");
			lines.push("- Location: `" + module.location + "`");
			lines.push("- Type usages: `" + module.typeUsages.length + "`");
			lines.push("- Member usages: `" + module.memberUsages.length + "`");
			lines.push("- Native imports: `" + module.nativeImports.length + "`");
			lines.push("");
		}
		lines.push("## Runtime capabilities");
		lines.push("");
		if (snapshot.capabilities.length == 0) {
			lines.push("- None.");
		} else {
			for (capability in snapshot.capabilities) {
				lines.push("- `" + capability.feature + "` from `" + capability.sourceKind + ":" + capability.source + "`");
			}
		}
		return lines.join("\n") + "\n";
	}

	function collectTypeUsage(module:MutableModuleEvidence, usage:Null<TypeUsageMap>):Void {
		if (usage == null) {
			return;
		}
		for (level in usage.keys()) {
			var values = usage.get(level);
			if (values == null) {
				continue;
			}
			var outwardLevel = GoTypeUsageLevelId.fromReflaxe(level);
			for (value in values) {
				reads.clear();
				switch (value) {
					case EModuleType(moduleType):
						var declaration = declarationTarget(moduleType);
						addTypeUsage(module, {
							level: outwardLevel,
							shape: declarationShape(moduleType, declaration.path)
						});
						addNativeImport(module, declaration, GoNativeImportUsageKind.fromTypeUsage(outwardLevel), module.location);
					case EType(type):
						addTypeUsage(module, {
							level: outwardLevel,
							shape: typeShape(type)
						});
						var targetModule = TypeHelper.toModuleType(type);
						if (targetModule != null) {
							addNativeImport(module, declarationTarget(targetModule), GoNativeImportUsageKind.fromTypeUsage(outwardLevel), module.location);
						}
				}
			}
		}
		reads.clear();
	}

	/** Record the declared type of a class field: a variable's at `VariableDeclaration`, a method's at `FunctionDeclaration`. */
	function recordFieldType(module:MutableModuleEvidence, field:ClassField):Void {
		switch (field.kind) {
			case FVar(_, _):
				addTypeShape(module, GoTypeUsageLevelId.VariableDeclaration, field.type);
			case FMethod(_):
				addTypeShape(module, GoTypeUsageLevelId.FunctionDeclaration, field.type);
		}
	}

	/**
		Record one expression of a class field body, without its subexpressions:
		its type (a construction's or a variable declaration's at their own
		levels), and the member it constructs, reads, or calls.
	**/
	function recordExpression(module:MutableModuleEvidence, expr:TypedExpr):Void {
		switch (expr.expr) {
			case TNew(classRef, parameters, _):
				addTypeShape(module, GoTypeUsageLevelId.Constructed, TInst(classRef, parameters));
				var target = declarationTarget(TClassDecl(classRef));
				addMemberUsage(module, GoMemberUsageKind.Construct, target.path, "new", target, expr.pos);
			case TVar(variable, _):
				addTypeShape(module, GoTypeUsageLevelId.VariableType, variable.t);
			case TField(targetExpr, access):
				addTypeShape(module, GoTypeUsageLevelId.Expression, expr.t);
				var resolved = resolveMember(access, targetExpr.t);
				if (resolved != null) {
					addMemberUsage(module, GoMemberUsageKind.FieldAccess, resolved.target, resolved.member, resolved.declaration, expr.pos);
				}
			case TCall(callee, _):
				addTypeShape(module, GoTypeUsageLevelId.Expression, expr.t);
				var resolved = resolveCallee(callee);
				if (resolved != null) {
					addMemberUsage(module, GoMemberUsageKind.Call, resolved.target, resolved.member, resolved.declaration, expr.pos);
				}
			case _:
				addTypeShape(module, GoTypeUsageLevelId.Expression, expr.t);
		}
	}

	function addTypeShape(module:MutableModuleEvidence, level:GoTypeUsageLevelId, type:Type):Void {
		if (type == null) {
			return;
		}
		addTypeUsage(module, {
			level: level,
			shape: typeShape(type)
		});
	}

	/**
		Record one type usage, keeping the last observation for each (level, shape).

		Why / What / How
		- The shape JSON is rendered here once and kept beside the evidence, so
		  `snapshot(...)` can sort without rendering it again.
		- The map key is the same `level + "\u0000" + shape JSON` string as before,
		  so deduplication is unchanged.
	**/
	function addTypeUsage(module:MutableModuleEvidence, evidence:GoTypeUsageEvidence):Void {
		var shapeJson = renderShapeJson(evidence.shape);
		module.typeUsages.set(evidence.level + "\u0000" + shapeJson, {evidence: evidence, shapeJson: shapeJson});
	}

	function addMemberUsage(module:MutableModuleEvidence, kind:GoMemberUsageKind, target:String, member:String, declaration:Null<DeclarationTarget>,
			pos:haxe.macro.Expr.Position):Void {
		var location = locationLabel(module.module, pos);
		var evidence:GoMemberUsageEvidence = {
			kind: kind,
			target: target,
			member: member,
			location: location
		};
		module.memberUsages.set(memberUsageKey(evidence), evidence);
		if (declaration != null) {
			addNativeImport(module, declaration, GoNativeImportUsageKind.fromMemberUsage(kind), location);
		}
	}

	function addNativeImport(module:MutableModuleEvidence, declaration:DeclarationTarget, usageKind:GoNativeImportUsageKind, location:String):Void {
		var importPath = declaration.importPath;
		if (importPath == null) {
			return;
		}
		var evidence:MutableNativeImportEvidence = {
			target: declaration.path,
			metadataImportPath: importPath,
			usageKind: usageKind,
			location: location
		};
		module.nativeImports.set(nativeImportKey(evidence), evidence);
	}

	/**
		Return the path and native import of one declaration.

		Why / What / How
		- An enum, typedef, or abstract is read the first time this ledger sees it
		  (see `declarationTargetsByPath`).
		- A class is read through `reads`, because type parameter classes print
		  alike; the one read gives both values.
	**/
	function declarationTarget(moduleType:ModuleType):DeclarationTarget {
		return switch (moduleType) {
			case TClassDecl(classRef):
				readDeclarationTarget(reads.read(classRef));
			case TEnumDecl(enumRef):
				namedDeclarationTarget("E", enumRef);
			case TTypeDecl(typeRef):
				namedDeclarationTarget("T", typeRef);
			case TAbstract(abstractRef):
				namedDeclarationTarget("A", abstractRef);
		};
	}

	function namedDeclarationTarget<T:BaseType>(prefix:String, ref:Ref<T>):DeclarationTarget {
		var key = prefix + GoTypeMapper.declarationPath(ref);
		var target = declarationTargetsByPath.get(key);
		if (target == null) {
			target = readDeclarationTarget(ref.get());
			declarationTargetsByPath.set(key, target);
		}
		return target;
	}

	/** Build a `DeclarationTarget` from one read of the declaration. */
	static function readDeclarationTarget(declaration:BaseType):DeclarationTarget {
		var module = declaration.module;
		var name = declaration.name;
		return {
			path: StringTools.endsWith(module, name) ? module : module + "." + name,
			importPath: goImportPath(declaration.meta)
		};
	}

	/**
		Convert one macro type into a `GoTypeShape`.

		Why
		Every typed expression of a project module passes through here, so a large
		program converts more than a hundred thousand types. Reading declarations
		with `ref.get()` was most of that cost (see `DeclarationFacts`).

		What
		The same shapes as before. `trail` holds the ids of the enclosing
		monomorphs, functions, anonymous structures, dynamics, lazy types, and the
		followed `Iterator` typedef. A type whose id is already on the trail becomes
		`UnknownShape(Recursive)`. Each id is exactly `TypeHelper.getUniqueId(...)`
		(see `trailId(...)`).

		How
		- A class is read through `reads`: that one read gives its kind, path, and
		  id, and the tracker's read of the same reference is reused (see
		  `GoClassReads`). Class facts are never kept by path, because type
		  parameter classes have references that print alike (every local `f<T>`
		  owns an `f.T`).
		- An enum, typedef, or abstract is read once per compilation
		  (see `declarationFactsByPath`).
		- Monomorphs and type arguments are read on every use, so a monomorph that
		  Haxe binds later is seen bound from then on, as before.
	**/
	function typeShape(type:Type, ?trail:Array<String>, depth:Int = 0):GoTypeShape {
		if (type == null) {
			return UnknownShape(GoUnknownTypeShapeReason.Missing);
		}
		if (depth >= 64) {
			return UnknownShape(GoUnknownTypeShapeReason.DepthLimit);
		}
		var activeTrail = trail == null ? [] : trail;
		return switch (type) {
			case TInst(classRef, parameters):
				var classType = reads.read(classRef);
				var facts = declarationFacts("C", classType);
				if (activeTrail.indexOf(facts.trailId) != -1) {
					UnknownShape(GoUnknownTypeShapeReason.Recursive);
				} else {
					switch (classType.kind) {
						case KTypeParameter(_):
							TypeParameter(facts.path);
						case _:
							nominalShape(GoTypeUsageTargetKind.Class, facts, parameters, activeTrail, depth);
					}
				}
			case TEnum(enumRef, parameters):
				nominalShape(GoTypeUsageTargetKind.Enum, namedDeclarationFacts("E", enumRef), parameters, activeTrail, depth);
			case TType(typeRef, parameters):
				var facts = namedDeclarationFacts("T", typeRef);
				if (facts.path == "StdTypes.Iterator" && parameters.length == 1 && activeTrail.indexOf(facts.trailId) == -1) {
					/*
						Why: Haxe Iterator<T> is the canonical structural
						hasNext/next protocol, but retaining only its typedef name
						hides those fields from exact registry matching.
						What: Follow this one compiler-known standard typedef into
						its anonymous shape while preserving the applied T.
						How: All user typedefs remain nominal and opaque, so this
						does not let aliases hide Dynamic or other storage.
					 */
					typeShape(Context.follow(type), extendedTrail(activeTrail, facts.trailId), depth + 1);
				} else {
					nominalShape(GoTypeUsageTargetKind.Typedef, facts, parameters, activeTrail, depth);
				}
			case TAbstract(abstractRef, parameters):
				nominalShape(GoTypeUsageTargetKind.Abstract, namedDeclarationFacts("A", abstractRef), parameters, activeTrail, depth);
			case TMono(_) | TFun(_, _) | TAnonymous(_) | TDynamic(_) | TLazy(_):
				structuralShape(type, activeTrail, depth);
		};
	}

	/** Convert a monomorph, function, anonymous structure, dynamic, or lazy type. */
	function structuralShape(type:Type, trail:Array<String>, depth:Int):GoTypeShape {
		var id = trailId(type);
		if (trail.indexOf(id) != -1) {
			return UnknownShape(GoUnknownTypeShapeReason.Recursive);
		}
		var nextTrail = extendedTrail(trail, id);

		return switch (type) {
			case TMono(reference):
				var resolved = reference.get();
				resolved == null ? UnknownShape(GoUnknownTypeShapeReason.Monomorph) : typeShape(resolved, nextTrail, depth + 1);
			case TFun(arguments, returnType):
				var outwardArguments = new Array<GoFunctionArgumentShape>();
				for (argument in arguments) {
					outwardArguments.push({
						name: argument.name,
						optional: argument.opt,
						shape: typeShape(argument.t, nextTrail, depth + 1)
					});
				}
				Function(GoImmutableList.fromArray(outwardArguments), typeShape(returnType, nextTrail, depth + 1));
			case TAnonymous(anonymousRef):
				var sourceFields = anonymousRef.get().fields.copy();
				sourceFields.sort((a, b) -> compareStrings(a.name, b.name));
				var outwardFields = new Array<GoAnonymousFieldShape>();
				for (field in sourceFields) {
					outwardFields.push({
						name: field.name,
						optional: field.meta != null && field.meta.has(":optional"),
						shape: typeShape(field.type, nextTrail, depth + 1)
					});
				}
				Anonymous(GoImmutableList.fromArray(outwardFields));
			case TDynamic(inner):
				DynamicShape(inner == null ? null : typeShape(inner, nextTrail, depth + 1));
			case TLazy(resolve):
				typeShape(resolve(), nextTrail, depth + 1);
			case TInst(_, _) | TEnum(_, _) | TType(_, _) | TAbstract(_, _):
				// `typeShape(...)` converts named declarations itself.
				typeShape(type, trail, depth);
		};
	}

	static function extendedTrail(trail:Array<String>, id:String):Array<String> {
		var next = trail.copy();
		next.push(id);
		return next;
	}

	/**
		Return the same string as `TypeHelper.getUniqueId(type)`.

		Why: `typeShape(...)` decides recursion by comparing these ids, so they must
		not change. The upstream helper reads each declaration with `ref.get()`.

		What: Functions and anonymous structures keep their `Std.string(...)` text;
		monomorphs, dynamics, and lazy types keep their prefixes around the inner id.

		How: A declaration's id is `"T"` plus `ModuleTypeHelper.getUniqueId(...)`,
		taken from `declarationFacts(...)` or `namedDeclarationFacts(...)`.
	**/
	function trailId(type:Type):String {
		return switch (type) {
			case TLazy(resolve):
				trailId(resolve());
			case TAnonymous(_) | TFun(_, _):
				Std.string(type);
			case TDynamic(inner):
				inner != null ? "TD" + trailId(inner) : "TD_Empty";
			case TMono(reference):
				var resolved = reference.get();
				resolved != null ? "TM" + trailId(resolved) : "TM_Empty";
			case TInst(classRef, _):
				declarationFacts("C", reads.read(classRef)).trailId;
			case TEnum(enumRef, _):
				namedDeclarationFacts("E", enumRef).trailId;
			case TType(typeRef, _):
				namedDeclarationFacts("T", typeRef).trailId;
			case TAbstract(abstractRef, _):
				namedDeclarationFacts("A", abstractRef).trailId;
		};
	}

	/**
		Return the facts of one enum (`"E"`), typedef (`"T"`), or abstract (`"A"`)
		declaration. The declaration is read only the first time this ledger sees
		it; `declarationFactsByPath` explains why the key names one declaration.
	**/
	function namedDeclarationFacts<T:BaseType>(prefix:String, ref:Ref<T>):DeclarationFacts {
		var key = prefix + GoTypeMapper.declarationPath(ref);
		var facts = declarationFactsByPath.get(key);
		if (facts == null) {
			facts = declarationFacts(prefix, ref.get());
			declarationFactsByPath.set(key, facts);
		}
		return facts;
	}

	/**
		Compute the facts of one declaration from a single read of it.

		Why: `ModuleTypeHelper.getPath(...)` and `ModuleTypeHelper.getUniqueId(...)`
		take a module type and read the declaration again for each answer.

		What: `path` equals `ModuleTypeHelper.getPath(...)`. `trailId` equals
		`"T" + ModuleTypeHelper.getUniqueId(...)` for a declaration of kind
		`prefix` (`C`, `E`, `T`, or `A`), which is `TypeHelper.getUniqueId(...)` of
		any type that names it.

		How: Both are built from `module`, `name`, and `pack` with the same
		expressions as the upstream helpers.
	**/
	static function declarationFacts(prefix:String, declaration:BaseType):DeclarationFacts {
		var module = declaration.module;
		var name = declaration.name;
		var path = StringTools.endsWith(module, name) ? module : module + "." + name;
		var trailId = "T" + prefix + "|" + declaration.pack.join("_") + declaration.globalName(false);
		return {path: path, trailId: trailId};
	}

	/** Convert a named declaration and its type arguments, unless it is already on the trail. */
	function nominalShape(kind:GoTypeUsageTargetKind, facts:DeclarationFacts, parameters:Array<Type>, trail:Array<String>, depth:Int):GoTypeShape {
		if (trail.indexOf(facts.trailId) != -1) {
			return UnknownShape(GoUnknownTypeShapeReason.Recursive);
		}
		var outwardParameters = new Array<GoTypeShape>();
		for (parameter in parameters) {
			outwardParameters.push(typeShape(parameter, trail, depth + 1));
		}
		return Nominal(kind, facts.path, GoImmutableList.fromArray(outwardParameters));
	}

	static function moduleTypeShape(moduleType:ModuleType):GoTypeShape {
		return declarationShape(moduleType, moduleType.getPath());
	}

	/** The shape of a declaration named in a type-usage map: no type arguments. */
	static function declarationShape(moduleType:ModuleType, path:String):GoTypeShape {
		return Nominal(moduleKind(moduleType), path, GoImmutableList.fromArray([]));
	}

	function resolveCallee(expr:TypedExpr):Null<ResolvedMember> {
		return switch (expr.expr) {
			case TField(target, access):
				resolveMember(access, target.t);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				resolveCallee(inner);
			case _:
				null;
		};
	}

	/**
		Name the target and member of one field access.

		Why / What / How
		- The target is the declaration's path from `declarationTarget(...)`, or a
		  placeholder for anonymous, unowned, and dynamic accesses.
		- A field reference prints exactly the field's name
		  (`GoTypeMapper.referencedFieldName(...)`), so the field is never decoded.
		  `GoTypeUsageLedgerContract` pins this for every kind of field access.
	**/
	function resolveMember(access:FieldAccess, targetType:Type):Null<ResolvedMember> {
		return switch (access) {
			case FInstance(classRef, _, fieldRef):
				var declaration = declarationTarget(TClassDecl(classRef));
				{target: declaration.path, member: GoTypeMapper.referencedFieldName(fieldRef), declaration: declaration};
			case FStatic(classRef, fieldRef):
				var declaration = declarationTarget(TClassDecl(classRef));
				{target: declaration.path, member: GoTypeMapper.referencedFieldName(fieldRef), declaration: declaration};
			case FEnum(enumRef, enumField):
				var declaration = declarationTarget(TEnumDecl(enumRef));
				{target: declaration.path, member: enumField.name, declaration: declaration};
			case FClosure(classRef, fieldRef):
				var moduleType:Null<ModuleType> = classRef == null ? TypeHelper.toModuleType(targetType) : TClassDecl(classRef.c);
				var declaration = moduleType == null ? null : declarationTarget(moduleType);
				{
					target: declaration == null ? "<function>" : declaration.path,
					member: GoTypeMapper.referencedFieldName(fieldRef),
					declaration: declaration
				};
			case FAnon(fieldRef):
				{target: "<anonymous>", member: GoTypeMapper.referencedFieldName(fieldRef), declaration: null};
			case FDynamic(name):
				var moduleType = TypeHelper.toModuleType(targetType);
				var declaration = moduleType == null ? null : declarationTarget(moduleType);
				{target: declaration == null ? "<dynamic>" : declaration.path, member: name, declaration: declaration};
		};
	}

	static function goImportPath(metadata:Null<MetaAccess>):Null<String> {
		if (metadata == null) {
			return null;
		}
		for (entry in metadata.extract(":go.import")) {
			if (entry.params == null || entry.params.length != 1) {
				continue;
			}
			switch (entry.params[0].expr) {
				case EConst(CString(value, _)) if (value != null && StringTools.trim(value) != ""):
					return StringTools.trim(value);
				case _:
			}
		}
		return null;
	}

	/**
		Whether the ledger records the module type as an owner.

		Why: `collect(...)` ignores every other module type, so the compiler builds
		a type-usage map only when this accepts the module type.

		What: False for the standard library, `StdTypes`, `go.*`, `hxrt.*`,
		`reflaxe.*`, and anything loaded from `std/`, `vendor/`, or the compiler's
		own sources.

		How: Reads the module path and the declaring file of the module type.
	**/
	public static function isProjectOwner(moduleType:ModuleType):Bool {
		var module = moduleName(moduleType);
		if (module == ""
			|| module == "StdTypes"
			|| StringTools.startsWith(module, "haxe.")
			|| StringTools.startsWith(module, "sys.")
			|| StringTools.startsWith(module, "go.")
			|| StringTools.startsWith(module, "hxrt.")
			|| StringTools.startsWith(module, "reflaxe.")) {
			return false;
		}
		var file = normalizePath(Context.getPosInfos(modulePosition(moduleType)).file);
		return file.indexOf("/std/") == -1 && file.indexOf("/vendor/") == -1 && file.indexOf("/src/reflaxe/") == -1;
	}

	static function moduleName(moduleType:ModuleType):String {
		return moduleType.getPath();
	}

	static function modulePosition(moduleType:ModuleType):haxe.macro.Expr.Position {
		return switch (moduleType) {
			case TClassDecl(classRef):
				classRef.get().pos;
			case TEnumDecl(enumRef):
				enumRef.get().pos;
			case TTypeDecl(typeRef):
				typeRef.get().pos;
			case TAbstract(abstractRef):
				abstractRef.get().pos;
		};
	}

	static function moduleKind(moduleType:ModuleType):GoTypeUsageTargetKind {
		return switch (moduleType) {
			case TClassDecl(_): GoTypeUsageTargetKind.Class;
			case TEnumDecl(_): GoTypeUsageTargetKind.Enum;
			case TTypeDecl(_): GoTypeUsageTargetKind.Typedef;
			case TAbstract(_): GoTypeUsageTargetKind.Abstract;
		};
	}

	static function locationLabel(module:String, pos:haxe.macro.Expr.Position):String {
		var line = 1;
		var location = PositionTools.toLocation(pos);
		if (location != null && location.range != null && location.range.start != null && location.range.start.line > 0) {
			line = location.range.start.line;
		}
		return module + ":" + line;
	}

	static function memberUsageKey(entry:GoMemberUsageEvidence):String {
		return entry.kind + "\u0000" + entry.target + "\u0000" + entry.member + "\u0000" + entry.location;
	}

	static function nativeImportKey(entry:MutableNativeImportEvidence):String {
		return entry.target + "\u0000" + entry.metadataImportPath + "\u0000" + entry.usageKind + "\u0000" + entry.location;
	}

	static function capabilityKey(entry:GoCapabilityUsageEvidence):String {
		return entry.feature + "\u0000" + entry.sourceKind + "\u0000" + entry.source;
	}

	static function compareTypeUsage(a:KeyedTypeUsageEvidence, b:KeyedTypeUsageEvidence):Int {
		var levelOrder = compareStrings(a.evidence.level, b.evidence.level);
		return levelOrder != 0 ? levelOrder : compareStrings(a.shapeJson, b.shapeJson);
	}

	static function compareMemberUsage(a:GoMemberUsageEvidence, b:GoMemberUsageEvidence):Int {
		var locationOrder = compareStrings(a.location, b.location);
		if (locationOrder != 0) {
			return locationOrder;
		}
		var kindOrder = compareStrings(a.kind, b.kind);
		if (kindOrder != 0) {
			return kindOrder;
		}
		var targetOrder = compareStrings(a.target, b.target);
		return targetOrder != 0 ? targetOrder : compareStrings(a.member, b.member);
	}

	static function compareMutableNativeImport(a:MutableNativeImportEvidence, b:MutableNativeImportEvidence):Int {
		var targetOrder = compareStrings(a.target, b.target);
		if (targetOrder != 0) {
			return targetOrder;
		}
		var importOrder = compareStrings(a.metadataImportPath, b.metadataImportPath);
		if (importOrder != 0) {
			return importOrder;
		}
		var usageOrder = compareStrings(a.usageKind, b.usageKind);
		return usageOrder != 0 ? usageOrder : compareStrings(a.location, b.location);
	}

	static function resolveImportPath(metadataImportPath:String, runtimeImportPath:String):String {
		if (metadataImportPath == "hxrt") {
			return runtimeImportPath == null || StringTools.trim(runtimeImportPath) == "" ? "hxrt" : StringTools.trim(runtimeImportPath);
		}
		return metadataImportPath;
	}

	static function compareCapabilities(a:GoCapabilityUsageEvidence, b:GoCapabilityUsageEvidence):Int {
		var featureOrder = compareStrings(a.feature, b.feature);
		if (featureOrder != 0) {
			return featureOrder;
		}
		var kindOrder = compareStrings(a.sourceKind, b.sourceKind);
		return kindOrder != 0 ? kindOrder : compareStrings(a.source, b.source);
	}

	static inline function compareStrings(a:String, b:String):Int {
		return a < b ? -1 : (a > b ? 1 : 0);
	}

	static function normalizePath(path:String):String {
		return path == null ? "" : path.split("\\").join("/");
	}

	/**
		Escape `value` for a JSON string literal.

		Why: Rendering a shape escapes every path and name in it, and almost none of
		them contain a character that needs escaping. Five split/join passes
		allocate new strings even then.

		What: Returns `value` itself when it contains none of the five escaped
		characters. Otherwise escapes them as before.

		How: Each split/join pass leaves a string without its separator unchanged,
		so skipping all five passes for such a string gives the same result.
	**/
	static function jsonEscape(value:String):String {
		if (value == null) {
			return "";
		}
		if (value.indexOf("\\") == -1 && value.indexOf('"') == -1 && value.indexOf("\n") == -1 && value.indexOf("\r") == -1 && value.indexOf("\t") == -1) {
			return value;
		}
		return value.split("\\")
			.join("\\\\")
			.split('"')
			.join('\\"')
			.split("\n")
			.join("\\n")
			.split("\r")
			.join("\\r")
			.split("\t")
			.join("\\t");
	}
}
#end
