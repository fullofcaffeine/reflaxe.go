package reflaxe.go;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.Expr.Binop;
import haxe.macro.Expr.Unop;
import haxe.macro.PositionTools;
import haxe.macro.Type;
import haxe.macro.TypeTools;
import haxe.macro.TypedExprTools;
import reflaxe.go.analyze.GoProfileContractAnalyzer;
import reflaxe.go.compiler.GoAutoLoweringMode;
import reflaxe.go.compiler.GoCompilerDefine;
import reflaxe.go.compiler.GoBuildConstraint;
import reflaxe.go.compiler.GoExprOperatorOps;
import reflaxe.go.compiler.GoHxrtFeatureAnalyzer;
import reflaxe.go.compiler.GoFunctionValueLowering.fresh as createFreshFunctionValue;
import reflaxe.go.compiler.GoFunctionValueLowering.callable as functionValueCallable;
import reflaxe.go.compiler.GoFunctionValueLowering.native as nativeFunctionValue;
import reflaxe.go.compiler.GoFunctionValueLowering.adapt as normalizeFunctionValue;
import reflaxe.go.compiler.GoHxrtFeatureAnalyzer.GoHxrtFeatureId;
import reflaxe.go.compiler.GoHxrtFeatureAnalyzer.GoHxrtFeatureInference;
import reflaxe.go.compiler.GoMetadataName;
import reflaxe.go.compiler.GoLambdaIterableLowering;
import reflaxe.go.compiler.GoStructuralObjectLowering;
import reflaxe.go.compiler.GoValueRecovery;
import reflaxe.go.compiler.GoNominalValueRecovery;
import reflaxe.go.compiler.GoNominalTypeTest;
import reflaxe.go.compiler.GoStoredValueClassScan;
import reflaxe.go.compiler.GoCarrierContractIndex;
import reflaxe.go.compiler.GoDeclaredFunctionMemo;
import reflaxe.go.compiler.GoRecoveryAvailability;
import reflaxe.go.compiler.GoRuntimeCapabilityManifest;
import reflaxe.go.compiler.GoRecoveryDispatch.GoGuardedRecoveryDeclaration;
import reflaxe.go.compiler.GoNativeTypeEligibility;
import reflaxe.go.compiler.GoNativeTypeEligibility.GoNativeEligibilityRole;
import reflaxe.go.compiler.GoNativeTypeEligibility.GoNativeTypeEligibilityResult;
import reflaxe.go.compiler.GoOutputIdentity;
import reflaxe.go.compiler.GoSourceModuleRegistry;
import reflaxe.go.compiler.GoSourceOwnedStdlibPlanner;
import reflaxe.go.compiler.GoSurfacePlanner;
import reflaxe.go.compiler.GoStdlibShimClassifier;
import reflaxe.go.compiler.GoStdlibOwnership;
import reflaxe.go.compiler.GoTestAstFixtureEmitter;
import reflaxe.go.compiler.GoTypeMapper;
import reflaxe.go.compiler.GoTypeMapper.GoNativeChanInfo;
import reflaxe.go.compiler.GoTypeMapper.GoNativeChanValueKind;
import reflaxe.go.compiler.emit.GoGeneratedFieldMetadataEmitter;
import reflaxe.go.compiler.emit.GoGeneratedMethodMetadataEmitter;
import reflaxe.go.compiler.emit.GoReflectMetadataEmitter;
import reflaxe.go.compiler.emit.GoStdStringProtocolEmitter;
import reflaxe.go.compiler.emit.GoTypeReflectionEmitter;
import reflaxe.go.compiler.emit.GoRttiMetadataEmitter;
import reflaxe.go.ast.GoAST.GoDecl;
import reflaxe.go.ast.GoAST.GoExpr;
import reflaxe.go.ast.GoAST.GoFile;
import reflaxe.go.ast.GoAST.GoInterfaceMethod;
import reflaxe.go.ast.GoAST.GoParam;
import reflaxe.go.ast.GoAST.GoSelectCase;
import reflaxe.go.ast.GoAST.GoSelectClause;
import reflaxe.go.ast.GoAST.GoStmt;
import reflaxe.go.ast.GoAST.GoSwitchCase;
import reflaxe.go.ast.GoAST.GoTypeSwitchCase;
import reflaxe.go.ast.GoASTPrinter;
import reflaxe.go.ast.GoASTTransformer;
import reflaxe.go.ast.GoBinaryOperator;
import reflaxe.go.ast.GoBuiltinType;
import reflaxe.go.ast.GoChannelDirection;
import reflaxe.go.ast.GoCompositeElement;
import reflaxe.go.ast.GoImportPath;
import reflaxe.go.ast.GoPackageName;
import reflaxe.go.ast.GoSimpleStmt;
import reflaxe.go.ast.GoSymbolUsage;
import reflaxe.go.ast.GoTermination;
import reflaxe.go.ast.GoType;
import reflaxe.go.ast.GoUnaryOperator;
import reflaxe.go.naming.GoFileNameAllocator;
import reflaxe.go.naming.GoNaming;
#end

typedef GoGeneratedFile = {
	final relativePath:String;
	final contents:String;
}

/**
	Why
	Go entrypoint naming, support placement, and lifecycle transforms must all use
	the same Haxe-selected class instead of independently assuming root-level
	`Main`.

	What
	Carries the selected Haxe class and source-module identities into Go lowering.

	How
	`GoReflaxeCompiler` derives both values from the authoritative typed main
	expression before constructing `GoCompiler`.
**/
typedef GoMainIdentity = {
	final className:String;
	final moduleName:String;
}

#if macro
/** One interface member after substituting every inherited type argument. */
private typedef AppliedInterfaceMember = {
	final owner:ClassType;
	final field:ClassField;
	final type:Type;
}

private typedef LoweredExpr = {
	final expr:GoExpr;
	final isStringLike:Bool;
}

private typedef LoweredExprWithPrefix = {
	final prefix:Array<GoStmt>;
	final expr:GoExpr;
	final isStringLike:Bool;
}

private typedef ArrayMethodCall = {
	final target:TypedExpr;
	final methodName:String;
}

/**
	What: The three Haxe Array searches that share one typed equality scan:
	`indexOf`, `lastIndexOf`, and `contains`.
	Why: They differ only in scan direction, start rule, and result value. One
	lowering keeps their Haxe equality and evaluation order identical.
	How: `lowerArraySearchExpr` switches on this value to choose the direction,
	the default start, the start normalization, and the found/not-found results.
**/
private enum ArraySearchKind {
	FirstIndex;
	LastIndex;
	Membership;
}

/**
	What: How a compiler-owned lowering receives an optional Int argument: the
	`String.substr` length, the `String.substring` end, or the start of
	`indexOf`/`lastIndexOf` on a String or an Array.
	Why: Haxe reads a null optional argument as omitted. An Int that cannot be
	null goes straight into typed Go code; a value that can be null needs a nil
	check first.
	How: `classifyOptionalIntArg` picks the case and gives the argument to
	lower. Each String lowering maps `Omitted` and `Plain` to its typed helper,
	and `Nullable` to its helper in `runtime/hxrt/string_optional.go`.
	`lowerArraySearchExpr` checks a `Nullable` start for nil before it uses it.
**/
private enum OptionalIntArg {
	/** No argument, or a `null` constant. **/
	Omitted;

	/** An argument that Haxe does not type as nullable, as `intrinsicCallArgs` retyped it. **/
	Plain(arg:TypedExpr);

	/** A `Null<Int>` or `Dynamic` value as Haxe typed it; it lowers to its Go `any` storage. **/
	Nullable(arg:TypedExpr);
}

private typedef GoChanMethodCall = {
	final target:TypedExpr;
	final methodName:String;
	final elementType:Type;
}

private typedef GoSliceMethodCall = {
	final target:TypedExpr;
	final methodName:String;
	final elementType:Type;
}

private typedef GoMapMethodCall = {
	final target:TypedExpr;
	final methodName:String;
	final keyType:Type;
	final valueType:Type;
}

private typedef NativeMapTypePair = {
	final keyGoType:String;
	final valueGoType:String;
}

private typedef TypeReflectionClassMetadata = {
	final goTypeName:String;
	final haxeTypeName:String;
	final constructorSymbol:String;
	final constructible:Bool;
	final superHaxeTypeName:Null<String>;
	final emptyInstanceCarrierGoTypeNames:Array<String>;
	final staticFieldNames:Array<String>;
	final instanceFieldNames:Array<String>;
}

private typedef RttiClassMetadata = {
	final haxeTypeName:String;
	final rttiSymbol:Null<String>;
	final metaSymbol:Null<String>;
}

private typedef TypeReflectionEnumConstructorMetadata = {
	final name:String;
	final index:Int;
	final symbol:String;
	final arity:Int;
}

private typedef TypeReflectionEnumMetadata = {
	final goTypeName:String;
	final haxeTypeName:String;
	final constructors:Array<TypeReflectionEnumConstructorMetadata>;
}

private typedef EmittedInstanceMethod = {
	final name:String;
	final selector:String;
	final func:TFunc;
	final fieldType:Type;
	final useCarrierOptionalAbi:Bool;
}

private typedef GeneratedMethodMetadataSeed = {
	final className:String;
	final goTypeName:String;
	final parentClassName:Null<String>;
	final ownMethods:Array<{
		final lookupKey:String;
		final selector:String;
		final boundValue:Void->GoExpr;
	}>;
}

private typedef GeneratedMethodClassMetadata = {
	final goTypeName:String;
	final resolverSymbol:String;
	final parentGoTypeName:Null<String>;
	final parentResolverSymbol:Null<String>;
	final ownMethods:Array<{
		final lookupKey:String;
		final selector:String;
		final boundValue:Void->GoExpr;
	}>;
}

private typedef GeneratedFieldMetadataSeed = {
	final className:String;
	final goTypeName:String;
	final parentClassName:Null<String>;
	final ownFields:Array<{
		final lookupKey:String;
		final selector:String;
		final typeName:GoType;
		final nullable:Bool;
	}>;
}

private typedef GeneratedFieldClassMetadata = {
	final goTypeName:String;
	final parentGoTypeName:Null<String>;
	final participatesInLookup:Bool;
	final allFields:Array<String>;
	final ownFields:Array<{
		final lookupKey:String;
		final selector:String;
		final typeName:GoType;
		final nullable:Bool;
	}>;
}

private typedef GoResultMethodCall = {
	final target:TypedExpr;
	final methodName:String;
	final elementType:Type;
}

private typedef FunctionInfo = {
	final func:TFunc;
	final defaults:Array<Null<TypedExpr>>;
}

private typedef ConstructorBodyLowering = {
	final superArgs:Null<Array<TypedExpr>>;
	final body:Array<GoStmt>;
}

private typedef ReturnRedirect = {
	final flagName:String;
	final valueName:Null<String>;
	final valueType:Null<Type>;
}

/**
	What: The return redirect used by one try/catch and the statements it declares.
	Why: A try nested in another try body already runs inside a Go closure, so its
	own flag could only leave that closure and the function result would be lost.
	How: The outermost try declares the flag and value slot. A nested try reuses
	them (`nested`) and, after its closures run, only leaves the enclosing closure.
**/
private typedef TryReturnRoute = {
	final redirect:ReturnRedirect;
	final declarations:Array<GoStmt>;
	final nested:Bool;
}

/** One Go `return` emitted for a Haxe `return`, with its source position. */
private typedef HaxeReturnStmt = {
	final stmt:GoStmt;
	final pos:Position;
}

private typedef LoopBreakTarget = {
	var label:Null<String>;
}

/**
	What:
	Represents the lowered write site for mutating a shared Haxe Array carrier or
	a native slice-shaped collection through a target expression.

	Why:
	Shared carriers need receiver capture for once-only evaluation, while raw slice
	fields may still need read -> mutate temp -> write-back when `append` replaces
	their header. Treating both as an unexamined Go lvalue would duplicate effects
	or lose a native header update.

	How:
	`lowerArrayMutationSite()` computes prefix statements, exposes the carrier/slice
	expression that later method lowering mutates, and returns a write-back closure
	for the native slice cases that must store a replacement header.
**/
private typedef ArrayMutationSite = {
	final prefix:Array<GoStmt>;
	final tempExpr:GoExpr;
	final sliceType:String;
	final writeBack:GoExpr->Array<GoStmt>;
}
#end

class GoCompiler {
	#if macro
	final compilationContext:CompilationContext;
	final mainIdentity:GoMainIdentity;
	final outputIdentity:GoOutputIdentity;
	final staticFunctionInfos:Map<String, FunctionInfo>;

	/** Declared functions of callees and of the methods that class lowering emits, decoded once per method; see `GoDeclaredFunctionMemo`. */
	final declaredFunctions:GoDeclaredFunctionMemo;

	final localFunctionScopes:Array<Map<String, FunctionInfo>>;
	final localLambdaAliasScopes:Array<Map<String, String>>;
	final localRestIteratorScopes:Array<Array<String>>;
	final localArrayStorageOverrides:Map<Int, Type>;
	final requiredStdlibShimGroups:Map<String, Bool>;
	final requiredNativeChanElementTypes:Map<String, Bool>;
	final requiredNativeSliceElementTypes:Map<String, Bool>;
	final requiredNativeMapTypePairs:Map<String, NativeMapTypePair>;
	final requiredNativeResultElementTypes:Map<String, Bool>;
	var requiresStringValueErrorResultNormalization:Bool;

	/**
		What: True once lowering emits a call to a `tryRecv` channel helper.
		Why: The `tryRecv` helpers construct `go.Result` and `go.Error`. A channel
		program that never calls `Chan.tryRecv` can lose `go.Result` to `--dce full`,
		and helpers that name it would not build.
		How: The `Chan.tryRecv` body and typed `tryRecv` calls set it; the helper
		declarations include the `tryRecv` helpers only when it is set.
	**/
	var requiresGoChanTryRecvShims:Bool;

	final externImportPaths:Map<String, Bool>;
	final externImportPackages:Map<String, String>;
	final reservedGoNames:Map<String, Bool> = [];
	final mainStaticGoNames:Map<String, Bool> = [];
	final usedExternClassPaths:Map<String, Bool>;
	final sourceModuleRegistry:GoSourceModuleRegistry;
	final sourceOwnedStdlibPlanner:GoSourceOwnedStdlibPlanner;
	final lambdaIterableLowering:GoLambdaIterableLowering;
	final structuralObjectLowering:GoStructuralObjectLowering;
	final valueRecovery:GoValueRecovery;
	final nominalValueRecovery:GoNominalValueRecovery;
	final nominalTypeTest:GoNominalTypeTest;
	final storedValueClassScan = new GoStoredValueClassScan();
	final carrierContractIndex = new GoCarrierContractIndex();
	final recoveryAvailability:GoRecoveryAvailability;
	final functionVarNameScopes:Array<Map<Int, String>>;
	final functionVarNameCountScopes:Array<Map<String, Int>>;
	final optionalPrimitiveParamScopes:Array<Map<Int, String>>;
	final nonNullPrimitiveLocalScopes:Array<Map<Int, String>>;
	final narrowedPrimitiveStorageScopes:Array<Map<Int, String>>;
	final localNeverReassignedScopes:Array<Map<Int, Bool>>;
	final functionReturnTypeScopes:Array<Type>;
	final returnRedirectScopes:Array<Null<ReturnRedirect>>;
	final haxeReturnStmts:Array<HaxeReturnStmt>;
	final constructorReturnScopes:Array<Bool>;
	final loopBreakTargetScopes:Array<LoopBreakTarget>;
	var switchDepth:Int;
	var throwFallbackSuppressionDepth:Int;
	final throwFallbackSuppressionDepthScopes:Array<Int>;
	var cachedVoidType:Null<Type>;
	var cachedIntType:Null<Type>;
	var requiresEqualitySurface:Bool;
	var requiresReflectTypeFieldMetadata:Bool;
	var requiresReflectEnumValueMetadata:Bool;
	var requiresGeneratedMethodLookup:Bool;
	var requiresGeneratedFieldLookup:Bool;
	var projectClasses:Array<ClassType>;
	var projectEnums:Array<EnumType>;
	final buildConstrainedClassNames:Map<String, Bool>;
	final buildConstrainedEnumNames:Map<String, Bool>;
	final availableClassesByName:Map<String, ClassType>;
	final pendingRequiredClassesByName:Map<String, ClassType>;
	final availableEnumsByName:Map<String, EnumType>;
	final pendingRequiredEnumsByName:Map<String, EnumType>;
	final requiredSourceOwnedClassNames:Map<String, Bool>;
	final requiredNominalClassTypeNames:Map<String, Bool>;
	final requiredEmbeddedSuperclassClassNames:Map<String, Bool>;

	/**
		What: Facts read from class and module declarations, remembered for this
		compilation (one `GoCompiler` serves one compilation).
		Why: Each fact needs a declaration's whole field list or every type of a
		module, and Haxe rebuilds those as fresh macro values on every read. The
		same questions repeat for every class and every recovery pass.
		How: Keys name exactly one declaration: `GoTypeMapper.uniqueClassPath`
		for classes (type parameters are never cached) and the module path for
		modules. Declarations no longer change after typing.
	**/
	final instanceMemberDeclarations:Map<String, Bool>;

	/** Keyed by `uniqueClassPath + "#" + methodName`; see `instanceMemberDeclarations`. */
	final optionalArgumentMethods:Map<String, Bool>;

	/** Keyed by module path; see `instanceMemberDeclarations`. */
	final buildConstraintEntriesByModule:Map<String, Array<Array<MetadataEntry>>>;

	final generatedMethodMetadataByClassName:Map<String, GeneratedMethodMetadataSeed>;
	final generatedFieldMetadataByClassName:Map<String, GeneratedFieldMetadataSeed>;
	var generatedMethodMetadataPlan:Array<GeneratedMethodClassMetadata>;
	var generatedFieldMetadataPlan:Array<GeneratedFieldClassMetadata>;
	var globalLeafReceiverTypes:Map<String, Bool>;
	var tempVarCounter:Int;
	var tempVarCountersByModule:Map<String, Int>;
	var requiresTypeValueSupport:Bool;

	/** Set when lowered code calls `runtimeTypeTokenTestSymbol`; see `lowerDynamicStdIsOfTypeExpr`. */
	var requiresRuntimeTypeTokenTest:Bool;

	/**
		Why / What / How
		- Selective packaging must copy `array.go` exactly when lowering emits the
		  shared portable Array carrier.
		- A typed Go AST walk sets this bit after lowering and before printing;
		  runtime inference reads it from that closed output plan.
		- This replaces the former final generated-text scan without treating every
		  typer-observed core Array signature as emitted runtime use.
	**/
	var requiresSharedArrayRuntime:Bool;
	#end

	public function new(?compilationContext:CompilationContext, ?mainIdentity:GoMainIdentity, ?outputIdentity:GoOutputIdentity) {
		#if macro
		this.compilationContext = compilationContext == null ? new CompilationContext(GoProfile.Portable, "snapshot") : compilationContext;
		this.mainIdentity = if (mainIdentity == null || mainIdentity.className == "" || mainIdentity.moduleName == "") {
			Context.fatalError("GoCompiler requires the Haxe-selected main class identity", Context.currentPos());
			{className: "", moduleName: ""};
		} else {
			mainIdentity;
		};
		this.outputIdentity = outputIdentity == null ? GoOutputIdentity.standalone(this.compilationContext.runtimeImportPath) : outputIdentity;
		staticFunctionInfos = new Map<String, FunctionInfo>();
		declaredFunctions = new GoDeclaredFunctionMemo(stableDeclaredFunction);
		localFunctionScopes = [];
		localLambdaAliasScopes = [];
		localRestIteratorScopes = [];
		localArrayStorageOverrides = new Map<Int, Type>();
		requiredStdlibShimGroups = new Map<String, Bool>();
		requiredNativeChanElementTypes = new Map<String, Bool>();
		requiredNativeSliceElementTypes = new Map<String, Bool>();
		requiredNativeMapTypePairs = new Map<String, NativeMapTypePair>();
		requiredNativeResultElementTypes = new Map<String, Bool>();
		requiresStringValueErrorResultNormalization = false;
		requiresGoChanTryRecvShims = false;
		externImportPaths = new Map<String, Bool>();
		externImportPackages = new Map<String, String>();
		usedExternClassPaths = new Map<String, Bool>();
		functionVarNameScopes = [];
		functionVarNameCountScopes = [];
		optionalPrimitiveParamScopes = [];
		nonNullPrimitiveLocalScopes = [];
		narrowedPrimitiveStorageScopes = [];
		localNeverReassignedScopes = [];
		functionReturnTypeScopes = [];
		returnRedirectScopes = [];
		haxeReturnStmts = [];
		constructorReturnScopes = [];
		loopBreakTargetScopes = [];
		switchDepth = 0;
		throwFallbackSuppressionDepth = 0;
		throwFallbackSuppressionDepthScopes = [];
		cachedVoidType = null;
		cachedIntType = null;
		requiresEqualitySurface = false;
		requiresReflectTypeFieldMetadata = false;
		requiresReflectEnumValueMetadata = false;
		requiresGeneratedMethodLookup = false;
		requiresGeneratedFieldLookup = false;
		projectClasses = [];
		projectEnums = [];
		buildConstrainedClassNames = new Map<String, Bool>();
		buildConstrainedEnumNames = new Map<String, Bool>();
		availableClassesByName = new Map<String, ClassType>();
		pendingRequiredClassesByName = new Map<String, ClassType>();
		availableEnumsByName = new Map<String, EnumType>();
		pendingRequiredEnumsByName = new Map<String, EnumType>();
		requiredSourceOwnedClassNames = new Map<String, Bool>();
		requiredNominalClassTypeNames = new Map<String, Bool>();
		requiredEmbeddedSuperclassClassNames = new Map<String, Bool>();
		instanceMemberDeclarations = new Map<String, Bool>();
		optionalArgumentMethods = new Map<String, Bool>();
		buildConstraintEntriesByModule = new Map<String, Array<Array<MetadataEntry>>>();
		generatedMethodMetadataByClassName = new Map<String, GeneratedMethodMetadataSeed>();
		generatedFieldMetadataByClassName = new Map<String, GeneratedFieldMetadataSeed>();
		generatedMethodMetadataPlan = [];
		generatedFieldMetadataPlan = [];
		sourceModuleRegistry = new GoSourceModuleRegistry(normalizeModuleLabel, normalizeSourcePath, sourceModuleToFilePath);
		sourceOwnedStdlibPlanner = new GoSourceOwnedStdlibPlanner({
			availableClassesByName: availableClassesByName,
			pendingRequiredClassesByName: pendingRequiredClassesByName,
			availableEnumsByName: availableEnumsByName,
			pendingRequiredEnumsByName: pendingRequiredEnumsByName,
			requiredSourceOwnedClassNames: requiredSourceOwnedClassNames,
			isCompilerOwnedAuthority: GoStdlibOwnership.isCompilerOwnedAuthority,
			fullClassName: fullClassName,
			fullEnumName: fullEnumName,
			requireStdlibShimGroup: requireStdlibShimGroup
		});
		recoveryAvailability = new GoRecoveryAvailability(packageName -> {
			if (packageName.value() == "hxrt")
				return compilationContext.runtimeImportPath;
			for (path => alias in externImportPackages)
				if (alias == packageName.value())
					return path;
			return null;
		});
		valueRecovery = new GoValueRecovery(recoveryAvailability, recoverStoredGoValue, lowerWithLocalTemps, storedValueRecoveryInputs);
		nominalValueRecovery = new GoNominalValueRecovery(recoveryAvailability, classTypeName, inheritancePath);
		nominalTypeTest = new GoNominalTypeTest(recoveryAvailability, classTypeName);
		structuralObjectLowering = new GoStructuralObjectLowering(recoveryAvailability, {
			freshTempName: freshTempName,
			sourceGoType: typeToGoType,
			readMember: lowerStructuralMemberRead,
			writeMember: lowerStructuralMemberWrite,
			noteSource: noteSourceOwnedStdlibUsage
		});
		lambdaIterableLowering = new GoLambdaIterableLowering({
			freshFunctionValue: freshFunctionValue,
			adaptFunctionValue: adaptFunctionValue,
			structuralObjectCoerce: structuralObjectLowering.coerce,
			lowerExpr: lowerExpr,
			lowerToStatements: lowerToStatements,
			freshTempName: freshTempName,
			isArrayType: isArrayType,
			isHaxeArrayType: isHaxeArrayType,
			arrayElementType: arrayElementType,
			arrayElementGoType: arrayElementGoType,
			haxeDsListElementType: haxeDsListElementType,
			scalarGoType: scalarGoType,
			functionResultGoType: function(type:Type):String return isNullablePrimitiveType(type) ? "any" : scalarGoType(type),
			lowerNullableAwareTypeAssertExpr: lowerNullableAwareTypeAssertExpr,
			interfaceFieldName: interfaceFieldName,
			noteSourceOwnedStdlibUsage: noteSourceOwnedStdlibUsage,
			localVarName: localVarName,
			lookupLocalLambdaAlias: lookupLocalLambdaAlias
		});
		globalLeafReceiverTypes = new Map<String, Bool>();
		tempVarCounter = 0;
		tempVarCountersByModule = new Map<String, Int>();
		requiresTypeValueSupport = false;
		requiresRuntimeTypeTokenTest = false;
		requiresSharedArrayRuntime = false;
		#end
	}

	#if macro
	public function compileModule(types:Array<ModuleType>):Array<GoGeneratedFile> {
		sourceOwnedStdlibPlanner.cacheAvailableClasses(collectAllClasses(types));
		sourceOwnedStdlibPlanner.cacheAvailableEnums(collectAllEnums(types));
		return compileResolvedTypes(collectProjectClasses(types), collectProjectEnums(types));
	}

	public function compileSelectedTypes(classes:Array<ClassType>, enums:Array<EnumType>):Array<GoGeneratedFile> {
		sourceOwnedStdlibPlanner.cacheAvailableClasses(classes);
		sourceOwnedStdlibPlanner.cacheAvailableEnums(enums);
		return compileResolvedTypes(normalizeProjectClasses(classes), normalizeProjectEnums(enums));
	}

	function compileResolvedTypes(classes:Array<ClassType>, enums:Array<EnumType>):Array<GoGeneratedFile> {
		reserveGoNames();
		reserveMainStaticGoNames(classes);
		projectClasses = classes.copy();
		projectEnums = enums.copy();
		sourceOwnedStdlibPlanner.cacheAvailableClasses(classes);
		sourceOwnedStdlibPlanner.cacheAvailableEnums(enums);
		clearClassMap(pendingRequiredClassesByName);
		clearEnumMap(pendingRequiredEnumsByName);
		clearBoolMap(requiredSourceOwnedClassNames);
		clearBoolMap(requiredNominalClassTypeNames);
		clearBoolMap(requiredEmbeddedSuperclassClassNames);
		sourceModuleRegistry.rebuild(classes, enums);
		globalLeafReceiverTypes = buildGlobalLeafReceiverTypes(projectClasses);
		syncCompilationContextLeafReceivers();
		clearBoolMap(compilationContext.leafReturningFunctions);
		requiresEqualitySurface = false;
		requiresReflectTypeFieldMetadata = false;
		requiresReflectEnumValueMetadata = false;
		requiresGeneratedMethodLookup = false;
		requiresGeneratedFieldLookup = false;
		requiresSharedArrayRuntime = false;
		clearGeneratedMethodMetadata();
		clearGeneratedFieldMetadata();
		recoveryAvailability.reset();
		recoveryAvailability.notePackage(compilationContext.runtimeImportPath, GoBuildConstraint.always());
		structuralObjectLowering.reset();
		valueRecovery.reset();
		nominalValueRecovery.reset();
		nominalTypeTest.reset();
		storedValueClassScan.reset();
		carrierContractIndex.reset();
		generatedMethodMetadataPlan = [];
		generatedFieldMetadataPlan = [];
		resetRequiredNativeChanElementTypes();
		resetRequiredNativeSliceElementTypes();
		resetRequiredNativeMapTypePairs();
		resetRequiredNativeResultElementTypes();
		requiresStringValueErrorResultNormalization = false;
		requiresGoChanTryRecvShims = false;
		resetExternImportPaths();
		buildStaticFunctionInfoTable(classes);
		requiresTypeValueSupport = false;
		requiresRuntimeTypeTokenTest = false;
		tempVarCounter = 0;
		tempVarCountersByModule = new Map<String, Int>();
		var moduleDecls = new Map<String, Array<GoDecl>>();
		var moduleBuildConstraints = collectModuleBuildConstraints(classes, enums);
		refreshBuildConstrainedTypes(moduleBuildConstraints);
		// The setup above (the leaf-receiver scan in `buildGlobalLeafReceiverTypes`)
		// can queue a superclass before anything is lowered. Lowering its subclass
		// queues it again, and that point gives the output its class order, so drop
		// those early entries. Keep the classes that the enums below require: each
		// enum is lowered only once, so nothing would queue them again.
		clearClassMap(pendingRequiredClassesByName);
		for (enumType in enums) {
			appendModuleDecls(moduleDecls, enumType.module, lowerModuleDecls(enumType.module, function() return lowerEnumDecls(enumType)));
		}
		var queuedClassNames = new Map<String, Bool>();
		var classQueue = classes.copy();
		for (classType in classes) {
			queuedClassNames.set(fullClassName(classType), true);
		}
		drainPendingClassQueue(moduleDecls, classQueue, queuedClassNames, projectClasses);
		var queuedEnumNames = new Map<String, Bool>();
		for (enumType in enums) {
			queuedEnumNames.set(fullEnumName(enumType), true);
		}
		var enumQueue = new Array<EnumType>();
		for (requiredName in pendingRequiredEnumsByName.keys()) {
			if (queuedEnumNames.exists(requiredName)) {
				continue;
			}
			var requiredEnum = pendingRequiredEnumsByName.get(requiredName);
			if (requiredEnum == null) {
				continue;
			}
			queuedEnumNames.set(requiredName, true);
			enumQueue.push(requiredEnum);
			projectEnums.push(requiredEnum);
		}
		clearEnumMap(pendingRequiredEnumsByName);
		drainPendingEnumQueue(moduleDecls, enumQueue, queuedEnumNames, projectEnums);
		drainPendingClassQueue(moduleDecls, classQueue, queuedClassNames, projectClasses);
		drainPendingEnumQueue(moduleDecls, enumQueue, queuedEnumNames, projectEnums);
		moduleBuildConstraints = collectModuleBuildConstraints(projectClasses, projectEnums);
		refreshBuildConstrainedTypes(moduleBuildConstraints);

		// Recovery can discover additional class layouts, nested callable targets,
		// metadata and runtime imports. Close every queue before freezing output.
		var preludeDecls = new Array<GoDecl>();
		var supportDecls = new Array<GoDecl>();
		var guardedRecoveryDecls = new Array<GoGuardedRecoveryDeclaration>();
		// Every pass rebuilds these declarations; their temporaries must not depend
		// on how many passes an unrelated change needed.
		var passTempCounter = tempVarCounter;
		while (true) {
			tempVarCounter = passTempCounter;
			recoveryAvailability.beginPass();
			noteRecoveryModuleOwners(moduleDecls, moduleBuildConstraints);
			var before = recoveryRequirementCount();
			if (requiredStdlibShimGroups.exists("type_metadata") || requiresReflectTypeFieldMetadata)
				requiresTypeValueSupport = true;
			generatedMethodMetadataPlan = requiresGeneratedMethodLookup ? generatedMethodClassMetadata() : [];
			generatedFieldMetadataPlan = requiresGeneratedFieldLookup ? generatedFieldClassMetadata() : [];
			preludeDecls = requiresTypeValueSupport ? lowerTypeValueDecls() : [];
			guardedRecoveryDecls = lowerWithLocalTemps(() -> structuralObjectLowering.emitRecoveries([
				for (source in projectClasses)
					if (generatedFieldMetadataByClassName.exists(fullClassName(source))) source
			]));
			supportDecls = lowerGeneratedMethodMetadataShimDecls();
			supportDecls = supportDecls.concat(lowerRegisteredCompilerCapabilityDecls());
			supportDecls = supportDecls.concat(lowerTestAstStmtDecls());
			supportDecls = supportDecls.concat(lowerRuntimeTypeTokenTestDecls());
			noteRecoveryTypeOwners(preludeDecls.concat(supportDecls), "compiler-support", GoBuildConstraint.always());
			valueRecovery.noteDeclarations(supportDecls);
			// Preserve common declaration order while conditional plans move to separate files.
			for (declaration in supportDecls)
				guardedRecoveryDecls.push({selection: GoBuildConstraint.always(), declaration: declaration});
			guardedRecoveryDecls = guardedRecoveryDecls.concat(valueRecovery.discover());
			guardedRecoveryDecls = guardedRecoveryDecls.concat(nominalValueRecovery.discover([
				for (source in projectClasses)
					if (hasGeneratedVirtualCarrier(source)) source
			]));
			guardedRecoveryDecls = guardedRecoveryDecls.concat(nominalTypeTest.discover([
				for (source in projectClasses)
					if (hasGeneratedVirtualCarrier(source)) source
			]));
			drainPendingClassQueue(moduleDecls, classQueue, queuedClassNames, projectClasses);
			drainPendingEnumQueue(moduleDecls, enumQueue, queuedEnumNames, projectEnums);
			moduleBuildConstraints = collectModuleBuildConstraints(projectClasses, projectEnums);
			refreshBuildConstrainedTypes(moduleBuildConstraints);
			if (before == recoveryRequirementCount())
				break;
		}
		recoveryAvailability.freeze();
		supportDecls = [];
		var conditionalRecoveryDecls = new Array<GoGuardedRecoveryDeclaration>();
		for (plan in guardedRecoveryDecls) {
			if (plan.selection.isAlways())
				supportDecls.push(plan.declaration);
			else if (!plan.selection.isNever())
				conditionalRecoveryDecls.push(plan);
		}
		valueRecovery.freeze();
		nominalValueRecovery.freeze();
		nominalTypeTest.freeze();
		structuralObjectLowering.freeze();
		populateLeafReturningFunctions(moduleDecls, preludeDecls, supportDecls);
		requiresSharedArrayRuntime = moduleDeclsUseSharedArraySurface(moduleDecls)
			|| declsUseSharedArraySurface(preludeDecls)
			|| declsUseSharedArraySurface(supportDecls)
			|| declsUseSharedArraySurface([for (plan in conditionalRecoveryDecls) plan.declaration]);
		var requiredShimGroups = sortedRequiredStdlibShimGroups();
		compilationContext.requiredStdlibShimGroups = requiredShimGroups.copy();
		var inferredRuntimeFeatures = inferRuntimeFeatures(requiredShimGroups);
		compilationContext.inferredHxrtFeatures = inferredRuntimeFeatures.features;
		compilationContext.inferredHxrtFeatureReasons = inferredRuntimeFeatures.reasons;
		// Prepend the report before the drain: Go runs deferred calls last in,
		// first out, so the report then sees an uncaught exception first.
		if (isProcessEntrypoint() && runtimeSelectsFeature(GoHxrtFeatureAnalyzer.FEATURE_EXCEPTION, inferredRuntimeFeatures)) {
			prependUncaughtExceptionReport(moduleDecls);
		}
		if (inferredRuntimeFeatures.features.indexOf(GoHxrtFeatureAnalyzer.FEATURE_THREAD) >= 0) {
			prependPortableThreadDrain(moduleDecls);
		}

		var supportImports = buildSupportImports();
		var testAstCase = Context.definedValue(GoCompilerDefine.DefineTestAstStatementCase);
		if (testAstCase != null && testAstCase != "") {
			supportImports = GoTestAstFixtureEmitter.imports(testAstCase).concat(supportImports);
		}
		var moduleImports = buildModuleImports();

		var moduleNames = [for (moduleName in moduleDecls.keys()) moduleName];
		moduleNames.sort(function(a, b) return Reflect.compare(a, b));

		// Files are named after all of them are rendered: `GoFileNameAllocator`
		// needs every base of the output to keep the names unique.
		var fileBases = new Array<String>();
		var fileSources = new Array<String>();
		for (moduleName in moduleNames) {
			var moduleFileDecls = moduleDecls.get(moduleName);
			if (moduleFileDecls == null || moduleFileDecls.length == 0) {
				continue;
			}

			var moduleConstraint = moduleBuildConstraints.get(moduleName);
			if (moduleConstraint != null && moduleConstraint.isNever())
				continue;
			var fileDecls = moduleFileDecls.copy();
			var candidateImports = moduleImports.copy();
			if (moduleName == mainIdentity.moduleName) {
				fileDecls = preludeDecls.concat(fileDecls).concat(supportDecls);
				candidateImports = supportImports.concat(candidateImports);
				preludeDecls = [];
				supportDecls = [];
			}
			fileBases.push(moduleFileBase(moduleName));
			fileSources.push(renderGeneratedSource(fileDecls, candidateImports, moduleBuildConstraints.get(moduleName)));
		}

		if (preludeDecls.length > 0 || supportDecls.length > 0) {
			fileBases.push(generatedFileBase("support"));
			fileSources.push(renderGeneratedSource(preludeDecls.concat(supportDecls), supportImports));
		}

		var conditionalGroups = new Map<String, Array<GoDecl>>();
		var conditionalSelections = new Map<String, GoBuildConstraint>();
		for (plan in conditionalRecoveryDecls) {
			var key = plan.selection.key();
			if (!conditionalGroups.exists(key))
				conditionalGroups.set(key, []);
			conditionalGroups.get(key).push(plan.declaration);
			conditionalSelections.set(key, plan.selection);
		}
		var conditionKeys = [for (key in conditionalGroups.keys()) key];
		conditionKeys.sort((left, right) -> left < right ? -1 : left > right ? 1 : 0);
		for (index in 0...conditionKeys.length) {
			var key = conditionKeys[index];
			fileBases.push(generatedFileBase("recovery_" + index));
			fileSources.push(renderGeneratedSource(conditionalGroups.get(key), supportImports.concat(moduleImports), conditionalSelections.get(key)));
		}
		var fileNames = GoFileNameAllocator.allocate(fileBases);
		var generated:Array<GoGeneratedFile> = [
			for (index in 0...fileNames.length)
				{relativePath: fileNames[index], contents: fileSources[index]}
		];
		return generated;
	}

	/**
		Why
		Go exits when `main` returns even if goroutines are still running, while
		portable Haxe threads are foreground threads that finish before shutdown.

		What
		Adds one deferred runtime drain to the generated Go entrypoint, but only
		when runtime feature inference proves the program uses `sys.thread`.

		How
		Rewrites the already-lowered `main` declaration through the typed Go AST.
		The runtime counter includes nested portable threads and deliberately excludes
		detached goroutines launched through `go.Go.spawn`.
	**/
	function prependPortableThreadDrain(moduleDecls:Map<String, Array<GoDecl>>):Void {
		prependEntrypointStatement(moduleDecls, GoStmt.GoDeferStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.ThreadWaitForAll"), [])));
	}

	/**
		Why
		Go ends a program whose `main` panics with exit status 2, a carrier
		address, and a goroutine trace. An uncaught Haxe throw must instead
		write `Uncaught exception <message>` to stderr and exit with status 1,
		as Haxe 4.3.7 `--interp` does and as portable worker threads already
		report. Only a call deferred in `main` itself can recover that panic.

		What
		Adds `defer hxrt.ReportUncaughtException()` to the generated process
		entry point. A normal return and a foreign Go panic keep their Go
		behavior.

		How
		Rewrites the already-lowered entry declaration through the typed Go AST.
		The caller checks `isProcessEntrypoint()` and that the copied runtime has
		the `exception` slice, which owns the helper.
	**/
	function prependUncaughtExceptionReport(moduleDecls:Map<String, Array<GoDecl>>):Void {
		prependEntrypointStatement(moduleDecls, GoStmt.GoDeferStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.ReportUncaughtException"), [])));
	}

	/** Puts `statement` before the body of the generated entry function, if the output has one. */
	function prependEntrypointStatement(moduleDecls:Map<String, Array<GoDecl>>, statement:GoStmt):Void {
		var mainDecls = moduleDecls.get(mainIdentity.moduleName);
		if (mainDecls == null) {
			return;
		}
		for (index in 0...mainDecls.length) {
			switch (mainDecls[index]) {
				case GoDecl.GoFuncDecl(name, null, params, results, body) if (name == outputIdentity.entrySymbol.value()):
					mainDecls[index] = GoDecl.GoFuncDecl(name, null, params, results, [statement].concat(body));
					return;
				case _:
			}
		}
	}

	/**
		Whether the generated entry function is the Go process entry point:
		`func main` in package `main`. A caller-bridge symbol is not; there the
		caller's Go program owns the process and receives a Haxe exception as an
		ordinary Go panic.
	**/
	function isProcessEntrypoint():Bool {
		return outputIdentity.packageName.value() == "main" && outputIdentity.entrySymbol.value() == "main";
	}

	/**
		Whether the copied runtime will contain `feature`.

		Generated code may name a runtime helper only when its slice is copied.
		With inference disabled, a manual selection can leave out a slice that
		inference always adds, such as `exception` in a core-only runtime. This
		asks the same manifest that later chooses the copied files.
	**/
	function runtimeSelectsFeature(feature:GoHxrtFeatureId, inferred:GoHxrtFeatureInference):Bool {
		var manifest = GoRuntimeCapabilityManifest.build(compilationContext.buildContext, inferred.features, inferred.reasons);
		for (selected in manifest.selectedFeatures) {
			if (selected == feature) {
				return true;
			}
		}
		return false;
	}

	/** All counts are monotone; generated temporary names do not affect closure. */
	function recoveryRequirementCount():Int {
		var count = recoveryAvailability.revision() + projectClasses.length + projectEnums.length + valueRecovery.requirementCount()
			+ nominalValueRecovery.requirementCount() + nominalTypeTest.requirementCount() + structuralObjectLowering.requirementCount();
		for (_ in requiredStdlibShimGroups.keys())
			count++;
		for (_ in externImportPaths.keys())
			count++;
		for (flag in [
			requiresTypeValueSupport,
			requiresRuntimeTypeTokenTest,
			requiresReflectTypeFieldMetadata,
			requiresReflectEnumValueMetadata,
			requiresGeneratedMethodLookup,
			requiresGeneratedFieldLookup
		])
			if (flag)
				count++;
		return count;
	}

	function appendModuleDecls(bucket:Map<String, Array<GoDecl>>, moduleName:String, decls:Array<GoDecl>):Void {
		valueRecovery.noteDeclarations(decls);
		if (decls.length == 0) {
			return;
		}
		var key = moduleName == null || moduleName == "" ? mainIdentity.moduleName : moduleName;
		if (GoStdlibOwnership.isCompilerOwnedModule(key)) {
			return;
		}
		var existing = bucket.get(key);
		if (existing == null) {
			existing = [];
			bucket.set(key, existing);
		}
		for (decl in decls) {
			existing.push(decl);
		}
	}

	function moduleFileBase(moduleName:String):String {
		if (moduleName == mainIdentity.moduleName) {
			return generatedFileBase("main");
		}
		var sanitized = sanitizeFileToken(moduleName).toLowerCase();
		if (sanitized == "") {
			sanitized = "module";
		}
		return generatedFileBase("module_" + sanitized);
	}

	/**
		The file name base of a generated Go file: the main file, a module file,
		the support file or a recovery file. `GoFileNameAllocator.allocate` turns
		all the bases of one output into names that are unique and clear of the
		suffixes Go reads as build constraints.
	**/
	function generatedFileBase(base:String):String {
		if (outputIdentity.usesExistingModuleFiles()) {
			return "haxego_generated_" + base;
		}
		return base;
	}

	function sanitizeFileToken(value:String):String {
		var token = ~/[^A-Za-z0-9]+/g.replace(value, "_");
		while (StringTools.startsWith(token, "_")) {
			token = token.substr(1);
		}
		while (StringTools.endsWith(token, "_")) {
			token = token.substr(0, token.length - 1);
		}
		return token;
	}

	function buildSupportImports(includePotential:Bool = false):Array<String> {
		var imports = [compilationContext.runtimeImportPath];
		if (includePotential || requiredStdlibShimGroups.exists("type_metadata")) {
			imports.push("reflect");
			imports.push("strings");
		}
		if (includePotential || requiredStdlibShimGroups.exists("go_result")) {
			imports.push("errors");
		}
		if (includePotential || requiredStdlibShimGroups.exists("go_concurrency")) {
			imports.push("reflect");
		}
		return imports;
	}

	function buildModuleImports():Array<String> {
		var imports = [compilationContext.runtimeImportPath];
		for (requirement in compilationContext.surfacePlan.requiredImports) {
			imports.push(requirement.path);
		}
		for (path in externImportPaths.keys()) {
			imports.push(path);
		}
		return imports;
	}

	function renderGeneratedSource(decls:Array<GoDecl>, candidateImports:Array<String>, ?buildConstraint:GoBuildConstraint):String {
		var file:GoFile = {
			packageName: outputIdentity.packageName,
			imports: [for (path in candidateImports) GoImportPath.parse(path)],
			decls: decls
		};
		var transformed = GoASTTransformer.transform(file, compilationContext);
		final usage = GoSymbolUsage.collect(transformed.decls);
		noteTransformedRuntimeFeatures(usage);
		var filtered = filterImportsByUsage(transformed, usage);
		final source = GoASTPrinter.printFile(filtered);
		return buildConstraint == null || buildConstraint.isAlways() ? source : '//go:build ${buildConstraint.render()}\n\n' + source;
	}

	function collectModuleBuildConstraints(classes:Array<ClassType>, enums:Array<EnumType>):Map<String, GoBuildConstraint> {
		final result = new Map<String, GoBuildConstraint>();
		final rendered = new Map<String, String>();
		var modules = new Map<String, Bool>();
		for (classType in classes)
			modules.set(classType.module, true);
		for (enumType in enums)
			modules.set(enumType.module, true);
		for (moduleName in modules.keys())
			collectRecoveryModuleConstraint(moduleName, result, rendered);
		return result;
	}

	/** Resolve the complete module contract before admitting an immutable owner witness. */
	function collectRecoveryModuleConstraint(moduleName:String, result:Map<String, GoBuildConstraint>, rendered:Map<String, String>):Void {
		for (entries in moduleBuildConstraintEntries(moduleName))
			collectModuleBuildConstraint(moduleName, entries, result, rendered);
	}

	/**
		What: Lists the `@:goBuildConstraint` entries of each class and enum in a
		module, in module order.
		Why: Build constraints are collected again for every recovery pass and every
		native type, and each pass would otherwise decode every type of the module.
		How: Remember the filtered entries per module path for this compilation;
		validation still runs on every use, so errors are reported unchanged.
	**/
	function moduleBuildConstraintEntries(moduleName:String):Array<Array<MetadataEntry>> {
		final cached = buildConstraintEntriesByModule.get(moduleName);
		if (cached != null)
			return cached;
		final perType = new Array<Array<MetadataEntry>>();
		for (type in Context.getModule(moduleName))
			switch (type) {
				case TInst(ref, _):
					perType.push(buildConstraintEntries(ref.get().meta));
				case TEnum(ref, _):
					perType.push(buildConstraintEntries(ref.get().meta));
				case _:
			}
		buildConstraintEntriesByModule.set(moduleName, perType);
		return perType;
	}

	function buildConstraintEntries(meta:MetaAccess):Array<MetadataEntry> {
		return [
			for (entry in meta.get())
				if (GoMetadataName.GoBuildConstraintMetadata.matches(entry.name)) entry
		];
	}

	function recoveryModuleSelection(moduleName:String):GoBuildConstraint {
		var conditions = new Map<String, GoBuildConstraint>();
		collectRecoveryModuleConstraint(moduleName, conditions, []);
		var condition = conditions.get(moduleName);
		return condition == null ? GoBuildConstraint.always() : condition;
	}

	function noteRecoveryModuleOwners(modules:Map<String, Array<GoDecl>>, conditions:Map<String, GoBuildConstraint>):Void {
		for (moduleName => declarations in modules) {
			var condition = conditions.get(moduleName);
			noteRecoveryTypeOwners(declarations, moduleName, condition == null ? GoBuildConstraint.always() : condition);
		}
	}

	/** Only emitted type declarations witness generated storage availability. */
	function noteRecoveryTypeOwners(declarations:Array<GoDecl>, owner:String, selection:GoBuildConstraint):Void {
		for (declaration in declarations)
			switch (declaration) {
				case GoStructDecl(name, _), GoInterfaceDecl(name, _):
					recoveryAvailability.noteGeneratedType(name, owner, selection);
				case _:
			}
	}

	function collectModuleBuildConstraint(moduleName:String, entries:Array<MetadataEntry>, result:Map<String, GoBuildConstraint>,
			rendered:Map<String, String>):Void {
		if (entries.length == 0)
			return;
		if (entries.length != 1)
			Context.fatalError("@:goBuildConstraint must appear at most once on a type", entries[1].pos);
		final entry = entries[0];
		if (entry.params == null || entry.params.length != 1)
			Context.fatalError("@:goBuildConstraint requires exactly one compile-time string parameter", entry.pos);
		final value = readConstStringExpr(entry.params[0]);
		if (value == null)
			Context.fatalError("@:goBuildConstraint requires exactly one compile-time string parameter", entry.pos);
		final constraint = try {
			GoBuildConstraint.parse(value);
		} catch (_:haxe.Exception) {
			Context.fatalError("@:goBuildConstraint value is not a valid Go build constraint", entry.pos);
			return;
		};
		final canonical = constraint.key();
		if (moduleName == mainIdentity.moduleName)
			Context.fatalError("@:goBuildConstraint cannot constrain the selected main module", entry.pos);
		if (rendered.exists(moduleName) && rendered.get(moduleName) != canonical)
			Context.fatalError("all types in one Haxe module must use the same @:goBuildConstraint value", entry.pos);
		result.set(moduleName, constraint);
		rendered.set(moduleName, canonical);
	}

	/**
		Records types whose declarations do not exist in every Go file set.

		Shared metadata helpers must omit these types: naming a constrained carrier
		from an unconstrained file makes the complementary Go build ill-typed before
		any runtime lookup can fail closed.
	**/
	function refreshBuildConstrainedTypes(moduleConstraints:Map<String, GoBuildConstraint>):Void {
		clearBoolMap(buildConstrainedClassNames);
		clearBoolMap(buildConstrainedEnumNames);
		for (classType in projectClasses)
			if (moduleConstraints.exists(classType.module) && !moduleConstraints.get(classType.module).isAlways())
				buildConstrainedClassNames.set(fullClassName(classType), true);
		for (enumType in projectEnums)
			if (moduleConstraints.exists(enumType.module) && !moduleConstraints.get(enumType.module).isAlways())
				buildConstrainedEnumNames.set(fullEnumName(enumType), true);
	}

	function noteTransformedRuntimeFeatures(usage:GoSymbolUsage):Void {
		for (symbol in [
			"hxrt.NativeErrorValue",
			"hxrt.RawError",
			"hxrt.ImportNativeError",
			"hxrt.ExportNativeError",
			"hxrt.ExportLegacyError",
			"hxrt.ExportErrors"
		])
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_NATIVE_ERROR, "lowered_go_ast:" + symbol);
				break;
			}
		for (symbol in [
			"hxrt.Anonymous",
			"hxrt.AnonymousField",
			"hxrt.AnonymousFromMap",
			"hxrt.AnonymousFromValue",
			"hxrt.NewAnonymousView",
			"hxrt.AnonymousLookup",
			"hxrt.AnonymousGet",
			"hxrt.AnonymousSet"
		]) {
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_ANONYMOUS, "lowered_go_ast:" + symbol);
				break;
			}
		}

		for (symbol in [
			"hxrt.Function",
			"hxrt.NewFunction",
			"hxrt.NamedFunction",
			"hxrt.BoundFunction",
			"hxrt.FunctionCall",
			"hxrt.FunctionNative",
			"hxrt.AdaptFunction",
			"hxrt.ProjectFunction",
			"hxrt.FunctionOrigin",
			"hxrt.FunctionReceiver",
			"hxrt.DefaultDynamicFunction",
			"hxrt.ReadDynamicFunction",
			"hxrt.ReadStoredField"
		]) {
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_FUNCTION, "lowered_go_ast:" + symbol);
				break;
			}
		}
		for (symbol in ["hxrt.ReflectIsFunction", "hxrt.ReflectCallMethod"])
			if (usage.uses(symbol))
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_REFLECTION, "lowered_go_ast:" + symbol);
		if (usage.uses("hxrt.ArraySort")) {
			requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_ARRAY_SORT, "lowered_go_ast:hxrt.ArraySort");
		}
		if (usage.uses("hxrt.StringCompareStringPtr")) {
			requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_STRING_COMPARE, "lowered_go_ast:hxrt.StringCompareStringPtr");
		}
		// The `runtime/hxrt/string_optional.go` helpers that `lowerStringInstanceCall` calls.
		for (symbol in [
			"hxrt.StringSubstrOptionalStringPtr",
			"hxrt.StringSubstringOptionalStringPtr",
			"hxrt.StringIndexOfOptionalStringPtr",
			"hxrt.StringLastIndexOfOptionalStringPtr",
			"hxrt.StringSubstrOptional",
			"hxrt.StringSubstringOptional",
			"hxrt.StringIndexOfOptional",
			"hxrt.StringLastIndexOfOptional"
		]) {
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_STRING_OPTIONAL, "lowered_go_ast:" + symbol);
				break;
			}
		}
		for (symbol in NULLABLE_ORDERED_COMPARISON_HELPERS) {
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_NULLABLE_COMPARE, "lowered_go_ast:" + symbol);
				break;
			}
		}
		for (symbol in DYNAMIC_OPERATOR_HELPERS) {
			if (usage.uses(symbol)) {
				requireGeneratedRuntimeFeature(GoHxrtFeatureAnalyzer.FEATURE_DYNAMIC_OPS, "lowered_go_ast:" + symbol);
				break;
			}
		}
	}

	function filterImportsByUsage(file:GoFile, usage:GoSymbolUsage):GoFile {
		var dedup = new Map<String, Bool>();
		var filtered = new Array<GoImportPath>();
		for (path in file.imports) {
			if (path == null) {
				continue;
			}
			var trimmed = path.value();
			if (dedup.exists(trimmed)) {
				continue;
			}
			var alias = importAliasForPath(trimmed);
			if (alias == "" || usage.uses(alias)) {
				dedup.set(trimmed, true);
				filtered.push(trimmed);
			}
		}
		filtered.sort(function(a, b) return Reflect.compare(a, b));
		return {
			packageName: file.packageName,
			imports: filtered,
			decls: file.decls
		};
	}

	function importAliasForPath(path:String):String {
		var alias = externImportPackages.exists(path) ? externImportPackages.get(path) : null;
		if (alias == null || alias == "") {
			var segments = [for (segment in path.split("/")) StringTools.trim(segment)];
			var index = segments.length - 1;
			while (index >= 0 && segments[index] == "") {
				index--;
			}
			alias = index >= 0 ? segments[index] : "";
		}
		return alias == null || alias == "" ? "" : normalizeIdent(alias);
	}

	/**
		Finds retained shared-Array references in the typed Go AST.

		Why / What / How
		- Surface contracts describe possible runtime consequences, but specialized
		  source shapes such as `Rest<T>` can avoid materializing `hxrt.Array`.
		- Inspect the final declaration algebra before printing and recognize only
		  the closed `hxrt.Array`, `hxrt.NewArray`, and `hxrt.ArrayFromValues`
		  symbols.
		- Controlled `GoRaw` islands are checked by the same qualified-symbol
		  matcher used by structural nodes; arbitrary generated text is never read.
	**/
	function moduleDeclsUseSharedArraySurface(moduleDecls:Map<String, Array<GoDecl>>):Bool {
		for (decls in moduleDecls) {
			if (declsUseSharedArraySurface(decls)) {
				return true;
			}
		}
		return false;
	}

	function declsUseSharedArraySurface(decls:Array<GoDecl>):Bool {
		final usage = GoSymbolUsage.collect(decls);
		return usage.uses("hxrt.Array") || usage.uses("hxrt.NewArray") || usage.uses("hxrt.ArrayFromValues");
	}

	function collectProjectClasses(types:Array<ModuleType>):Array<ClassType> {
		var collected = new Array<ClassType>();
		for (moduleType in types) {
			switch (moduleType) {
				case TClassDecl(classRef):
					collected.push(classRef.get());
				case _:
			}
		}
		return normalizeProjectClasses(collected);
	}

	function collectAllClasses(types:Array<ModuleType>):Array<ClassType> {
		var collected = new Array<ClassType>();
		for (moduleType in types) {
			switch (moduleType) {
				case TClassDecl(classRef):
					collected.push(classRef.get());
				case _:
			}
		}
		return collected;
	}

	function normalizeProjectClasses(classes:Array<ClassType>):Array<ClassType> {
		var dedup = new Map<String, ClassType>();
		for (classType in classes) {
			if (!isProjectClass(classType)) {
				continue;
			}
			var className = fullClassName(classType);
			if (!dedup.exists(className)) {
				dedup.set(className, classType);
			}
		}

		var normalized = [for (classType in dedup) classType];
		normalized.sort(function(a, b) return Reflect.compare(fullClassName(a), fullClassName(b)));
		ensureSelectedMainClass(normalized);
		return normalized;
	}

	/**
		Why
		Manual DCE may pass only selected project types into this compiler, so a stale
		or missing selected-main identity must fail before codegen can silently emit a
		library-shaped Go package.

		What
		Confirms that the Haxe-selected entry class is present in the normalized
		project class set.

		How
		Matches both class and module identities; no other static `main` method can
		satisfy this contract.
	**/
	function ensureSelectedMainClass(classes:Array<ClassType>):Void {
		for (classType in classes) {
			if (isSelectedMainClass(classType)) {
				return;
			}
		}
		Context.fatalError('Haxe-selected main class "' + mainIdentity.className + '" was not found among project modules', Context.currentPos());
	}

	function isSelectedMainClass(classType:ClassType):Bool {
		return classType.module == mainIdentity.moduleName && fullClassName(classType) == mainIdentity.className;
	}

	function collectProjectEnums(types:Array<ModuleType>):Array<EnumType> {
		var collected = new Array<EnumType>();
		for (moduleType in types) {
			switch (moduleType) {
				case TEnumDecl(enumRef):
					collected.push(enumRef.get());
				case _:
			}
		}
		return normalizeProjectEnums(collected);
	}

	function collectAllEnums(types:Array<ModuleType>):Array<EnumType> {
		var collected = new Array<EnumType>();
		for (moduleType in types) {
			switch (moduleType) {
				case TEnumDecl(enumRef):
					collected.push(enumRef.get());
				case _:
			}
		}
		return collected;
	}

	function normalizeProjectEnums(enums:Array<EnumType>):Array<EnumType> {
		var dedup = new Map<String, EnumType>();
		for (enumType in enums) {
			if (!isProjectEnum(enumType)) {
				continue;
			}
			var enumName = fullEnumName(enumType);
			if (!dedup.exists(enumName)) {
				dedup.set(enumName, enumType);
			}
		}
		var normalized = [for (enumType in dedup) enumType];
		normalized.sort(function(a, b) return Reflect.compare(fullEnumName(a), fullEnumName(b)));
		return normalized;
	}

	function isProjectClass(classType:ClassType):Bool {
		if (isRequiredStdlibClass(classType) || requiredSourceOwnedClassNames.exists(fullClassName(classType))) {
			return true;
		}

		if (classType.isExtern) {
			return false;
		}

		var moduleName = classType.module;
		if (StringTools.startsWith(moduleName, "haxe.")
			|| StringTools.startsWith(moduleName, "sys.")
			|| StringTools.startsWith(moduleName, "StdTypes")
			|| StringTools.startsWith(moduleName, "reflaxe.go")) {
			return false;
		}

		var file = Std.string(PositionTools.toLocation(classType.pos).file);
		if (file == null) {
			return false;
		}
		if (StringTools.contains(file, "/std/") || StringTools.contains(file, "/vendor/")) {
			return false;
		}

		return true;
	}

	function isProjectEnum(enumType:EnumType):Bool {
		if (isRequiredStdlibEnum(enumType) || isRequiredPortableFacadeEnum(enumType)) {
			return true;
		}

		if (enumType.isExtern) {
			return false;
		}

		var moduleName = enumType.module;
		if (StringTools.startsWith(moduleName, "haxe.")
			|| StringTools.startsWith(moduleName, "sys.")
			|| StringTools.startsWith(moduleName, "StdTypes")
			|| StringTools.startsWith(moduleName, "reflaxe.go")) {
			return false;
		}

		var file = Std.string(PositionTools.toLocation(enumType.pos).file);
		if (file == null) {
			return false;
		}
		if (StringTools.contains(file, "/std/") || StringTools.contains(file, "/vendor/")) {
			return false;
		}

		return true;
	}

	function isRequiredStdlibClass(classType:ClassType):Bool {
		var pack = classType.pack.join(".");
		return (pack == "haxe" && classType.name == "Int64Helper")
			|| (pack == "haxe" && classType.name == "Json")
			|| (pack == "haxe" && classType.name == "IMap")
			|| (pack == "haxe._EnumFlags" && classType.name == "EnumFlags_Impl_")
			|| (pack == "haxe.format" && (classType.name == "JsonParser" || classType.name == "JsonPrinter"))
			|| (pack == "haxe._Int64" && (classType.name == "Int64_Impl_" || classType.name == "___Int64"))
			|| (pack == "haxe._Int32" && classType.name == "Int32_Impl_")
			|| (pack == "haxe.ds" && classType.name == "HashMap")
			|| (pack == "haxe.ds._HashMap" && classType.name == "HashMapData")
			|| (pack == "haxe.iterators" && classType.name == "HashMapKeyValueIterator")
			|| (pack == "" && classType.name == "Lambda")
			|| (pack == "go" && (classType.name == "Go" || classType.name == "Chan" || classType.name == "Select"));
	}

	function isRequiredStdlibEnum(enumType:EnumType):Bool {
		return false;
	}

	/**
		Recognizes exact externally supplied portable facade declarations.

		Why / What / How
		- `reflaxe.std` is a future standalone dependency, not compiler-owned source.
		- Installed or vendored dependency paths must not make an actually referenced
		  Option/Result declaration disappear from generated Go.
		- Match only the two admitted enum identities; namespace membership alone is
		  never retention or specialization authority.
	**/
	function isRequiredPortableFacadeEnum(enumType:EnumType):Bool {
		var path = enumType.pack.concat([enumType.name]).join(".");
		return path == "reflaxe.std.Option" || path == "reflaxe.std.Result";
	}

	/**
		Recognizes an expression whose enum declaration is one of the admitted
		portable facades.

		Why / What / How
		- Portable `Option` must preserve `Some(null)` as distinct from `None`.
		- Haxe references remain nullable even without an explicit `Null<T>`
		  wrapper, so every facade payload needs the nil-safe extraction path
		  instead of a direct Go type assertion that panics on stored nil.
		- Keep this compatibility behavior scoped to the two exact admitted enum
		  identities so this contract does not silently rewrite unrelated enum
		  output before the general nullable-enum policy is designed and tested.
	**/
	function isAdmittedPortableFacadeEnumType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TEnum(enumRef, _):
				isRequiredPortableFacadeEnum(enumRef.get());
			case _:
				false;
		};
	}

	function fullClassName(classType:ClassType):String {
		return classType.pack.length == 0 ? classType.name : classType.pack.join(".") + "." + classType.name;
	}

	function fullEnumName(enumType:EnumType):String {
		return enumType.pack.length == 0 ? enumType.name : enumType.pack.join(".") + "." + enumType.name;
	}

	function goRawQuotedString(value:String):String {
		var escaped = StringTools.replace(value, "\\", "\\\\");
		escaped = StringTools.replace(escaped, "\"", "\\\"");
		escaped = StringTools.replace(escaped, "\n", "\\n");
		escaped = StringTools.replace(escaped, "\r", "\\r");
		escaped = StringTools.replace(escaped, "\t", "\\t");
		return "\"" + escaped + "\"";
	}

	function goStringArrayCarrierLiteral(values:Array<String>):String {
		if (values.length == 0) {
			return "hxrt.NewArray()";
		}
		var entries = [for (value in values) "hxrt.StringFromLiteral(" + goRawQuotedString(value) + ")"];
		return "hxrt.NewArray(" + entries.join(", ") + ")";
	}

	/**
		What: materialize the backend-owned `haxe.Resource.content` table.

		Why: `haxe.Resource` methods can come from source-owned std inclusion, but the
		actual resource payloads are exposed to targets through compiler resources
		(`Context.getResources()` / `__resources__()`), not reusable Haxe source. If we
		do nothing, generated Go has the helper methods but an empty content table.

		How: sort resource names for deterministic output and place the existing
		`{name,data,str}` records in the shared Array carrier, storing every payload in
		the `data` field as base64 so both text and binary resources flow through the
		stdlib `getString` / `getBytes` decode paths unchanged.
	**/
	function haxeResourceContentLiteral():GoExpr {
		var resources = Context.getResources();
		var names = [for (name in resources.keys()) name];
		names.sort(function(a, b) return Reflect.compare(a, b));
		if (names.length == 0) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.NewArray"), []);
		}

		var entries = new Array<String>();
		for (name in names) {
			var bytes = resources.get(name);
			var encoded = bytes == null ? "" : haxe.crypto.Base64.encode(bytes);
			entries.push('map[string]any{"name": hxrt.StringFromLiteral(' + goRawQuotedString(name) + '), "data": hxrt.StringFromLiteral('
				+ goRawQuotedString(encoded) + '), "str": nil}');
		}
		return GoExpr.GoRaw("hxrt.NewArray(" + entries.join(", ") + ")");
	}

	function classHasInstanceLayout(classType:ClassType):Bool {
		if (requiredEmbeddedSuperclassClassNames.exists(fullClassName(classType))) {
			return true;
		}
		var instanceDataCount = 0;
		var instanceMethodCount = 0;
		for (field in classType.fields.get()) {
			switch (field.kind) {
				case FVar(_, _):
					instanceDataCount++;
				case FMethod(MethDynamic):
					instanceDataCount++;
				case FMethod(_):
					if (field.name != "new" && unwrapFunction(field.expr()) != null) {
						instanceMethodCount++;
					}
			}
		}
		var hasCtor = false;
		if (classType.constructor != null) {
			hasCtor = unwrapFunction(classType.constructor.get().expr()) != null;
		}
		return projectSuperClass(classType) != null || instanceDataCount > 0 || instanceMethodCount > 0 || hasCtor;
	}

	/**
		What: Remember the exact Haxe lookup keys and Go selectors emitted for one
		generated concrete class.

		Why: Go reflection cannot discover lowercase methods, while normal method
		lowering may normalize a Haxe name such as `type` to a different Go selector.
		Recomputing that choice later would let dynamic lookup drift from direct calls.

		How: Record only own ordinary methods that already have emitted bodies. The
		final metadata pass runs after all class queues drain, sorts these records, and
		links a direct generated superclass only when that superclass was also emitted.
	**/
	function recordGeneratedMethodMetadata(classType:ClassType, goTypeName:String, superClass:Null<ClassType>, methods:Array<EmittedInstanceMethod>):Void {
		var ownMethods = [
			for (method in methods)
				{
					lookupKey: method.name,
					selector: method.selector,
					// Each value is its own function literal in a compiler-owned resolver.
					boundValue: () -> lowerWithLocalTemps(() -> lowerBoundFunctionValue(GoExpr.GoIdent("value"), classType, method.fieldType, method.name,
						method.selector, method.func))
				}
		];
		ownMethods.sort(function(a, b) {
			var byKey = Reflect.compare(a.lookupKey, b.lookupKey);
			return byKey == 0 ? Reflect.compare(a.selector, b.selector) : byKey;
		});
		var className = fullClassName(classType);
		generatedMethodMetadataByClassName.set(className, {
			className: className,
			goTypeName: goTypeName,
			parentClassName: superClass == null ? null : fullClassName(superClass),
			ownMethods: ownMethods
		});
	}

	/**
		What: Record exact generated field selectors and their emitted Go types.

		Why: Lowercase Haxe fields cannot cross the separate hxrt package through Go
		reflection, and a Dynamic setter still needs a checked assignment to the exact
		generated storage type.

		How: Capture only own stored variables and dynamic-method slots in the typer's
		source declaration order. The final metadata pass retains that order for
		enumeration, sorts only the semantically unordered lookup switches, and uses the
		same canonical-receiver and superclass topology as generated method lookup.
	**/
	function recordGeneratedFieldMetadata(classType:ClassType, goTypeName:String, superClass:Null<ClassType>):Void {
		var ownFields = new Array<{
			final lookupKey:String;
			final selector:String;
			final typeName:GoType;
			final nullable:Bool;
		}>();
		for (field in classType.fields.get()) {
			switch (field.kind) {
				case FVar(readAccess, writeAccess) if (hasReflectableGeneratedFieldStorage(readAccess, writeAccess)):
					// A `Null<Int|Float|Bool>` field is stored as `any` (`valueStorageGoType`).
					// Record its value type so a write is still checked, and mark it nullable
					// so a null write stores nil instead of the zero value.
					ownFields.push({
						lookupKey: field.name,
						selector: normalizeIdent(field.name),
						typeName: scalarGoType(field.type),
						nullable: isNullablePrimitiveType(field.type)
					});
				case FMethod(MethDynamic):
					ownFields.push({
						lookupKey: field.name,
						selector: normalizeIdent(field.name),
						typeName: scalarGoType(field.type),
						nullable: false
					});
				case _:
			}
		}
		var className = fullClassName(classType);
		generatedFieldMetadataByClassName.set(className, {
			className: className,
			goTypeName: goTypeName,
			parentClassName: superClass == null ? null : fullClassName(superClass),
			ownFields: ownFields
		});
	}

	/**
		What: Distinguish stored Haxe variables from accessor-only properties.

		Why: Go class lowering carries a zero-value slot for every typed `FVar`, but
		Haxe reflection does not expose a `get`/`set`-only property as a field. Treating
		that target representation slot as source-visible would make `field`,
		`hasField`, and `fields` disagree with the interpreter.

		How: Admit the field when either access path is a real storage access. Mixed
		`default`/accessor properties retain their backing slot; pure accessor pairs do
		not enter generated reflection metadata.
	**/
	function hasReflectableGeneratedFieldStorage(readAccess:VarAccess, writeAccess:VarAccess):Bool {
		function isStorageAccess(access:VarAccess):Bool {
			return switch (access) {
				case AccNormal | AccInline | AccRequire(_, _): true;
				case _: false;
			};
		}
		return isStorageAccess(readAccess) || isStorageAccess(writeAccess);
	}

	function generatedMethodResolverSymbol(goTypeName:String):String {
		return "hxrt__generated_method_field__" + goTypeName;
	}

	/**
		What: Select only generated classes that can participate in a successful
		method lookup or carry a descendant that can.

		Why: A reachable Reflect call does not imply that the final program contains
		an emitted instance method. Empty resolvers add code without adding a lookup
		capability, but an otherwise empty ancestor must remain when a descendant can
		be observed through that physical upcast carrier.

		How: First mark classes with own emitted methods and descendants that inherit
		from an already-marked class. Then add every generated ancestor of an own-method
		class. This excludes unrelated empty siblings while retaining both inherited
		resolvers and canonical-receiver recovery paths.
	**/
	function relevantGeneratedMethodClassNames(seeds:Array<GeneratedMethodMetadataSeed>):Map<String, Bool> {
		var effective = new Map<String, Bool>();
		for (seed in seeds) {
			if (seed.ownMethods.length > 0) {
				effective.set(seed.className, true);
			}
		}
		var changed = true;
		while (changed) {
			changed = false;
			for (seed in seeds) {
				if (effective.exists(seed.className) || seed.parentClassName == null || !effective.exists(seed.parentClassName)) {
					continue;
				}
				effective.set(seed.className, true);
				changed = true;
			}
		}

		var relevant = new Map<String, Bool>();
		for (className in effective.keys()) {
			relevant.set(className, true);
		}
		for (seed in seeds) {
			if (seed.ownMethods.length == 0) {
				continue;
			}
			var current:Null<GeneratedMethodMetadataSeed> = seed;
			var visited = new Map<String, Bool>();
			while (current != null && !visited.exists(current.className)) {
				visited.set(current.className, true);
				relevant.set(current.className, true);
				current = current.parentClassName == null ? null : generatedMethodMetadataByClassName.get(current.parentClassName);
			}
		}
		return relevant;
	}

	/** Build the post-reachability metadata input consumed by the typed emitter. */
	function generatedMethodClassMetadata():Array<GeneratedMethodClassMetadata> {
		var seeds = [
			for (seed in generatedMethodMetadataByClassName)
				if (!buildConstrainedClassNames.exists(seed.className)) seed
		];
		seeds.sort(function(a, b) return Reflect.compare(a.goTypeName, b.goTypeName));
		var relevantClassNames = relevantGeneratedMethodClassNames(seeds);
		var entries = new Array<GeneratedMethodClassMetadata>();
		for (seed in seeds) {
			if (!relevantClassNames.exists(seed.className)) {
				continue;
			}
			var parentSeed:Null<GeneratedMethodMetadataSeed> = seed.parentClassName == null ? null : generatedMethodMetadataByClassName.get(seed.parentClassName);
			if (parentSeed != null && !relevantClassNames.exists(parentSeed.className)) {
				parentSeed = null;
			}
			entries.push({
				goTypeName: seed.goTypeName,
				resolverSymbol: generatedMethodResolverSymbol(seed.goTypeName),
				parentGoTypeName: parentSeed == null ? null : parentSeed.goTypeName,
				parentResolverSymbol: parentSeed == null ? null : generatedMethodResolverSymbol(parentSeed.goTypeName),
				ownMethods: seed.ownMethods.copy()
			});
		}
		return entries;
	}

	/**
		What: Select the generated-class topology needed by field get/has/set adapters.

		Why: Emitting three per-class resolvers for a class with no own or inherited
		stored fields adds footprint without providing a successful lookup path, while
		descendants and ancestors on an effective inheritance path must remain linked.

		How: Mark classes with own fields, propagate the mark to descendants, then add
		every generated ancestor required for one-step superclass fallback.
	**/
	function relevantGeneratedFieldClassNames(seeds:Array<GeneratedFieldMetadataSeed>):Map<String, Bool> {
		var effective = new Map<String, Bool>();
		for (seed in seeds) {
			if (seed.ownFields.length > 0) {
				effective.set(seed.className, true);
			}
		}
		var changed = true;
		while (changed) {
			changed = false;
			for (seed in seeds) {
				if (effective.exists(seed.className) || seed.parentClassName == null || !effective.exists(seed.parentClassName)) {
					continue;
				}
				effective.set(seed.className, true);
				changed = true;
			}
		}

		var relevant = new Map<String, Bool>();
		for (className in effective.keys()) {
			relevant.set(className, true);
		}
		for (seed in seeds) {
			if (seed.ownFields.length == 0) {
				continue;
			}
			var current:Null<GeneratedFieldMetadataSeed> = seed;
			var visited = new Map<String, Bool>();
			while (current != null && !visited.exists(current.className)) {
				visited.set(current.className, true);
				relevant.set(current.className, true);
				current = current.parentClassName == null ? null : generatedFieldMetadataByClassName.get(current.parentClassName);
			}
		}
		return relevant;
	}

	/**
		What: Build the complete source-visible stored-field set for one generated class.

		Why: `Reflect.fields` observes the canonical runtime class even through a Haxe
		superclass upcast, while cross-package Go reflection cannot enumerate lowercase
		generated members and would expose embedded Go carrier fields instead.

		How: Walk the generated superclass chain root-first and append each declaration
		once in source order. This matches Haxe's serialized field order while remaining
		deterministic; accessor-only properties were removed when each seed was recorded.
	**/
	function allGeneratedFieldNames(seed:GeneratedFieldMetadataSeed):Array<String> {
		var chain = new Array<GeneratedFieldMetadataSeed>();
		var current:Null<GeneratedFieldMetadataSeed> = seed;
		var visited = new Map<String, Bool>();
		while (current != null && !visited.exists(current.className)) {
			visited.set(current.className, true);
			chain.unshift(current);
			current = current.parentClassName == null ? null : generatedFieldMetadataByClassName.get(current.parentClassName);
		}
		var seenNames = new Map<String, Bool>();
		var names = new Array<String>();
		for (entry in chain) {
			for (field in entry.ownFields) {
				if (!seenNames.exists(field.lookupKey)) {
					seenNames.set(field.lookupKey, true);
					names.push(field.lookupKey);
				}
			}
		}
		return names;
	}

	/**
		What: Finalize exact generated-class field metadata for typed adapters.

		Why: Lookup helpers need only classes with effective stored fields, but
		enumeration must classify every generated carrier—including an empty class—to
		avoid falling through to native Go struct reflection.

		How: Retain every generated seed, mark only the lookup-relevant topology for
		per-class get/has/set resolvers, and attach the complete inherited field-name
		set used by the canonical enumeration switch.
	**/
	function generatedFieldClassMetadata():Array<GeneratedFieldClassMetadata> {
		var seeds = [
			for (seed in generatedFieldMetadataByClassName)
				if (!buildConstrainedClassNames.exists(seed.className)) seed
		];
		seeds.sort(function(a, b) return Reflect.compare(a.goTypeName, b.goTypeName));
		var relevantClassNames = relevantGeneratedFieldClassNames(seeds);
		var entries = new Array<GeneratedFieldClassMetadata>();
		for (seed in seeds) {
			var parentSeed:Null<GeneratedFieldMetadataSeed> = seed.parentClassName == null ? null : generatedFieldMetadataByClassName.get(seed.parentClassName);
			if (parentSeed != null && !relevantClassNames.exists(parentSeed.className)) {
				parentSeed = null;
			}
			var lookupFields = seed.ownFields.copy();
			lookupFields.sort(function(a, b) {
				var byKey = Reflect.compare(a.lookupKey, b.lookupKey);
				return byKey == 0 ? Reflect.compare(a.selector, b.selector) : byKey;
			});
			entries.push({
				goTypeName: seed.goTypeName,
				parentGoTypeName: parentSeed == null ? null : parentSeed.goTypeName,
				participatesInLookup: relevantClassNames.exists(seed.className),
				allFields: allGeneratedFieldNames(seed),
				ownFields: lookupFields
			});
		}
		return entries;
	}

	function lowerGeneratedMethodMetadataShimDecls():Array<GoDecl> {
		return generatedMethodMetadataPlan.length > 0 ? GoGeneratedMethodMetadataEmitter.emit(generatedMethodMetadataPlan) : [];
	}

	function collectClassStaticFieldNames(classType:ClassType):Array<String> {
		var names = new Array<String>();
		for (field in classType.statics.get()) {
			switch (field.kind) {
				case FVar(_, _):
					if (field.name != "__init__") {
						names.push(field.name);
					}
				case FMethod(_):
					names.push(field.name);
			}
		}
		names.sort(function(a, b) return Reflect.compare(a, b));
		return names;
	}

	function appendClassInstanceFieldNames(classType:ClassType, names:Map<String, Bool>, out:Array<String>):Void {
		if (classType.superClass != null) {
			appendClassInstanceFieldNames(classType.superClass.t.get(), names, out);
		}
		for (field in classType.fields.get()) {
			var include = switch (field.kind) {
				case FVar(_, _):
					true;
				case FMethod(_):
					field.name != "new";
			}
			if (include && !names.exists(field.name)) {
				names.set(field.name, true);
				out.push(field.name);
			}
		}
	}

	function collectClassInstanceFieldNames(classType:ClassType):Array<String> {
		var names = new Map<String, Bool>();
		var out = new Array<String>();
		appendClassInstanceFieldNames(classType, names, out);
		out.sort(function(a, b) return Reflect.compare(a, b));
		return out;
	}

	/**
		What: Record the generated superclass carriers that a constructor-free
		instance must allocate.

		Why: `Type.createEmptyInstance` intentionally skips user constructors, but
		embedded superclass pointers and every carrier's `__hx_this` still belong to
		the generated object representation. Leaving them nil loses inherited fields
		and virtual dispatch after unserialization.

		How: Follow the same generated-only superclass projection used by ordinary
		class lowering and record the direct-to-root Go carrier names. The Type
		metadata emitter turns this data into typed allocations and self assignments.
	**/
	function emptyInstanceCarrierGoTypeNames(classType:ClassType):Array<String> {
		var out = new Array<String>();
		var current = projectSuperClass(classType);
		while (current != null) {
			out.push(classTypeName(current));
			current = projectSuperClass(current);
		}
		return out;
	}

	function typeReflectionClassMetadata():Array<TypeReflectionClassMetadata> {
		var entries = new Array<TypeReflectionClassMetadata>();
		for (classType in projectClasses) {
			if (classType.isExtern || classType.isInterface || buildConstrainedClassNames.exists(fullClassName(classType))) {
				continue;
			}
			switch (classType.kind) {
				case KTypeParameter(_):
					continue;
				case _:
			}
			var constructible = classHasInstanceLayout(classType);
			var superName:Null<String> = null;
			if (classType.superClass != null) {
				superName = fullClassName(classType.superClass.t.get());
			}
			entries.push({
				goTypeName: classTypeName(classType),
				haxeTypeName: fullClassName(classType),
				constructorSymbol: constructible ? constructorSymbol(classType) : "",
				constructible: constructible,
				superHaxeTypeName: superName,
				emptyInstanceCarrierGoTypeNames: constructible ? emptyInstanceCarrierGoTypeNames(classType) : [],
				staticFieldNames: collectClassStaticFieldNames(classType),
				instanceFieldNames: constructible ? collectClassInstanceFieldNames(classType) : []
			});
		}
		entries.sort(function(a, b) return Reflect.compare(a.goTypeName, b.goTypeName));
		return entries;
	}

	function rttiClassMetadata():Array<RttiClassMetadata> {
		var entries = new Array<RttiClassMetadata>();
		for (classType in projectClasses) {
			if (classType.isExtern || classType.isInterface || buildConstrainedClassNames.exists(fullClassName(classType))) {
				continue;
			}
			switch (classType.kind) {
				case KTypeParameter(_):
					continue;
				case _:
			}
			var rttiSymbol:Null<String> = null;
			var metaSymbol:Null<String> = null;
			for (field in classType.statics.get()) {
				switch (field.kind) {
					case FVar(_, _):
						if (field.name == "__rtti") {
							rttiSymbol = staticSymbol(classType, field.name);
						} else if (field.name == "__meta__") {
							metaSymbol = staticSymbol(classType, field.name);
						}
					case _:
				}
			}
			if (rttiSymbol != null || metaSymbol != null) {
				entries.push({
					haxeTypeName: fullClassName(classType),
					rttiSymbol: rttiSymbol,
					metaSymbol: metaSymbol
				});
			}
		}
		entries.sort(function(a, b) return Reflect.compare(a.haxeTypeName, b.haxeTypeName));
		return entries;
	}

	function typeReflectionEnumMetadata():Array<TypeReflectionEnumMetadata> {
		var entries = new Array<TypeReflectionEnumMetadata>();
		for (enumType in projectEnums) {
			if (enumType.isExtern || buildConstrainedEnumNames.exists(fullEnumName(enumType))) {
				continue;
			}
			var constructors = new Array<TypeReflectionEnumConstructorMetadata>();
			for (constructor in enumType.constructs) {
				constructors.push({
					name: constructor.name,
					index: constructor.index,
					symbol: enumConstructorSymbol(enumType, constructor.name),
					arity: enumConstructorArgs(constructor.type).length
				});
			}
			constructors.sort(function(a, b) return a.index - b.index);
			entries.push({
				goTypeName: enumTypeName(enumType),
				haxeTypeName: fullEnumName(enumType),
				constructors: constructors
			});
		}
		entries.sort(function(a, b) return Reflect.compare(a.goTypeName, b.goTypeName));
		return entries;
	}

	/**
		What: Resolve the superclass whose layout participates in generated Go.

		Why: Go needs an explicit embedded-base selector for Haxe nominal upcasts.
		A user class can extend staged std even when manual DCE did not initially put
		that std class in the project queue, so selection order must not erase the
		inheritance link.

		How: Promote typed source-backed std superclasses through the planner, then
		apply the existing project, required-source, and compiler-owned embedding
		authorities.
	**/
	function projectSuperClass(classType:ClassType):Null<ClassType> {
		if (classType.superClass == null) {
			return null;
		}
		if (GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType))) {
			// A compiler-owned carrier controls its own concrete Go layout. Promoting a
			// typed Haxe superclass here would claim an embedding that the synthetic
			// declaration does not actually emit and would force invalid virtual calls.
			return null;
		}
		var superType = classType.superClass.t.get();
		var superName = fullClassName(superType);
		if (sourceOwnedStdlibPlanner.hasLoadedSourceOwnedStdlibClass(superName)
			|| sourceOwnedStdlibPlanner.requireSourceOwnedStdlibSuperclass(superType)) {
			requireSourceOwnedStdlibClass(superName);
			return superType;
		}
		if (isProjectClass(superType)) {
			// A reachable child owns a concrete dependency on its base carrier even when
			// manual DCE omitted that base from Reflaxe's initial module list. Queue the
			// typed superclass so embedding and constructor calls cannot outlive its Go
			// declaration. The queue deduplicates classes already selected normally.
			pendingRequiredClassesByName.set(superName, superType);
			requiredEmbeddedSuperclassClassNames.set(superName, true);
			return superType;
		}
		return (requiredSourceOwnedClassNames.exists(superName)
			|| GoStdlibOwnership.isEmbeddableCompilerOwnedSuper(superName)) ? superType : null;
	}

	function buildGlobalLeafReceiverTypes(classes:Array<ClassType>):Map<String, Bool> {
		var hasSubclass = new Map<String, Bool>();
		for (classType in classes) {
			if (classType.isExtern || classType.isInterface) {
				continue;
			}
			var superClass = projectSuperClass(classType);
			if (superClass != null) {
				hasSubclass.set(fullClassName(superClass), true);
			}
		}

		var out = new Map<String, Bool>();
		for (classType in classes) {
			if (classType.isExtern || classType.isInterface) {
				continue;
			}
			var className = fullClassName(classType);
			if (!hasSubclass.exists(className)) {
				out.set("*" + classTypeName(classType), true);
			}
		}
		return out;
	}

	function syncCompilationContextLeafReceivers():Void {
		clearBoolMap(compilationContext.leafReceiverTypes);
		for (typeName in globalLeafReceiverTypes.keys()) {
			compilationContext.leafReceiverTypes.set(typeName, true);
		}
	}

	function populateLeafReturningFunctions(moduleDecls:Map<String, Array<GoDecl>>, preludeDecls:Array<GoDecl>, supportDecls:Array<GoDecl>):Void {
		clearBoolMap(compilationContext.leafReturningFunctions);
		for (decl in preludeDecls) {
			noteLeafReturningFunctionDecl(decl);
		}
		for (decl in supportDecls) {
			noteLeafReturningFunctionDecl(decl);
		}
		for (moduleName in moduleDecls.keys()) {
			var decls = moduleDecls.get(moduleName);
			if (decls == null) {
				continue;
			}
			for (decl in decls) {
				noteLeafReturningFunctionDecl(decl);
			}
		}
	}

	function noteLeafReturningFunctionDecl(decl:GoDecl):Void {
		switch (decl) {
			case GoDecl.GoFuncDecl(name, receiver, _, results, _):
				if (receiver == null && results.length == 1 && globalLeafReceiverTypes.exists(results[0].render())) {
					compilationContext.leafReturningFunctions.set(name, true);
				}
			case _:
		}
	}

	function clearBoolMap(map:Map<String, Bool>):Void {
		var keys = [for (key in map.keys()) key];
		for (key in keys) {
			map.remove(key);
		}
	}

	function clearStringMap(map:Map<String, String>):Void {
		var keys = [for (key in map.keys()) key];
		for (key in keys) {
			map.remove(key);
		}
	}

	function clearClassMap(map:Map<String, ClassType>):Void {
		var keys = [for (key in map.keys()) key];
		for (key in keys) {
			map.remove(key);
		}
	}

	function clearGeneratedMethodMetadata():Void {
		var keys = [for (key in generatedMethodMetadataByClassName.keys()) key];
		for (key in keys) {
			generatedMethodMetadataByClassName.remove(key);
		}
	}

	function clearGeneratedFieldMetadata():Void {
		var keys = [for (key in generatedFieldMetadataByClassName.keys()) key];
		for (key in keys) {
			generatedFieldMetadataByClassName.remove(key);
		}
	}

	function clearEnumMap(map:Map<String, EnumType>):Void {
		var keys = [for (key in map.keys()) key];
		for (key in keys) {
			map.remove(key);
		}
	}

	function interfaceSymbol(classType:ClassType):String {
		return "I_" + classTypeName(classType);
	}

	function buildStaticFunctionInfoTable(classes:Array<ClassType>):Void {
		for (classType in classes) {
			var fields = classType.statics.get();
			for (field in fields) {
				var func = declaredFunctions.get(classType, field);
				if (func != null) {
					staticFunctionInfos.set(staticSymbol(classType, field.name), buildFunctionInfo(func));
				}
			}
		}
	}

	function lowerEnums(enums:Array<EnumType>):Array<GoDecl> {
		var decls = new Array<GoDecl>();
		for (enumType in enums) {
			decls = decls.concat(lowerModuleDecls(enumType.module, function() return lowerEnumDecls(enumType)));
		}
		return decls;
	}

	function lowerEnumDecls(enumType:EnumType):Array<GoDecl> {
		if (GoStdlibOwnership.isCompilerOwnedAuthority(fullEnumName(enumType))) {
			return [];
		}
		var decls = new Array<GoDecl>();
		var enumName = enumTypeName(enumType);
		decls.push(GoDecl.GoStructDecl(enumName, [{name: "tag", typeName: "int"}, {name: "params", typeName: "[]any"}]));

		var constructors = [for (field in enumType.constructs) field];
		constructors.sort(function(a, b) return a.index - b.index);
		if (constructors.length > 0) {
			decls.push(GoStdStringProtocolEmitter.enumValueDecl(enumName, [for (constructor in constructors) constructor.name]));
		}

		for (constructor in constructors) {
			var symbol = enumConstructorSymbol(enumType, constructor.name);
			var ctorArgs = enumConstructorArgs(constructor.type);
			var enumLiteral = GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoCompositeLiteral(GoType.named(enumName), [
				GoCompositeElement.GoCompositeField("tag", GoExpr.GoIntLiteral(constructor.index))
			]));
			if (ctorArgs.length == 0) {
				decls.push(GoDecl.GoGlobalVarDecl(symbol, "*" + enumName, enumLiteral));
			} else {
				var params = new Array<GoParam>();
				var payloadExprs = new Array<GoExpr>();
				for (index in 0...ctorArgs.length) {
					var arg = ctorArgs[index];
					var argName = normalizeIdent(arg.name == "" ? ("arg" + index) : arg.name);
					params.push({
						name: argName,
						typeName: nilCapablePrimitiveParamType(arg.t)
					});
					payloadExprs.push(GoExpr.GoIdent(argName));
				}

				decls.push(GoDecl.GoFuncDecl(symbol, null, params, ["*" + enumName], [
					GoStmt.GoVarDecl("enumValue", null, enumLiteral, true),
					GoStmt.GoAssign(GoExpr.GoSelector(GoExpr.GoIdent("enumValue"), "params"),
						GoExpr.GoCompositeLiteral(GoType.slice(GoType.builtin(GoBuiltinType.AnyType)),
							[for (payload in payloadExprs) GoCompositeElement.GoCompositeValue(payload)])),
					GoStmt.GoReturn(GoExpr.GoIdent("enumValue"))
				]));
			}
		}
		return decls;
	}

	function enumConstructorArgs(type:Type):Array<{name:String, opt:Bool, t:Type}> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TFun(args, _):
				args;
			case _:
				[];
		};
	}

	function lowerClasses(classes:Array<ClassType>):Array<GoDecl> {
		var decls = new Array<GoDecl>();
		for (classType in classes) {
			decls = decls.concat(lowerModuleDecls(classType.module, function() return lowerClassDecls(classType)));
		}
		return decls;
	}

	function drainPendingClassQueue(moduleDecls:Map<String, Array<GoDecl>>, classQueue:Array<ClassType>, queuedClassNames:Map<String, Bool>,
			projectClasses:Array<ClassType>):Void {
		for (requiredName in pendingRequiredClassesByName.keys()) {
			if (queuedClassNames.exists(requiredName)) {
				continue;
			}
			var requiredClass = pendingRequiredClassesByName.get(requiredName);
			if (requiredClass == null) {
				continue;
			}
			queuedClassNames.set(requiredName, true);
			classQueue.push(requiredClass);
			projectClasses.push(requiredClass);
		}
		clearClassMap(pendingRequiredClassesByName);
		while (classQueue.length > 0) {
			var classType = classQueue.shift();
			appendModuleDecls(moduleDecls, classType.module, lowerModuleDecls(classType.module, function() return lowerClassDecls(classType)));
			for (requiredName in pendingRequiredClassesByName.keys()) {
				if (queuedClassNames.exists(requiredName)) {
					continue;
				}
				var requiredClass = pendingRequiredClassesByName.get(requiredName);
				if (requiredClass == null) {
					continue;
				}
				queuedClassNames.set(requiredName, true);
				classQueue.push(requiredClass);
				projectClasses.push(requiredClass);
			}
			clearClassMap(pendingRequiredClassesByName);
		}
	}

	function drainPendingEnumQueue(moduleDecls:Map<String, Array<GoDecl>>, enumQueue:Array<EnumType>, queuedEnumNames:Map<String, Bool>,
			projectEnums:Array<EnumType>):Void {
		for (requiredName in pendingRequiredEnumsByName.keys()) {
			if (queuedEnumNames.exists(requiredName)) {
				continue;
			}
			var requiredEnum = pendingRequiredEnumsByName.get(requiredName);
			if (requiredEnum == null) {
				continue;
			}
			queuedEnumNames.set(requiredName, true);
			enumQueue.push(requiredEnum);
			projectEnums.push(requiredEnum);
		}
		clearEnumMap(pendingRequiredEnumsByName);
		while (enumQueue.length > 0) {
			var enumType = enumQueue.shift();
			appendModuleDecls(moduleDecls, enumType.module, lowerModuleDecls(enumType.module, function() return lowerEnumDecls(enumType)));
			for (requiredName in pendingRequiredEnumsByName.keys()) {
				if (queuedEnumNames.exists(requiredName)) {
					continue;
				}
				var requiredEnum = pendingRequiredEnumsByName.get(requiredName);
				if (requiredEnum == null) {
					continue;
				}
				queuedEnumNames.set(requiredName, true);
				enumQueue.push(requiredEnum);
				projectEnums.push(requiredEnum);
			}
			clearEnumMap(pendingRequiredEnumsByName);
		}
	}

	function lowerTypeValueDecls():Array<GoDecl> {
		return [
			GoDecl.GoStructDecl("hxrt__TypeClassValue", [{name: "name", typeName: "*string"}]),
			GoDecl.GoStructDecl("hxrt__TypeEnumValue", [{name: "name", typeName: "*string"}])
		];
	}

	/**
		What: Dispatch only compiler capabilities registered for the current program.

		Why: The remaining portable entries need finalized compiler metadata, while
		explicit `go.*` APIs need native specialization. Neither category is an
		unfinished compiler-owned standard-library implementation.

		How: Select each independently registered emitter by its exact capability
		key. The intrinsic registry checks this list bidirectionally, and the
		individual emitters remain visible to the compiler-debt ratchet.
	**/
	function lowerRegisteredCompilerCapabilityDecls():Array<GoDecl> {
		var decls = new Array<GoDecl>();
		if (requiredStdlibShimGroups.exists("type_metadata")) {
			decls = decls.concat(lowerTypeMetadataShimDecls());
		}
		if (requiredStdlibShimGroups.exists("reflect_metadata")) {
			decls = decls.concat(lowerReflectMetadataShimDecls());
		}
		if (requiredStdlibShimGroups.exists("go_concurrency")) {
			decls = decls.concat(lowerGoConcurrencyShimDecls());
		}
		if (requiredStdlibShimGroups.exists("go_collections")) {
			decls = decls.concat(lowerTypedGoCollectionShimDecls());
		}
		if (requiredStdlibShimGroups.exists("go_result")) {
			decls = decls.concat(lowerGoResultShimDecls());
		}
		return decls;
	}

	function lowerGoConcurrencyShimDecls():Array<GoDecl> {
		var spawnBody = shouldScopeDetachedGoroutineIdentity() ? [
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.ThreadSpawnDetached"), [GoExpr.GoIdent("fn")]))
		] : [GoStmt.GoGoStmt(GoExpr.GoCall(GoExpr.GoIdent("fn"), []))];
		var decls = [
			GoDecl.GoFuncDecl("go__concurrency_makeChan", null, [{name: "buffer", typeName: "int"}], ["any"], [
				GoStmt.GoIf(GoExpr.GoBinary(">", GoExpr.GoIdent("buffer"), GoExpr.GoIntLiteral(0)), [GoStmt.GoReturn(GoExpr.GoRaw("make(chan any, buffer)"))],
					null),
				GoStmt.GoReturn(GoExpr.GoRaw("make(chan any)"))
			]),
			GoDecl.GoFuncDecl("go__concurrency_send", null, [
				{
					name: "channel",
					typeName: "any"
				},
				{name: "value", typeName: "any"}
			], [], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("sendValue := reflect.ValueOf(value)"),
				GoStmt.GoRaw("if !sendValue.IsValid() {"),
				GoStmt.GoRaw("\tsendValue = reflect.Zero(chanValue.Type().Elem())"),
				GoStmt.GoRaw("} else if !sendValue.Type().AssignableTo(chanValue.Type().Elem()) {"),
				GoStmt.GoRaw("\tif sendValue.Type().ConvertibleTo(chanValue.Type().Elem()) {"),
				GoStmt.GoRaw("\t\tsendValue = sendValue.Convert(chanValue.Type().Elem())"),
				GoStmt.GoRaw("\t} else {"),
				GoStmt.GoRaw("\t\treturn"),
				GoStmt.GoRaw("\t}"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("chanValue.Send(sendValue)")
			]),
			GoDecl.GoFuncDecl("go__concurrency_trySend", null, [
				{
					name: "channel",
					typeName: "any"
				},
				{name: "value", typeName: "any"}
			], ["bool"], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn false"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("sendValue := reflect.ValueOf(value)"),
				GoStmt.GoRaw("if !sendValue.IsValid() {"),
				GoStmt.GoRaw("\tsendValue = reflect.Zero(chanValue.Type().Elem())"),
				GoStmt.GoRaw("} else if !sendValue.Type().AssignableTo(chanValue.Type().Elem()) {"),
				GoStmt.GoRaw("\tif sendValue.Type().ConvertibleTo(chanValue.Type().Elem()) {"),
				GoStmt.GoRaw("\t\tsendValue = sendValue.Convert(chanValue.Type().Elem())"),
				GoStmt.GoRaw("\t} else {"),
				GoStmt.GoRaw("\t\treturn false"),
				GoStmt.GoRaw("\t}"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("cases := []reflect.SelectCase{"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectSend, Chan: chanValue, Send: sendValue},"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectDefault},"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("chosen, _, _ := reflect.Select(cases)"),
				GoStmt.GoRaw("return chosen == 0")
			]),
			GoDecl.GoFuncDecl("go__concurrency_recv", null, [
				{
					name: "channel",
					typeName: "any"
				}
			], ["any"], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn nil"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("recvValue, _ := chanValue.Recv()"),
				GoStmt.GoRaw("if !recvValue.IsValid() {"),
				GoStmt.GoRaw("\treturn nil"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("return recvValue.Interface()")
			]),
			GoDecl.GoFuncDecl("go__concurrency_recvOr", null, [
				{
					name: "channel",
					typeName: "any"
				},
				{name: "defaultValue", typeName: "any"}
			], ["any"], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn defaultValue"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("cases := []reflect.SelectCase{"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectRecv, Chan: chanValue},"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectDefault},"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("chosen, recvValue, received := reflect.Select(cases)"),
				GoStmt.GoRaw("if chosen == 0 {"),
				GoStmt.GoRaw("\tif !received {"),
				GoStmt.GoRaw("\t\treturn defaultValue"),
				GoStmt.GoRaw("\t}"),
				GoStmt.GoRaw("\treturn recvValue.Interface()"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("return defaultValue")
			])
		];
		// `tryRecv` constructs `go.Result`, which `--dce full` removes from a program
		// that never calls `Chan.tryRecv`; see `requiresGoChanTryRecvShims`.
		if (requiresGoChanTryRecvShims) {
			decls.push(GoDecl.GoFuncDecl("go__concurrency_tryRecv", null, [
				{
					name: "channel",
					typeName: "any"
				}
			], ["*go___Result"], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral(\"empty\")))"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("cases := []reflect.SelectCase{"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectRecv, Chan: chanValue},"),
				GoStmt.GoRaw("\t{Dir: reflect.SelectDefault},"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("chosen, recvValue, received := reflect.Select(cases)"),
				GoStmt.GoRaw("if chosen == 0 {"),
				GoStmt.GoRaw("\tif !received {"),
				GoStmt.GoRaw("\t\treturn New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral(\"closed\")))"),
				GoStmt.GoRaw("\t}"),
				GoStmt.GoRaw("\treturn New_go___Result(recvValue.Interface(), nil)"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("return New_go___Result(nil, New_go___Error(hxrt.StringFromLiteral(\"empty\")))")
			]));
		}
		decls = decls.concat([
			GoDecl.GoFuncDecl("go__concurrency_close", null, [
				{
					name: "channel",
					typeName: "any"
				}
			], [], [
				GoStmt.GoRaw("chanValue := reflect.ValueOf(channel)"),
				GoStmt.GoRaw("if !chanValue.IsValid() || chanValue.Kind() != reflect.Chan {"),
				GoStmt.GoRaw("\treturn"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("chanValue.Close()")
			]),
			GoDecl.GoFuncDecl("go__concurrency_spawn", null, [
				{
					name: "fn",
					typeName: "func()"
				}
			], [], spawnBody)
		]);
		if (useTypedGoConcurrencySpecialization()) {
			decls = decls.concat(lowerTypedGoConcurrencyShimDecls());
		}
		return decls;
	}

	/**
		Why
		`go.Go.spawn` must remain a bare native goroutine unless the program can
		actually request portable thread identity. When `sys.thread` is present,
		callbacks can call `Thread.current()` or `Tls`, so the compiler-owned spawn
		boundary must release that lazily-created state on return or panic.

		What
		Detects whether the finalized project class graph contains a portable
		`sys.thread` surface.

		How
		Uses the same class-path condition as HXRT thread feature inference. The
		generated wrapper still does not join or recover the goroutine.
	**/
	function shouldScopeDetachedGoroutineIdentity():Bool {
		for (classType in projectClasses) {
			if (StringTools.startsWith(fullClassName(classType), "sys.thread.")) {
				return true;
			}
		}
		return false;
	}

	function lowerTypedGoConcurrencyShimDecls():Array<GoDecl> {
		var elementTypes = [for (elementType in requiredNativeChanElementTypes.keys()) elementType];
		if (elementTypes.length == 0) {
			return [];
		}

		elementTypes.sort(function(a, b) return Reflect.compare(a, b));

		var chanTypeName = GoNaming.typeSymbol(["go"], "Chan");
		var chanCtorName = GoNaming.constructorSymbol(["go"], "Chan");
		var chanPointerType = "*" + chanTypeName;
		var decls = new Array<GoDecl>();

		for (elementType in elementTypes) {
			var chanType = "chan " + elementType;
			var makeName = nativeChanShimName("go__concurrency_makeChan", elementType);
			var setBufferName = nativeChanShimName("go__concurrency_setBuffer", elementType);
			var newChanName = nativeChanShimName("go__concurrency_newChan", elementType);
			var sendName = nativeChanShimName("go__concurrency_send", elementType);
			var trySendName = nativeChanShimName("go__concurrency_trySend", elementType);
			var recvName = nativeChanShimName("go__concurrency_recv", elementType);
			var recvOrName = nativeChanShimName("go__concurrency_recvOr", elementType);
			var tryRecvName = nativeChanShimName("go__concurrency_tryRecv", elementType);
			var closeName = nativeChanShimName("go__concurrency_close", elementType);

			decls.push(GoDecl.GoFuncDecl(makeName, null, [{name: "buffer", typeName: "int"}], ["any"], [
				GoStmt.GoIf(GoExpr.GoBinary(">", GoExpr.GoIdent("buffer"), GoExpr.GoIntLiteral(0)),
					[GoStmt.GoReturn(GoExpr.GoRaw("make(" + chanType + ", buffer)"))], null),
				GoStmt.GoReturn(GoExpr.GoRaw("make(" + chanType + ")"))
			]));

			decls.push(GoDecl.GoFuncDecl(setBufferName, null, [{name: "channel", typeName: chanPointerType}, {name: "buffer", typeName: "int"}], [], [
				GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("channel"), GoExpr.GoNil), [GoStmt.GoReturn(null)], null),
				GoStmt.GoAssign(GoExpr.GoSelector(GoExpr.GoIdent("channel"), "__hx_native"),
					GoExpr.GoCall(GoExpr.GoIdent(makeName), [GoExpr.GoIdent("buffer")]))
			]));

			decls.push(GoDecl.GoFuncDecl(newChanName, null, [{name: "buffer", typeName: "int"}], [chanPointerType], [
				GoStmt.GoVarDecl("channel", null, GoExpr.GoCall(GoExpr.GoIdent(chanCtorName), []), true),
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent(setBufferName), [GoExpr.GoIdent("channel"), GoExpr.GoIdent("buffer")])),
				GoStmt.GoReturn(GoExpr.GoIdent("channel"))
			]));

			decls.push(GoDecl.GoFuncDecl(sendName, null, [{name: "channel", typeName: "any"}, {name: "value", typeName: elementType}], [], [
				GoStmt.GoSendStmt(GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType), GoExpr.GoIdent("value"))
			]));

			decls.push(GoDecl.GoFuncDecl(trySendName, null, [{name: "channel", typeName: "any"}, {name: "value", typeName: elementType}], ["bool"], [
				GoStmt.GoSelect([
					{
						clause: GoSelectClause.GoSelectSend(GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType), GoExpr.GoIdent("value")),
						body: [GoStmt.GoReturn(GoExpr.GoBoolLiteral(true))]
					},
					{
						clause: GoSelectClause.GoSelectDefault,
						body: [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))]
					}
				])
			]));

			decls.push(GoDecl.GoFuncDecl(recvName, null, [{name: "channel", typeName: "any"}], [elementType], [
				GoStmt.GoReturn(GoExpr.GoRecvExpr(GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType)))
			]));

			decls.push(GoDecl.GoFuncDecl(recvOrName, null, [
				{name: "channel", typeName: "any"},
				{name: "defaultValue", typeName: elementType}
			], [elementType], [
				GoStmt.GoSelect([
					{
						clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent("value"), GoExpr.GoIdent("received"),
							GoExpr.GoRecvExpr(GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType)), true),
						body: [
							GoStmt.GoIf(GoExpr.GoUnary("!", GoExpr.GoIdent("received")), [GoStmt.GoReturn(GoExpr.GoIdent("defaultValue"))], null),
							GoStmt.GoReturn(GoExpr.GoIdent("value"))
						]
					},
					{
						clause: GoSelectClause.GoSelectDefault,
						body: [GoStmt.GoReturn(GoExpr.GoIdent("defaultValue"))]
					}
				])
			]));

			if (requiresGoChanTryRecvShims) {
				decls.push(GoDecl.GoFuncDecl(tryRecvName, null, [{name: "channel", typeName: "any"}], ["*go___Result"], [
					GoStmt.GoSelect([
						{
							clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent("value"), GoExpr.GoIdent("received"),
								GoExpr.GoRecvExpr(GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType)), true),
							body: [
								GoStmt.GoIf(GoExpr.GoUnary("!", GoExpr.GoIdent("received")), [
									GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [
										GoExpr.GoNil,
										GoExpr.GoCall(GoExpr.GoIdent("New_go___Error"), [
											GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral("closed")])
										])
									]))
								], null),
								GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [GoExpr.GoIdent("value"), GoExpr.GoNil]))
							]
						},
						{
							clause: GoSelectClause.GoSelectDefault,
							body: [
								GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [
									GoExpr.GoNil,
									GoExpr.GoCall(GoExpr.GoIdent("New_go___Error"), [
										GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral("empty")])
									])
								]))
							]
						}
					])
				]));
			}

			decls.push(GoDecl.GoFuncDecl(closeName, null, [{name: "channel", typeName: "any"}], [], [
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("close"), [GoExpr.GoTypeAssert(GoExpr.GoIdent("channel"), chanType)]))
			]));
		}
		return decls;
	}

	function lowerTypedGoCollectionShimDecls():Array<GoDecl> {
		if (!useTypedGoCollectionsSpecialization()) {
			return [];
		}

		var decls = new Array<GoDecl>();
		var sliceElementTypes = [for (elementType in requiredNativeSliceElementTypes.keys()) elementType];
		sliceElementTypes.sort(function(a, b) return Reflect.compare(a, b));
		var sliceTypeName = GoNaming.typeSymbol(["go"], "Slice");
		var slicePointerType = "*" + sliceTypeName;
		for (elementType in sliceElementTypes) {
			var pushName = nativeSliceShimName("go__slice_push", elementType);
			var setName = nativeSliceShimName("go__slice_set", elementType);
			var getName = nativeSliceShimName("go__slice_get", elementType);
			var lengthName = nativeSliceShimName("go__slice_length", elementType);
			var toArrayName = nativeSliceShimName("go__slice_toArray", elementType);

			decls.push(GoDecl.GoFuncDecl(pushName, null, [
				{
					name: "slice",
					typeName: slicePointerType
				},
				{name: "value", typeName: elementType}
			], [], [
				GoStmt.GoAssign(GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data"),
					GoExpr.GoCall(GoExpr.GoIdent("append"), [GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data"), GoExpr.GoIdent("value")]))
			]));

			decls.push(GoDecl.GoFuncDecl(setName, null, [
				{
					name: "slice",
					typeName: slicePointerType
				},
				{name: "index", typeName: "int"},
				{name: "value", typeName: elementType}
			], [], [
				GoStmt.GoAssign(GoExpr.GoIndex(GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data"), GoExpr.GoIdent("index")), GoExpr.GoIdent("value"))
			]));

			decls.push(GoDecl.GoFuncDecl(getName, null, [
				{
					name: "slice",
					typeName: slicePointerType
				},
				{name: "index", typeName: "int"}
			], [elementType], [
				GoStmt.GoVarDecl("raw", "any", GoExpr.GoIndex(GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data"), GoExpr.GoIdent("index")), true),
				GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("raw"), GoExpr.GoNil), [
					GoStmt.GoVarDecl("zero", elementType, null, false),
					GoStmt.GoReturn(GoExpr.GoIdent("zero"))
				], null),
				GoStmt.GoReturn(GoExpr.GoTypeAssert(GoExpr.GoIdent("raw"), elementType))
			]));

			decls.push(GoDecl.GoFuncDecl(lengthName, null, [
				{
					name: "slice",
					typeName: slicePointerType
				}
			], ["int"], [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("len"), [GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data")]))
			]));

			decls.push(GoDecl.GoFuncDecl(toArrayName, null, [
				{
					name: "slice",
					typeName: slicePointerType
				}
			], ["[]" + elementType], [
				GoStmt.GoVarDecl("raw", "[]any", GoExpr.GoSelector(GoExpr.GoIdent("slice"), "data"), true),
				GoStmt.GoVarDecl("out", "[]" + elementType,
					GoExpr.GoMakeSlice(elementType, GoExpr.GoCall(GoExpr.GoIdent("len"), [GoExpr.GoIdent("raw")]), null), true),
				GoStmt.GoRangeStmt("idx", "value", GoExpr.GoIdent("raw"), true, [
					GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("value"), GoExpr.GoNil), [GoStmt.GoContinue], null),
					GoStmt.GoAssign(GoExpr.GoIndex(GoExpr.GoIdent("out"), GoExpr.GoIdent("idx")), GoExpr.GoTypeAssert(GoExpr.GoIdent("value"), elementType))
				]),
				GoStmt.GoReturn(GoExpr.GoIdent("out"))
			]));
		}

		var mapSignatures = [for (signature in requiredNativeMapTypePairs.keys()) signature];
		mapSignatures.sort(function(a, b) return Reflect.compare(a, b));
		var mapTypeName = GoNaming.typeSymbol(["go"], "Map");
		var mapPointerType = "*" + mapTypeName;
		for (signature in mapSignatures) {
			var pair = requiredNativeMapTypePairs.get(signature);
			if (pair == null) {
				continue;
			}
			var keyType = pair.keyGoType;
			var valueType = pair.valueGoType;
			var setName = nativeMapShimName("go__map_set", keyType, valueType);
			var getName = nativeMapShimName("go__map_get", keyType, valueType);
			var existsName = nativeMapShimName("go__map_exists", keyType, valueType);

			decls.push(GoDecl.GoFuncDecl(setName, null, [
				{
					name: "mapValue",
					typeName: mapPointerType
				},
				{name: "key", typeName: keyType},
				{name: "value", typeName: valueType}
			], [], [
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoSelector(GoExpr.GoIdent("mapValue"), "inner"), "set"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [GoExpr.GoCall(GoExpr.GoIdent("any"), [GoExpr.GoIdent("key")])]),
					GoExpr.GoIdent("value")
				]))
			]));

			decls.push(GoDecl.GoFuncDecl(getName, null, [
				{
					name: "mapValue",
					typeName: mapPointerType
				},
				{name: "key", typeName: keyType}
			], ["any"], [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoSelector(GoExpr.GoIdent("mapValue"), "inner"), "get"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [GoExpr.GoCall(GoExpr.GoIdent("any"), [GoExpr.GoIdent("key")])])
				]))
			]));

			decls.push(GoDecl.GoFuncDecl(existsName, null, [
				{
					name: "mapValue",
					typeName: mapPointerType
				},
				{name: "key", typeName: keyType}
			], ["bool"], [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoSelector(GoExpr.GoIdent("mapValue"), "inner"), "exists"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [GoExpr.GoCall(GoExpr.GoIdent("any"), [GoExpr.GoIdent("key")])])
				]))
			]));
		}

		return decls;
	}

	function lowerGoResultShimDecls():Array<GoDecl> {
		var resultTypeName = GoNaming.typeSymbol(["go"], "Result");
		var resultPointerType = "*" + resultTypeName;
		var fromValueErrorBody = [
			GoStmt.GoIf(GoExpr.GoBinary("!=", GoExpr.GoIdent("err"), GoExpr.GoNil), [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [
					GoExpr.GoNil,
					GoExpr.GoCall(GoExpr.GoIdent("New_go___Error"), [
						GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent("err"), "Error"), [])])
					])
				]))
			], null)
		];
		if (requiresStringValueErrorResultNormalization) {
			// Native Go strings cross the extern boundary as values, while Haxe
			// String uses the target's nil-capable pointer carrier. Normalize only
			// programs with a Result<String> value/error boundary so unrelated
			// Result users keep their existing generated output.
			fromValueErrorBody.push(GoStmt.GoTypeSwitch(GoExpr.GoIdent("value"), "typed", [
				{
					typeName: GoType.builtin(GoBuiltinType.StringType),
					body: [
						GoStmt.GoAssign(GoExpr.GoIdent("value"), GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [GoExpr.GoIdent("typed")]))
					]
				}
			], null));
		}
		fromValueErrorBody.push(GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [GoExpr.GoIdent("value"), GoExpr.GoNil])));
		var decls = [
			GoDecl.GoFuncDecl("go__result_fromValueError", null, [{name: "value", typeName: "any"}, {name: "err", typeName: "error"}], [resultPointerType],
				fromValueErrorBody)
		];
		return decls.concat(lowerTypedGoResultShimDecls());
	}

	function lowerTypedGoResultShimDecls():Array<GoDecl> {
		if (!useTypedGoResultSpecialization()) {
			return [];
		}

		var elementTypes = [for (elementType in requiredNativeResultElementTypes.keys()) elementType];
		if (elementTypes.length == 0) {
			return [];
		}

		elementTypes.sort(function(a, b) return Reflect.compare(a, b));
		var resultTypeName = GoNaming.typeSymbol(["go"], "Result");
		var resultPointerType = "*" + resultTypeName;
		var decls = new Array<GoDecl>();

		for (elementType in elementTypes) {
			var okName = nativeResultShimName("go__result_ok", elementType);
			var failureName = nativeResultShimName("go__result_failure", elementType);
			var valueErrorName = nativeResultShimName("go__result_valueError", elementType);
			var isOkName = nativeResultShimName("go__result_isOk", elementType);
			var isErrName = nativeResultShimName("go__result_isErr", elementType);
			var unwrapName = nativeResultShimName("go__result_unwrap", elementType);
			var errorName = nativeResultShimName("go__result_error", elementType);

			decls.push(GoDecl.GoFuncDecl(okName, null, [{name: "value", typeName: elementType}], [resultPointerType], [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [GoExpr.GoIdent("value"), GoExpr.GoNil]))
			]));

			decls.push(GoDecl.GoFuncDecl(failureName, null, [{name: "message", typeName: "*string"}], [resultPointerType], [
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Result"), [
					GoExpr.GoNil,
					GoExpr.GoCall(GoExpr.GoIdent("New_go___Error"), [GoExpr.GoIdent("message")])
				]))
			]));

			decls.push(GoDecl.GoFuncDecl(valueErrorName, null, [{name: "result", typeName: resultPointerType}], [elementType, "error"], [
				GoStmt.GoRaw("var zero " + elementType),
				GoStmt.GoRaw("if result == nil {"),
				GoStmt.GoRaw("return zero, errors.New(\"nil go.Result\")"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("if result.errorValue != nil {"),
				GoStmt.GoRaw("return zero, errors.New(*hxrt.StdString(result.errorValue.message))"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("if result.value == nil {"),
				GoStmt.GoRaw("return zero, nil"),
				GoStmt.GoRaw("}"),
				GoStmt.GoRaw("return result.value.(" + elementType + "), nil")
			]));

			decls.push(GoDecl.GoFuncDecl(isOkName, null, [{name: "result", typeName: resultPointerType}], ["bool"], [
				GoStmt.GoRaw("_, err := " + valueErrorName + "(result)"),
				GoStmt.GoReturn(GoExpr.GoBinary("==", GoExpr.GoIdent("err"), GoExpr.GoNil))
			]));

			decls.push(GoDecl.GoFuncDecl(isErrName, null, [{name: "result", typeName: resultPointerType}], ["bool"], [
				GoStmt.GoRaw("_, err := " + valueErrorName + "(result)"),
				GoStmt.GoReturn(GoExpr.GoBinary("!=", GoExpr.GoIdent("err"), GoExpr.GoNil))
			]));

			decls.push(GoDecl.GoFuncDecl(unwrapName, null, [{name: "result", typeName: resultPointerType}], [elementType], [
				GoStmt.GoRaw("value, err := " + valueErrorName + "(result)"),
				GoStmt.GoRaw("if err != nil {"),
				GoStmt.GoRaw("hxrt.Throw(hxrt.StringFromLiteral(err.Error()))"),
				GoStmt.GoRaw("var zero " + elementType),
				GoStmt.GoRaw("return zero"),
				GoStmt.GoRaw("}"),
				GoStmt.GoReturn(GoExpr.GoIdent("value"))
			]));

			decls.push(GoDecl.GoFuncDecl(errorName, null, [{name: "result", typeName: resultPointerType}], ["*string"], [
				GoStmt.GoRaw("_, err := " + valueErrorName + "(result)"),
				GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("err"), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent("err"), "Error"), [])]))
			]));
		}

		return decls;
	}

	/**
		What: Emit only the exact Type operations that consume the finalized class,
		enum, constructor, and representation tables.

		Why: Type metadata authority is compile-context-sensitive, but it must not
		select ordinary Reflect runtime behavior or share its ownership group.

		How: Keep the nominal extern carrier beside the dedicated typed metadata
		emitter and register the public operations individually in the canonical
		intrinsic registry.
	**/
	function lowerTypeMetadataShimDecls():Array<GoDecl> {
		return [GoDecl.GoStructDecl("Type",
			[])].concat(GoTypeReflectionEmitter.emit(typeReflectionClassMetadata(), typeReflectionEnumMetadata(), goRawQuotedString, goStringArrayCarrierLiteral));
	}

	/**
		What: Emit same-package metadata adapters used by staged Reflect.

		Why: RTTI symbols, lowercase generated members, and exact enum carriers cannot
		be discovered by the separate hxrt package without a registry or unsafe access.

		How: Emit only the adapter families selected by reachable Reflect operations;
		ordinary map, struct, and function inspection stays in runtime/hxrt/reflect.go.
	**/
	function lowerReflectMetadataShimDecls():Array<GoDecl> {
		var decls = new Array<GoDecl>();
		if (requiresReflectTypeFieldMetadata) {
			decls = decls.concat(GoRttiMetadataEmitter.emit(rttiClassMetadata(), goRawQuotedString));
		}
		if (requiresGeneratedFieldLookup) {
			decls = decls.concat(GoGeneratedFieldMetadataEmitter.emit(generatedFieldMetadataPlan, recoverStoredGoValue));
		}
		// Haxe emits the complete staged Reflect class once any of its public API is
		// selected. Keep the referenced enum adapter link-complete even when the
		// original call site used another Reflect member; an empty reachable-enum
		// set still lowers to the tiny typed `false` stub.
		var requiresEnumValueAdapter = requiresReflectEnumValueMetadata || requiredSourceOwnedClassNames.exists("Reflect");
		var enumGoTypeNames = requiresEnumValueAdapter ? [for (entry in typeReflectionEnumMetadata()) entry.goTypeName] : [];
		decls = decls.concat(GoReflectMetadataEmitter.emit(requiresReflectTypeFieldMetadata, requiresGeneratedMethodLookup,
			generatedMethodMetadataPlan.length > 0, requiresEnumValueAdapter, enumGoTypeNames));
		return decls;
	}

	function lowerClassDecls(classType:ClassType):Array<GoDecl> {
		if (GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType))) {
			return [];
		}
		if (classType.isInterface) {
			return lowerInterfaceDecls(classType);
		}

		var decls = new Array<GoDecl>();
		var typeName = classTypeName(classType);
		var superClass = projectSuperClass(classType);

		var instanceDataFields = new Array<GoParam>();
		var instanceMethods = new Array<EmittedInstanceMethod>();
		for (field in classType.fields.get()) {
			switch (field.kind) {
				case FVar(_, _):
					instanceDataFields.push({
						name: normalizeIdent(field.name),
						typeName: valueStorageGoType(field.type)
					});
				case FMethod(MethDynamic):
					// Haxe dynamic methods are mutable per-instance function values, not
					// virtual methods in the generated Go interface.
					instanceDataFields.push({
						name: normalizeIdent(field.name),
						typeName: scalarGoType(field.type)
					});
				case FMethod(_):
					if (field.name != "new") {
						var methodFunc = declaredFunctions.get(classType, field);
						if (methodFunc != null) {
							instanceMethods.push({
								name: field.name,
								selector: emittedInstanceMethodSelector(field),
								func: methodFunc,
								fieldType: field.type,
								useCarrierOptionalAbi: methodUsesCarrierOptionalAbi(classType, field.name)
							});
						}
					}
			}
		}

		var ctorRef = classType.constructor;
		var ctorFunc:Null<TFunc> = null;
		if (ctorRef != null) {
			ctorFunc = unwrapFunction(ctorRef.get().expr());
		}

		var hasInstanceLayout = superClass != null
			|| requiredEmbeddedSuperclassClassNames.exists(fullClassName(classType))
			|| instanceDataFields.length > 0
			|| instanceMethods.length > 0
			|| ctorFunc != null;
		var dispatchMethods = hasInstanceLayout ? collectDispatchMethods(classType) : [];
		if (hasInstanceLayout) {
			recordGeneratedMethodMetadata(classType, typeName, superClass, instanceMethods);
			recordGeneratedFieldMetadata(classType, typeName, superClass);
			var instanceFields = new Array<GoParam>();
			if (superClass != null) {
				instanceFields.push({
					name: "",
					typeName: "*" + classTypeName(superClass)
				});
			}
			instanceFields.push({
				name: "__hx_this",
				typeName: interfaceSymbol(classType)
			});
			instanceFields = instanceFields.concat(instanceDataFields);

			var interfaceMethods = new Array<GoInterfaceMethod>();
			for (method in dispatchMethods) {
				interfaceMethods.push({
					name: method.name,
					params: lowerFunctionParams(method.func, typedFunctionArgs(method.fieldType), method.useCarrierOptionalAbi),
					results: lowerFunctionResults(method.func.t)
				});
			}
			decls.push(GoDecl.GoInterfaceDecl(interfaceSymbol(classType), interfaceMethods));
			decls.push(GoDecl.GoStructDecl(typeName, instanceFields));
			decls.push(GoDecl.GoFuncDecl("HxFunctionReceiver", {name: "self", typeName: GoType.parse("*" + typeName)}, [], [GoType.parse("any")],
				[GoStmt.GoReturn(GoExpr.GoSelector(GoExpr.GoIdent("self"), "__hx_this"))]));
			decls.push(lowerConstructorDecl(classType, ctorFunc, ctorRef == null ? null : ctorRef.get().type, superClass));
			decls.push(lowerAllocationDecl(classType, superClass));
			decls.push(lowerConstructorInitDecl(classType, ctorFunc, ctorRef == null ? null : ctorRef.get().type, superClass));
		} else if (requiredNominalClassTypeNames.exists(fullClassName(classType))) {
			// What: retain the nominal Go type for a static-only Haxe class.
			// Why: Haxe still permits that class in type positions (for example
			// `var probe:Sys = null`) even though it has no instance layout to lower.
			// How: emit only the empty carrier; no constructor or instance interface is
			// invented for a class whose staged source declares only static members.
			decls.push(GoDecl.GoStructDecl(typeName, []));
		}

		for (method in instanceMethods) {
			decls.push(lowerInstanceMethodDecl(classType, method.selector, method.func, method.fieldType, method.useCarrierOptionalAbi));
		}
		if (hasPortableToString(dispatchMethods)) {
			decls.push(lowerGoStringerAdapterDecl(classType));
		} else if (hasInstanceLayout) {
			decls.push(GoStdStringProtocolEmitter.classNameDecl(typeName, fullClassName(classType)));
		}
		var staticFields = classType.statics.get().copy();
		staticFields.sort(function(a, b) return Reflect.compare(a.name, b.name));
		for (field in staticFields) {
			var symbol = staticSymbol(classType, field.name);
			switch (field.kind) {
				case FVar(_, _):
					if (field.name == "__init__") {
						continue;
					}
					var loweredValue = if (fullClassName(classType) == "haxe.Resource" && field.name == "content") {
						haxeResourceContentLiteral();
					} else {
						var valueExpr = field.expr();
						valueExpr == null ? null : lowerStaticInitializer(valueExpr, field.type);
					}
					decls.push(GoDecl.GoGlobalVarDecl(symbol, valueStorageGoType(field.type), loweredValue));
				case FMethod(MethDynamic):
					// Static dynamic methods are mutable function values just like their
					// instance counterparts. A named Go function is not assignable and
					// breaks APIs such as haxe.Log.trace rebinding.
					var valueExpr = field.expr();
					var loweredValue = valueExpr == null ? null : lowerStaticInitializer(valueExpr, field.type);
					decls.push(GoDecl.GoGlobalVarDecl(symbol, scalarGoType(field.type), loweredValue));
				case FMethod(_):
					var func = declaredFunctions.get(classType, field);
					if (func != null) {
						decls.push(lowerFunctionDecl(symbol, func, null, classType.module, field.type));
					}
			}
		}

		return decls;
	}

	/**
		What: Lowers one static (or module-level) field initializer in its own local scope.

		Why: An initializer that needs statements becomes a Go function literal that runs
		once (`var x T = func() T { ... }()`), so its Haxe locals need unique Go names just
		like a function body. The Haxe typer unrolls `for (v in [a, b])` into one block per
		element, each declaring its own `v`, and nested blocks share one Go scope. Without a
		scope `localVarName` returned the bare name for every copy, and Go rejected the
		repeated `v := ...` with "no new variables on left side of :=".

		How: Push the per-function naming scope (`pushFunctionVarNameScope`) that every
		function declaration and literal uses for the duration of the lowering, so repeated
		names become `v`, `v_1`, ... and each closure created in the loop captures its own
		iteration's variable.
	**/
	function lowerStaticInitializer(valueExpr:TypedExpr, fieldType:Type):GoExpr {
		pushFunctionVarNameScope();
		var lowered = materializeExprWithPrefix(lowerStoredExprWithExpectedType(valueExpr, fieldType, fieldType), fieldType).expr;
		popFunctionVarNameScope();
		return lowered;
	}

	function lowerInterfaceDecls(classType:ClassType):Array<GoDecl> {
		var methods = new Array<GoInterfaceMethod>();
		var seen = new Map<String, Bool>();
		for (member in appliedInterfaceMembers(classType)) {
			var method = lowerInterfaceMethod(member.owner, member.field, member.type);
			if (method != null && !seen.exists(method.name)) {
				seen.set(method.name, true);
				methods.push(method);
			}
		}
		return [GoDecl.GoInterfaceDecl(classTypeName(classType), methods)];
	}

	/** Share inherited generic signatures between declarations and structural extraction. */
	function appliedInterfaceMembers(classType:ClassType):Array<AppliedInterfaceMember> {
		var members = new Array<AppliedInterfaceMember>();
		var visited = new Map<String, Bool>();

		/**
			What: Collect the complete Haxe interface method set for declarations and structural
			method extraction.

			Why: Haxe interface inheritance is nominal, while the generated Go interface
			is structural. Emitting only `classType.fields` drops inherited methods and
			makes otherwise valid calls fail during `go test`.

			How: Walk parents first, substitute each edge's type arguments into the
			parent fields, guard repeated diamond visits by nominal interface identity,
			and retain each member owner so callers use the same signature and selector metadata.
		**/
		function collect(interfaceType:ClassType, appliedParams:Null<Array<Type>>):Void {
			var interfaceName = fullClassName(interfaceType);
			if (visited.exists(interfaceName)) {
				return;
			}
			visited.set(interfaceName, true);

			function collectParent(entry:{t:Ref<ClassType>, params:Array<Type>}):Void {
				var parentParams = entry.params;
				if (appliedParams != null) {
					parentParams = [
						for (param in entry.params)
							TypeTools.applyTypeParameters(param, interfaceType.params, appliedParams)
					];
				}
				collect(entry.t.get(), parentParams);
			}
			for (entry in interfaceType.interfaces) {
				collectParent(entry);
			}

			for (field in interfaceType.fields.get()) {
				switch (field.kind) {
					case FMethod(_):
						if (field.name == "new") {
							continue;
						}
						var fieldType = appliedParams == null ? field.type : TypeTools.applyTypeParameters(field.type, interfaceType.params, appliedParams);
						members.push({owner: interfaceType, field: field, type: fieldType});
					case _:
				}
			}
		}

		collect(classType, null);
		return members;
	}

	function lowerInterfaceMethod(classType:ClassType, field:ClassField, declaredType:Type):Null<GoInterfaceMethod> {
		var methodName = interfaceFieldName(classType, field);
		var followed = Context.follow(declaredType);
		return switch (followed) {
			case TFun(args, returnType):
				{
					name: methodName,
					params: lowerTypedFunArgs(args),
					results: lowerFunctionResults(returnType)
				};
			case _:
				var methodFunc = unwrapFunction(field.expr());
				if (methodFunc == null) {
					null;
				} else {
					{
						name: methodName,
						params: lowerFunctionParams(methodFunc, typedFunctionArgs(declaredType)),
						results: lowerFunctionResults(methodFunc.t)
					};
				}
		};
	}

	function lowerTypedFunArgs(args:Array<{name:String, opt:Bool, t:Type}>):Array<GoParam> {
		var out = new Array<GoParam>();
		var used = new Map<String, Int>();
		for (index in 0...args.length) {
			var arg = args[index];
			var rawName = arg.name;
			if (rawName == null || rawName == "") {
				rawName = "arg" + index;
			}
			var baseName = normalizeIdent(rawName);
			var count = used.exists(baseName) ? used.get(baseName) : 0;
			used.set(baseName, count + 1);
			var finalName = count == 0 ? baseName : baseName + "_" + count;
			out.push({
				name: finalName,
				typeName: functionParameterStorageGoType(arg)
			});
		}
		return out;
	}

	function lowerFunctionDecl(name:String, func:TFunc, receiver:Null<GoParam>, ?sourceModule:String, ?functionType:Type,
			useCarrierOptionalAbi:Bool = false):GoDecl {
		pushFunctionVarNameScope();
		var typedArgs = typedFunctionArgs(functionType == null ? func.t : functionType);
		var params = lowerFunctionParams(func, typedArgs, useCarrierOptionalAbi);
		var results = lowerFunctionResults(func.t);
		pushFunctionReturnType(func.t);
		var body = lowerFunctionBody(func.expr);
		body = lowerParameterDefaultPrelude(func, typedArgs, params).concat(body);
		prependLineDirective(body, func.expr.pos, sourceModule);
		popFunctionReturnType();
		popFunctionVarNameScope();
		return GoDecl.GoFuncDecl(name, receiver, params, results, body);
	}

	/**
		Allocate the complete inheritance layout before any user expression executes.
		Every physical carrier receives the final logical owner immediately, so an
		escaped this, a base-constructor map key and an early virtual call agree.
		Initialization remains ordered by the authored constructor and super calls.
	**/
	function lowerAllocationDecl(classType:ClassType, superClass:Null<ClassType>):GoDecl {
		var typeName = classTypeName(classType);
		var self = GoExpr.GoIdent("self");
		var owner = GoExpr.GoIdent("owner");
		var canonical = GoExpr.GoSelector(self, "__hx_this");
		var body = [
			GoStmt.GoVarDecl("self", null, GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoCompositeLiteral(GoType.named(typeName), [])), true),
			GoStmt.GoIf(GoExpr.GoBinary("==", owner, GoExpr.GoNil), [GoStmt.GoAssign(canonical, self)], [
				GoStmt.GoAssign(canonical, GoExpr.GoTypeAssert(owner, interfaceSymbol(classType)))
			])
		];
		if (superClass != null)
			body.push(GoStmt.GoAssign(GoExpr.GoSelector(self, classTypeName(superClass)),
				GoExpr.GoCall(GoExpr.GoIdent("hx_alloc_" + classTypeName(superClass)), [canonical])));
		body.push(GoStmt.GoReturn(self));
		return GoDecl.GoFuncDecl("hx_alloc_" + typeName, null, [{name: "owner", typeName: "any"}], ["*" + typeName], body);
	}

	/** Keep the public constructor signature while separating allocation from effects. */
	function lowerConstructorDecl(classType:ClassType, ctorFunc:Null<TFunc>, ctorType:Null<Type>, superClass:Null<ClassType>):GoDecl {
		pushFunctionVarNameScope();
		var params = ctorFunc == null ? [] : lowerFunctionParams(ctorFunc, typedFunctionArgs(ctorType == null ? ctorFunc.t : ctorType));
		var allocation = GoExpr.GoCall(GoExpr.GoIdent("hx_alloc_" + classTypeName(classType)), [GoExpr.GoNil]);
		var arguments = [allocation].concat([for (param in params) GoExpr.GoIdent(param.name)]);
		popFunctionVarNameScope();
		return GoDecl.GoFuncDecl(constructorSymbol(classType), null, params, ["*" + classTypeName(classType)], [
			GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("hx_init_" + classTypeName(classType)), arguments))
		]);
	}

	function lowerConstructorInitDecl(classType:ClassType, ctorFunc:Null<TFunc>, ctorType:Null<Type>, superClass:Null<ClassType>):GoDecl {
		pushFunctionVarNameScope();
		var typeName = classTypeName(classType);
		var params = ctorFunc == null ? [] : lowerFunctionParams(ctorFunc, typedFunctionArgs(ctorType == null ? ctorFunc.t : ctorType));
		var body = new Array<GoStmt>();
		params.unshift({name: "self", typeName: "*" + typeName});

		var loweredCtorBody:ConstructorBodyLowering = {
			superArgs: null,
			body: []
		};
		if (ctorFunc != null) {
			pushConstructorReturnScope();
			loweredCtorBody = lowerConstructorBody(ctorFunc.expr);
			popConstructorReturnScope();
			// Defaults apply before the superclass call, which may pass the parameters on.
			body = lowerParameterDefaultPrelude(ctorFunc, typedFunctionArgs(ctorType == null ? ctorFunc.t : ctorType), params.slice(1));
		}

		if (superClass != null) {
			var superTypeName = classTypeName(superClass);
			var superCarrier = GoExpr.GoSelector(GoExpr.GoIdent("self"), superTypeName);
			var superParams = classType.superClass == null ? null : classType.superClass.params;
			var superCtorArgs = loweredCtorBody.superArgs == null ? [] : [
				for (index in 0...loweredCtorBody.superArgs.length)
					lowerConstructorArg(superClass, loweredCtorBody.superArgs[index], index, superParams)
			];
			var superCtor = resolveConstructorInfo(superClass);
			if (superCtor != null) {
				for (index in superCtorArgs.length...superCtor.defaults.length) {
					var fallback = superCtor.defaults[index];
					if (fallback == null)
						Context.fatalError("Missing required superclass constructor argument at position " + index, classType.pos);
					superCtorArgs.push(lowerConstructorArg(superClass, fallback, index, superParams));
				}
			}
			body.push(GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hx_init_" + superTypeName), [superCarrier].concat(superCtorArgs))));
		}
		body = body.concat(lowerDynamicMethodInitializers(classType));
		if (ctorFunc != null) {
			prependLineDirective(loweredCtorBody.body, ctorFunc.expr.pos, classType.module);
		}
		body = body.concat(loweredCtorBody.body);
		body.push(GoStmt.GoReturn(GoExpr.GoIdent("self")));
		popFunctionVarNameScope();
		return GoDecl.GoFuncDecl("hx_init_" + typeName, null, params, ["*" + typeName], body);
	}

	/**
		What: Initialize each Haxe `dynamic function` as a function-valued instance field.

		Why: Dynamic methods can be reassigned independently on every object (the callback
		surface on `haxe.http.HttpBase` is a canonical example). A Go interface method is
		shared by the type and its selector cannot appear on the left side of assignment.

		How: Keep the typed source function expression, lower it with the declared field
		type, and assign it after the concrete receiver is wired but before the user
		constructor body runs. Inherited dynamic fields are initialized by the superclass
		constructor and remain ordinary promoted Go fields.
	**/
	function lowerDynamicMethodInitializers(classType:ClassType):Array<GoStmt> {
		var out = new Array<GoStmt>();
		for (field in classType.fields.get()) {
			switch (field.kind) {
				case FMethod(MethDynamic):
					var value = field.expr();
					if (value != null) {
						var lowered = lowerStoredExprWithExpectedType(value, field.type);
						out = out.concat(lowered.prefix);
						var receiver = GoExpr.GoFuncLiteral([], ["any"], [GoStmt.GoReturn(GoExpr.GoSelector(GoExpr.GoIdent("self"), "__hx_this"))]);
						var initial = GoExpr.GoCall(GoExpr.GoIdent("hxrt.DefaultDynamicFunction"),
							[lowered.expr, receiver, GoExpr.GoStringLiteral(field.name)]);
						out.push(GoStmt.GoAssign(GoExpr.GoSelector(GoExpr.GoIdent("self"), normalizeIdent(field.name)), initial));
					}
				case _:
			}
		}
		return out;
	}

	/**
		What: Select the Go method identifier used for one generated Haxe method.
		Why: Dynamic generated-method metadata must return the exact same selector as
		the ordinary declaration, including keyword normalization.
		How: Make this single helper authoritative for both declaration lowering and
		the post-reachability metadata record.
	**/
	function emittedInstanceMethodSelector(field:ClassField):String {
		return normalizeIdent(field.name);
	}

	function lowerInstanceMethodDecl(classType:ClassType, selector:String, func:TFunc, fieldType:Type, useCarrierOptionalAbi:Bool):GoDecl {
		return lowerFunctionDecl(selector, func, {
			name: "self",
			typeName: "*" + classTypeName(classType)
		}, classType.module, fieldType, useCarrierOptionalAbi);
	}

	/**
		What: Detect the ordinary Haxe `toString():String` object protocol.

		Why: Generated Haxe methods intentionally use their source spelling, so
		`toString` is unexported to the separate `hxrt` Go package. Without a small
		generated adapter, `Std.string` could not call it.

		How: Recognize the method only from typed dispatch information. Inherited and
		overridden implementations therefore follow the same `__hx_this` virtual
		dispatch path as an ordinary Haxe call. A class without this method gets
		`HxClassName()` instead (see `GoStdStringProtocolEmitter`), so `Std.string`
		prints its class path as Haxe does.
	**/
	function hasPortableToString(methods:Array<{name:String, func:TFunc, fieldType:Type}>):Bool {
		for (method in methods) {
			if (method.name == "toString" && method.func.args.length == 0 && isStringType(method.func.t)) {
				return true;
			}
		}
		return false;
	}

	/**
		What: Expose Haxe `toString()` through Go's standard `fmt.Stringer` shape.

		Why: `hxrt.StdString` receives erased values and cannot call unexported Haxe
		methods across a Go package boundary. The adapter keeps object policy in the
		source method while making that policy visible to the runtime formatter.

		How: Emit `String() string` as a typed AST declaration and delegate through
		`__hx_this.toString()` so subclass overrides remain authoritative.
	**/
	function lowerGoStringerAdapterDecl(classType:ClassType):GoDecl {
		var receiver = GoExpr.GoIdent("self");
		var virtualReceiver = GoExpr.GoSelector(receiver, "__hx_this");
		var portableString = GoExpr.GoCall(GoExpr.GoSelector(virtualReceiver, "toString"), []);
		return GoDecl.GoFuncDecl("String", {
			name: "self",
			typeName: "*" + classTypeName(classType)
		}, [], ["string"], [GoStmt.GoReturn(GoExpr.GoUnary("*", portableString))]);
	}

	function prependLineDirective(body:Array<GoStmt>, pos:haxe.macro.Expr.Position, sourceModule:Null<String>):Void {
		var directive = lineDirectiveStmt(pos, sourceModule);
		if (directive == null) {
			return;
		}
		body.unshift(directive);
	}

	function lineDirectiveStmt(pos:haxe.macro.Expr.Position, sourceModule:Null<String>):Null<GoStmt> {
		if (!compilationContext.emitLineDirectives || sourceModule == null || sourceModule == "") {
			return null;
		}
		var line = 1;
		var location = PositionTools.toLocation(pos);
		if (location != null && location.range != null && location.range.start != null && location.range.start.line > 0) {
			line = location.range.start.line;
		}
		return GoStmt.GoRaw("//line " + sourceModuleToFilePath(sourceModule) + ":" + line);
	}

	function sourceModuleToFilePath(moduleName:String):String {
		return StringTools.replace(moduleName, ".", "/") + ".hx";
	}

	function hasStructField(fields:Array<GoParam>, fieldName:String):Bool {
		for (field in fields) {
			if (field.name == fieldName) {
				return true;
			}
		}
		return false;
	}

	function lowerConstructorBody(expr:TypedExpr):ConstructorBodyLowering {
		pushLocalScope();
		var bodyExprs:Array<TypedExpr> = switch (expr.expr) {
			case TBlock(exprs): exprs;
			case _:
				[expr];
		};

		var startIndex = 0;
		var superArgs:Null<Array<TypedExpr>> = null;
		if (bodyExprs.length > 0) {
			var extracted = extractSuperCtorArgs(bodyExprs[0]);
			if (extracted != null) {
				superArgs = extracted;
				startIndex = 1;
			}
		}

		var out = new Array<GoStmt>();
		for (index in startIndex...bodyExprs.length) {
			out = out.concat(lowerToStatements(bodyExprs[index]));
		}
		popLocalScope();

		return {
			superArgs: superArgs,
			body: out
		};
	}

	function extractSuperCtorArgs(expr:TypedExpr):Null<Array<TypedExpr>> {
		return switch (expr.expr) {
			case TCall(callee, args):
				isSuperCtorCall(callee) ? args : null;
			case TMeta(_, inner):
				extractSuperCtorArgs(inner);
			case TParenthesis(inner):
				extractSuperCtorArgs(inner);
			case TCast(inner, _):
				extractSuperCtorArgs(inner);
			case _:
				null;
		};
	}

	function collectDispatchMethods(classType:ClassType):Array<{
		name:String,
		func:TFunc,
		fieldType:Type,
		useCarrierOptionalAbi:Bool
	}> {
		var orderedNames = new Array<String>();
		var methods = new Map<String, {func:TFunc, fieldType:Type, useCarrierOptionalAbi:Bool}>();

		function collect(current:ClassType):Void {
			var superClass = projectSuperClass(current);
			if (superClass != null) {
				collect(superClass);
			}

			for (field in current.fields.get()) {
				switch (field.kind) {
					case FMethod(MethDynamic):
						// Mutable function fields do not participate in virtual dispatch.
						null;
					case FMethod(_):
						if (field.name == "new") {
							continue;
						}
						var methodFunc = declaredFunctions.get(current, field);
						if (methodFunc == null) {
							continue;
						}
						var methodName = normalizeIdent(field.name);
						if (!methods.exists(methodName)) {
							orderedNames.push(methodName);
						}
						methods.set(methodName, {
							func: methodFunc,
							fieldType: field.type,
							useCarrierOptionalAbi: methodUsesCarrierOptionalAbi(current, field.name)
						});
					case _:
				}
			}
		}

		collect(classType);

		var out = new Array<{
			name:String,
			func:TFunc,
			fieldType:Type,
			useCarrierOptionalAbi:Bool
		}>();
		for (name in orderedNames) {
			var method = methods.get(name);
			out.push({
				name: name,
				func: method.func,
				fieldType: method.fieldType,
				useCarrierOptionalAbi: method.useCarrierOptionalAbi
			});
		}
		return out;
	}

	function unwrapFunction(expr:Null<TypedExpr>):Null<TFunc> {
		if (expr == null) {
			return null;
		}

		return switch (expr.expr) {
			case TFunction(func):
				func;
			case TMeta(_, inner):
				unwrapFunction(inner);
			case TParenthesis(inner):
				unwrapFunction(inner);
			case TCast(inner, _):
				unwrapFunction(inner);
			case _:
				null;
		};
	}

	function typedFunctionArgs(functionType:Type):Array<{name:String, opt:Bool, t:Type}> {
		return switch (Context.follow(functionType)) {
			case TFun(args, _):
				args;
			case _:
				[];
		};
	}

	function lowerFunctionParams(func:TFunc, ?typedArgs:Array<{name:String, opt:Bool, t:Type}>, useCarrierOptionalAbi:Bool = false):Array<GoParam> {
		if (typedArgs == null) {
			typedArgs = typedFunctionArgs(func.t);
		}
		var params = new Array<GoParam>();
		for (index in 0...func.args.length) {
			var arg = func.args[index];
			var typedArg = index < typedArgs.length ? typedArgs[index] : null;
			var isOptionalPrimitive = isOptionalPrimitiveFunctionArg(arg, typedArg, useCarrierOptionalAbi);
			var isNilCapablePrimitive = isOptionalPrimitive || isNullablePrimitiveParamType(arg.v.t, typedArg);
			registerOptionalPrimitiveParam(arg.v, isNilCapablePrimitive);
			params.push({
				name: localVarName(arg.v),
				typeName: isNilCapablePrimitive ? "any" : scalarGoType(arg.v.t)
			});
		}
		return params;
	}

	/**
		What: Detect an optional primitive method contract reached through a Haxe
		interface implemented by the generated class.

		Why: Haxe permits an implementation to choose its own non-null default value.
		The interface call therefore needs a nil-capable carrier so the selected
		implementation, rather than the static interface declaration, applies that
		default. Emitting the interface as `get(any)` and the implementation as
		`get(int)` also violates Go method-set identity.

		How: Walk the class's declared interface graph, inherited class contracts, and
		reachable subclasses that satisfy an interface through this inherited method.
		Match the source method name and select the carrier ABI only for that complete
		method-set family. `carrierContractIndex` names the project classes whose
		declared interface graph has the method name, so only those subclasses are
		walked; see `GoCarrierContractIndex`.
	**/
	function methodUsesCarrierOptionalAbi(classType:ClassType, methodName:String):Bool {
		function classDeclaresCarrierContract(root:ClassType):Bool {
			var visitedInterfaces = new Map<String, Bool>();

			function interfaceDeclaresCarrierMethod(interfaceType:ClassType):Bool {
				var interfaceName = fullClassName(interfaceType);
				if (visitedInterfaces.exists(interfaceName)) {
					return false;
				}
				visitedInterfaces.set(interfaceName, true);
				if (declaresOptionalArgumentMethod(interfaceType, methodName)) {
					return true;
				}
				for (entry in interfaceType.interfaces) {
					if (interfaceDeclaresCarrierMethod(entry.t.get())) {
						return true;
					}
				}
				return false;
			}

			function visitClass(current:ClassType):Bool {
				for (entry in current.interfaces) {
					if (interfaceDeclaresCarrierMethod(entry.t.get())) {
						return true;
					}
				}
				var superClass = projectSuperClass(current);
				return superClass != null && visitClass(superClass);
			}

			return visitClass(root);
		}

		if (classDeclaresCarrierContract(classType)) {
			return true;
		}

		// A subclass may implement an interface with a method inherited from a base
		// class that does not name the interface itself. Go method signatures are
		// attached to the defining receiver, so the inherited implementation must use
		// the same missing-argument carrier as the subclass interface method set.
		var ownerName = fullClassName(classType);
		for (candidate in carrierContractIndex.contractClasses(projectClasses, methodName)) {
			if (fullClassName(candidate) == ownerName) {
				continue;
			}
			var current:Null<ClassType> = candidate;
			while (current != null) {
				var definesMethod = false;
				for (field in current.fields.get()) {
					if (field.name == methodName) {
						switch (field.kind) {
							case FMethod(MethDynamic):
								null;
							case FMethod(_):
								definesMethod = true;
							case _:
						}
						break;
					}
				}
				if (definesMethod) {
					if (fullClassName(current) == ownerName) {
						return true;
					}
					break;
				}
				current = current.superClass == null ? null : current.superClass.t.get();
			}
		}
		return false;
	}

	/** True when a class's own field `methodName` is a function with an optional argument. */
	function declaresOptionalArgumentMethod(classType:ClassType, methodName:String):Bool {
		final path = GoTypeMapper.uniqueClassPath(classType);
		final key = path == null ? null : path + "#" + methodName;
		if (key != null) {
			final cached = optionalArgumentMethods.get(key);
			if (cached != null)
				return cached;
		}
		var declares = false;
		for (field in classType.fields.get()) {
			if (field.name != methodName) {
				continue;
			}
			switch (Context.follow(field.type)) {
				case TFun(args, _):
					for (arg in args) {
						if (arg.opt) {
							declares = true;
							break;
						}
					}
				case _:
			}
			if (declares)
				break;
		}
		if (key != null)
			optionalArgumentMethods.set(key, declares);
		return declares;
	}

	/**
		What: Apply implementation-owned non-null parameter defaults at function entry.

		Why: Haxe applies a parameter's default whenever the incoming value is null,
		not only when the argument is omitted, and the called implementation owns
		that default. An interface call does not know which override will receive
		the call, and a function value or a `null` String argument reaches the body
		as nil. The nil value must therefore reach the implementation before
		becoming its declared default value.

		How: For each parameter of `params` (the emitted Go parameters of `func`)
		whose Go type can hold nil, test the raw value before typed body lowering
		reads it, then replace nil with the implementation's typed default
		expression. Optional primitives reached through a carrier use `any`;
		String, enum, class and other reference parameters keep their ordinary
		nil-capable Go type. A parameter emitted as plain `int`, `float64` or `bool`
		cannot receive nil, so its callers select the default instead (see
		`lowerNullablePrimitiveArgForDefault`).
	**/
	function lowerParameterDefaultPrelude(func:TFunc, typedArgs:Array<{name:String, opt:Bool, t:Type}>, params:Array<GoParam>):Array<GoStmt> {
		var out = new Array<GoStmt>();
		for (index in 0...func.args.length) {
			var arg = func.args[index];
			var typedArg = index < typedArgs.length ? typedArgs[index] : null;
			if (typedArg == null || !typedArg.opt || arg.value == null || isGoNilDefaultValue(arg.value)) {
				continue;
			}
			var paramGoType = index < params.length ? params[index].typeName.render() : null;
			if (paramGoType == null || (paramGoType != "any" && !enumPayloadGoTypeCanBeNil(arg.v.t, paramGoType))) {
				continue;
			}
			var name = localVarName(arg.v);
			var defaultValue = materializeExprWithPrefix(lowerExprWithExpectedUpcast(arg.value, arg.v.t), arg.v.t).expr;
			out.push(GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, GoExpr.GoIdent(name), GoExpr.GoNil),
				[GoStmt.GoAssign(GoExpr.GoIdent(name), defaultValue)], null));
		}
		return out;
	}

	/**
		What: Lowers one Haxe function literal with an optional callable storage type.

		Why: A mutable function field can carry optional-parameter information that is
		not repeated by the literal's internal `TFunc`. Using only the literal type can
		emit `func(int)` into a `func(any)` field, while widening every named defaulted
		function would degrade unrelated direct Go APIs.

		How: When a target function type is known, use its argument list as the ABI
		authority; otherwise preserve the literal's own type. Function-body lowering
		continues to assert widened primitive values at their typed uses.
	**/
	function lowerFunctionLiteral(func:TFunc, ?functionType:Type):GoExpr {
		pushFunctionVarNameScope();
		var typedArgs = functionType == null ? null : typedFunctionArgs(functionType);
		var loweredParams = lowerFunctionParams(func, typedArgs, functionType != null);
		var resultType = func.t;
		var loweredResults = lowerFunctionResults(resultType);
		pushFunctionReturnType(resultType);
		var loweredBody = lowerFunctionBody(func.expr);
		loweredBody = lowerParameterDefaultPrelude(func, typedArgs == null ? typedFunctionArgs(func.t) : typedArgs, loweredParams).concat(loweredBody);
		popFunctionReturnType();
		popFunctionVarNameScope();
		var value = freshFunctionValue(GoExpr.GoFuncLiteral(loweredParams, loweredResults, loweredBody));
		var actualType = GoType.pointer(GoType.generic(GoType.qualified("hxrt", "Function"), [
			GoType.functionType([for (param in loweredParams) param.typeName], loweredResults)
		]));
		return functionType == null ? value : valueRecovery.convert(value, actualType, GoType.parse(typeToGoType(functionType)));
	}

	function buildFunctionInfo(func:TFunc):FunctionInfo {
		return {
			func: func,
			defaults: [for (arg in func.args) arg.value]
		};
	}

	function resolveConstructorInfo(classType:ClassType):Null<FunctionInfo> {
		if (classType.constructor == null) {
			return null;
		}
		var ctorExpr = classType.constructor.get().expr();
		var ctorFunc = unwrapFunction(ctorExpr);
		return ctorFunc == null ? null : buildFunctionInfo(ctorFunc);
	}

	/**
		What: Resolves one constructor parameter as emitted by the shared Go class.
		Why: Haxe has already validated concrete generic arguments, but a generated
		generic constructor keeps erased method signatures such as `next():any` inside
		the structural carrier. Adapting to the applied source type would violate that
		hidden Go ABI even though both outer values are `map[string]any`.
		How: Read the requested argument from the constructor's declared function type
		before class-generic substitution.
	**/
	function emittedConstructorParamType(classType:ClassType, index:Int):Null<Type> {
		if (classType.constructor == null) {
			return null;
		}
		return callParamType(classType.constructor.get().type, index);
	}

	/**
		What: Lowers one explicit or default constructor argument for its parameter type.
		Why: Constructors previously bypassed structural and prefix-aware expected-type
		coercion even though ordinary calls used it.
		How: Reuse `lowerStoredExprWithExpectedType` and materialize any ordered prefix into
		one expression suitable for the generated Go constructor call. A possibly-null
		argument for an Int, Float or Bool parameter with a default value selects that
		default when it is null (`lowerNullablePrimitiveArgForDefault`). An Int argument
		for a parameter that `typeParams` applies as Float is converted first, using
		the declared parameter as its storage (see `lowerIntToFloatSlot`). A nullable
		primitive value for an Int, Float or Bool parameter, and a `Dynamic` value for
		a typed parameter, is recovered from its Go `any` storage, as at returns and
		assignments (`recoverErasedValueForSlot`).
	**/
	function lowerConstructorArg(classType:ClassType, arg:TypedExpr, index:Int, ?typeParams:Array<Type>):GoExpr {
		var paramType = emittedConstructorParamType(classType, index);
		if (paramType == null) {
			return lowerExpr(arg).expr;
		}
		var ctorInfo = GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType)) ? null : resolveConstructorInfo(classType);
		if (ctorInfo != null && classType.constructor != null) {
			var ctorArgs = typedFunctionArgs(classType.constructor.get().type);
			var defaulted = lowerNullablePrimitiveArgForDefault(arg, index < ctorArgs.length ? ctorArgs[index] : null, false,
				index < ctorInfo.defaults.length ? ctorInfo.defaults[index] : null, value -> lowerConstructorArg(classType, value, index, typeParams));
			if (defaulted != null) {
				return defaulted;
			}
		}
		var appliedType = typeParams == null
			|| typeParams.length != classType.params.length ? paramType : TypeTools.applyTypeParameters(paramType, classType.params, typeParams);
		var widened = lowerIntToFloatSlot(arg, appliedType, paramType);
		if (widened != null) {
			return materializeExprWithPrefix(widened, appliedType).expr;
		}
		var stored = lowerStoredExprWithExpectedType(arg, paramType);
		return materializeExprWithPrefix(recoverErasedValueForSlot(arg, paramType, stored), paramType).expr;
	}

	function lowerFunctionResults(returnType:Type):Array<GoType> {
		if (isVoidType(returnType)) {
			return [];
		}
		// A public `Null<Int|Float|Bool>` result must retain the nil state in Go.
		// `Context.follow()` erases the Haxe `Null` wrapper inside scalarGoType(), so
		// select nil-capable storage before applying the ordinary scalar mapping.
		return [
			GoType.parse(GoTypeMapper.functionResultStorageGoType(returnType, classTypeNameForMappedType, enumTypeName))
		];
	}

	function lowerToStatements(expr:TypedExpr):Array<GoStmt> {
		var anonymousMutation = lowerAnonymousMutation(expr, false);
		if (anonymousMutation != null)
			return exprStatement(anonymousMutation.expr);
		return switch (expr.expr) {
			case TBlock(exprs):
				lowerBlock(exprs);
			case TMeta(_, inner):
				lowerToStatements(inner);
			case TParenthesis(inner):
				lowerToStatements(inner);
			// A checked cast used as a statement still throws for a value of another type.
			case TCast(_, _) if (isTestedCheckedCast(expr)):
				exprStatement(lowerExpr(expr).expr);
			case TCast(inner, _):
				lowerToStatements(inner);
			case TVar(variable, value):
				var variableName = localVarName(variable);
				var restIteratorCtorArg = restIteratorCtorArg(value);
				if (restIteratorCtorArg != null) {
					registerRestIterator(variableName);
					return lowerRestIteratorCtor(variableName, restIteratorCtorArg);
				}

				var functionValue = unwrapFunction(value);
				if (functionValue != null) {
					registerLocalFunction(variableName, functionValue);
				}
				var lambdaAlias = value == null ? null : lambdaIterableLowering.functionAliasName(value);
				if (lambdaAlias != null) {
					registerLocalLambdaAlias(variableName, lambdaAlias);
				}

				var needsCallableStorageAdapter = value != null
					&& (functionTypeHasOptionalArgs(value.t)
						|| (switch (Context.follow(variable.t)) {
							case TFun(_, _): true;
							case _: false;
						})
						|| !localNeverReassigned(variable)
						|| (functionTypeHasOptionalArgs(variable.t) && declaredStableFunctionValue(value) != null));
				var lowered = value == null ? null : (needsCallableStorageAdapter ? lowerStoredExprWithExpectedType(value,
					variable.t) : lowerExprWithExpectedUpcast(value, variable.t));
				var prefix = lowered == null ? [] : lowered.prefix;
				var loweredValue = lowered == null ? null : lowered.expr;
				if (value != null && loweredValue != null) {
					var valueKnownNonNullPrimitive = nonNullPrimitiveExprGoType(value) != null;
					loweredValue = coerceAnyExprToType(loweredValue, value.t, variable.t, !isSharedArrayElementExpr(value) && ((exprBackedByAny(value)
						&& !valueKnownNonNullPrimitive)
						|| shouldForceAnyCoerce(value.t, variable.t)));
				}
				var storageOverride = localArrayStorageOverrides.exists(variable.id) ? localArrayStorageOverrides.get(variable.id) : null;
				var goType = storageOverride == null ? valueStorageGoType(variable.t) : typeToGoType(storageOverride);
				// A proven non-null value narrows to the local's own primitive: an Int value
				// stored in a `Null<Float>` local is converted to float64 first.
				var narrowedStorageGoType = value == null
					|| nonNullPrimitiveExprGoType(value) == null ? null : nullablePrimitiveValueGoType(variable.t);
				// Keep storage narrowing local to immutable-after-declaration vars; reassigned
				// nullable primitives still need nil-capable storage for later writes.
				if (narrowedStorageGoType != null && isNullablePrimitiveType(variable.t) && localNeverReassigned(variable)) {
					goType = narrowedStorageGoType;
					registerNarrowedPrimitiveStorage(variable, narrowedStorageGoType);
				}
				var useShort = loweredValue != null
					&& !isNilExpr(loweredValue)
					&& goType != "any"
					&& !isInterfaceType(variable.t)
					&& !(needsCallableStorageAdapter && functionTypeUsesOptionalPrimitiveCarrier(variable.t));
				var decl = GoStmt.GoVarDecl(variableName, goType, loweredValue, useShort);
				var consume = GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(variableName));

				if (prefix.length > 0) {
					prefix.push(decl);
					prefix.push(consume);
					prefix;
				} else {
					[decl, consume];
				}
			case TBinop(op, left, right):
				switch (op) {
					case OpAssign:
						var indexedArrayAssign = lowerHaxeArrayIndexAssignStatements(left, right);
						if (indexedArrayAssign != null) {
							indexedArrayAssign;
						} else {
							var loweredRight = lowerReturnedExprWithExpectedType(right, assignmentStorageType(left), declaredAssignmentStorage(left, right));
							var assignmentValue = normalizeNativeStorageAssignment(left, loweredRight.expr);
							var lengthAssignStmts = lowerArrayLengthAssign(left, assignmentValue);
							var assignStmts = if (lengthAssignStmts != null) {
								lengthAssignStmts;
							} else {
								[GoStmt.GoAssign(lowerLValue(left), assignmentValue)];
							};
							if (loweredRight.prefix.length > 0) {
								loweredRight.prefix.concat(assignStmts);
							} else {
								assignStmts;
							}
						}
					case OpAssignOp(assignOp):
						var sharedArrayAssign = lowerHaxeArrayIndexAssignOpExpr(left, right, assignOp, expr.pos);
						if (sharedArrayAssign != null) {
							exprStatement(sharedArrayAssign.expr);
						} else {
							var loweredRight = lowerExprWithPrefix(right);
							var stringAppendFromSharedArray = isAdditionBinop(assignOp)
								&& (isStringType(left.t) || isStringType(right.t))
								&& isSharedArrayElementExpr(right);
							var rightExpr = stringAppendFromSharedArray ? lowerSharedArrayElementStorageExpr(right) : upcastIfNeeded(loweredRight.expr,
								right.t, left.t, right);
							if (!stringAppendFromSharedArray && isSharedArrayElementExpr(right)) {
								rightExpr = coerceStoredArrayElementExpr(rightExpr, left.t);
							}
							var targetExpr = lowerLValue(left);
							var leftValueExpr = normalizeNativeStorageAssignmentResult(left, targetExpr);
							var assignExpr = lowerAssignOpExpr(assignOp, leftValueExpr, rightExpr, left.t, right.t, expr.pos, stringAppendFromSharedArray);
							var assignStmt = GoStmt.GoAssign(targetExpr, normalizeNativeStorageAssignment(left, assignExpr));
							if (loweredRight.prefix.length > 0) {
								loweredRight.prefix.concat([assignStmt]);
							} else {
								[assignStmt];
							}
						}
					case _:
						exprStatement(lowerExpr(expr).expr);
				}
			case TIf(condition, thenBranch, elseBranch):
				var facts = conditionNonNullFacts(condition);
				var thenBody = lowerWithNonNullPrimitiveFacts(facts.thenFacts, function() return lowerToStatements(thenBranch));
				var elseBody = elseBranch == null ? null : lowerWithNonNullPrimitiveFacts(facts.elseFacts, function() return lowerToStatements(elseBranch));
					[GoStmt.GoIf(lowerConditionExpr(condition), thenBody, elseBody)];
			case TWhile(condition, body, normalWhile):
				if (normalWhile) {
					[lowerLoopStmt(lowerConditionExpr(condition), body)];
				} else {
					var firstPassVar = freshTempName("hx_do_first");
					var loweredCondition = lowerConditionExpr(condition);
					var loopCondition = GoExpr.GoBinary("||", GoExpr.GoIdent(firstPassVar), loweredCondition);
					var target:LoopBreakTarget = {label: null};
					loopBreakTargetScopes.push(target);
					var loopBody = [GoStmt.GoAssign(GoExpr.GoIdent(firstPassVar), GoExpr.GoBoolLiteral(false))].concat(lowerToStatements(body));
					loopBreakTargetScopes.pop();
					var loopStmt:GoStmt = GoStmt.GoWhile(loopCondition, loopBody);
					if (target.label != null) {
						loopStmt = GoStmt.GoLabeled(target.label, loopStmt);
					}
					[GoStmt.GoVarDecl(firstPassVar, null, GoExpr.GoBoolLiteral(true), true), loopStmt];
				}
			case TBreak:
				[GoStmt.GoBreak(switchDepth > 0 ? currentLoopBreakLabel() : null)];
			case TContinue:
				[GoStmt.GoContinue];
			case TUnop(op, postFix, value):
				switch (op) {
					case OpIncrement:
						var sharedArrayUnit = lowerHaxeArrayIndexUnitExpr(value, op, postFix, expr.pos);
						if (sharedArrayUnit != null) {
							exprStatement(sharedArrayUnit.expr);
						} else {
							var target = lowerLValue(value);
							[
								GoStmt.GoAssign(target, unitStepExpr(nullableNumericStorageRead(target, value.t), GoBinaryOperator.Add, value.t, expr.pos))
							];
						}
					case OpDecrement:
						var sharedArrayUnit = lowerHaxeArrayIndexUnitExpr(value, op, postFix, expr.pos);
						if (sharedArrayUnit != null) {
							exprStatement(sharedArrayUnit.expr);
						} else {
							var target = lowerLValue(value);
							[
								GoStmt.GoAssign(target, unitStepExpr(nullableNumericStorageRead(target, value.t), GoBinaryOperator.Subtract, value.t, expr.pos))
							];
						}
					case _:
						exprStatement(lowerExpr(expr).expr);
				}
			case TSwitch(value, cases, defaultExpr):
				[lowerSwitchStmt(value, cases, defaultExpr)];
			case TThrow(value):
				var loweredValue = lowerExprWithPrefix(value);
				loweredValue.prefix.concat([
					GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [exceptionSourceCall("thrown", loweredValue.expr)]))
				]).concat(nonVoidThrowFallbackReturnStmts());
			case TTry(tryExpr, catches):
				lowerTryCatchStmt(tryExpr, catches);
			case TReturn(value):
				// Arrow bodies can carry an implicit return around a block that already
				// returns explicitly. Preserve that escaping control flow as statements;
				// it never produces a value for the outer return to evaluate.
				if (value != null && exprContainsReturn(value) && exprAlwaysTerminates(value)) {
					return lowerToStatements(value);
				}
				var redirect = currentReturnRedirect();
				if (redirect != null) {
					var redirected = new Array<GoStmt>();
					if (value != null) {
						var loweredReturn = redirect.valueName != null
							&& redirect.valueType != null ? lowerReturnedExprWithExpectedType(value, redirect.valueType,
								redirect.valueType) : lowerExprWithPrefix(value);
						var returnExpr = loweredReturn.expr;
						redirected = redirected.concat(loweredReturn.prefix);
						if (redirect.valueName != null && redirect.valueType != null) {
							redirected.push(GoStmt.GoAssign(GoExpr.GoIdent(redirect.valueName), returnExpr));
						} else {
							redirected.push(GoStmt.GoExprStmt(returnExpr));
						}
					}
					redirected.push(GoStmt.GoAssign(GoExpr.GoIdent(redirect.flagName), GoExpr.GoBoolLiteral(true)));
					redirected.push(recordHaxeReturn(GoStmt.GoReturn(null), expr.pos));
					redirected;
				} else if (value == null) {
					[
						recordHaxeReturn(GoStmt.GoReturn(inConstructorReturnScope()
							&& currentFunctionReturnType() == null ? GoExpr.GoIdent("self") : null),
							expr.pos)
					];
				} else {
					var expectedReturnType = currentFunctionReturnType();
					var loweredReturn = expectedReturnType == null ? lowerExprWithPrefix(value) : lowerReturnedExprWithExpectedType(value, expectedReturnType,
						expectedReturnType);
					var returnExpr = loweredReturn.expr;
					var returnStmt = recordHaxeReturn(GoStmt.GoReturn(returnExpr), expr.pos);
					if (loweredReturn.prefix.length > 0) {
						loweredReturn.prefix.concat([returnStmt]);
					} else {
						[returnStmt];
					}
				}
			case TCall(callee, args):
				if (isSuperCtorCall(callee)) {
					[];
				} else if (nativeAnyMapSetTarget(callee) != null) {
					lowerNativeAnyMapSet(callee, args);
				} else if (matchNativeChanSend(callee, args) != null) {
					lowerNativeChanSendStmt(callee, args);
				} else {
					var arrayCall = asArrayMethodCall(callee);
					if (arrayCall != null && arrayCall.methodName == "push") {
						var site = lowerArrayMutationSite(arrayCall.target);
						var shouldMaskToByte = isBytesBufferStorageArray(arrayCall.target);
						var pushArgs = usesSharedArrayCarrier(arrayCall.target) ? [] : [site.tempExpr];
						var body = site.prefix.copy();
						for (arg in args) {
							var loweredArg = lowerArrayElementValueWithPrefix(arg, arrayCall.target.t);
							body = body.concat(loweredArg.prefix);
							var appendValue = loweredArg.expr;
							if (shouldMaskToByte) {
								appendValue = GoExpr.GoBinary("&", appendValue, GoExpr.GoIntLiteral(255));
							}
							pushArgs.push(appendValue);
						}
						if (usesSharedArrayCarrier(arrayCall.target)) {
							body.concat([
								GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Push"), pushArgs))
							]);
						} else {
							body.concat([
								GoStmt.GoAssign(site.tempExpr, GoExpr.GoCall(GoExpr.GoIdent("append"), pushArgs))
							]).concat(site.writeBack(site.tempExpr));
						}
					} else if (arrayCall != null && arrayCall.methodName == "pop") {
						var site = lowerArrayMutationSite(arrayCall.target);
						if (usesSharedArrayCarrier(arrayCall.target)) {
							site.prefix.concat([GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Pop"), []))]);
						} else {
							var lenExpr = GoExpr.GoCall(GoExpr.GoIdent("len"), [site.tempExpr]);
							site.prefix.concat([
								GoStmt.GoIf(GoExpr.GoBinary(">", lenExpr, GoExpr.GoIntLiteral(0)), [
									GoStmt.GoAssign(site.tempExpr, GoExpr.GoSlice(site.tempExpr, null, GoExpr.GoBinary("-", lenExpr, GoExpr.GoIntLiteral(1))))
								], null)
							]).concat(site.writeBack(site.tempExpr));
						}
					} else {
						exprStatement(lowerCall(callee, args, expr.t).expr);
					}
				}
			case _:
				exprStatement(lowerExpr(expr).expr);
		};
	}

	function exprStatement(expr:GoExpr):Array<GoStmt> {
		return switch (expr) {
			case GoExpr.GoCall(_, _) | GoExpr.GoVariadicCall(_, _):
				[GoStmt.GoExprStmt(expr)];
			case _:
				if (isNilExpr(expr)) {
					[];
				} else {
					[GoStmt.GoAssign(GoExpr.GoIdent("_"), expr)];
				}
		};
	}

	function fieldAccessName(access:FieldAccess):Null<String> {
		return switch (access) {
			case FInstance(_, _, field):
				field.get().name;
			case FAnon(field):
				field.get().name;
			case FDynamic(name):
				name;
			case _:
				null;
		};
	}

	function isBytesBufferStorageArray(target:TypedExpr):Bool {
		return switch (target.expr) {
			case TField(receiver, access):
				var fieldName = fieldAccessName(access);
				if (fieldName != "b") {
					false;
				} else {
					switch (Context.follow(receiver.t)) {
						case TInst(classRef, _): var classType = classRef.get(); classType.pack.join(".") == "haxe.io" && classType.name == "BytesBuffer";
						case _:
							false;
					}
				}
			case TMeta(_, inner):
				isBytesBufferStorageArray(inner);
			case TParenthesis(inner):
				isBytesBufferStorageArray(inner);
			case TCast(inner, _):
				isBytesBufferStorageArray(inner);
			case _:
				false;
		};
	}

	/**
		What: Lowers one indexed write through the shared portable Array carrier.
		Why: Direct Go indexing cannot grow sparse Haxe arrays and cannot update one
		shared header across aliases.
		How: Evaluate receiver, index, and value once in source order, then call the
		carrier's typed boundary method that owns null-filled growth.
	**/
	function lowerHaxeArrayIndexAssignStatements(left:TypedExpr, right:TypedExpr):Null<Array<GoStmt>> {
		return switch (left.expr) {
			case TArray(target, index) if (usesSharedArrayCarrier(target)):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				var loweredRight = lowerExprWithExpectedUpcast(right, left.t);
				var targetName = freshTempName("hx_array_target");
				var indexName = freshTempName("hx_array_index");
				var targetExpr = GoExpr.GoIdent(targetName);
				loweredTarget.prefix.concat([
					GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
				]).concat(loweredIndex.prefix).concat([
					GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(index, loweredIndex.expr), true)
					]).concat(loweredRight.prefix).concat([
					GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Set"), [GoExpr.GoIdent(indexName), loweredRight.expr]))
					]);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerHaxeArrayIndexAssignStatements(inner, right);
			case _:
				null;
		};
	}

	function lowerHaxeArrayIndexAssignExpr(left:TypedExpr, right:TypedExpr):Null<LoweredExpr> {
		return switch (left.expr) {
			case TArray(target, index) if (usesSharedArrayCarrier(target)):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				var loweredRight = lowerExprWithExpectedUpcast(right, left.t);
				var targetName = freshTempName("hx_array_target");
				var indexName = freshTempName("hx_array_index");
				var assigned = GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent(targetName), "Set"), [GoExpr.GoIdent(indexName), loweredRight.expr]);
				var result = coerceAnyExprToType(assigned, left.t, left.t, true);
				var prefix = loweredTarget.prefix.concat([
					GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
				]).concat(loweredIndex.prefix).concat([
					GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(index, loweredIndex.expr), true)
				]).concat(loweredRight.prefix);
				{
					expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(left.t)], prefix.concat([GoStmt.GoReturn(result)])), []),
					isStringLike: isStringType(left.t)
				};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerHaxeArrayIndexAssignExpr(inner, right);
			case _:
				null;
		};
	}

	/**
		What: Lowers a compound indexed mutation through the shared Array carrier.
		Why: A carrier pointer is not a Go indexable lvalue, and expanding the source
		operation with repeated receiver/index expressions would duplicate side effects.
		How: Capture receiver, index, and the current typed element in source order,
		then evaluate the right side once, compute the assigned value, store it through
		`Set`, and return that same value for expression-form assignments.
	**/
	function lowerHaxeArrayIndexAssignOpExpr(left:TypedExpr, right:TypedExpr, op:Binop, sourcePos:haxe.macro.Expr.Position):Null<LoweredExpr> {
		return switch (left.expr) {
			case TArray(target, index) if (usesSharedArrayCarrier(target)):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				var loweredRight = lowerExprWithPrefix(right);
				var targetName = freshTempName("hx_array_target");
				var indexName = freshTempName("hx_array_index");
				var currentName = freshTempName("hx_array_current");
				var assignedName = freshTempName("hx_array_assigned");
				var targetExpr = GoExpr.GoIdent(targetName);
				var indexExpr = GoExpr.GoIdent(indexName);
				var currentExpr = coerceStoredArrayElementExpr(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Get"), [indexExpr]), left.t);
				var stringAppendFromSharedArray = isAdditionBinop(op)
					&& (isStringType(left.t) || isStringType(right.t))
					&& isSharedArrayElementExpr(right);
				var rightExpr = stringAppendFromSharedArray ? lowerSharedArrayElementStorageExpr(right) : upcastIfNeeded(loweredRight.expr, right.t, left.t,
					right);
				if (!stringAppendFromSharedArray && isSharedArrayElementExpr(right)) {
					// An Int element added to a Float element is read as Int; the operator widens it.
					rightExpr = coerceStoredArrayElementExpr(rightExpr, isIntToFloatWidening(right.t, left.t) ? right.t : left.t);
				}
				var assignedExpr = lowerAssignOpExpr(op, GoExpr.GoIdent(currentName), rightExpr, left.t, right.t, sourcePos, stringAppendFromSharedArray);
				var resultGoType = valueStorageGoType(left.t);
				var body = loweredTarget.prefix.concat([
					GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
				]).concat(loweredIndex.prefix).concat([
					GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(index, loweredIndex.expr), true),
					GoStmt.GoVarDecl(currentName, resultGoType, currentExpr, false)
				]).concat(loweredRight.prefix).concat([
					GoStmt.GoVarDecl(assignedName, resultGoType, assignedExpr, false),
					GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Set"), [indexExpr, GoExpr.GoIdent(assignedName)])),
					GoStmt.GoReturn(GoExpr.GoIdent(assignedName))
				]);
				{
					expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [resultGoType], body), []),
					isStringLike: isStringType(left.t)
				};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerHaxeArrayIndexAssignOpExpr(inner, right, op, sourcePos);
			case _:
				null;
		};
	}

	/**
		What: Lowers prefix/postfix increment and decrement on one shared Array slot.
		Why: Unary mutation needs the same once-only receiver/index capture as compound
		assignment, plus the correct old-vs-new expression result.
		How: Read the typed element once, compute and store the next value through
		`Set`, then return the captured old value for postfix or the new value for prefix.
	**/
	function lowerHaxeArrayIndexUnitExpr(value:TypedExpr, op:Unop, postFix:Bool, sourcePos:haxe.macro.Expr.Position):Null<LoweredExpr> {
		return switch (value.expr) {
			case TArray(target, index) if (usesSharedArrayCarrier(target)):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				var targetName = freshTempName("hx_array_target");
				var indexName = freshTempName("hx_array_index");
				var currentName = freshTempName("hx_array_current");
				var nextName = freshTempName("hx_array_next");
				var targetExpr = GoExpr.GoIdent(targetName);
				var indexExpr = GoExpr.GoIdent(indexName);
				var storedExpr = GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Get"), [indexExpr]);
				// A `Null<Int>` element is stepped as a typed `int`, the operator's value type;
				// other element types keep their stored-element recovery.
				var currentExpr = isNullablePrimitiveType(value.t) ? nullableNumericStorageRead(storedExpr,
					value.t) : coerceStoredArrayElementExpr(storedExpr, value.t);
				var opSymbol = op == OpIncrement ? GoBinaryOperator.Add : GoBinaryOperator.Subtract;
				var resultGoType = typeToGoType(value.t);
				var body = loweredTarget.prefix.concat([
					GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
				]).concat(loweredIndex.prefix).concat([
					GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(index, loweredIndex.expr), true),
					GoStmt.GoVarDecl(currentName, resultGoType, currentExpr, false),
					GoStmt.GoVarDecl(nextName, resultGoType, unitStepExpr(GoExpr.GoIdent(currentName), opSymbol, value.t, sourcePos), false),
					GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Set"), [indexExpr, GoExpr.GoIdent(nextName)])),
					GoStmt.GoReturn(GoExpr.GoIdent(postFix ? currentName : nextName))
				]);
				{
					expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [resultGoType], body), []),
					isStringLike: false
				};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerHaxeArrayIndexUnitExpr(inner, op, postFix, sourcePos);
			case _:
				null;
		};
	}

	function lowerArrayLengthAssign(left:TypedExpr, rightExpr:GoExpr):Null<Array<GoStmt>> {
		return switch (left.expr) {
			case TField(target, access):
				var fieldName = fieldAccessName(access);
				if (fieldName != "length" || !isArrayType(target.t)) {
					null;
				} else {
					var targetExpr = lowerExpr(target).expr;
					if (usesSharedArrayCarrier(target)) {
						return [
							GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "SetLength"), [rightExpr]))
						];
					}
					var desiredLenName = freshTempName("hx_len");
					var zeroName = freshTempName("hx_zero");
					var desiredLen = GoExpr.GoIdent(desiredLenName);
					var currentLen = GoExpr.GoCall(GoExpr.GoIdent("len"), [targetExpr]);
					[
						GoStmt.GoVarDecl(desiredLenName, "int", rightExpr, true),
						GoStmt.GoIf(GoExpr.GoBinary("<", desiredLen, GoExpr.GoIntLiteral(0)), [GoStmt.GoAssign(desiredLen, GoExpr.GoIntLiteral(0))], null),
						GoStmt.GoIf(GoExpr.GoBinary("<=", desiredLen, currentLen),
							[GoStmt.GoAssign(targetExpr, GoExpr.GoSlice(targetExpr, null, desiredLen))], [
								GoStmt.GoVarDecl(zeroName, arrayElementGoType(target.t), null, false),
								GoStmt.GoWhile(GoExpr.GoBinary("<", GoExpr.GoCall(GoExpr.GoIdent("len"), [targetExpr]), desiredLen), [
									GoStmt.GoAssign(targetExpr, GoExpr.GoCall(GoExpr.GoIdent("append"), [targetExpr, GoExpr.GoIdent(zeroName)]))
								])
							])
					];
				}
			case _:
				null;
		};
	}

	function lowerFunctionBody(expr:TypedExpr):Array<GoStmt> {
		pushLocalScope();
		pushReturnRedirectMask();
		var firstReturn = haxeReturnStmts.length;
		var out = lowerToStatements(expr);
		var returnType = currentFunctionReturnType();
		if (returnType != null && !isVoidType(returnType) && endsWithTryReturnRedirect(out)) {
			out = out.concat(unreachableReturnFallbackStmts(returnType));
		}
		if (returnType != null && !isVoidType(returnType) && !GoTermination.endsInTerminatingStatement(out)) {
			out = out.concat([unreachableEndOfFunctionStmt()]);
		}
		requireOwnedHaxeReturns(firstReturn, out);
		popReturnRedirect();
		popLocalScope();
		return out;
	}

	/**
		What: The statement that ends a non-Void function body whose end Go cannot
		prove unreachable.

		Why: Haxe only accepts a non-Void function when every path returns or
		throws, so the end of its body is never reached. Go's own check is narrower:
		an exhaustive enum `switch` has no `default`, and `while (true)` prints as a
		`for` loop with a condition, so Go reports "missing return" for bodies that
		Haxe accepted.

		How: `lowerFunctionBody` adds this `panic` only when the lowered body does
		not already end in a Go terminating statement (`GoTermination`), so bodies
		that Go accepts keep their exact output. Only a value outside its Haxe type
		can reach it, such as an enum abstract value made with `cast` that matches
		no case; `--interp` returns null there, and Go stops instead.
	**/
	function unreachableEndOfFunctionStmt():GoStmt {
		return GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("panic"), [GoExpr.GoStringLiteral("unreachable")]));
	}

	/** Records a Go `return` that implements a Haxe `return` (directly or through a try redirect). */
	function recordHaxeReturn(stmt:GoStmt, pos:Position):GoStmt {
		haxeReturnStmts.push({stmt: stmt, pos: pos});
		return stmt;
	}

	/**
		What: Checks that every Haxe `return` lowered for one Go body is still part of
		that body's own statements.

		Why: Lowering builds statements bottom-up, and many value positions (call
		arguments, operands, conditions) run a sub-expression's statements inside a
		generated `func() T { ... }()`. A `return` captured there would leave only that
		closure: the program would continue with a wrong value instead of leaving the
		function. Failing at compile time is the only safe result.

		How: Each Go function body and each try/catch closure body that owns returns
		records the index of the first return lowered for it. When the body is
		complete, every later return must be reachable through statement nesting
		alone (if/switch/loop bodies), never inside an expression closure. Checked
		returns are then forgotten, so an enclosing body only checks its own.
	**/
	function requireOwnedHaxeReturns(firstReturn:Int, body:Array<GoStmt>):Void {
		if (haxeReturnStmts.length <= firstReturn)
			return;
		var owned = new Array<GoStmt>();
		collectStatementReturns(body, owned);
		for (index in firstReturn...haxeReturnStmts.length) {
			var record = haxeReturnStmts[index];
			// GoStmt values compare by identity here, so a structurally equal
			// return elsewhere in the body cannot hide a captured one.
			if (owned.indexOf(record.stmt) < 0)
				Context.fatalError("Unsupported return inside a value expression: haxe.go evaluates this expression inside a generated Go closure, "
					+ "so the return cannot leave the enclosing function. Assign the value to a local variable first.",
					record.pos);
		}
		haxeReturnStmts.resize(firstReturn);
	}

	function collectStatementReturns(stmts:Array<GoStmt>, out:Array<GoStmt>):Void {
		for (stmt in stmts) {
			switch (stmt) {
				case GoReturn(_) | GoReturnValues(_):
					out.push(stmt);
				case GoIf(_, thenBody, elseBody):
					collectStatementReturns(thenBody, out);
					if (elseBody != null)
						collectStatementReturns(elseBody, out);
				case GoSwitch(_, cases, defaultBody):
					for (entry in cases)
						collectStatementReturns(entry.body, out);
					if (defaultBody != null)
						collectStatementReturns(defaultBody, out);
				case GoTypeSwitch(_, _, cases, defaultBody):
					for (entry in cases)
						collectStatementReturns(entry.body, out);
					if (defaultBody != null)
						collectStatementReturns(defaultBody, out);
				case GoSelect(cases):
					for (entry in cases)
						collectStatementReturns(entry.body, out);
				case GoWhile(_, body) | GoFor(_, _, _, body) | GoRangeStmt(_, _, _, _, body):
					collectStatementReturns(body, out);
				case GoLabeled(_, inner):
					collectStatementReturns([inner], out);
				case _:
			}
		}
	}

	/**
		What: Lowers a value-producing branch against its callable result signature.
		Why: Branch temporaries must preserve optional arguments and result-discard
		conversions just like fields and returns, before Go checks the assignment.
		How: Route callable branches through the common stored-value adapter and keep
		the existing expression lowering for other result types.
	**/
	function lowerCallableBranch(expr:TypedExpr, resultType:Type, fallback:Void->LoweredExprWithPrefix):LoweredExprWithPrefix {
		return switch (Context.follow(resultType)) {
			case TFun(_, _): lowerStoredExprWithExpectedType(expr, resultType);
			case _: fallback();
		};
	}

	function lowerSwitchStmt(value:TypedExpr, cases:Array<{values:Array<TypedExpr>, expr:TypedExpr}>, defaultExpr:Null<TypedExpr>):GoStmt {
		var stringSwitch = GoTypeMapper.isStringSwitchType(value.t);
		var loweredCases = new Array<GoSwitchCase>();
		for (caseEntry in cases) {
			loweredCases.push({
				values: [
					for (caseValue in caseEntry.values)
						stringSwitch ? lowerStringComparableExpr(caseValue) : lowerExpr(caseValue).expr
				],
				body: lowerInSwitchContext(function() return lowerToStatements(caseEntry.expr))
			});
		}

		return GoStmt.GoSwitch(stringSwitch ? lowerStringComparableExpr(value) : lowerExpr(value).expr, loweredCases,
			defaultExpr == null ? null : lowerInSwitchContext(function() return lowerToStatements(defaultExpr)));
	}

	function lowerSwitchExpr(value:TypedExpr, cases:Array<{values:Array<TypedExpr>, expr:TypedExpr}>, defaultExpr:Null<TypedExpr>,
			resultType:Type):LoweredExprWithPrefix {
		var temp = freshTempName("hx_switch");
		var stringSwitch = GoTypeMapper.isStringSwitchType(value.t);
		var loweredCases = new Array<GoSwitchCase>();

		for (caseEntry in cases) {
			loweredCases.push({
				values: [
					for (caseValue in caseEntry.values)
						stringSwitch ? lowerStringComparableExpr(caseValue) : lowerExpr(caseValue).expr
				],
				body: lowerSwitchValueBranch(caseEntry.expr, resultType, temp)
			});
		}

		var defaultBody:Null<Array<GoStmt>> = null;
		if (defaultExpr != null) {
			defaultBody = lowerSwitchValueBranch(defaultExpr, resultType, temp);
		}

		return {
			prefix: [
				GoStmt.GoVarDecl(temp, valueStorageGoType(resultType), null, false),
				GoStmt.GoSwitch(stringSwitch ? lowerStringComparableExpr(value) : lowerExpr(value).expr, loweredCases, defaultBody)
			],
			expr: GoExpr.GoIdent(temp),
			isStringLike: isStringType(resultType)
		};
	}

	/**
		What: Lowers one branch of a value-producing switch into statements.

		Why: Haxe permits a case to return from the enclosing function, or to break or
		continue the enclosing loop, instead of producing the switch value. Treating
		that exit as an ordinary value asks the expression lowerer to compile control
		flow and fails before Go is emitted.

		How: Preserve a leaving branch as statements (`break` still targets the loop
		label because the branch is lowered in switch context). Every branch that can
		produce a value is projected through the shared expected-type path before it
		enters the existing typed temporary assignment.
	**/
	function lowerSwitchValueBranch(expr:TypedExpr, resultType:Type, temp:String):Array<GoStmt> {
		if (valueBranchLeaves(expr))
			return lowerInSwitchContext(function() return lowerToStatements(expr));
		var lowered = lowerInSwitchContext(function() return lowerCallableBranch(expr, resultType,
			function() return lowerExprWithExpectedUpcast(expr, resultType, resultType)));
		return lowered.prefix.concat([GoStmt.GoAssign(GoExpr.GoIdent(temp), lowered.expr)]);
	}

	/**
		What: Detects a value branch whose final operation is `return`, `break` or
		`continue`, so the branch never produces a value.

		Why: The typer can wrap a source-level exit in transparent nodes or a block,
		and a guarded case (`case A if (cond): return x;`) arrives as a value `if`
		whose taken branch exits. Testing only the outer expression misses both.

		How: Follow only transparent wrappers and the final block expression. Earlier
		conditional exits still fall through to a real branch value and remain false.
		A branch that ends in `throw` also stays false: the typed throw lowering
		already gives it the expected result type.
	**/
	function valueBranchLeaves(expr:TypedExpr):Bool {
		return switch expr.expr {
			case TReturn(_) | TBreak | TContinue: true;
			case TBlock(exprs): exprs.length > 0 && valueBranchLeaves(exprs[exprs.length - 1]);
			case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _): valueBranchLeaves(inner);
			case _: false;
		};
	}

	function lowerStringComparableExpr(expr:TypedExpr):GoExpr {
		return GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [lowerExpr(expr).expr]));
	}

	function lowerLoopStmt(condition:GoExpr, body:TypedExpr):GoStmt {
		var target:LoopBreakTarget = {label: null};
		loopBreakTargetScopes.push(target);
		var bodyStmts = lowerToStatements(body);
		loopBreakTargetScopes.pop();
		var loopStmt:GoStmt = GoStmt.GoWhile(condition, bodyStmts);
		if (target.label != null) {
			return GoStmt.GoLabeled(target.label, loopStmt);
		}
		return loopStmt;
	}

	function lowerInSwitchContext<T>(lower:Void->T):T {
		switchDepth++;
		var out = lower();
		switchDepth--;
		return out;
	}

	function currentLoopBreakLabel():Null<String> {
		if (loopBreakTargetScopes.length == 0) {
			return null;
		}
		var target = loopBreakTargetScopes[loopBreakTargetScopes.length - 1];
		if (target.label == null) {
			target.label = freshTempName("hx_loop");
		}
		return target.label;
	}

	/**
		What: Recovers a boolean at a control-flow condition boundary.
		Why: Optional boolean fields retain nil-capable storage, but Go conditions
		require bool and Haxe treats an absent boolean as false in this context.
		How: Reuse typed primitive recovery and keep expression prefixes inside the
		condition so loops preserve their evaluation order and frequency.
	**/
	function lowerConditionExpr(condition:TypedExpr):GoExpr {
		var boolType = Context.getType("Bool");
		return materializeExprWithPrefix(lowerConditionWithPrefix(condition), boolType).expr;
	}

	/**
		What: Lowers the condition of an `if`, `while`, `do`-`while` or `?:`.
		Why: A `Dynamic` condition (a local, a field or a call result) is Go
		`any`, which Go does not accept as a condition. `--interp` and neko take
		the branch only for the Bool `true`; null, `false` and every other value
		(Int `1`, a String) do not take it.
		How: A `Dynamic` condition calls `hxrt.DynamicIsTrue`; any other
		condition keeps the typed Bool recovery.
	**/
	function lowerConditionWithPrefix(condition:TypedExpr):LoweredExprWithPrefix {
		if (!isDynamicOperand(condition))
			return lowerReturnedExprWithExpectedType(condition, Context.getType("Bool"));
		var lowered = lowerExprWithPrefix(asDynamicOperand(condition));
		return {prefix: lowered.prefix, expr: dynamicTruthExpr(lowered.expr), isStringLike: false};
	}

	function lowerIfExpr(condition:TypedExpr, thenBranch:TypedExpr, elseBranch:Null<TypedExpr>, resultType:Type):LoweredExprWithPrefix {
		var elseExpr = elseBranch;
		if (elseExpr == null) {
			Context.fatalError("If-expression requires an else branch", condition.pos);
		}

		var loweredCondition = lowerConditionWithPrefix(condition);
		var facts = conditionNonNullFacts(condition);
		var thenLeaves = valueBranchLeaves(thenBranch);
		var elseLeaves = valueBranchLeaves(elseExpr);
		var loweredThen = lowerWithNonNullPrimitiveFacts(facts.thenFacts, function() return lowerIfValueBranch(thenBranch, thenLeaves, resultType));
		var loweredElse = lowerWithNonNullPrimitiveFacts(facts.elseFacts, function() return lowerIfValueBranch(elseExpr, elseLeaves, resultType));
		var temp = freshTempName("hx_if");
		var loweredThenValue = loweredThen.expr;
		var loweredElseValue = loweredElse.expr;
		var thenKnownNonNullPrimitive = nonNullPrimitiveExprGoTypeWithFacts(thenBranch, facts.thenFacts) != null;
		var elseKnownNonNullPrimitive = nonNullPrimitiveExprGoTypeWithFacts(elseExpr, facts.elseFacts) != null;
		if (!thenLeaves)
			loweredThenValue = coerceAnyExprToType(loweredThenValue, thenBranch.t, resultType, !thenKnownNonNullPrimitive && (exprBackedByAny(thenBranch)
				|| shouldForceAnyCoerce(thenBranch.t, resultType)));
		if (!elseLeaves)
			loweredElseValue = coerceAnyExprToType(loweredElseValue, elseExpr.t, resultType, !elseKnownNonNullPrimitive && (exprBackedByAny(elseExpr)
				|| shouldForceAnyCoerce(elseExpr.t, resultType)));

		var prefix = [GoStmt.GoVarDecl(temp, valueStorageGoType(resultType), null, false)].concat(loweredCondition.prefix);
		var thenBody = thenLeaves ? loweredThen.prefix : loweredThen.prefix.concat([GoStmt.GoAssign(GoExpr.GoIdent(temp), loweredThenValue)]);
		var elseBody = elseLeaves ? loweredElse.prefix : loweredElse.prefix.concat([GoStmt.GoAssign(GoExpr.GoIdent(temp), loweredElseValue)]);

		prefix.push(GoStmt.GoIf(loweredCondition.expr, thenBody, elseBody));

		return {
			prefix: prefix,
			expr: GoExpr.GoIdent(temp),
			isStringLike: isStringType(resultType)
		};
	}

	/**
		What: Lowers one branch of a value `if`, either as a value or, when it leaves
		through `return`, `break` or `continue`, as statements.

		Why: A leaving branch has no value to store. Its statements must run in place
		so the exit happens before the rest of the enclosing statement. Haxe also
		lowers a guarded switch case (`case A if (cond): return x;`) to this shape.

		How: A leaving branch keeps its statements in `prefix`; its placeholder `expr`
		is never read because the caller skips the temporary assignment.
	**/
	function lowerIfValueBranch(branch:TypedExpr, leaves:Bool, resultType:Type):LoweredExprWithPrefix {
		if (leaves)
			return {prefix: lowerToStatements(branch), expr: GoExpr.GoNil, isStringLike: false};
		return lowerCallableBranch(branch, resultType, function() return lowerExprWithExpectedUpcast(branch, resultType, resultType));
	}

	/** Resolve source-owned exception policy through the normal stdlib discovery queue. */
	function exceptionSourceCall(member:String, value:GoExpr):GoExpr {
		requireSourceOwnedStdlibClass("haxe.Exception");
		var owner = classFromType(Context.getType("haxe.Exception"));
		if (owner == null)
			Context.fatalError("Missing source-owned exception class", Context.currentPos());
		return GoExpr.GoCall(GoExpr.GoIdent(staticSymbol(owner, member)), [value]);
	}

	/**
		What: Calls one member of the staged `Reflect` class from lowered code.
		Why: Haxe gives a field read or write on a `Dynamic` receiver the meaning of
		`Reflect.field` or `Reflect.setField`. Calling that staged member reuses its
		lookup order and generated-member adapters instead of adding a second
		compiler-owned dynamic field mechanism.
		How: Record the usage as a source call to the member would, so the class and
		its metadata adapters are emitted, then call the member's static symbol.
		Dead-code elimination runs before this lowering. The staged members keep
		themselves with `@:ifFeature` for every access that Haxe reports as dynamic;
		report any other access here, at its source position, instead of emitting
		Go that calls a removed function.
	**/
	function reflectSourceCall(member:String, arguments:Array<GoExpr>, pos:Position):GoExpr {
		var owner = classFromType(Context.getType("Reflect"));
		if (owner == null)
			Context.fatalError("Missing source-owned Reflect class", pos);
		if (owner.statics.get().filter(field -> field.name == member).length == 0) {
			final removed = "Reflect." + member;
			Context.error('Dead-code elimination removed $removed, which this dynamic field access needs. '
				+ "Haxe reports this access as a structural read when the value's type is a typedef of Dynamic or nullable Dynamic. "
				+ 'Type the value as Dynamic, or add --macro keep(\'$removed\').',
				pos);
		}
		noteStaticStdlibFieldUsage(owner, member, pos);
		return GoExpr.GoCall(GoExpr.GoIdent(staticSymbol(owner, member)), arguments);
	}

	/**
		Preserve ordered catches with separate exception and payload views. The
		frontend supplies raw catch nodes, so both statement and expression paths
		must use the same conversion, nominal ancestry and typed recovery rules.
	 */
	function lowerCatchDispatch(caughtName:String, catches:Array<{variable:TVar, body:Array<GoStmt>}>):Array<GoStmt> {
		var raw = GoExpr.GoIdent(caughtName);
		var exceptionName = freshTempName("hx_exception");
		var payloadName = freshTempName("hx_payload");
		var prefix = [
			GoStmt.GoVarDecl(exceptionName, null, exceptionSourceCall("caught", raw), true),
			GoStmt.GoVarDecl(payloadName, null, exceptionSourceCall("catchValue", raw), true),
			GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(exceptionName)),
			GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(payloadName))
		];
		var next = [GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [raw]))];
		var index = catches.length;
		while (index-- > 0) {
			var entry = catches[index];
			var type = entry.variable.t;
			var name = localVarName(entry.variable);
			var owner = classFromType(type);
			var isException = isHaxeExceptionFamilyType(type);
			var input = GoExpr.GoIdent(isException ? exceptionName : payloadName);
			var wildcard = isDynamicCatchType(type) || isHaxeExceptionType(type) || typeToGoType(type) == "any";
			var value = lowerNullableAwareTypeAssertExpr(input, type);
			var body = [
				GoStmt.GoVarDecl(name, typeToGoType(type), value, false),
				GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(name))
			].concat(entry.body);
			if (wildcard) {
				next = body;
			} else {
				var condition = owner != null
					&& !owner.isExtern ? stdIsOfTypeClassExpr(input, TDynamic(null), owner) : stdIsOfTypeTypeSwitch(input, [typeToGoType(type)]);
				next = [GoStmt.GoIf(condition, body, next)];
			}
		}
		return prefix.concat(next);
	}

	function lowerTryCatchStmt(tryExpr:TypedExpr, catches:Array<{v:TVar, expr:TypedExpr}>):Array<GoStmt> {
		var route = openTryReturnRoute(tryExpr, catches);
		var redirect = route == null ? null : route.redirect;
		var redirectPrefix = route == null ? new Array<GoStmt>() : route.declarations;

		if (catches.length == 0) {
			var tryBody = lowerStatementsWithReturnType(tryExpr, voidType(), redirect);
			var out = redirectPrefix.concat([GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], tryBody), []))]);
			if (route != null) {
				out.push(closeTryReturnRoute(route, tryExpr.pos));
			}
			return out;
		}

		var caughtName = freshTempName("hx_caught");
		var catchBody = lowerCatchDispatch(caughtName, [
			for (entry in catches)
				{
					variable: entry.v,
					body: lowerStatementsWithReturnType(entry.expr, voidType(), redirect)
				}
		]);

		var out = redirectPrefix.concat([
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.TryCatch"), [
				GoExpr.GoFuncLiteral([], [], lowerStatementsWithReturnType(tryExpr, voidType(), redirect)),
				GoExpr.GoFuncLiteral([
					{
						name: caughtName,
						typeName: "any"
					}
				], [], catchBody)
			]))
		]);
		if (route != null) {
			out.push(closeTryReturnRoute(route, tryExpr.pos));
		}
		return out;
	}

	/**
		What: Chooses how a `return` inside a try/catch reaches the enclosing function.

		Why: Try and catch bodies run as Go closures, so a Haxe `return` there records
		its value, sets a flag and leaves the closure. A try inside another try body is
		already in a closure: a second flag would only leave the outer closure and the
		returned value would be lost.

		How: Return null when the try has no `return`. The outermost try declares the
		flag and (for a non-Void function) the value slot. A try nested inside an
		active redirect reuses it and declares nothing.
	**/
	function openTryReturnRoute(tryExpr:TypedExpr, catches:Array<{v:TVar, expr:TypedExpr}>):Null<TryReturnRoute> {
		var outerReturnType = currentFunctionReturnType();
		if (outerReturnType == null || !tryCatchContainsReturn(tryExpr, catches)) {
			return null;
		}
		var active = currentReturnRedirect();
		if (active != null) {
			return {redirect: active, declarations: [], nested: true};
		}
		var flagName = freshTempName("hx_try_return");
		var valueName:Null<String> = null;
		var valueType:Null<Type> = null;
		var declarations = [GoStmt.GoVarDecl(flagName, "bool", GoExpr.GoBoolLiteral(false), true)];
		if (!isVoidType(outerReturnType)) {
			valueName = freshTempName("hx_try_value");
			valueType = outerReturnType;
			declarations.push(GoStmt.GoVarDecl(valueName, typeToGoType(outerReturnType), null, false));
		}
		return {
			redirect: {
				flagName: flagName,
				valueName: valueName,
				valueType: valueType
			},
			declarations: declarations,
			nested: false
		};
	}

	/**
		What: The statement that runs after a try/catch whose closures may have returned.
		How: The outermost try returns the recorded value from the function. A nested
		try only leaves its enclosing closure; the outermost check then returns.
	**/
	function closeTryReturnRoute(route:TryReturnRoute, pos:Position):GoStmt {
		var valueName = route.nested ? null : route.redirect.valueName;
		var returnStmt = valueName == null ? GoStmt.GoReturn(null) : GoStmt.GoReturn(GoExpr.GoIdent(valueName));
		return GoStmt.GoIf(GoExpr.GoIdent(route.redirect.flagName), [recordHaxeReturn(returnStmt, pos)], null);
	}

	function tryCatchContainsReturn(tryExpr:TypedExpr, catches:Array<{v:TVar, expr:TypedExpr}>):Bool {
		if (exprContainsReturn(tryExpr)) {
			return true;
		}
		for (catchEntry in catches) {
			if (exprContainsReturn(catchEntry.expr)) {
				return true;
			}
		}
		return false;
	}

	/**
		What: Detects a function whose final lowered statement is its try return bridge.
		Why: Equivalent class and module-level Haxe functions have different typed-AST
		wrappers, while the compiler-owned Go bridge shape is stable for both.
		How: Match only the generated terminal guard and its compiler-owned flag name;
		earlier try/catch statements retain their normal continuation unchanged.
	**/
	function endsWithTryReturnRedirect(statements:Array<GoStmt>):Bool {
		if (statements.length == 0) {
			return false;
		}
		return switch (statements[statements.length - 1]) {
			case GoIf(GoIdent(flagName), _, null): StringTools.startsWith(flagName, "hx_try_return_");
			case _: false;
		};
	}

	function unreachableReturnFallbackStmts(returnType:Null<Type>):Array<GoStmt> {
		if (returnType == null || isVoidType(returnType)) {
			return [GoStmt.GoReturn(null)];
		}
		var zeroName = freshTempName("hx_try_zero");
		return [
			GoStmt.GoVarDecl(zeroName, valueStorageGoType(returnType), null, false),
			GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
		];
	}

	function exprContainsReturn(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TReturn(_):
				true;
			case TFunction(_):
				false;
			case TMeta(_, inner):
				exprContainsReturn(inner);
			case TParenthesis(inner):
				exprContainsReturn(inner);
			case TCast(inner, _):
				exprContainsReturn(inner);
			case TEnumIndex(inner):
				exprContainsReturn(inner);
			case TEnumParameter(target, _, _):
				exprContainsReturn(target);
			case TVar(_, value): value != null && exprContainsReturn(value);
			case TArray(target, index): exprContainsReturn(target) || exprContainsReturn(index);
			case TBinop(_, left, right): exprContainsReturn(left) || exprContainsReturn(right);
			case TUnop(_, _, value):
				exprContainsReturn(value);
			case TField(target, _):
				exprContainsReturn(target);
			case TNew(_, _, args):
				var hasReturn = false;
				for (arg in args) {
					if (exprContainsReturn(arg)) {
						hasReturn = true;
						break;
					}
				}
				hasReturn;
			case TCall(callee, args):
				if (exprContainsReturn(callee)) {
					true;
				} else {
					var hasReturn = false;
					for (arg in args) {
						if (exprContainsReturn(arg)) {
							hasReturn = true;
							break;
						}
					}
					hasReturn;
				}
			case TObjectDecl(fields):
				var hasReturn = false;
				for (field in fields) {
					if (exprContainsReturn(field.expr)) {
						hasReturn = true;
						break;
					}
				}
				hasReturn;
			case TArrayDecl(values):
				var hasReturn = false;
				for (value in values) {
					if (exprContainsReturn(value)) {
						hasReturn = true;
						break;
					}
				}
				hasReturn;
			case TBlock(exprs):
				var hasReturn = false;
				for (inner in exprs) {
					if (exprContainsReturn(inner)) {
						hasReturn = true;
						break;
					}
				}
				hasReturn;
			case TIf(condition, thenBranch, elseBranch): exprContainsReturn(condition) || exprContainsReturn(thenBranch) || (elseBranch != null
					&& exprContainsReturn(elseBranch));
			case TSwitch(value, cases, defaultExpr):
				if (exprContainsReturn(value)) {
					true;
				} else {
					var hasReturn = false;
					for (caseEntry in cases) {
						for (caseValue in caseEntry.values) {
							if (exprContainsReturn(caseValue)) {
								hasReturn = true;
								break;
							}
						}
						if (hasReturn || exprContainsReturn(caseEntry.expr)) {
							hasReturn = true;
							break;
						}
					}
					hasReturn || (defaultExpr != null && exprContainsReturn(defaultExpr))
					;
				}
			case TWhile(condition, body, _): exprContainsReturn(condition) || exprContainsReturn(body);
			case TFor(_, iterator, body): exprContainsReturn(iterator) || exprContainsReturn(body);
			case TTry(innerTry, innerCatches):
				if (exprContainsReturn(innerTry)) {
					true;
				} else {
					var hasReturn = false;
					for (catchEntry in innerCatches) {
						if (exprContainsReturn(catchEntry.expr)) {
							hasReturn = true;
							break;
						}
					}
					hasReturn;
				}
			case TThrow(value):
				exprContainsReturn(value);
			case TConst(_):
				false;
			case TLocal(_):
				false;
			case TIdent(_):
				false;
			case TTypeExpr(_):
				false;
			case TBreak:
				false;
			case TContinue:
				false;
		};
	}

	function lowerTryCatchExpr(tryExpr:TypedExpr, catches:Array<{v:TVar, expr:TypedExpr}>, resultType:Type):LoweredExprWithPrefix {
		var temp = freshTempName("hx_try");
		var route = openTryReturnRoute(tryExpr, catches);
		var tempExpr = GoExpr.GoIdent(temp);
		var tryBody = lowerTryValueBody(tryExpr, resultType, tempExpr, route);

		var tryCall = if (catches.length == 0) {
			GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], tryBody), []);
		} else {
			var caughtName = freshTempName("hx_caught");
			var catchBody = lowerCatchDispatch(caughtName, [
				for (entry in catches)
					{variable: entry.v, body: lowerTryValueBody(entry.expr, resultType, tempExpr, route)}
			]);
			GoExpr.GoCall(GoExpr.GoIdent("hxrt.TryCatch"), [
				GoExpr.GoFuncLiteral([], [], tryBody),
				GoExpr.GoFuncLiteral([
					{
						name: caughtName,
						typeName: "any"
					}
				], [], catchBody)
			]);
		};

		var prefix = [GoStmt.GoVarDecl(temp, valueStorageGoType(resultType), null, false)];
		if (route != null) {
			prefix = prefix.concat(route.declarations);
		}
		prefix.push(GoStmt.GoExprStmt(tryCall));
		if (route != null) {
			prefix.push(closeTryReturnRoute(route, tryExpr.pos));
		}
		return {
			prefix: prefix,
			expr: tempExpr,
			isStringLike: isStringType(resultType)
		};
	}

	/**
		What: Lowers the try body or one catch body of a value `try` into the
		statements of its Go closure.

		Why: The closure stores the branch value in the shared temporary. When the try
		contains a Haxe `return` (`final x = try f() catch (e:Dynamic) return 0;`),
		a plain Go `return` would leave only the closure, so the closure must use the
		same return route as a statement try.

		How: Without a route the value lowering is unchanged. With a route, the body
		is lowered as a Void closure with the redirect active; a branch that leaves
		is lowered as statements instead of a value. The closure owns the returns
		lowered inside it.
	**/
	function lowerTryValueBody(branch:TypedExpr, resultType:Type, tempExpr:GoExpr, route:Null<TryReturnRoute>):Array<GoStmt> {
		if (route == null) {
			var lowered = lowerCallableBranch(branch, resultType, function() return lowerExprWithExpectedUpcast(branch, resultType, resultType));
			return lowered.prefix.concat([GoStmt.GoAssign(tempExpr, lowered.expr)]);
		}
		pushFunctionReturnType(voidType());
		pushReturnRedirect(route.redirect);
		var firstReturn = haxeReturnStmts.length;
		var body = if (valueBranchLeaves(branch)) {
			lowerToStatements(branch);
		} else {
			var lowered = lowerCallableBranch(branch, resultType, function() return lowerExprWithExpectedUpcast(branch, resultType, resultType));
			lowered.prefix.concat([GoStmt.GoAssign(tempExpr, lowered.expr)]);
		};
		requireOwnedHaxeReturns(firstReturn, body);
		popReturnRedirect();
		popFunctionReturnType();
		return body;
	}

	function lowerObjectDeclExpr(fields:Array<{name:String, expr:TypedExpr}>):LoweredExprWithPrefix {
		var temp = freshTempName("hx_obj");
		var objectType = GoType.map(GoType.builtin(GoBuiltinType.StringType), GoType.builtin(GoBuiltinType.AnyType));
		var prefix = [
			GoStmt.GoVarDecl(temp, objectType, GoExpr.GoCompositeLiteral(objectType, []), true)
		];
		var targetExpr = GoExpr.GoIdent(temp);

		for (field in fields) {
			var loweredValue = lowerExprWithPrefix(field.expr);
			prefix = prefix.concat(loweredValue.prefix);
			prefix.push(GoStmt.GoAssign(GoExpr.GoIndex(targetExpr, GoExpr.GoStringLiteral(field.name)), loweredValue.expr));
		}

		return {
			prefix: prefix,
			expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousFromMap"), [targetExpr]),
			isStringLike: false
		};
	}

	/**
		What: Lowers a statement block while retaining local and continuation facts.
		Why: A throw inside any non-final statement has later generated code, so adding
		a synthetic function return there can use the wrong type after inline expansion.
		How: Suppress throw fallbacks only before the final statement; terminal throws
		still receive the enclosing function's required Go zero return.
	**/
	function lowerBlock(exprs:Array<TypedExpr>):Array<GoStmt> {
		var goSelectStmts = tryLowerGoSelectBlock(exprs);
		if (goSelectStmts != null) {
			return goSelectStmts;
		}
		pushLocalScope();
		var out = new Array<GoStmt>();
		var appliedNonNullFacts = new Map<Int, Null<String>>();
		for (index in 0...exprs.length) {
			var inner = exprs[index];
			registerBlockLocalReassignmentInfo(inner, exprs, index);
			var loweredInner = index < exprs.length - 1 ? withoutThrowFallback(function() return lowerToStatements(inner)) : lowerToStatements(inner);
			out = out.concat(loweredInner);
			var continuingFacts = continuingNonNullPrimitiveFactsAfterGuard(inner, exprs, index);
			for (fact in continuingFacts) {
				var scope = currentNonNullPrimitiveLocalScope();
				if (scope != null) {
					if (!appliedNonNullFacts.exists(fact.variable.id)) {
						appliedNonNullFacts.set(fact.variable.id, scope.exists(fact.variable.id) ? scope.get(fact.variable.id) : null);
					}
					scope.set(fact.variable.id, fact.goType);
				}
			}
		}
		restoreBlockNonNullPrimitiveFacts(appliedNonNullFacts);
		popLocalScope();
		return out;
	}

	function restoreBlockNonNullPrimitiveFacts(previous:Map<Int, Null<String>>):Void {
		var scope = currentNonNullPrimitiveLocalScope();
		if (scope == null) {
			return;
		}
		for (variableId => old in previous) {
			if (old == null) {
				scope.remove(variableId);
			} else {
				scope.set(variableId, old);
			}
		}
	}

	/**
		What: Lowers a `go.Select.run(...)` macro-expanded marker block directly into
		a structured `GoStmt.GoSelect` statement.

		Why: Go `select` needs real native channel send/receive/comma-ok/default
		clauses with unbiased runtime selection and blocking waits, without raw
		`__go__` injection or `reflect.Select` fallback.

		How: Recognizes the `__selectBegin()` .. `__selectEnd()` marker block emitted
		by `GoSelectMacro`, lowers the single-evaluation prefix bindings in source
		order, extracts nil-safe typed native Go channels (`chan T` when specialized,
		`chan any` otherwise), and builds `GoStmt.GoSelect` with `switchDepth++` so
		Haxe `break` inside an arm continues to target any enclosing Haxe loop.
	**/
	function tryLowerGoSelectBlock(exprs:Array<TypedExpr>):Null<Array<GoStmt>> {
		if (exprs.length < 2) {
			return null;
		}
		if (!isSelectIntrinsicExpr(exprs[0], "__selectBegin")) {
			return null;
		}

		var endIndex = isSelectIntrinsicExpr(exprs[exprs.length - 1], "__selectEnd") ? (exprs.length - 1) : exprs.length;
		if (endIndex < 2) {
			return null;
		}

		pushLocalScope();
		var out = new Array<GoStmt>();
		var chainIndex = endIndex - 1;
		for (index in 1...chainIndex) {
			out = out.concat(lowerToStatements(exprs[index]));
		}

		var rawArms = new Array<{cond:TypedExpr, bodyStmts:Array<TypedExpr>, pos:Position}>();
		var cursor:Null<TypedExpr> = exprs[chainIndex];
		while (cursor != null) {
			var unwrapped = unwrapSelectTransparent(cursor);
			switch (unwrapped.expr) {
				case TIf(cond, thenExpr, elseExpr):
					rawArms.push({cond: unwrapSelectTransparent(cond), bodyStmts: selectBlockStatements(thenExpr), pos: thenExpr.pos});
					cursor = elseExpr;
				case _:
					var tailStmts = selectBlockStatements(unwrapped);
					if (tailStmts.length > 0 && extractSelectIntrinsicCall(tailStmts[0]) != null) {
						rawArms.push({cond: unwrapSelectTransparent(tailStmts[0]), bodyStmts: tailStmts.slice(1), pos: unwrapped.pos});
					} else {
						Context.fatalError("Malformed go.Select.run expansion: expected select clause chain", unwrapped.pos);
					}
					cursor = null;
			}
		}

		var selectCases = new Array<GoSelectCase>();
		for (arm in rawArms) {
			var armCall = extractSelectIntrinsicCall(arm.cond);
			if (armCall == null) {
				Context.fatalError("Malformed go.Select.run expansion: expected __SelectIntrinsics arm marker", arm.cond.pos);
				continue;
			}
			var armExprs = arm.bodyStmts;
			switch (armCall.name) {
				case "__armDefault":
					var defaultBody = lowerSelectArmBody(armExprs);
					selectCases.push({
						clause: GoSelectClause.GoSelectDefault,
						body: defaultBody
					});
				case "__armRecvDiscard":
					var chExpr = armCall.args[0];
					var handle = lowerSelectChannelHandle(chExpr, arm.cond.pos, out);
					var discardBody = lowerSelectArmBody(armExprs);
					selectCases.push({
						clause: GoSelectClause.GoSelectRecv(GoExpr.GoRecvExpr(handle.chanExpr)),
						body: discardBody
					});
				case "__armSend":
					var chExpr = armCall.args[0];
					var valExpr = armCall.args[1];
					var handle = lowerSelectChannelHandle(chExpr, arm.cond.pos, out);
					var loweredVal = lowerSelectSendValue(valExpr, handle, out);
					var sendBody = lowerSelectArmBody(armExprs);
					selectCases.push({
						clause: GoSelectClause.GoSelectSend(handle.chanExpr, loweredVal),
						body: sendBody
					});
				case "__armRecv":
					var chExpr = armCall.args[0];
					var handle = lowerSelectChannelHandle(chExpr, arm.cond.pos, out);
					if (armExprs.length == 0) {
						Context.fatalError("Malformed go.Select recv arm: missing value binding", arm.pos);
					}
					var valVar = extractSelectBindingVar(armExprs[0], "__recvValue");
					pushLocalScope();
					var valName = localVarName(valVar);
					var valGoType = valueStorageGoType(valVar.t);
					var userStmts = lowerSelectArmBody(armExprs.slice(1));
					popLocalScope();
					if (handle.valueKind != GoNativeChanValueKind.Ordinary) {
						var rawName = freshTempName("hx_sel_raw");
						var prefix = lowerNativeValueChanBindFromRaw(rawName, valName, handle.valueKind);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssign(GoExpr.GoIdent(rawName), GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: prefix.concat(userStmts)
						});
					} else if (handle.specialized && valGoType == handle.elemGoType) {
						var body = [GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(valName))].concat(userStmts);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssign(GoExpr.GoIdent(valName), GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: body
						});
					} else {
						var rawName = freshTempName("hx_sel_raw");
						var prefix = lowerSelectBindFromRaw(rawName, null, valName, valVar.t, valGoType, handle.specialized);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssign(GoExpr.GoIdent(rawName), GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: prefix.concat(userStmts)
						});
					}
				case "__armRecvOk":
					var chExpr = armCall.args[0];
					var handle = lowerSelectChannelHandle(chExpr, arm.cond.pos, out);
					if (armExprs.length < 2) {
						Context.fatalError("Malformed go.Select recvOk arm: missing value/ok bindings", arm.pos);
					}
					var valVar = extractSelectBindingVar(armExprs[0], "__recvValue");
					var okVar = extractSelectBindingVar(armExprs[1], "__recvOkFlag");
					var discardVal = StringTools.startsWith(valVar.name, "__hx_sel_discard_val_");
					var discardOk = StringTools.startsWith(okVar.name, "__hx_sel_discard_ok_");
					pushLocalScope();
					var valName = localVarName(valVar);
					var okName = localVarName(okVar);
					var valGoType = valueStorageGoType(valVar.t);
					var userStmts = lowerSelectArmBody(armExprs.slice(2));
					popLocalScope();
					if (discardVal && discardOk) {
						selectCases.push({
							clause: GoSelectClause.GoSelectRecv(GoExpr.GoRecvExpr(handle.chanExpr)),
							body: userStmts
						});
					} else if (discardVal) {
						var body = [GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(okName))].concat(userStmts);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent("_"), GoExpr.GoIdent(okName), GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: body
						});
					} else if (handle.valueKind != GoNativeChanValueKind.Ordinary) {
						var rawName = freshTempName("hx_sel_raw");
						var prefix = lowerNativeValueChanBindFromRaw(rawName, valName, handle.valueKind);
						if (!discardOk) {
							prefix.push(GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(okName)));
						}
						var okTarget = discardOk ? GoExpr.GoIdent("_") : GoExpr.GoIdent(okName);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent(rawName), okTarget, GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: prefix.concat(userStmts)
						});
					} else if (handle.specialized && valGoType == handle.elemGoType) {
						var okTarget = discardOk ? GoExpr.GoIdent("_") : GoExpr.GoIdent(okName);
						var guards = [GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(valName))];
						if (!discardOk) {
							guards.push(GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(okName)));
						}
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent(valName), okTarget, GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: guards.concat(userStmts)
						});
					} else {
						var rawName = freshTempName("hx_sel_raw");
						var prefix = lowerSelectBindFromRaw(rawName, discardOk ? null : okName, valName, valVar.t, valGoType, handle.specialized);
						if (!discardOk) {
							prefix.push(GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(okName)));
						}
						var okTarget = discardOk ? GoExpr.GoIdent("_") : GoExpr.GoIdent(okName);
						selectCases.push({
							clause: GoSelectClause.GoSelectRecvAssignOk(GoExpr.GoIdent(rawName), okTarget, GoExpr.GoRecvExpr(handle.chanExpr), true),
							body: prefix.concat(userStmts)
						});
					}
				case other:
					Context.fatalError('Unsupported go.Select intrinsic arm "$other"', arm.cond.pos);
			}
		}

		out.push(GoStmt.GoSelect(selectCases));
		popLocalScope();
		return out;
	}

	function lowerSelectArmBody(exprs:Array<TypedExpr>):Array<GoStmt> {
		switchDepth++;
		var body = new Array<GoStmt>();
		for (index in 0...exprs.length) {
			var inner = exprs[index];
			registerBlockLocalReassignmentInfo(inner, exprs, index);
			body = body.concat(lowerToStatements(inner));
		}
		switchDepth--;
		return body;
	}

	function lowerSelectBindFromRaw(rawName:String, okName:Null<String>, valName:String, valType:Type, valGoType:String, specialized:Bool):Array<GoStmt> {
		if (valGoType == "any") {
			return [
				GoStmt.GoVarDecl(valName, GoType.parse("any"), GoExpr.GoIdent(rawName), false),
				GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(valName))
			];
		}
		var coerced = specialized ? coerceAnyExprToType(GoExpr.GoIdent(rawName), valType, valType,
			false) : coerceAnyExprToType(GoExpr.GoIdent(rawName), TDynamic(null), valType, true);
		var guard:GoExpr = if (okName != null && !specialized) {
			GoExpr.GoBinary("&&", GoExpr.GoIdent(okName), GoExpr.GoBinary("!=", GoExpr.GoIdent(rawName), GoExpr.GoNil));
		} else if (okName != null) {
			GoExpr.GoIdent(okName);
		} else {
			GoExpr.GoBinary("!=", GoExpr.GoIdent(rawName), GoExpr.GoNil);
		};
		return [
			GoStmt.GoVarDecl(valName, GoType.parse(valGoType), null, false),
			GoStmt.GoIf(guard, [GoStmt.GoAssign(GoExpr.GoIdent(valName), coerced)], null),
			GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(valName))
		];
	}

	function lowerSelectSendValue(valExpr:TypedExpr, handle:{
		chanExpr:GoExpr,
		elemType:Null<Type>,
		elemGoType:String,
		valueKind:GoNativeChanValueKind,
		specialized:Bool
	}, out:Array<GoStmt>):GoExpr {
		var loweredVal = if (handle.specialized && handle.elemType != null) {
			var expected = lowerReturnedExprWithExpectedType(valExpr, handle.elemType);
			for (stmt in expected.prefix) {
				out.push(stmt);
			}
			expected.expr;
		} else {
			lowerExpr(valExpr).expr;
		};
		if (handle.valueKind == GoNativeChanValueKind.NativeValueString) {
			return nativeGoStringValue(loweredVal);
		}
		if (handle.valueKind == GoNativeChanValueKind.NativeValueExtern) {
			return GoExpr.GoUnary(GoUnaryOperator.Dereference, loweredVal);
		}
		if (handle.specialized && handle.elemGoType != "any" && exprBackedByAny(valExpr)) {
			return GoExpr.GoTypeAssert(loweredVal, GoType.parse(handle.elemGoType));
		}
		return loweredVal;
	}

	function lowerNativeValueChanBindFromRaw(rawName:String, valName:String, valueKind:GoNativeChanValueKind):Array<GoStmt> {
		var initExpr:GoExpr = switch (valueKind) {
			case NativeValueString:
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoIdent(rawName)]);
			case NativeValueExtern:
				GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(rawName));
			case Ordinary:
				GoExpr.GoIdent(rawName);
		};
		return [
			GoStmt.GoVarDecl(valName, null, initExpr, true),
			GoStmt.GoAssign(GoExpr.GoIdent("_"), GoExpr.GoIdent(valName))
		];
	}

	function lowerSelectChannelHandle(chExpr:TypedExpr, pos:Position, out:Array<GoStmt>):{
		chanExpr:GoExpr,
		elemType:Null<Type>,
		elemGoType:String,
		valueKind:GoNativeChanValueKind,
		specialized:Bool
	} {
		var nativeChanInfo = GoTypeMapper.nativeChanTypeInfo(chExpr.t);
		if (nativeChanInfo != null) {
			var elemGoType = GoTypeMapper.nativeChanElementGoType(nativeChanInfo, classTypeName, enumTypeName);
			return {
				chanExpr: lowerExpr(chExpr).expr,
				elemType: nativeChanInfo.elementType,
				elemGoType: elemGoType,
				valueKind: nativeChanInfo.valueKind,
				specialized: true
			};
		}

		var elemType = goChanElementType(chExpr.t);
		var elemGoType = "any";
		var specialized = false;
		if (useTypedGoConcurrencySpecialization()) {
			noteLoweringAttempt("go.concurrency.typed", "go_select_arm", pos, "Attempt typed go.Select channel specialization.");
			var eligibility = goChanElementEligibility(chExpr.t, "Could not resolve go.Chan element type for go.Select specialization.");
			if (eligibility.eligible && eligibility.goType != null) {
				elemGoType = eligibility.goType;
				specialized = true;
				requireStdlibShimGroup("go_concurrency");
				registerNativeChanElementGoType(elemGoType);
				noteProvenConcurrencyFastpathHit(pos);
				noteLoweringSuccess("go.concurrency.typed", "go_select_arm", pos,
					"Applied typed go.Select channel specialization (element type: " + elemGoType + ").");
			} else {
				if (elemType != null) {
					switch (Context.follow(elemType)) {
						case TInst(classRef, _) if (switch (classRef.get().kind) {
								case KTypeParameter(_): true;
								case _: false;
							}):
							Context.fatalError("go.Select.run requires concrete channel element types under typed concurrency specialization; mark generic helpers @:generic",
								pos);
						case _:
					}
				}
				noteProvenConcurrencyFastpathFallback(pos);
				noteLoweringFallback("go.concurrency.typed", "go_select_unmorphable", pos,
					withEligibilityReason("Could not monomorphize go.Select channel element type for native specialization.", eligibility));
			}
		}

		var chanGoType = GoType.channel(GoChannelDirection.Bidirectional, GoType.parse(elemGoType));
		var nativeChanVar = freshTempName("hx_sel_ch");
		var loweredCh = lowerExpr(chExpr).expr;
		out.push(GoStmt.GoVarDecl(nativeChanVar, chanGoType, null, false));
		out.push(GoStmt.GoIf(GoExpr.GoBinary("&&", GoExpr.GoBinary("!=", loweredCh, GoExpr.GoNil),
			GoExpr.GoBinary("!=", GoExpr.GoSelector(loweredCh, "__hx_native"), GoExpr.GoNil)),
			[
				GoStmt.GoAssign(GoExpr.GoIdent(nativeChanVar), GoExpr.GoTypeAssert(GoExpr.GoSelector(loweredCh, "__hx_native"), chanGoType))
			], null));
		return {
			chanExpr: GoExpr.GoIdent(nativeChanVar),
			elemType: elemType,
			elemGoType: elemGoType,
			valueKind: GoNativeChanValueKind.Ordinary,
			specialized: specialized
		};
	}

	function extractSelectBindingVar(stmt:TypedExpr, expectedIntrinsic:String):TVar {
		switch (unwrapSelectTransparent(stmt).expr) {
			case TVar(variable, init) if (init != null && isSelectIntrinsicExpr(init, expectedIntrinsic)):
				return variable;
			case _:
				Context.fatalError('Malformed go.Select arm: expected binding from $expectedIntrinsic', stmt.pos);
				return null;
		}
	}

	function selectBlockStatements(expr:TypedExpr):Array<TypedExpr> {
		return switch (unwrapSelectTransparent(expr).expr) {
			case TBlock(stmts): stmts;
			case _: [expr];
		};
	}

	function unwrapSelectTransparent(expr:TypedExpr):TypedExpr {
		var current = expr;
		while (true) {
			switch (current.expr) {
				case TParenthesis(inner) | TMeta(_, inner):
					current = inner;
				case _:
					return current;
			}
		}
	}

	function isSelectIntrinsicExpr(expr:TypedExpr, fieldName:String):Bool {
		var call = extractSelectIntrinsicCall(expr);
		return call != null && call.name == fieldName;
	}

	function extractSelectIntrinsicCall(expr:TypedExpr):Null<{name:String, args:Array<TypedExpr>}> {
		return switch (unwrapSelectTransparent(expr).expr) {
			case TCall(callee, args):
				switch (callee.expr) {
					case TField(_, FStatic(classRef, field)) if (GoTypeMapper.declarationPath(classRef) == "go.__SelectIntrinsics"):
						{name: GoTypeMapper.referencedFieldName(field), args: args};
					case _:
						null;
				}
			case _:
				null;
		};
	}

	function rejectDirectSelectIntrinsicCall(callee:TypedExpr):Void {
		switch (callee.expr) {
			case TField(_, FStatic(classRef, _)) if (GoTypeMapper.declarationPath(classRef) == "go.__SelectIntrinsics"):
				Context.fatalError("go.Select.__SelectIntrinsics is internal to go.Select.run(...) and cannot be called directly", callee.pos);
			case _:
		}
	}

	function continuingNonNullPrimitiveFactsAfterGuard(expr:TypedExpr, block:Array<TypedExpr>, index:Int):Array<{variable:TVar, goType:String}> {
		return switch (expr.expr) {
			case TIf(condition, thenBranch, elseBranch):
				var facts = conditionNonNullFacts(condition);
				var continuingFacts = new Array<{variable:TVar, goType:String}>();
				if (exprAlwaysTerminates(thenBranch)) {
					continuingFacts = facts.elseFacts;
				} else if (elseBranch != null && exprAlwaysTerminates(elseBranch)) {
					continuingFacts = facts.thenFacts;
				}
				[
					for (fact in continuingFacts)
						if (!blockAssignsToVariableAfter(block, index, fact.variable)) fact
				];
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				continuingNonNullPrimitiveFactsAfterGuard(inner, block, index);
			case _:
				[];
		};
	}

	/**
		What: Conservatively recognizes expressions with no normal fallthrough.
		Why: Guard facts and nested returns must distinguish escaping control flow
		from expressions that still produce a value for their enclosing statement.
		How: Follow transparent wrappers and final block statements, requiring every
		if branch and every try/catch path to terminate. Unknown shapes remain false.
	**/
	function exprAlwaysTerminates(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TReturn(_) | TThrow(_):
				true;
			case TBlock(exprs): exprs.length > 0 && exprAlwaysTerminates(exprs[exprs.length - 1]);
			case TIf(_, thenBranch, elseBranch): elseBranch != null && exprAlwaysTerminates(thenBranch) && exprAlwaysTerminates(elseBranch);
			case TTry(tryExpr, catches):
				var allTerminate = exprAlwaysTerminates(tryExpr);
				if (allTerminate)
					for (entry in catches)
						if (!exprAlwaysTerminates(entry.expr)) {
							allTerminate = false;
							break;
						}
				allTerminate;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				exprAlwaysTerminates(inner);
			case _:
				false;
		};
	}

	function pushLocalScope():Void {
		localFunctionScopes.push(new Map<String, FunctionInfo>());
		localLambdaAliasScopes.push(new Map<String, String>());
		localRestIteratorScopes.push([]);
		localNeverReassignedScopes.push(new Map<Int, Bool>());
	}

	function popLocalScope():Void {
		if (localFunctionScopes.length > 0) {
			localFunctionScopes.pop();
		}
		if (localLambdaAliasScopes.length > 0) {
			localLambdaAliasScopes.pop();
		}
		if (localRestIteratorScopes.length > 0) {
			localRestIteratorScopes.pop();
		}
		if (localNeverReassignedScopes.length > 0) {
			localNeverReassignedScopes.pop();
		}
	}

	function pushFunctionVarNameScope():Void {
		functionVarNameScopes.push(new Map<Int, String>());
		functionVarNameCountScopes.push(new Map<String, Int>());
		optionalPrimitiveParamScopes.push(new Map<Int, String>());
		nonNullPrimitiveLocalScopes.push(new Map<Int, String>());
		narrowedPrimitiveStorageScopes.push(new Map<Int, String>());
	}

	function popFunctionVarNameScope():Void {
		if (functionVarNameScopes.length > 0) {
			functionVarNameScopes.pop();
		}
		if (functionVarNameCountScopes.length > 0) {
			functionVarNameCountScopes.pop();
		}
		if (optionalPrimitiveParamScopes.length > 0) {
			optionalPrimitiveParamScopes.pop();
		}
		if (nonNullPrimitiveLocalScopes.length > 0) {
			nonNullPrimitiveLocalScopes.pop();
		}
		if (narrowedPrimitiveStorageScopes.length > 0) {
			narrowedPrimitiveStorageScopes.pop();
		}
	}

	function currentLocalNeverReassignedScope():Null<Map<Int, Bool>> {
		if (localNeverReassignedScopes.length == 0) {
			return null;
		}
		return localNeverReassignedScopes[localNeverReassignedScopes.length - 1];
	}

	function registerBlockLocalReassignmentInfo(expr:TypedExpr, block:Array<TypedExpr>, index:Int):Void {
		switch (expr.expr) {
			case TVar(variable, _):
				var scope = currentLocalNeverReassignedScope();
				if (scope != null) {
					scope.set(variable.id, !blockAssignsToVariableAfter(block, index, variable));
				}
			case _:
		}
	}

	function blockAssignsToVariableAfter(block:Array<TypedExpr>, index:Int, variable:TVar):Bool {
		var next = index + 1;
		while (next < block.length) {
			if (exprAssignsToVariable(block[next], variable)) {
				return true;
			}
			next++;
		}
		return false;
	}

	function exprAssignsToVariable(expr:TypedExpr, variable:TVar):Bool {
		return switch (expr.expr) {
			case TBinop(OpAssign, left, right) | TBinop(OpAssignOp(_), left, right): exprTargetsVariable(left,
					variable) || exprAssignsToVariable(right, variable);
			case TVar(_, value): value != null && exprAssignsToVariable(value, variable);
			case TBlock(exprs):
				var found = false;
				for (inner in exprs) {
					if (exprAssignsToVariable(inner, variable)) {
						found = true;
						break;
					}
				}
				found;
			case TIf(condition, thenBranch, elseBranch): exprAssignsToVariable(condition,
					variable) || exprAssignsToVariable(thenBranch, variable) || (elseBranch != null
					&& exprAssignsToVariable(elseBranch, variable));
			case TSwitch(value, cases, defaultExpr):
				if (exprAssignsToVariable(value, variable)) {
					true;
				} else {
					var found = false;
					for (caseEntry in cases) {
						for (caseValue in caseEntry.values) {
							if (exprAssignsToVariable(caseValue, variable)) {
								found = true;
								break;
							}
						}
						if (!found && exprAssignsToVariable(caseEntry.expr, variable)) {
							found = true;
						}
						if (found) {
							break;
						}
					}
					found || (defaultExpr != null && exprAssignsToVariable(defaultExpr, variable))
					;
				}
			case TTry(tryExpr, catches):
				if (exprAssignsToVariable(tryExpr, variable)) {
					true;
				} else {
					var found = false;
					for (catchEntry in catches) {
						if (exprAssignsToVariable(catchEntry.expr, variable)) {
							found = true;
							break;
						}
					}
					found;
				}
			case TWhile(condition, body, _): exprAssignsToVariable(condition, variable) || exprAssignsToVariable(body, variable);
			case TFor(_, iterator, body): exprAssignsToVariable(iterator, variable) || exprAssignsToVariable(body, variable);
			case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _):
				exprAssignsToVariable(inner, variable);
			case TArray(target, index): exprAssignsToVariable(target, variable) || exprAssignsToVariable(index, variable);
			case TField(target, _):
				exprAssignsToVariable(target, variable);
			case TCall(callee, args):
				if (exprAssignsToVariable(callee, variable)) {
					true;
				} else {
					var found = false;
					for (arg in args) {
						if (exprAssignsToVariable(arg, variable)) {
							found = true;
							break;
						}
					}
					found;
				}
			case TUnop(_, _, value) | TThrow(value) | TReturn(value): value != null && exprAssignsToVariable(value, variable);
			case TFunction(func):
				exprAssignsToVariable(func.expr, variable);
			case _:
				false;
		};
	}

	function exprTargetsVariable(expr:TypedExpr, variable:TVar):Bool {
		return switch (expr.expr) {
			case TLocal(target):
				target.id == variable.id;
			case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _):
				exprTargetsVariable(inner, variable);
			case _:
				false;
		};
	}

	/**
		What: Starts a generated function's return and throw-fallback scope.
		Why: Continuation-aware suppression in an outer statement must not remove the
		terminal fallback required by a nested function literal.
		How: Save the outer suppression depth, reset it for the nested function, then
		restore it when that function's return scope closes.
	**/
	function pushFunctionReturnType(returnType:Type):Void {
		functionReturnTypeScopes.push(returnType);
		throwFallbackSuppressionDepthScopes.push(throwFallbackSuppressionDepth);
		throwFallbackSuppressionDepth = 0;
	}

	function popFunctionReturnType():Void {
		if (functionReturnTypeScopes.length > 0) {
			functionReturnTypeScopes.pop();
		}
		if (throwFallbackSuppressionDepthScopes.length > 0) {
			throwFallbackSuppressionDepth = throwFallbackSuppressionDepthScopes.pop();
		}
	}

	function currentFunctionReturnType():Null<Type> {
		if (functionReturnTypeScopes.length == 0) {
			return null;
		}
		return functionReturnTypeScopes[functionReturnTypeScopes.length - 1];
	}

	/**
		What: Lowers statements that are guaranteed to have a later continuation.
		Why: A guard throw before a value block's terminal expression does not need a
		synthetic Go return; the generated tail already satisfies the function or IIFE.
		How: Suppress only fallback returns while lowering the pre-tail statement.
	**/
	function withoutThrowFallback<T>(lower:Void->T):T {
		throwFallbackSuppressionDepth++;
		var out = lower();
		throwFallbackSuppressionDepth--;
		return out;
	}

	function pushConstructorReturnScope():Void {
		constructorReturnScopes.push(true);
	}

	function popConstructorReturnScope():Void {
		if (constructorReturnScopes.length > 0) {
			constructorReturnScopes.pop();
		}
	}

	function inConstructorReturnScope():Bool {
		return constructorReturnScopes.length > 0;
	}

	function pushReturnRedirectMask():Void {
		returnRedirectScopes.push(null);
	}

	function pushReturnRedirect(redirect:ReturnRedirect):Void {
		returnRedirectScopes.push(redirect);
	}

	function popReturnRedirect():Void {
		if (returnRedirectScopes.length > 0) {
			returnRedirectScopes.pop();
		}
	}

	function currentReturnRedirect():Null<ReturnRedirect> {
		if (returnRedirectScopes.length == 0) {
			return null;
		}
		return returnRedirectScopes[returnRedirectScopes.length - 1];
	}

	function lowerStatementsWithReturnType(expr:TypedExpr, returnType:Type, ?redirect:Null<ReturnRedirect>):Array<GoStmt> {
		pushFunctionReturnType(returnType);
		if (redirect != null) {
			pushReturnRedirect(redirect);
		}
		var firstReturn = haxeReturnStmts.length;
		var lowered = lowerToStatements(expr);
		if (redirect != null) {
			// A try/catch closure owns the redirected returns lowered inside it.
			requireOwnedHaxeReturns(firstReturn, lowered);
			popReturnRedirect();
		}
		popFunctionReturnType();
		return lowered;
	}

	function voidType():Type {
		if (cachedVoidType == null) {
			cachedVoidType = Context.getType("Void");
		}
		return cachedVoidType;
	}

	function intType():Type {
		if (cachedIntType == null) {
			cachedIntType = Context.getType("Int");
		}
		return cachedIntType;
	}

	function nonVoidThrowFallbackReturnStmts():Array<GoStmt> {
		if (throwFallbackSuppressionDepth > 0) {
			return [];
		}
		var returnType = currentFunctionReturnType();
		if (returnType == null || isVoidType(returnType)) {
			return [];
		}

		var zeroName = freshTempName("hx_throw_zero");
		var returnTypeName = valueStorageGoType(returnType);
		return [
			GoStmt.GoVarDecl(zeroName, returnTypeName, null, false),
			GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
		];
	}

	/**
		What: Lowers a throwing value expression for its immediate expected result type.
		Why: Haxe inline expansion can give the `TThrow` node a surrounding comparison
		or interpolation type even though the enclosing accessor branch must still
		produce the accessor's own result type for Go's unreachable fallback return.
		How: Emit the shared runtime throw, then a typed zero return using the caller's
		expected storage type solely to satisfy Go's static return rules.
	**/
	function lowerThrowExprForType(value:TypedExpr, resultType:Type):LoweredExpr {
		var loweredValue = lowerExprWithPrefix(value);
		var throwBody = loweredValue.prefix.concat([
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [exceptionSourceCall("thrown", loweredValue.expr)]))
		]);
		if (isVoidType(resultType)) {
			return {
				expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], throwBody), []),
				isStringLike: false
			};
		}
		var resultTypeName = valueStorageGoType(resultType);
		var zeroName = freshTempName("hx_throw_zero");
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [resultTypeName], throwBody.concat([
				GoStmt.GoVarDecl(zeroName, resultTypeName, null, false),
				GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
			])), []),
			isStringLike: isStringType(resultType)
		};
	}

	/**
		What: Lowers a wrapper or block chain whose terminal value is a throw.
		Why: Inline accessor guards commonly represent their throwing branch as a
		one-expression `TBlock`, so recognizing only a bare `TThrow` still loses the
		immediate expected type.
		How: Recurse through compile-only wrappers and the final block expression,
		retaining every preceding block statement in source order; decline normal tails.
	**/
	function lowerExpectedThrowExpr(expr:TypedExpr, resultType:Type):Null<LoweredExprWithPrefix> {
		return switch (expr.expr) {
			case TThrow(value):
				var loweredThrow = lowerThrowExprForType(value, resultType);
				{
					prefix: [],
					expr: loweredThrow.expr,
					isStringLike: loweredThrow.isStringLike
				};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerExpectedThrowExpr(inner, resultType);
			case TBlock(exprs) if (exprs.length > 0):
				var loweredTail = lowerExpectedThrowExpr(exprs[exprs.length - 1], resultType);
				if (loweredTail == null) {
					null;
				} else {
					var prefix = new Array<GoStmt>();
					for (index in 0...exprs.length - 1) {
						prefix = prefix.concat(withoutThrowFallback(function() return lowerToStatements(exprs[index])));
					}
					{
						prefix: prefix.concat(loweredTail.prefix),
						expr: loweredTail.expr,
						isStringLike: loweredTail.isStringLike
					};
				}
			case _: null;
		};
	}

	function currentFunctionVarNameScope():Null<Map<Int, String>> {
		if (functionVarNameScopes.length == 0) {
			return null;
		}
		return functionVarNameScopes[functionVarNameScopes.length - 1];
	}

	function currentFunctionVarNameCountScope():Null<Map<String, Int>> {
		if (functionVarNameCountScopes.length == 0) {
			return null;
		}
		return functionVarNameCountScopes[functionVarNameCountScopes.length - 1];
	}

	/**
		Reserve Go's predeclared identifiers and typed package qualifiers before
		allocating any local or selected-main static names.

		Why: a Haxe local or selected-main static that takes one of these names
		shadows it, and generated code in that scope still needs the original
		(`any`, `string`, `len`, `hxrt`, an imported `strings`), so the Go
		package stops compiling.

		How: Go's predeclared identifiers are a fixed list
		(`GoNaming.goPredeclaredIdentifiers`). Extern imports are discovered
		lazily during lowering, so the used-import map is incomplete here. The
		completed Haxe module inventory supplies their declared aliases without
		adding imports. Compiler support imports can also be requested by later
		recovery; use their existing finite inventory. `unsafe` is reserved
		too: `go.NativeUintptr.syscallAddress` writes `unsafe.Pointer` inside
		the function that calls it, and no extern declares that import. Locals
		avoid every reserved name with a `_local` suffix. Selected-main
		statics, which otherwise print as bare package-level names, use their
		qualified `Type_field` form instead (see `GoNaming.staticSymbol`).
	**/
	function reserveGoNames():Void {
		reservedGoNames.clear();
		for (name in GoNaming.goPredeclaredIdentifiers)
			reservedGoNames.set(name, true);
		reservedGoNames.set("hxrt", true);
		reservedGoNames.set("unsafe", true);
		for (path in buildSupportImports(true))
			reservedGoNames.set(importAliasForPath(path), true);
		for (requirement in compilationContext.surfacePlan.requiredImports)
			reservedGoNames.set(importAliasForPath(requirement.path), true);
		for (moduleType in Context.getAllModuleTypes()) {
			switch (moduleType) {
				case TClassDecl(ref) if (ref.get().isExtern):
					var alias = externClassPackageName(ref.get());
					if (alias != null)
						reservedGoNames.set(alias, true);
				case _:
			}
		}
	}

	/**
		Reserve the Go name of every selected-main static for locals.

		Why: selected-main statics print as bare package-level names (`count`,
		`helper`), and every class of the program lowers into that one Go
		package. A Haxe local, parameter, loop or catch variable, or local
		function with the same name is legal Haxe, because Haxe code reaches the
		static through `Main.count`. In Go the local shadows the package-level
		name for its whole scope, so `Main.helper(1, 2)` fails `go build` and
		`Main.count` silently reads or writes the local.

		What: fills `mainStaticGoNames` with the symbol `staticSymbol` gives each
		static of the selected main class, bare or qualified.

		How: runs after `reserveGoNames`, because a static's symbol depends on
		those reservations, and before any body is lowered. `localVarName` then
		gives every local with one of these names the `_local` suffix, the same
		escape it uses for predeclared identifiers and package names. Renaming
		the local keeps the static's Go name stable for every other reference
		and for Go code that calls it. The rule holds in every function, even
		one that never names the static, so it stays correct however lowering
		nests generated code (for example a dynamic method body that becomes a
		closure inside the generated constructor). The cost is a cosmetic
		rename of such locals, including in staged standard-library code.
	**/
	function reserveMainStaticGoNames(classes:Array<ClassType>):Void {
		mainStaticGoNames.clear();
		for (classType in classes)
			if (isSelectedMainClass(classType))
				for (field in classType.statics.get()) {
					final symbol = GoNaming.staticSymbol(classType.pack, classType.name, field.name, outputIdentity.entrySymbol.value(), reservedGoNames);
					mainStaticGoNames.set(symbol, true);
				}
	}

	/** Whether a local must not take `name`; see `reserveGoNames` and `reserveMainStaticGoNames`. */
	function isReservedLocalGoName(name:String):Bool {
		return reservedGoNames.exists(name) || mainStaticGoNames.exists(name);
	}

	function activeScopesContainLocalName(candidate:String):Bool {
		for (scope in functionVarNameScopes)
			for (name in scope)
				if (name == candidate)
					return true;
		return false;
	}

	function localVarName(variable:TVar):String {
		var index = functionVarNameScopes.length - 1;
		while (index >= 0) {
			var scope = functionVarNameScopes[index];
			if (scope.exists(variable.id)) {
				return scope.get(variable.id);
			}
			index--;
		}

		var base = normalizeIdent(variable.name);
		while (isReservedLocalGoName(base))
			base += "_local";
		var currentScope = currentFunctionVarNameScope();
		var countScope = currentFunctionVarNameCountScope();
		if (currentScope == null || countScope == null) {
			return base;
		}

		var next = countScope.exists(base) ? countScope.get(base) : 0;
		var assigned = next == 0 ? base : base + "_" + next;
		while (isReservedLocalGoName(assigned) || activeScopesContainLocalName(assigned)) {
			next++;
			assigned = base + "_" + next;
		}
		countScope.set(base, next + 1);
		currentScope.set(variable.id, assigned);
		return assigned;
	}

	/**
		What: Detects typed optional primitive parameters in the callable ABI selected
		for one generated function.

		Why: A mutable function carrier can mark a non-null-default parameter optional
		even when the literal's internal `TFunc` does not. Expected-type lowering
		supplies that carrier authority so the literal and storage signatures match
		without widening ordinary named functions.

		How: Trust the selected typed function argument's optional bit. Preserve typed
		non-null defaults for ordinary named functions, but allow an explicitly selected
		carrier ABI to widen them. Limit the rule to Go scalar primitives.
	**/
	function isOptionalPrimitiveFunctionArg(arg:{v:TVar, value:Null<TypedExpr>}, typedArg:Null<{name:String, opt:Bool, t:Type}>,
			useCarrierOptionalAbi:Bool):Bool {
		if (typedArg == null || !typedArg.opt) {
			return false;
		}
		if (!useCarrierOptionalAbi && !isGoNilDefaultValue(arg.value)) {
			return false;
		}
		var goType = typeToGoType(arg.v.t);
		return goType == "int" || goType == "float64" || goType == "bool";
	}

	function isNullablePrimitiveParamType(variableType:Type, typedArg:Null<{name:String, opt:Bool, t:Type}>):Bool {
		if (typedArg != null && typedArg.opt) {
			return false;
		}
		return isNullablePrimitiveType(variableType) || (typedArg != null && !typedArg.opt && isNullablePrimitiveType(typedArg.t));
	}

	function nilCapablePrimitiveParamType(type:Type):String {
		return isNullablePrimitiveType(type) ? "any" : scalarGoType(type);
	}

	function isGoNilDefaultValue(expr:Null<TypedExpr>):Bool {
		if (expr == null) {
			return false;
		}
		return switch (expr.expr) {
			case TConst(TNull):
				true;
			case TMeta(_, inner):
				isGoNilDefaultValue(inner);
			case TParenthesis(inner):
				isGoNilDefaultValue(inner);
			case TCast(inner, _):
				isGoNilDefaultValue(inner);
			case _:
				false;
		};
	}

	/**
		What:
		Returns the Go storage type for an enum constructor payload.

		Why:
		`TEnumParameter` can appear with a narrowed expression type, but the
		constructor declaration is the source of truth for whether the payload was
		`Null<Int>`, `Null<Float>`, or `Null<Bool>`. Those payloads must stay `any`
		until a null guard proves they contain the primitive value.

		How:
		Look up the constructor argument type by index and use `any` only for
		declared nullable primitives. For generic payload constructors, prefer the
		concrete expression type so `Either<String, Int>` still extracts `*string`
		and `int` from the enum payload array.
	**/
	function enumPayloadStorageGoType(constructor:EnumField, index:Int, fallback:Type):String {
		var ctorArgs = enumConstructorArgs(constructor.type);
		var payloadType = index >= 0 && index < ctorArgs.length ? ctorArgs[index].t : fallback;
		if (isNullablePrimitiveType(payloadType)) {
			return "any";
		}
		var fallbackType = scalarGoType(fallback);
		return fallbackType != "any" ? fallbackType : scalarGoType(payloadType);
	}

	/**
		Returns whether an asserted enum payload uses a nil-capable Go type.

		Why: Haxe reference values can be null even when `Null<T>` is erased during
		typing. A direct Go assertion on a stored nil interface panics before Haxe
		code can test the extracted payload for null.

		What: Recognize the Go reference carriers emitted by this compiler.

		How: Recognize named structural and nominal interfaces from Haxe typing,
		then recognize native reference carriers from their Go spelling. Keep value
		carriers on the direct assertion path and recover references with null safety.
	**/
	function enumPayloadGoTypeCanBeNil(type:Type, goType:String):Bool {
		return isAnonymousObjectType(type)
			|| GoTypeMapper.isInterfaceType(type)
			|| StringTools.startsWith(goType, "*")
			|| StringTools.startsWith(goType, "map[")
			|| StringTools.startsWith(goType, "[]")
			|| StringTools.startsWith(goType, "func(")
			|| StringTools.startsWith(goType, "interface{")
			|| StringTools.startsWith(goType, "chan ")
			|| StringTools.startsWith(goType, "<-chan ");
	}

	function registerOptionalPrimitiveParam(variable:TVar, isOptionalPrimitive:Bool):Void {
		if (!isOptionalPrimitive) {
			return;
		}
		var goType = typeToGoType(variable.t);
		if (goType != "int" && goType != "float64" && goType != "bool") {
			return;
		}
		var scope = currentOptionalPrimitiveParamScope();
		if (scope == null) {
			return;
		}
		scope.set(variable.id, goType);
	}

	function currentOptionalPrimitiveParamScope():Null<Map<Int, String>> {
		if (optionalPrimitiveParamScopes.length == 0) {
			return null;
		}
		return optionalPrimitiveParamScopes[optionalPrimitiveParamScopes.length - 1];
	}

	function isRegisteredOptionalPrimitiveParam(variable:TVar):Bool {
		return registeredOptionalPrimitiveParamGoType(variable) != null;
	}

	function registeredOptionalPrimitiveParamGoType(variable:TVar):Null<String> {
		var index = optionalPrimitiveParamScopes.length - 1;
		while (index >= 0) {
			var scope = optionalPrimitiveParamScopes[index];
			if (scope.exists(variable.id)) {
				return scope.get(variable.id);
			}
			index--;
		}
		return null;
	}

	function nullablePrimitiveValueGoType(type:Type):Null<String> {
		if (isNullableIntType(type) || isIntType(type) || isHaxeInt32Type(type)) {
			return "int";
		}
		if (isNullableFloatType(type) || isFloatType(type)) {
			return "float64";
		}
		if (isNullableBoolType(type) || isBoolType(type)) {
			return "bool";
		}
		return null;
	}

	function primitiveNilCapableLocalGoType(variable:TVar):Null<String> {
		var optionalGoType = registeredOptionalPrimitiveParamGoType(variable);
		if (optionalGoType != null) {
			return optionalGoType;
		}
		return isNullablePrimitiveType(variable.t) ? nullablePrimitiveValueGoType(variable.t) : null;
	}

	function currentNonNullPrimitiveLocalScope():Null<Map<Int, String>> {
		if (nonNullPrimitiveLocalScopes.length == 0) {
			return null;
		}
		return nonNullPrimitiveLocalScopes[nonNullPrimitiveLocalScopes.length - 1];
	}

	function currentNarrowedPrimitiveStorageScope():Null<Map<Int, String>> {
		if (narrowedPrimitiveStorageScopes.length == 0) {
			return null;
		}
		return narrowedPrimitiveStorageScopes[narrowedPrimitiveStorageScopes.length - 1];
	}

	function registerNonNullPrimitiveLocal(variable:TVar, goType:String):Void {
		var scope = currentNonNullPrimitiveLocalScope();
		if (scope != null) {
			scope.set(variable.id, goType);
		}
	}

	function registerNarrowedPrimitiveStorage(variable:TVar, goType:String):Void {
		var scope = currentNarrowedPrimitiveStorageScope();
		if (scope != null) {
			scope.set(variable.id, goType);
		}
		registerNonNullPrimitiveLocal(variable, goType);
	}

	function registeredNonNullPrimitiveLocalGoType(variable:TVar):Null<String> {
		var index = nonNullPrimitiveLocalScopes.length - 1;
		while (index >= 0) {
			var scope = nonNullPrimitiveLocalScopes[index];
			if (scope.exists(variable.id)) {
				return scope.get(variable.id);
			}
			index--;
		}
		return null;
	}

	function registeredNarrowedPrimitiveStorageGoType(variable:TVar):Null<String> {
		var index = narrowedPrimitiveStorageScopes.length - 1;
		while (index >= 0) {
			var scope = narrowedPrimitiveStorageScopes[index];
			if (scope.exists(variable.id)) {
				return scope.get(variable.id);
			}
			index--;
		}
		return null;
	}

	function localNeverReassigned(variable:TVar):Bool {
		var index = localNeverReassignedScopes.length - 1;
		while (index >= 0) {
			var scope = localNeverReassignedScopes[index];
			if (scope.exists(variable.id)) {
				return scope.get(variable.id);
			}
			index--;
		}
		return false;
	}

	function nonNullPrimitiveExprGoType(expr:TypedExpr):Null<String> {
		return switch (expr.expr) {
			case TLocal(variable):
				var narrowedStorage = registeredNarrowedPrimitiveStorageGoType(variable);
				if (narrowedStorage != null) {
					narrowedStorage;
				} else {
					registeredNonNullPrimitiveLocalGoType(variable);
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				nonNullPrimitiveExprGoType(inner);
			case _:
				null;
		};
	}

	function nonNullPrimitiveExprGoTypeWithFacts(expr:TypedExpr, facts:Array<{variable:TVar, goType:String}>):Null<String> {
		var current = nonNullPrimitiveExprGoType(expr);
		if (current != null) {
			return current;
		}
		var factExpr = nullablePrimitiveLocalFact(expr);
		if (factExpr == null) {
			return null;
		}
		for (fact in facts) {
			if (fact.variable.id == factExpr.variable.id) {
				return fact.goType;
			}
		}
		return null;
	}

	function nullablePrimitiveLocalFact(expr:TypedExpr):Null<{variable:TVar, goType:String}> {
		return switch (expr.expr) {
			case TLocal(variable):
				var goType = primitiveNilCapableLocalGoType(variable);
				goType == null ? null : {variable: variable, goType: goType};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				nullablePrimitiveLocalFact(inner);
			case _:
				null;
		};
	}

	function conditionNonNullFacts(condition:TypedExpr):{thenFacts:Array<{variable:TVar, goType:String}>, elseFacts:Array<{variable:TVar, goType:String}>} {
		var empty = {thenFacts: [], elseFacts: []};
		return switch (condition.expr) {
			case TBinop(op, left, right):
				var leftFact = nullablePrimitiveLocalFact(left);
				var rightFact = nullablePrimitiveLocalFact(right);
				var fact = null;
				if (leftFact != null && isNullLiteralExpr(right)) {
					fact = leftFact;
				} else if (rightFact != null && isNullLiteralExpr(left)) {
					fact = rightFact;
				}
				if (fact == null) {
					empty;
				} else {
					switch (op) {
						case OpNotEq:
							{thenFacts: [fact], elseFacts: []};
						case OpEq:
							{thenFacts: [], elseFacts: [fact]};
						case _:
							empty;
					}
				}
			case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _):
				conditionNonNullFacts(inner);
			case _:
				empty;
		};
	}

	function lowerWithNonNullPrimitiveFacts<T>(facts:Array<{variable:TVar, goType:String}>, lower:Void->T):T {
		var scope = currentNonNullPrimitiveLocalScope();
		if (scope == null || facts.length == 0) {
			return lower();
		}
		var previous = new Map<Int, Null<String>>();
		for (fact in facts) {
			previous.set(fact.variable.id, scope.exists(fact.variable.id) ? scope.get(fact.variable.id) : null);
			scope.set(fact.variable.id, fact.goType);
		}
		var result = lower();
		for (fact in facts) {
			var old = previous.get(fact.variable.id);
			if (old == null) {
				scope.remove(fact.variable.id);
			} else {
				scope.set(fact.variable.id, old);
			}
		}
		return result;
	}

	function registerLocalFunction(name:String, func:TFunc):Void {
		var scope = currentLocalScope();
		if (scope == null) {
			return;
		}
		scope.set(name, buildFunctionInfo(func));
	}

	function currentLocalScope():Null<Map<String, FunctionInfo>> {
		if (localFunctionScopes.length == 0) {
			return null;
		}
		return localFunctionScopes[localFunctionScopes.length - 1];
	}

	function registerLocalLambdaAlias(name:String, alias:String):Void {
		var scope = currentLocalLambdaAliasScope();
		if (scope == null) {
			return;
		}
		scope.set(name, alias);
	}

	function currentLocalLambdaAliasScope():Null<Map<String, String>> {
		if (localLambdaAliasScopes.length == 0) {
			return null;
		}
		return localLambdaAliasScopes[localLambdaAliasScopes.length - 1];
	}

	function lookupLocalLambdaAlias(name:String):Null<String> {
		var index = localLambdaAliasScopes.length - 1;
		while (index >= 0) {
			var scope = localLambdaAliasScopes[index];
			if (scope.exists(name)) {
				return scope.get(name);
			}
			index--;
		}
		return null;
	}

	function registerRestIterator(name:String):Void {
		var scope = currentRestIteratorScope();
		if (scope == null) {
			return;
		}
		scope.push(name);
	}

	function currentRestIteratorScope():Null<Array<String>> {
		if (localRestIteratorScopes.length == 0) {
			return null;
		}
		return localRestIteratorScopes[localRestIteratorScopes.length - 1];
	}

	function isRegisteredRestIterator(name:String):Bool {
		var index = localRestIteratorScopes.length - 1;
		while (index >= 0) {
			var scope = localRestIteratorScopes[index];
			for (registered in scope) {
				if (registered == name) {
					return true;
				}
			}
			index--;
		}
		return false;
	}

	function resolveImplicitRestIteratorTarget():Null<String> {
		var index = localRestIteratorScopes.length - 1;
		while (index >= 0) {
			var scope = localRestIteratorScopes[index];
			if (scope.length > 0) {
				return scope[scope.length - 1];
			}
			index--;
		}
		return null;
	}

	function resolveFunctionInfo(callee:TypedExpr):Null<FunctionInfo> {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, field)):
				var classType = classRef.get();
				var resolved = field.get();
				var func = declaredFunctions.get(classType, resolved);
				var symbol = staticSymbol(classType, resolved.name);
				if (func == null) {
					null;
				} else if (staticFunctionInfos.exists(symbol)) {
					staticFunctionInfos.get(symbol);
				} else if (GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType))) {
					null;
				} else {
					// Source-owned std classes can be queued after the initial static-info pass;
					// resolve their defaults lazily without changing compiler-owned vararg shims.
					var info = buildFunctionInfo(func);
					staticFunctionInfos.set(symbol, info);
					info;
				}
			case TField(_, FInstance(classRef, _, field)):
				var func = declaredFunctions.get(classRef.get(), field.get());
				func == null ? null : buildFunctionInfo(func);
			case TField(_, FAnon(field)) | TField(_, FClosure(_, field)):
				var func = stableDeclaredFunction(field.get());
				func == null ? null : buildFunctionInfo(func);
			case TLocal(variable):
				localNeverReassigned(variable) ? lookupLocalFunction(localVarName(variable)) : null;
			case TMeta(_, inner):
				resolveFunctionInfo(inner);
			case TParenthesis(inner):
				resolveFunctionInfo(inner);
			case TCast(inner, _):
				resolveFunctionInfo(inner);
			case _:
				null;
		};
	}

	/**
		What: Returns declaration-owned defaults only for a stable named method.

		Why: `dynamic function` and function-valued fields are mutable storage. After a
		reassignment, padding an omitted call with the original declaration's concrete
		default bypasses the currently stored implementation's default.

		How: Treat ordinary named methods as stable callable declarations and make every
		mutable callable return no source-side default information. The generic call path
		then passes nil for optional carrier arguments so the selected implementation can
		apply its own default.
	**/
	function stableDeclaredFunction(field:ClassField):Null<TFunc> {
		return switch (field.kind) {
			case FMethod(MethDynamic):
				null;
			case FMethod(_):
				unwrapFunction(field.expr());
			case _:
				null;
		};
	}

	function shouldApplySourceDefaultArgPadding(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TField(_, FStatic(_, _)):
				true;
			case TField(_, FInstance(_, _, _)):
				true;
			case TField(target, FAnon(field)) | TField(target, FClosure(_, field)):
				true;
			case TLocal(_):
				true;
			case TMeta(_, inner):
				shouldApplySourceDefaultArgPadding(inner);
			case TParenthesis(inner):
				shouldApplySourceDefaultArgPadding(inner);
			case TCast(inner, _):
				shouldApplySourceDefaultArgPadding(inner);
			case _:
				false;
		};
	}

	function lookupLocalFunction(name:String):Null<FunctionInfo> {
		var index = localFunctionScopes.length - 1;
		while (index >= 0) {
			var scope = localFunctionScopes[index];
			if (scope.exists(name)) {
				return scope.get(name);
			}
			index--;
		}
		return null;
	}

	function resolveRestIteratorTargetName(target:TypedExpr):Null<String> {
		return switch (target.expr) {
			case TLocal(variable):
				var name = localVarName(variable);
				isRegisteredRestIterator(name) ? name : null;
			case TConst(TThis):
				resolveImplicitRestIteratorTarget();
			case TMeta(_, inner):
				resolveRestIteratorTargetName(inner);
			case TParenthesis(inner):
				resolveRestIteratorTargetName(inner);
			case TCast(inner, _):
				resolveRestIteratorTargetName(inner);
			case _:
				null;
		};
	}

	function restIteratorFieldName(targetName:Null<String>, fieldName:String):Null<String> {
		if (targetName == null) {
			return null;
		}
		return switch (fieldName) {
			case "args":
				targetName + "_args";
			case "current":
				targetName + "_current";
			case _:
				null;
		};
	}

	/**
		What: Lower structural and `Dynamic` field mutation through live storage access.
		Why: An anonymous value can be a map or a source-backed view, and a `Dynamic`
		value is Go `any`, so neither has a Go lvalue. Capturing the receiver before
		the right side also preserves Haxe evaluation order and avoids repeating side
		effects for compound operations.
		How: Read and write through the shared structural boundary, or through staged
		`Reflect.field`/`Reflect.setField` for a `Dynamic` receiver, with typed
		temporaries for the old and new values. An index of a `Dynamic` value
		(`d[i] = v`, `d[i] += v`, `d[i]++`) reads and writes through
		`hxrt.DynamicIndexGet`/`hxrt.DynamicIndexSet`; its index runs once, after
		the receiver and before the right side. The same expression serves all
		statement contexts. In a value position (`usesValue`), the value of a
		`Dynamic` field's `++`, `--` or compound update takes the expression's
		type; a statement leaves it unconverted, as Haxe does not read it.
	**/
	function lowerAnonymousMutation(expr:TypedExpr, usesValue:Bool = true):Null<LoweredExpr> {
		var operation = switch (expr.expr) {
			case TBinop(OpAssign, left, right): {
					left: left,
					right: right,
					op: null,
					unit: null,
					post: false
				};
			case TBinop(OpAssignOp(op), left, right): {
					left: left,
					right: right,
					op: op,
					unit: null,
					post: false
				};
			case TUnop(OpIncrement, post, left): {
					left: left,
					right: null,
					op: null,
					unit: GoBinaryOperator.Add,
					post: post
				};
			case TUnop(OpDecrement, post, left): {
					left: left,
					right: null,
					op: null,
					unit: GoBinaryOperator.Subtract,
					post: post
				};
			case _: null;
		};
		if (operation == null)
			return null;
		var field = anonymousMutationField(operation.left);
		if (field == null)
			return null;
		var tempPrefix = field.dynamicReceiver ? "hx_dynamic" : "hx_structural";
		var loweredTarget = lowerExprWithPrefix(field.target);
		var objectName = freshTempName(tempPrefix + "_target");
		var objectExpr = GoExpr.GoIdent(objectName);
		// A field of a `Dynamic` element (`d[0].n = v`, see `dynamicStructureField`)
		// is a `Dynamic` field whose receiver must not be null. For `d[0].n += v`
		// Haxe first stores the element in a local typed as a structure.
		var structureField = dynamicStructureField(operation.left) != null;
		var body = loweredTarget.prefix.concat([
			GoStmt.GoVarDecl(objectName, field.dynamicReceiver ? "any" : "hxrt.Anonymous",
				structureField ? dynamicStructureReceiverExpr(loweredTarget.expr) : loweredTarget.expr, true)
		]);
		var indexExpr:Null<GoExpr> = null;
		var index = field.index;
		if (index != null) {
			var loweredIndex = lowerExprWithPrefix(index);
			var indexName = freshTempName("hx_dynamic_index");
			body = body.concat(loweredIndex.prefix);
			body.push(GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(index, loweredIndex.expr), true));
			indexExpr = GoExpr.GoIdent(indexName);
		}
		// The element of a `Dynamic` value, and a field of it, is itself `Dynamic`,
		// whatever type the use gave the read (see `dynamicIndexOperand`).
		var dynamicElement = index != null || structureField;
		var left:TypedExpr = dynamicElement ? {expr: operation.left.expr, pos: operation.left.pos, t: TDynamic(null)} : operation.left;
		var oldName = freshTempName(tempPrefix + "_old");
		var resultName = freshTempName(tempPrefix + "_value");
		// `++` and `--` produce the field's value type (`Int` for a `Null<Int>`
		// field), so they step a typed copy instead of the nil-capable storage.
		var storage = operation.unit != null ? typeToGoType(left.t) : valueStorageGoType(left.t);
		if (operation.op != null || operation.unit != null) {
			var oldValue = if (indexExpr != null) {
				lowerDynamicIndexRead(objectExpr, indexExpr, left.t);
			} else if (field.dynamicReceiver) {
				lowerDynamicFieldRead(objectExpr, field.name, left.t, expr.pos);
			} else if (operation.unit != null && isNullablePrimitiveType(left.t)) {
				nullableNumericStorageRead(anonymousFieldStorageRead(objectExpr, field.name), left.t);
			} else {
				lowerAnonymousFieldRead(objectExpr, field.name, left.t);
			};
			body.push(GoStmt.GoVarDecl(oldName, storage, oldValue, true));
		}
		var result:GoExpr;
		if (operation.unit != null) {
			result = unitStepExpr(GoExpr.GoIdent(oldName), operation.unit, left.t, expr.pos);
		} else {
			// An Int operand of a compound update on a Float field is widened by the
			// operator itself, so lower it at its own type instead of the field's.
			var compoundIntOperand = operation.op != null && isIntToFloatWidening(operation.right.t, left.t);
			// A plain `=` recovers a nullable primitive value for a typed field, like
			// any other assignment; compound operators read it themselves.
			var rightType = compoundIntOperand ? operation.right.t : left.t;
			var right = operation.op == null ? lowerReturnedExprWithExpectedType(operation.right,
				rightType) : lowerStoredExprWithExpectedType(operation.right, rightType);
			body = body.concat(right.prefix);
			result = operation.op == null ? right.expr : lowerAssignOpExpr(operation.op, GoExpr.GoIdent(oldName), right.expr, left.t, operation.right.t,
				expr.pos, false);
		}
		body.push(GoStmt.GoVarDecl(resultName, storage, result, true));
		var write = if (indexExpr != null) {
			GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicIndexSet"), [objectExpr, indexExpr, GoExpr.GoIdent(resultName)]);
		} else if (field.dynamicReceiver) {
			reflectSourceCall("setField", [objectExpr, lowerConst(TString(field.name)).expr, GoExpr.GoIdent(resultName)], expr.pos);
		} else {
			GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousSet"), [objectExpr, GoExpr.GoStringLiteral(field.name), GoExpr.GoIdent(resultName)]);
		};
		body.push(GoStmt.GoExprStmt(write));
		body.push(GoStmt.GoReturn(GoExpr.GoIdent(operation.post ? oldName : resultName)));
		var mutation = GoExpr.GoCall(GoExpr.GoFuncLiteral([], [storage], body), []);
		return {
			expr: usesValue
			&& (operation.unit != null || operation.op != null || dynamicElement) ? dynamicUnitResult(mutation, left, expr.t) : mutation,
			isStringLike: isStringType(dynamicElement ? expr.t : left.t)
		};
	}

	/**
		Resolve only structural and `Dynamic` field targets, and indexes of a
		`Dynamic` value, preserving typed receiver ownership. A `Dynamic` receiver
		has no Go lvalue either; a field reads and writes through staged
		`Reflect.field` and `Reflect.setField`, and an index (`index`, with an
		empty `name`) through the `dynamic_ops` index helpers. A field of a
		`Dynamic` element (see `dynamicStructureField`) has a `Dynamic` receiver,
		lowered typed `Dynamic` so that it is not converted to a structure.
	**/
	function anonymousMutationField(expr:TypedExpr):Null<{
		target:TypedExpr,
		name:String,
		dynamicReceiver:Bool,
		index:Null<TypedExpr>
	}> {
		var member = dynamicStructureField(expr);
		if (member != null)
			return {
				target: asDynamicOperand(member.target),
				name: member.name,
				dynamicReceiver: true,
				index: null
			};
		return switch (expr.expr) {
			case TField(target, FAnon(field)) if (isAnonymousObjectType(target.t)): {
					target: target,
					name: field.get().name,
					dynamicReceiver: false,
					index: null
				};
			case TField(target, FDynamic(name)) if (isAnonymousObjectType(target.t)): {
					target: target,
					name: name,
					dynamicReceiver: false,
					index: null
				};
			case TField(target, FDynamic(name)) if (isDynamicFieldReceiver(target)): {
					target: target,
					name: name,
					dynamicReceiver: true,
					index: null
				};
			case TArray(target, index) if (isDynamicIndexTarget(target)): {
					target: target,
					name: "",
					dynamicReceiver: true,
					index: index
				};
			case TParenthesis(inner) | TCast(inner, _) | TMeta(_, inner): anonymousMutationField(inner);
			case _: null;
		};
	}

	function lowerLValue(expr:TypedExpr):GoExpr {
		return switch (expr.expr) {
			case TLocal(variable):
				GoExpr.GoIdent(localVarName(variable));
			case TArray(target, index):
				GoExpr.GoIndex(recoverSharedArrayReceiver(target, lowerExpr(target).expr), recoverErasedInt(index, lowerExpr(index).expr));
			case TField(target, access):
				switch (access) {
					case FInstance(classRef, _, field) if (isImportedGoExternClass(classRef.get())):
						var classType = classRef.get();
						var packageName = externClassPackageName(classType);
						if (packageName != null) {
							noteExternImportPath(classType, packageName);
						}
						GoExpr.GoSelector(lowerExpr(target).expr, externFieldName(field.get()));
					case FAnon(field) if (isAnonymousObjectType(target.t)):
						GoExpr.GoIndex(lowerExpr(target).expr, GoExpr.GoStringLiteral(field.get().name));
					case FDynamic(name) if (isAnonymousObjectType(target.t)):
						GoExpr.GoIndex(lowerExpr(target).expr, GoExpr.GoStringLiteral(name));
					case _:
						lowerField(target, access, false).expr;
				}
			case TParenthesis(inner):
				lowerLValue(inner);
			case TCast(inner, _):
				lowerLValue(inner);
			case _:
				unsupportedExpr(expr, "Unsupported assignment target");
				GoExpr.GoNil;
		};
	}

	/**
		What: Stabilizes a marked native field receiver in an assignment expression.
		Why: The write and returned value both use its selector. Repeating a receiver
		call would duplicate effects, while capturing it after the right side would
		change Haxe evaluation order.
		How: Capture only marked field receivers before right-side prefixes; leave
		ordinary assignment targets on their existing lowering path.
	**/
	function lowerNativeValueFieldAssignmentTarget(expr:TypedExpr):LoweredExprWithPrefix {
		return switch (expr.expr) {
			case TField(target, FInstance(classRef, _, fieldRef))
				if (isImportedGoExternClass(classRef.get()) && !isHxrtExternClass(classRef.get()) && isNativeGoValueField(fieldRef.get())):
				var lowered = lowerExprWithPrefix(target);
				var targetName = freshTempName("hx_native_target");
				{
					prefix: lowered.prefix.concat([GoStmt.GoVarDecl(targetName, null, lowered.expr, true)]),
					expr: GoExpr.GoSelector(GoExpr.GoIdent(targetName), externFieldName(fieldRef.get())),
					isStringLike: false
				};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerNativeValueFieldAssignmentTarget(inner);
			case _:
				{prefix: [], expr: lowerLValue(expr), isStringLike: isStringType(expr.t)};
		};
	}

	/**
		What: The explicitly typed Go storage written by a plain assignment, or null.
		Why: An Int constant assigned to a declared float64 local or field can stay
		an untyped Go constant, but a generic field erased to `any` would store an
		`int` (see `lowerIntToFloatSlot`).
		How: Only for an Int value entering a Float target, use the assignment
		storage type unless the target is an erased field.
	**/
	function declaredAssignmentStorage(left:TypedExpr, right:TypedExpr):Null<Type> {
		var storage = assignmentStorageType(left);
		if (!isIntToFloatWidening(implicitIntToFloatSource(right).t, storage) || isErasedFieldRead(left)) {
			return null;
		}
		return storage;
	}

	/** Resolves a local's representation-only array type for assignments. */
	function assignmentStorageType(expr:TypedExpr):Type {
		return switch (expr.expr) {
			case TLocal(variable):
				localArrayStorageOverrides.exists(variable.id) ? localArrayStorageOverrides.get(variable.id) : expr.t;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				assignmentStorageType(inner);
			case _:
				expr.t;
		};
	}

	/**
		What:
		Builds a safe mutation plan for shared Arrays and raw native slices.

		Why:
		The shared carrier owns header updates internally. Raw Go slices still require
		explicit write-back when `append` replaces a field or computed lvalue header.

		How:
		Keep plain locals direct. Capture other receivers once; retain the original
		raw-slice write-back paths, while shared carriers use a no-op write-back.
	**/
	function lowerArrayMutationSite(target:TypedExpr):ArrayMutationSite {
		var shared = usesSharedArrayCarrier(target);
		var sliceType = typeToGoType(target.t);
		var tempName = freshTempName("hx_arr");
		var tempExpr = GoExpr.GoIdent(tempName);

		return switch (target.expr) {
			case TLocal(_):
				{
					prefix: [],
					tempExpr: lowerLValue(target),
					sliceType: sliceType,
					writeBack: function(_value:GoExpr):Array<GoStmt> {
						return [];
					}
				};
			case TField(parent, FAnon(field)) if (!shared && isAnonymousObjectType(parent.t)):
				var objectName = freshTempName("hx_obj");
				var objectExpr = GoExpr.GoIdent(objectName);
				var fieldName = field.get().name;
				{
					prefix: [
						GoStmt.GoVarDecl(objectName, typeToGoType(parent.t), lowerExpr(parent).expr, true),
						GoStmt.GoVarDecl(tempName, sliceType, lowerAnonymousFieldRead(objectExpr, fieldName, target.t), true)
					],
					tempExpr: tempExpr,
					sliceType: sliceType,
					writeBack: function(value:GoExpr):Array<GoStmt> {
						return [
							GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousSet"), [objectExpr, GoExpr.GoStringLiteral(fieldName), value]))
						];
					}
				};
			case TField(parent, FDynamic(name)) if (!shared && isAnonymousObjectType(parent.t)):
				var objectName = freshTempName("hx_obj");
				var objectExpr = GoExpr.GoIdent(objectName);
				{
					prefix: [
						GoStmt.GoVarDecl(objectName, typeToGoType(parent.t), lowerExpr(parent).expr, true),
						GoStmt.GoVarDecl(tempName, sliceType, lowerAnonymousFieldRead(objectExpr, name, target.t), true)
					],
					tempExpr: tempExpr,
					sliceType: sliceType,
					writeBack: function(value:GoExpr):Array<GoStmt> {
						return [
							GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousSet"), [objectExpr, GoExpr.GoStringLiteral(name), value]))
						];
					}
				};
			case TParenthesis(inner):
				lowerArrayMutationSite(inner);
			case TMeta(_, inner):
				lowerArrayMutationSite(inner);
			case TCast(inner, _):
				lowerArrayMutationSite(inner);
			case _:
				var targetExpr:GoExpr = shared ? GoExpr.GoNil : lowerLValue(target);
				{
					prefix: [
						GoStmt.GoVarDecl(tempName, sliceType, recoverSharedArrayReceiver(target, lowerExpr(target).expr), true)
					],
					tempExpr: tempExpr,
					sliceType: sliceType,
					writeBack: function(value:GoExpr):Array<GoStmt> {
						return shared ? [] : [GoStmt.GoAssign(targetExpr, value)];
					}
				};
		};
	}

	function lowerExpr(expr:TypedExpr):LoweredExpr {
		if (isNullLiteralExpr(expr)) {
			final carrier = GoTypeMapper.nativeScalarCarrierName(expr.t);
			if (carrier != null)
				Context.fatalError("go." + carrier + " is a non-nullable native Go " + GoTypeMapper.nativeScalarCarrierGoType(carrier) + " value", expr.pos);
		}
		var anonymousMutation = lowerAnonymousMutation(expr);
		if (anonymousMutation != null)
			return anonymousMutation;
		return switch (expr.expr) {
			case TConst(constant):
				lowerConst(constant);
			case TArrayDecl(values):
				{
					expr: isHaxeArrayType(expr.t) ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.NewArray"),
						[for (value in values) lowerArrayElementValue(value, expr.t)]) : GoExpr.GoCompositeLiteral(GoType.slice(arrayElementGoType(expr.t)), [
							for (value in values)
								GoCompositeElement.GoCompositeValue(lowerArrayElementValue(value, expr.t))
						]),
					isStringLike: false
				};
			case TObjectDecl(fields):
				materializeExprWithPrefix(lowerObjectDeclExpr(fields), expr.t);
			case TBlock(exprs):
				var restPacked = lowerRestPackBlock(exprs);
				if (restPacked != null) {
					{expr: restPacked, isStringLike: false};
				} else {
					materializeExprWithPrefix(lowerExprWithPrefix(expr), expr.t);
				}
			case TArray(target, index) if (isDynamicIndexTarget(target)):
				{
					expr: lowerDynamicIndexRead(lowerExpr(target).expr, recoverErasedInt(index, lowerExpr(index).expr), expr.t),
					isStringLike: isStringType(expr.t)
				};
			case TArray(target, index):
				var loweredTarget = recoverSharedArrayReceiver(target, lowerExpr(target).expr);
				var loweredIndex = recoverErasedInt(index, lowerExpr(index).expr);
				var indexed = usesSharedArrayCarrier(target) ? GoExpr.GoCall(GoExpr.GoSelector(loweredTarget, "Get"),
					[loweredIndex]) : GoExpr.GoIndex(loweredTarget, loweredIndex);
				{
					expr: normalizeNativeSliceElementRead(target, indexed),
					isStringLike: isStringType(expr.t)
				};
			case TEnumIndex(inner):
				{
					expr: GoExpr.GoSelector(lowerExpr(inner).expr, "tag"),
					isStringLike: false
				};
			case TEnumParameter(target, constructor, index):
				var payload = GoExpr.GoIndex(GoExpr.GoSelector(lowerExpr(target).expr, "params"), GoExpr.GoIntLiteral(index));
				var payloadType = enumPayloadStorageGoType(constructor, index, expr.t);
				var needsNilSafePayload = isAdmittedPortableFacadeEnumType(target.t) || enumPayloadGoTypeCanBeNil(expr.t, payloadType);
				{
					expr: payloadType == "any" ? payload : needsNilSafePayload ? lowerNullableAwareTypeAssertExpr(payload,
						expr.t) : GoExpr.GoTypeAssert(payload, payloadType),
					isStringLike: isStringType(expr.t)
				};
			case TNew(classRef, typeParams, args):
				var classType = classRef.get();
				noteSourceOwnedStdlibUsage(classType);
				var loweredArgs = [
					for (index in 0...args.length)
						lowerConstructorArg(classType, args[index], index, typeParams)
				];
				var ctorInfo = resolveConstructorInfo(classType);
				if (ctorInfo != null
					&& !GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType))
					&& loweredArgs.length < ctorInfo.defaults.length) {
					for (i in loweredArgs.length...ctorInfo.defaults.length) {
						var defaultValue = ctorInfo.defaults[i];
						if (defaultValue == null) {
							Context.fatalError("Missing required constructor argument at position " + i, expr.pos);
						}
						loweredArgs.push(lowerConstructorArg(classType, defaultValue, i, typeParams));
					}
				}
				if (GoTypeMapper.isNativeAnyMapType(expr.t)) {
					{
						expr: GoExpr.GoCompositeLiteral(GoType.map(GoType.parse("string"), GoType.parse("any")), []),
						isStringLike: false
					};
				} else if (isNativeGoStructExtern(classType)) {
					if (loweredArgs.length != 0) {
						Context.fatalError("Native Go struct zero-value construction does not accept arguments", expr.pos);
					}
					{
						expr: GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoCompositeLiteral(nativeGoStructType(classType), [])),
						isStringLike: false
					};
				} else if (useTypedGoConcurrencySpecialization() && isGoChanClass(classType)) {
					noteLoweringAttempt("go.concurrency.typed", "go_chan_new", expr.pos, "Attempt typed go.Chan constructor specialization.");
					var elementEligibility = goChanElementEligibility(expr.t, "Could not resolve go.Chan element type for constructor specialization.");
					if (elementEligibility.eligible) {
						var elementGoType = elementEligibility.goType;
						requireStdlibShimGroup("go_concurrency");
						registerNativeChanElementGoType(elementGoType);
						noteProvenConcurrencyFastpathHit(expr.pos);
						noteLoweringSuccess("go.concurrency.typed", "go_chan_new", expr.pos,
							'Applied typed go.Chan constructor specialization (element type: ' + elementGoType + ").");
						{
							expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_newChan", elementGoType)), [GoExpr.GoIntLiteral(0)]),
							isStringLike: false
						};
					} else {
						noteProvenConcurrencyFastpathFallback(expr.pos);
						noteLoweringFallback("go.concurrency.typed", "go_chan_new_unmorphable", expr.pos,
							withEligibilityReason("Could not monomorphize go.Chan element type for constructor specialization.", elementEligibility));
						{
							expr: GoExpr.GoCall(GoExpr.GoIdent(constructorSymbol(classType)), loweredArgs),
							isStringLike: false
						};
					}
				} else if (classType.pack.length == 0 && classType.name == "Array") {
					{
						expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.NewArray"), []),
						isStringLike: false
					};
				} else {
					{
						expr: GoExpr.GoCall(GoExpr.GoIdent(constructorSymbol(classType)), loweredArgs),
						isStringLike: false
					};
				}
			case TFunction(func):
				{
					expr: lowerFunctionLiteral(func),
					isStringLike: false
				};
			case TLocal(variable):
				var localExpr:GoExpr = GoExpr.GoIdent(localVarName(variable));
				var narrowedStorageGoType = registeredNarrowedPrimitiveStorageGoType(variable);
				var arrayStorageOverride = localArrayStorageOverrides.exists(variable.id) ? localArrayStorageOverrides.get(variable.id) : null;
				var variableGoType = arrayStorageOverride != null ? typeToGoType(arrayStorageOverride) : (narrowedStorageGoType == null ? valueStorageGoType(variable.t) : narrowedStorageGoType);
				var exprGoType = valueStorageGoType(expr.t);
				var optionalPrimitiveGoType = registeredOptionalPrimitiveParamGoType(variable);
				var nonNullPrimitiveGoType = registeredNonNullPrimitiveLocalGoType(variable);
				if (narrowedStorageGoType != null) {
					localExpr = GoExpr.GoIdent(localVarName(variable));
				} else if (nonNullPrimitiveGoType != null && variableGoType == "any") {
					localExpr = GoExpr.GoTypeAssert(localExpr, nonNullPrimitiveGoType);
				} else if (optionalPrimitiveGoType != null) {
					// A nil-capable primitive parameter (`?x:Int`, `x:Null<Float>`, or a
					// carrier-ABI default) is stored as Go `any`. Like a `Null<T>` local, a
					// read typed `Null<T>` keeps that storage so an omitted argument is Haxe
					// null; only a read typed as the plain primitive asserts the value.
					if (exprGoType != "any")
						localExpr = GoExpr.GoTypeAssert(localExpr, optionalPrimitiveGoType);
				} else if (variableGoType == "any" && exprGoType != "any") {
					localExpr = GoExpr.GoTypeAssert(localExpr, exprGoType);
				} else if (variableGoType != exprGoType) {
					// Local polymorphic functions retain their declaration's erased ABI.
					// Adapt that carrier before a concrete use-site signature consumes it.
					localExpr = adaptErasedFunctionCallArg(localExpr, variable.t, expr.t);
				}
				{
					expr: localExpr,
					isStringLike: isStringType(expr.t)
				};
			case TIdent(name):
				{
					expr: GoExpr.GoIdent(name),
					isStringLike: isStringType(expr.t)
				};
			case TParenthesis(inner):
				lowerExpr(inner);
			case TMeta(_, inner):
				lowerExpr(inner);
			case TCast(inner, _):
				// The typer's unsafe Int-to-Float cast (inlined Float parameters and
				// structure fields) converts the value; its destination is unknown here.
				var widenedCast = lowerIntToFloatSlot(expr, expr.t);
				if (widenedCast != null)
					return materializeExprWithPrefix(widenedCast, expr.t);
				// Array storage has no source-retaining structural member view yet.
				// Check the cast itself: inlining can erase its surrounding API call.
				if (isArrayType(inner.t) && isAnonymousObjectType(expr.t))
					Context.fatalError("Array-to-structural casts are not supported on Go; retain a concrete iterable carrier", expr.pos);
				final checkedTestType = checkedCastTestType(expr);
				if (checkedTestType != null && isTestedCheckedCast(expr))
					return {expr: lowerCheckedCastExpr(inner, checkedTestType, expr.t, expr.pos), isStringLike: isStringType(expr.t)};
				var loweredInner = lowerExpr(inner);
				var innerGoType = castOperandGoType(expr, inner);
				var castGoType = typeToGoType(expr.t);
				var castExpr = loweredInner.expr;
				// Array-like casts inside inline abstracts expose their underlying storage.
				// Convert only when an assignment, call, or return supplies a real expected
				// type; converting here turns every Vector index/length access into a copy.
				var storageTransparentArrayCast = isArrayType(inner.t) && isArrayType(expr.t);
				// `cast d` of a `Dynamic` value to Int, Float, Bool or String (also
				// `Any` promoted to them) converts like an implicit slot does.
				var dynamicCast = isDynamicValueType(inner.t)
					&& !isDynamicValueType(expr.t) ? lowerDynamicSlotExpr(castExpr, expr.t) : null;
				// A Float read of a type parameter or another erased value
				// (`cast value`) can find an Int there.
				if (dynamicCast == null && innerGoType == "any" && !storageTransparentArrayCast)
					dynamicCast = lowerUnprovenFloatRead(castExpr, inner.t, expr.t);
				// `castLoweringTypesAnyOperand` mirrors which branches below type an `any`
				// operand; keep the two in step.
				if (dynamicCast != null) {
					castExpr = dynamicCast;
				} else if (!storageTransparentArrayCast && innerGoType != castGoType) {
					if (castGoType != "any" && innerGoType == "any") {
						castExpr = lowerNullableAwareTypeAssertExpr(castExpr, expr.t);
					} else if (castGoType == "any" && innerGoType != "any" && !exprBackedByAny(inner)) {
						castExpr = GoExpr.GoCall(GoExpr.GoIdent("any"), [castExpr]);
					} else {
						var concreteDowncast = lowerConcreteClassDowncastExpr(castExpr, inner.t, expr.t);
						if (concreteDowncast != null) {
							castExpr = concreteDowncast;
						} else if (isInterfaceType(inner.t)
							&& !isInterfaceType(expr.t)
							&& interfaceViewSourceGoType(inner) != castGoType) {
							// What: retain Haxe's proven interface-to-concrete nominal cast in Go.
							// Why: multi-type abstracts such as Map store IMap but inline calls through
							// their selected concrete implementation; dropping the cast leaves an
							// interface receiver with a concrete-only method selector.
							// How: use the ordinary Go type assertion for the concrete target type,
							// unless the operand only views a value of that Go type as the interface.
							castExpr = GoExpr.GoTypeAssert(castExpr, castGoType);
						}
					}
				}
				{
					expr: castExpr,
					isStringLike: isStringType(expr.t)
				};
			case TIf(condition, thenBranch, elseBranch):
				materializeExprWithPrefix(lowerIfExpr(condition, thenBranch, elseBranch, expr.t), expr.t);
			case TSwitch(value, cases, defaultExpr):
				materializeExprWithPrefix(lowerSwitchExpr(value, cases, defaultExpr, expr.t), expr.t);
			case TTry(tryExpr, catches):
				materializeExprWithPrefix(lowerTryCatchExpr(tryExpr, catches, expr.t), expr.t);
			case TField(target, access):
				var lowered = lowerField(target, access, true, expr.t);
				{expr: adaptDeclaredFieldValue(access, lowered.expr, expr.t), isStringLike: lowered.isStringLike};
			case TCall(callee, args):
				var injected = lowerTargetCodeInjectionExpr(expr);
				injected != null ? injected : lowerCall(callee, args, expr.t);
			case TThrow(value):
				lowerThrowExprForType(value, expr.t);
			case TTypeExpr(moduleType):
				lowerTypeExpr(moduleType);
			case TBinop(op, left, right):
				switch (op) {
					case OpAssign:
						var indexedArrayAssign = lowerHaxeArrayIndexAssignExpr(left, right);
						if (indexedArrayAssign != null) {
							indexedArrayAssign;
						} else {
							var loweredTarget = lowerNativeValueFieldAssignmentTarget(left);
							var targetExpr = loweredTarget.expr;
							var loweredRight = lowerReturnedExprWithExpectedType(right, assignmentStorageType(left), declaredAssignmentStorage(left, right));
							var rightExpr = normalizeNativeStorageAssignment(left, loweredRight.expr);
							var resultExpr = normalizeNativeStorageAssignmentResult(left, targetExpr);
							{
								expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(left.t)],
									loweredTarget.prefix.concat(loweredRight.prefix)
										.concat([GoStmt.GoAssign(targetExpr, rightExpr), GoStmt.GoReturn(resultExpr)])),
									[]),
								isStringLike: isStringType(left.t)
							};
						}
					case OpAssignOp(assignOp):
						var sharedArrayAssign = lowerHaxeArrayIndexAssignOpExpr(left, right, assignOp, expr.pos);
						if (sharedArrayAssign != null) {
							sharedArrayAssign;
						} else {
							var targetExpr = lowerLValue(left);
							var loweredRight = lowerExprWithPrefix(right);
							var stringAppendFromSharedArray = isAdditionBinop(assignOp)
								&& (isStringType(left.t) || isStringType(right.t))
								&& isSharedArrayElementExpr(right);
							var rightExpr = stringAppendFromSharedArray ? lowerSharedArrayElementStorageExpr(right) : upcastIfNeeded(loweredRight.expr,
								right.t, left.t, right);
							if (!stringAppendFromSharedArray && isSharedArrayElementExpr(right)) {
								rightExpr = coerceStoredArrayElementExpr(rightExpr, left.t);
							}
							var leftValueExpr = normalizeNativeStorageAssignmentResult(left, targetExpr);
							var assignExpr = lowerAssignOpExpr(assignOp, leftValueExpr, rightExpr, left.t, right.t, expr.pos, stringAppendFromSharedArray);
							var storageExpr = normalizeNativeStorageAssignment(left, assignExpr);
							var resultExpr = normalizeNativeStorageAssignmentResult(left, targetExpr);
							{
								expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(left.t)],
									loweredRight.prefix.concat([GoStmt.GoAssign(targetExpr, storageExpr), GoStmt.GoReturn(resultExpr)])),
									[]),
								isStringLike: isStringType(left.t)
							};
						}
					case _:
						lowerBinop(op, left, right, expr.t);
				}
			case TUnop(op, postFix, value):
				var sharedArrayUnit = (op == OpIncrement || op == OpDecrement) ? lowerHaxeArrayIndexUnitExpr(value, op, postFix, expr.pos) : null;
				if (sharedArrayUnit != null) {
					return {expr: dynamicUnitResult(sharedArrayUnit.expr, value, expr.t), isStringLike: sharedArrayUnit.isStringLike};
				}
				if (postFix) {
					return switch (op) {
						case OpIncrement, OpDecrement:
							var target = lowerLValue(value);
							var temp = freshTempName("hx_post");
							var opSymbol = op == OpIncrement ? GoBinaryOperator.Add : GoBinaryOperator.Subtract;
							{
								expr: dynamicUnitResult(GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(value.t)], [
									GoStmt.GoVarDecl(temp, null, nullableNumericStorageRead(target, value.t), true),
									GoStmt.GoAssign(target, unitStepExpr(unitStepSource(target, temp, value.t), opSymbol, value.t, expr.pos)),
									GoStmt.GoReturn(GoExpr.GoIdent(temp))
								]), []), value, expr.t),
								isStringLike: isStringType(expr.t)
							};
						case _:
							unsupportedExpr(expr, "Unsupported postfix unary operator");
					};
				}
				return switch (op) {
					case OpIncrement, OpDecrement if (isNullablePrimitiveType(value.t)):
						// Read the nil-capable storage once; the operator's value is the typed result.
						var target = lowerLValue(value);
						var next = freshTempName("hx_pre");
						var opSymbol = op == OpIncrement ? GoBinaryOperator.Add : GoBinaryOperator.Subtract;
						{
							expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(value.t)], [
								GoStmt.GoVarDecl(next, null, unitStepExpr(nullableNumericStorageRead(target, value.t), opSymbol, value.t, expr.pos), true),
								GoStmt.GoAssign(target, GoExpr.GoIdent(next)),
								GoStmt.GoReturn(GoExpr.GoIdent(next))
							]), []),
							isStringLike: false
						};
					case OpIncrement, OpDecrement:
						var target = lowerLValue(value);
						var opSymbol = op == OpIncrement ? GoBinaryOperator.Add : GoBinaryOperator.Subtract;
						{
							expr: dynamicUnitResult(GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(value.t)], [
								GoStmt.GoAssign(target, unitStepExpr(target, opSymbol, value.t, expr.pos)),
								GoStmt.GoReturn(target)
							]), []), value, expr.t),
							isStringLike: isStringType(expr.t)
						};
					case OpNot | OpNeg | OpNegBits if (isDynamicOperand(value)):
						{expr: lowerDynamicUnopExpr(op, lowerExpr(asDynamicOperand(value)).expr, expr.t), isStringLike: false};
					case _:
						var loweredValue = nullableUnaryOperandExpr(lowerExpr(value).expr, value);
						var unaryExpr = if (isInt32SemanticType(expr.t, expr.pos) && (op == OpNeg || op == OpNegBits)) {
							GoExprOperatorOps.widenNativeInt32Expr(GoExpr.GoUnary(unopSymbol(op), GoExpr.GoCall(GoExpr.GoIdent("int32"), [loweredValue])));
						} else {
							GoExpr.GoUnary(unopSymbol(op), loweredValue);
						}
						{
							expr: unaryExpr,
							isStringLike: isStringType(expr.t)
						};
				};
			case _:
				unsupportedExpr(expr, "Unsupported expression");
		};
	}

	/**
		What
		Lower the framework raw Go escape hatch `__go__`.

		Why
		`CompilerInit` already declares `targetCodeInjectionName: "__go__"`, and sibling
		backends (`reflaxe.rust`, `reflaxe.ocaml`) treat raw target injection as an explicit
		backend responsibility. Before this hook existed, `haxe.go` policy scanners could
		recognize `__go__`, but the manual lowering pipeline never turned it into raw Go,
		so allowed callsites still emitted unresolved `__go__(...)` into generated output.

		How
		Recognize typed `__go__` calls, require a constant first string argument, and expand
		`{0}`, `{1}`, ... placeholders by lowering only the referenced Haxe expressions and
		printing them with `GoASTPrinter.printExprForInjection`. If the template has no
		placeholders, treat it as literal raw Go text.
	**/
	function lowerTargetCodeInjectionExpr(expr:TypedExpr):Null<LoweredExpr> {
		if (!GoProfileContractAnalyzer.isGoInjectionCall(expr)) {
			return null;
		}

		var arguments = switch (expr.expr) {
			case TCall(_, args): args;
			case _: null;
		};
		if (arguments == null) {
			return null;
		}

		if (arguments.length == 0) {
			Context.error("__go__ requires at least one constant String argument.", expr.pos);
			return {
				expr: GoExpr.GoNil,
				isStringLike: isStringType(expr.t)
			};
		}

		var injectionString = switch (arguments[0].expr) {
			case TConst(TString(value)): value;
			case _:
				Context.error("__go__ first parameter must be a constant String.", arguments[0].pos);
				null;
		};
		if (injectionString == null) {
			return {
				expr: GoExpr.GoNil,
				isStringLike: isStringType(expr.t)
			};
		}

		var cachedArgs:Array<Null<GoExpr>> = [for (_ in 1...arguments.length) null];
		function getRenderedArg(index:Int):Null<String> {
			if (index < 0 || index >= cachedArgs.length) {
				return null;
			}
			if (cachedArgs[index] == null) {
				cachedArgs[index] = lowerExpr(arguments[index + 1]).expr;
			}
			return GoASTPrinter.printExprForInjection(cachedArgs[index]);
		}

		var rendered = new StringBuf();
		var lastMatchPosition:Null<{pos:Int, len:Int}> = null;
		~/{(\d+)}/g.map(injectionString, function(ereg) {
			var lastPos = lastMatchPosition == null ? 0 : lastMatchPosition.pos + lastMatchPosition.len;
			lastMatchPosition = ereg.matchedPos();
			if (lastMatchPosition.pos != lastPos) {
				rendered.add(injectionString.substring(lastPos, lastMatchPosition.pos));
			}

			var expressionIndex = Std.parseInt(ereg.matched(1));
			if (expressionIndex != null) {
				var compiled = getRenderedArg(expressionIndex);
				if (compiled != null) {
					rendered.add(compiled);
				}
			}
			return "";
		});

		if (lastMatchPosition == null) {
			rendered.add(injectionString);
		} else {
			rendered.add(injectionString.substring(lastMatchPosition.pos + lastMatchPosition.len));
		}

		return {
			expr: GoExpr.GoRaw(rendered.toString()),
			isStringLike: isStringType(expr.t)
		};
	}

	function lowerTargetCodeInjectionCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (!isTargetCodeInjectionCallee(callee)) {
			return null;
		}

		if (args.length == 0) {
			Context.error("__go__ requires at least one constant String argument.", callee.pos);
			return {
				expr: GoExpr.GoNil,
				isStringLike: isStringType(returnType)
			};
		}

		var injectionString = switch (args[0].expr) {
			case TConst(TString(value)): value;
			case _:
				Context.error("__go__ first parameter must be a constant String.", args[0].pos);
				null;
		};
		if (injectionString == null) {
			return {
				expr: GoExpr.GoNil,
				isStringLike: isStringType(returnType)
			};
		}

		var cachedArgs:Array<Null<GoExpr>> = [for (_ in 1...args.length) null];
		function getRenderedArg(index:Int):Null<String> {
			if (index < 0 || index >= cachedArgs.length) {
				return null;
			}
			if (cachedArgs[index] == null) {
				cachedArgs[index] = lowerExpr(args[index + 1]).expr;
			}
			return GoASTPrinter.printExprForInjection(cachedArgs[index]);
		}

		var rendered = new StringBuf();
		var lastMatchPosition:Null<{pos:Int, len:Int}> = null;
		~/{(\d+)}/g.map(injectionString, function(ereg) {
			var lastPos = lastMatchPosition == null ? 0 : lastMatchPosition.pos + lastMatchPosition.len;
			lastMatchPosition = ereg.matchedPos();
			if (lastMatchPosition.pos != lastPos) {
				rendered.add(injectionString.substring(lastPos, lastMatchPosition.pos));
			}

			var expressionIndex = Std.parseInt(ereg.matched(1));
			if (expressionIndex != null) {
				var compiled = getRenderedArg(expressionIndex);
				if (compiled != null) {
					rendered.add(compiled);
				}
			}
			return "";
		});

		if (lastMatchPosition == null) {
			rendered.add(injectionString);
		} else {
			rendered.add(injectionString.substring(lastMatchPosition.pos + lastMatchPosition.len));
		}

		return {
			expr: GoExpr.GoRaw(rendered.toString()),
			isStringLike: isStringType(returnType)
		};
	}

	function isTargetCodeInjectionCallee(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TIdent(name):
				name == "__go__";
			case TLocal(variable):
				variable.name == "__go__";
			case TField(_, fieldAccess):
				switch (fieldAccess) {
					case FInstance(_, _, classField) | FStatic(_, classField) | FAnon(classField) | FClosure(_, classField):
						GoTypeMapper.referencedFieldName(classField) == "__go__";
					case FEnum(_, enumField):
						enumField.name == "__go__";
					case FDynamic(name):
						name == "__go__";
				}
			case _:
				false;
		};
	}

	function materializeExprWithPrefix(lowered:LoweredExprWithPrefix, resultType:Type):LoweredExpr {
		if (lowered.prefix.length == 0) {
			return {
				expr: lowered.expr,
				isStringLike: lowered.isStringLike
			};
		}

		if (isVoidType(resultType)) {
			return {
				expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], lowered.prefix), []),
				isStringLike: false
			};
		}

		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [valueStorageGoType(resultType)], lowered.prefix.concat([GoStmt.GoReturn(lowered.expr)])), []),
			isStringLike: lowered.isStringLike
		};
	}

	function lowerExprWithPrefix(expr:TypedExpr):LoweredExprWithPrefix {
		var anonymousMutation = lowerAnonymousMutation(expr);
		if (anonymousMutation != null)
			return {prefix: [], expr: anonymousMutation.expr, isStringLike: anonymousMutation.isStringLike};
		return switch (expr.expr) {
			case TBlock(exprs):
				var storageOverride = vectorBlockStorageOverride(expr.t, exprs);
				if (storageOverride != null) {
					localArrayStorageOverrides.set(storageOverride.variable.id, storageOverride.storageType);
				}
				var result:LoweredExprWithPrefix = if (exprs.length == 0) {
					{prefix: [], expr: GoExpr.GoNil, isStringLike: false};
				} else {
					var prefix = new Array<GoStmt>();
					for (index in 0...exprs.length - 1) {
						prefix = prefix.concat(withoutThrowFallback(function() return lowerToStatements(exprs[index])));
					}
					var tailExpr = exprs[exprs.length - 1];
					var tail = lowerCallableBranch(tailExpr, expr.t, function() {
						var lowered = lowerExprWithExpectedUpcast(tailExpr, expr.t);
						// Inline Any conversions can retain erased tail storage while the
						// block itself promises a concrete reference result.
						var recovered = typeToGoType(tailExpr.t) == "any"
							&& !isAnonymousObjectType(expr.t) ? lowerNullableAwareTypeAssertExpr(lowered.expr, expr.t) : lowered.expr;
						return {prefix: lowered.prefix, expr: recovered, isStringLike: lowered.isStringLike};
					});
					{
						prefix: prefix.concat(tail.prefix),
						expr: tail.expr,
						isStringLike: tail.isStringLike
					};
				};
				if (storageOverride != null) {
					localArrayStorageOverrides.remove(storageOverride.variable.id);
				}
				result;
			case TSwitch(value, cases, defaultExpr):
				lowerSwitchExpr(value, cases, defaultExpr, expr.t);
			case TIf(condition, thenBranch, elseBranch):
				lowerIfExpr(condition, thenBranch, elseBranch, expr.t);
			case TTry(tryExpr, catches):
				lowerTryCatchExpr(tryExpr, catches, expr.t);
			case TObjectDecl(fields):
				lowerObjectDeclExpr(fields);
			case TArray(target, index) if (isDynamicIndexTarget(target)):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				{
					prefix: loweredTarget.prefix.concat(loweredIndex.prefix),
					expr: lowerDynamicIndexRead(loweredTarget.expr, recoverErasedInt(index, loweredIndex.expr), expr.t),
					isStringLike: isStringType(expr.t)
				};
			case TArray(target, index):
				var loweredTarget = lowerExprWithPrefix(target);
				var loweredIndex = lowerExprWithPrefix(index);
				var targetExpr = recoverSharedArrayReceiver(target, loweredTarget.expr);
				var indexExpr = recoverErasedInt(index, loweredIndex.expr);
				var indexed = usesSharedArrayCarrier(target) ? GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Get"),
					[indexExpr]) : GoExpr.GoIndex(targetExpr, indexExpr);
				{
					prefix: loweredTarget.prefix.concat(loweredIndex.prefix),
					expr: normalizeNativeSliceElementRead(target, indexed),
					isStringLike: isStringType(expr.t)
				};
			case TUnop(op, postFix, value):
				var sharedArrayUnit = (op == OpIncrement || op == OpDecrement) ? lowerHaxeArrayIndexUnitExpr(value, op, postFix, expr.pos) : null;
				if (sharedArrayUnit != null) {
					{
						prefix: [],
						expr: dynamicUnitResult(sharedArrayUnit.expr, value, expr.t),
						isStringLike: sharedArrayUnit.isStringLike
					};
				} else if (postFix) {
					switch (op) {
						case OpIncrement, OpDecrement:
							var target = lowerLValue(value);
							var temp = freshTempName("hx_post");
							var opSymbol = op == OpIncrement ? GoBinaryOperator.Add : GoBinaryOperator.Subtract;
							{
								prefix: [
									GoStmt.GoVarDecl(temp, null, nullableNumericStorageRead(target, value.t), true),
									GoStmt.GoAssign(target, unitStepExpr(unitStepSource(target, temp, value.t), opSymbol, value.t, expr.pos))
								],
								expr: dynamicUnitResult(GoExpr.GoIdent(temp), value, expr.t),
								isStringLike: false
							};
						case _:
							Context.fatalError("Unsupported postfix unary operator :: " + Std.string(expr.expr), expr.pos);
							{
								prefix: [],
								expr: GoExpr.GoNil,
								isStringLike: false
							};
					}
				} else {
					var lowered = lowerExpr(expr);
					{
						prefix: [],
						expr: lowered.expr,
						isStringLike: lowered.isStringLike
					};
				}
			case TMeta(_, inner):
				lowerExprWithPrefix(inner);
			case TParenthesis(inner):
				lowerExprWithPrefix(inner);
			case TCast(inner, _):
				var lowered = lowerExpr(expr);
				{
					prefix: [],
					expr: lowered.expr,
					isStringLike: lowered.isStringLike
				};
			case _:
				var lowered = lowerExpr(expr);
				{
					prefix: [],
					expr: lowered.expr,
					isStringLike: lowered.isStringLike
				};
		};
	}

	function lowerTypeExpr(moduleType:ModuleType):LoweredExpr {
		requiresTypeValueSupport = true;
		var markerType = moduleTypeRepresentsEnumValue(moduleType) ? "hxrt__TypeEnumValue" : "hxrt__TypeClassValue";
		return {
			expr: GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoCompositeLiteral(GoType.named(markerType), [
				GoCompositeElement.GoCompositeField("name",
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral(moduleTypeDisplayName(moduleType))]))
			])),
			isStringLike: false
		};
	}

	function lowerTestAstStmtDecls():Array<GoDecl> {
		var testCase = Context.definedValue(GoCompilerDefine.DefineTestAstStatementCase);
		if (testCase == null || testCase == "") {
			return [];
		}

		var emitted = GoTestAstFixtureEmitter.emit(testCase);
		if (emitted == null) {
			Context.fatalError('Unknown AST statement test case "' + testCase + '"', Context.currentPos());
			return [];
		}

		return emitted;
	}

	function moduleTypeRepresentsEnumValue(moduleType:ModuleType):Bool {
		return switch (moduleType) {
			case TEnumDecl(_):
				true;
			case TTypeDecl(typeRef):
				switch (Context.follow(TType(typeRef, []))) {
					case TEnum(_, _):
						true;
					case _:
						false;
				}
			case _:
				false;
		};
	}

	function moduleTypeDisplayName(moduleType:ModuleType):String {
		return switch (moduleType) {
			case TClassDecl(classRef):
				fullClassName(classRef.get());
			case TEnumDecl(enumRef):
				fullEnumName(enumRef.get());
			case TTypeDecl(typeRef):
				var typeDef = typeRef.get();
				typeDef.pack.length == 0 ? typeDef.name : typeDef.pack.join(".") + "." + typeDef.name;
			case TAbstract(abstractRef):
				var abstractType = abstractRef.get();
				abstractType.pack.length == 0 ? abstractType.name : abstractType.pack.join(".") + "." + abstractType.name;
		};
	}

	function lowerConst(constant:TConstant):LoweredExpr {
		return switch (constant) {
			case TNull:
				{expr: GoExpr.GoNil, isStringLike: true};
			case TInt(value):
				{expr: GoExpr.GoIntLiteral(value), isStringLike: false};
			case TFloat(value):
				{expr: GoExpr.GoFloatLiteral(value), isStringLike: false};
			case TString(value):
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral(value)]),
					isStringLike: true
				};
			case TBool(value):
				{expr: GoExpr.GoBoolLiteral(value), isStringLike: false};
			case TThis:
				{expr: GoExpr.GoIdent("self"), isStringLike: false};
			case TSuper:
				{expr: GoExpr.GoIdent("self"), isStringLike: false};
		};
	}

	/** Keep direct declarations as Go calls; only extracted values carry identity. */
	function lowerDirectCallee(callee:TypedExpr):GoExpr {
		return switch (callee.expr) {
			case TMeta(_, inner) | TParenthesis(inner): lowerDirectCallee(inner);
			case TCast(_, _): lowerExpr(callee).expr;
			case TField(target, FDynamic(name)) if (isAnonymousObjectType(target.t)):
				// Haxe synthesizes structural property accessors as dynamic fields,
				// but the call still carries their precise function type. Recover the
				// erased member before placing it in the typed invocation carrier.
				lowerAnonymousFieldRead(lowerExpr(target).expr, name, callee.t);
			case TField(target, access):
				var value = lowerField(target, access, false).expr;
				isFunctionValueCall(callee) ? adaptDeclaredFieldValue(access, value, callee.t) : value;
			case _:
				var lowered = lowerExpr(callee).expr;
				// Portable arrays erase element storage, including callable carriers.
				isSharedArrayElementExpr(callee) ? coerceStoredArrayElementExpr(lowered, callee.t) : lowered;
		};
	}

	/** Source-owned specializations can receive a known declaration or its alias. */
	function lowerSpecializedCallableTarget(callee:TypedExpr):GoExpr {
		var value = lowerDirectCallee(callee);
		return isFunctionValueCall(callee) ? functionValueCallable(value) : value;
	}

	/** Mutable defaults need fresh extraction until a function is assigned. */
	function isDynamicMethod(field:ClassField):Bool {
		return switch (field.kind) {
			case FMethod(MethDynamic): true;
			case _: false;
		};
	}

	function isOrdinaryMethod(field:ClassField):Bool {
		return switch (field.kind) {
			case FMethod(MethDynamic): false;
			case FMethod(_): true;
			case _: false;
		};
	}

	/**
		Bind a source method through the live logical receiver, evaluated once.
		A callback saved by a base constructor must see a later subclass rebinding
		in both invocation and comparison. Interfaces use the same receiver accessor.
	**/
	function lowerBoundFunctionValue(target:GoExpr, classType:ClassType, methodType:Type, name:String, selector:String, ?implementation:TFunc):GoExpr {
		return switch (Context.follow(methodType)) {
			case TFun(args, result):
				var receiverName = freshTempName("hx_receiver");
				var receiver = GoExpr.GoIdent(receiverName);
				var canonical = classType.isInterface ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.FunctionReceiver"),
					[receiver]) : GoExpr.GoSelector(receiver, "__hx_this");
				var dispatch = classType.isInterface ? GoExpr.GoTypeAssert(canonical, classTypeName(classType)) : canonical;
				pushFunctionVarNameScope();
				var params = new Array<GoParam>();
				var actuals = new Array<GoExpr>();
				var useCarrierAbi = classType.isInterface || methodUsesCarrierOptionalAbi(classType, name);
				for (index in 0...args.length) {
					var sourceArg = implementation == null ? null : implementation.args[index];
					var argName = sourceArg == null ? "hx_arg_" + index : localVarName(sourceArg.v);
					params.push({name: argName, typeName: GoType.parse(functionParameterStorageGoType(args[index]))});
					var actual:GoExpr = GoExpr.GoIdent(argName);
					if (sourceArg != null
						&& functionParameterStorageGoType(args[index]) == "any"
						&& !isOptionalPrimitiveFunctionArg(sourceArg, args[index], useCarrierAbi)
						&& !isNullablePrimitiveParamType(sourceArg.v.t, args[index])) {
						// The declaration uses a scalar after applying its default even when
						// Haxe retains Null<T> on the source argument variable.
						actual = recoverStoredGoValue(actual, GoType.parse(scalarGoType(sourceArg.v.t)));
					}
					actuals.push(actual);
				}
				// Interface implementations own their defaults; direct scalar signatures
				// need the missing-argument conversion in this bound value instead.
				var body = implementation == null || useCarrierAbi ? [] : lowerParameterDefaultPrelude(implementation, args, params);
				var call = GoExpr.GoCall(GoExpr.GoSelector(dispatch, selector), actuals);
				body.push(isVoidType(result) ? GoStmt.GoExprStmt(call) : GoStmt.GoReturn(call));
				var callable = GoExpr.GoFuncLiteral(params, lowerFunctionResults(result), body);
				valueRecovery.noteLiteralSource(callable);
				popFunctionVarNameScope();
				var receiverGetter = GoExpr.GoFuncLiteral([], [GoType.parse("any")], [GoStmt.GoReturn(canonical)]);
				GoExpr.GoCall(GoExpr.GoFuncLiteral([], [
					GoType.parse(GoTypeMapper.typeToGoType(methodType, classTypeNameForMappedType, enumTypeName))
				], [
					GoStmt.GoVarDecl(receiverName, null, target, true),
					GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("hxrt.BoundFunction"), [callable, receiverGetter, GoExpr.GoStringLiteral(name)]))
				]), []);
			case _: target;
		};
	}

	/** Read the actual source declaration, then adapt its value to a structural slot. */
	function lowerStructuralMemberRead(source:GoExpr, sourceClass:ClassType, field:ClassField, targetType:Type):Null<GoExpr> {
		// Accessor-only properties have no source-visible raw slot. Their getter
		// and setter methods remain available through the same live source view.
		switch (field.kind) {
			case FVar(read, write) if (!hasReflectableGeneratedFieldStorage(read, write)):
				return null;
			case _:
		}
		var sourceType = field.type;
		var selector = normalizeIdent(field.name);
		if (sourceClass.isInterface) {
			for (member in appliedInterfaceMembers(sourceClass))
				if (member.field.name == field.name) {
					sourceType = member.type;
					selector = interfaceFieldName(member.owner, member.field);
					break;
				}
		}
		// `sourceClass` declares or inherits `field`; see `GoDeclaredFunctionMemo` for that key.
		var value = isOrdinaryMethod(field) ? lowerBoundFunctionValue(source, sourceClass, sourceType, field.name, selector,
			declaredFunctions.get(sourceClass, field)) : GoExpr.GoSelector(source, selector);
		if (isDynamicMethod(field))
			value = GoExpr.GoCall(GoExpr.GoIdent("hxrt.ReadDynamicFunction"), [value]);

		return value;
	}

	/** Only source storage fields are writable; a target method declaration is not storage authority. */
	function lowerStructuralMemberWrite(source:GoExpr, sourceClass:ClassType, field:ClassField, targetType:Type, incoming:GoExpr):Null<GoStmt> {
		var writable = switch (field.kind) {
			case FMethod(MethDynamic): true;
			case FVar(_, AccNormal): true;
			case _: false;
		};
		if (!writable)
			return null;
		var value = lowerNullableAwareTypeAssertExpr(incoming, field.type);
		return GoStmt.GoAssign(GoExpr.GoSelector(source, normalizeIdent(field.name)), value);
	}

	/**
		What: Adapt a generic declaration after extracting its function value.
		Why: Haxe applies type parameters at the use site, while the emitted shared
		Go declaration keeps erased parameters and results. The carrier must match
		that applied type before entering locals, sorting or other typed storage.
		How: Use declaration metadata, exclude native boundaries, and reuse the
		identity-preserving callable adapter. Direct calls bypass this extraction.
	**/
	function adaptDeclaredFieldValue(access:FieldAccess, value:GoExpr, applied:Type):GoExpr {
		var declared = switch (access) {
			case FStatic(owner, field) | FInstance(owner, _, field) if (!owner.get().isExtern): field.get().type;
			case FClosure(owner, field) if (owner != null && !owner.c.get().isExtern): field.get().type;
			case _: null;
		};
		if (declared == null) {
			return value;
		}
		if (valueStorageGoType(declared) == "any" && valueStorageGoType(applied) != "any") {
			// A source generic field has erased physical storage even when its use
			// has a precise type. Recover once before a receiver, argument or scalar
			// operation can consume it; nil remains a valid reference value.
			return lowerNullableAwareTypeAssertExpr(value, applied);
		}
		return adaptErasedFunctionCallArg(value, declared, applied);
	}

	function lowerField(target:TypedExpr, access:FieldAccess, asValue:Bool = true, ?appliedType:Type):LoweredExpr {
		return switch (access) {
			case FStatic(classRef, field):
				var resolved = field.get();
				var classType = classRef.get();
				if (asValue && classType.pack.join(".") == "go" && classType.name == "NativePointer" && resolved.name == "of")
					Context.fatalError("go.NativePointer.of must be called directly; method values are unsupported", resolved.pos);
				if (asValue && isNativeChanClassOrImpl(classType))
					Context.fatalError(nativeChanOwnerName(classType) + "." + resolved.name + " must be called directly; method values are unsupported",
						target == null ? resolved.pos : target.pos);
				if (asValue && isNativeAnyImplClass(classType))
					Context.fatalError("go.NativeAny." + resolved.name + " must be called directly; method values are unsupported",
						target == null ? resolved.pos : target.pos);
				if (asValue && GoTypeMapper.nativeScalarCarrierClassGoType(classType) != null)
					Context.fatalError("go." + classType.name + "." + resolved.name + " must be called directly; method values are unsupported",
						target == null ? resolved.pos : target.pos);
				noteStaticStdlibFieldUsage(classType, resolved.name, resolved.pos);
				if (classType.isExtern) {
					var externPackage = externClassPackageName(classType);
					if (externPackage != null) {
						noteExternImportPath(classType, externPackage);
						var selector = GoExpr.GoSelector(GoExpr.GoIdent(externPackage), externFieldName(resolved));
						var adapted = if (!asValue) {
							null;
						} else if (isOrdinaryMethod(resolved)) {
							lowerImportedExternMethodValue(GoExpr.GoIdent(externPackage), classType, resolved, externFieldName(resolved), appliedType);
						} else {
							// A Go package-level variable, such as io.EOF, is native storage
							// like a struct field, so a read crosses the same import boundary.
							// Assignment targets and direct calls keep the bare selector.
							typeNativeScalarPackageRead(resolved, normalizeImportedExternFieldRead(classType, resolved, selector));
						};
						return {
							expr: adapted == null ? selector : adapted,
							isStringLike: isStringType(resolved.type)
						};
					}
				}
				{
					expr: asValue
					&& isOrdinaryMethod(resolved) ? lowerNamedFunctionValue(staticSymbol(classType, resolved.name),
						fullClassName(classType) + "." + resolved.name) : GoExpr.GoIdent(staticSymbol(classType, resolved.name)),
					isStringLike: isStringType(resolved.type)
				};
			case FInstance(classRef, _, field):
				var resolved = field.get();
				var classType = classRef.get();
				if (asValue && classType.pack.join(".") == "go" && classType.name == "NativePointer" && resolved.name == "get")
					Context.fatalError("go.NativePointer.get must be called directly; method values are unsupported", resolved.pos);
				if (asValue && isNativeChanClassOrImpl(classType))
					Context.fatalError(nativeChanOwnerName(classType) + "." + resolved.name + " must be called directly; method values are unsupported",
						target.pos);
				noteSourceOwnedStdlibUsage(classType);
				var loweredTarget = lowerExpr(target).expr;
				if (isSharedArrayElementExpr(target)) {
					loweredTarget = coerceStoredArrayElementExpr(loweredTarget, target.t);
				}
				if (asValue && !classType.isExtern && isDynamicMethod(resolved)) {
					return {
						expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ReadDynamicFunction"), [GoExpr.GoSelector(loweredTarget, normalizeIdent(resolved.name))]),
						isStringLike: false
					};
				}
				var staticInterfaceSelector = interfaceSelectorForStaticReceiver(target.t, resolved.name);

				if (isSuperTarget(target) && isMethodField(resolved)) {
					var baseSelector = GoExpr.GoSelector(GoExpr.GoIdent("self"), classTypeName(classType));
					return {
						expr: GoExpr.GoSelector(baseSelector, normalizeIdent(resolved.name)),
						isStringLike: isStringType(resolved.type)
					};
				}

				if (staticInterfaceSelector != null) {
					return {
						expr: GoExpr.GoSelector(loweredTarget, staticInterfaceSelector),
						isStringLike: isStringType(resolved.type)
					};
				}

				if (classType.isInterface) {
					return {
						expr: GoExpr.GoSelector(loweredTarget, interfaceFieldName(classType, resolved)),
						isStringLike: isStringType(resolved.type)
					};
				}

				if (classType.pack.length == 0 && classType.name == "String" && resolved.name == "length") {
					var lengthHelper = if (useStringFastpath()) {
						compilationContext.optimizerStringLengthFieldTypedLowerings++;
						"hxrt.StringLengthStringPtr";
					} else {
						compilationContext.optimizerStringLengthFieldLegacyLowerings++;
						"hxrt.StringLength";
					};
					return {
						expr: GoExpr.GoCall(GoExpr.GoIdent(lengthHelper), [loweredTarget]),
						isStringLike: false
					};
				}

				var restTargetName = resolveRestIteratorTargetName(target);
				var restFieldName = restIteratorFieldName(restTargetName, resolved.name);
				if (restFieldName != null) {
					return {
						expr: GoExpr.GoIdent(restFieldName),
						isStringLike: isStringType(resolved.type)
					};
				}
				if (resolved.name == "length" && isArrayType(target.t)) {
					{
						expr: usesSharedArrayCarrier(target) ? GoExpr.GoCall(GoExpr.GoSelector(loweredTarget, "Len"),
							[]) : GoExpr.GoCall(GoExpr.GoIdent("len"), [loweredTarget]),
						isStringLike: false
					};
				} else if (classType.isInterface) {
					{
						expr: GoExpr.GoSelector(loweredTarget, interfaceFieldName(classType, resolved)),
						isStringLike: isStringType(resolved.type)
					};
				} else if (classType.isExtern) {
					var externPackage = externClassPackageName(classType);
					if (externPackage != null) {
						noteExternImportPath(classType, externPackage);
					}
					{
						expr: normalizeImportedExternFieldRead(classType, resolved, GoExpr.GoSelector(loweredTarget, externFieldName(resolved))),
						isStringLike: isStringType(resolved.type)
					};
				} else if (shouldUseVirtualDispatch(classType, resolved, target.t)) {
					{
						expr: GoExpr.GoSelector(GoExpr.GoSelector(loweredTarget, "__hx_this"), normalizeIdent(resolved.name)),
						isStringLike: isStringType(resolved.type)
					};
				} else {
					{
						expr: GoExpr.GoSelector(loweredTarget, normalizeIdent(resolved.name)),
						isStringLike: isStringType(resolved.type)
					};
				}
			case FAnon(field):
				var resolved = field.get();
				// A field of a `Dynamic` element reads as a `Dynamic` field.
				if (isDynamicStructureReceiver(target)) {
					return {
						expr: lowerDynamicStructureFieldRead(target, resolved.name, appliedType, target.pos),
						isStringLike: appliedType != null && isStringType(appliedType)
					};
				}
				var loweredTarget = lowerExpr(target).expr;
				if (isSharedArrayElementExpr(target)) {
					loweredTarget = coerceStoredArrayElementExpr(loweredTarget, target.t);
				}
				if (isAnonymousObjectType(target.t)) {
					return {
						expr: lowerAnonymousFieldRead(loweredTarget, resolved.name, resolved.type),
						isStringLike: isStringType(resolved.type)
					};
				}

				var restTargetName = resolveRestIteratorTargetName(target);
				var restFieldName = restIteratorFieldName(restTargetName, resolved.name);
				if (restFieldName != null) {
					return {
						expr: GoExpr.GoIdent(restFieldName),
						isStringLike: isStringType(resolved.type)
					};
				}
				if (resolved.name == "length" && isArrayType(target.t)) {
					{
						expr: usesSharedArrayCarrier(target) ? GoExpr.GoCall(GoExpr.GoSelector(loweredTarget, "Len"),
							[]) : GoExpr.GoCall(GoExpr.GoIdent("len"), [loweredTarget]),
						isStringLike: false
					};
				} else {
					{
						expr: GoExpr.GoSelector(loweredTarget, normalizeIdent(resolved.name)),
						isStringLike: isStringType(resolved.type)
					};
				}
			case FDynamic(name):
				if (isDynamicStructureReceiver(target)) {
					return {
						expr: lowerDynamicStructureFieldRead(target, name, appliedType, target.pos),
						isStringLike: appliedType != null && isStringType(appliedType)
					};
				}
				var loweredTarget = lowerExpr(target).expr;
				if (isSharedArrayElementExpr(target) && typeToGoType(target.t) != "any") {
					loweredTarget = coerceStoredArrayElementExpr(loweredTarget, target.t);
				}
				if (isAnonymousObjectType(target.t)) {
					return {
						expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousGet"), [loweredTarget, GoExpr.GoStringLiteral(name)]),
						isStringLike: false
					};
				}
				if (isDynamicFieldReceiver(target)) {
					return {
						expr: lowerDynamicFieldRead(loweredTarget, name, appliedType, target.pos),
						isStringLike: false
					};
				}
				var dynamicExpr = if (name == "length" && isArrayType(target.t)) {
					usesSharedArrayCarrier(target) ? GoExpr.GoCall(GoExpr.GoSelector(loweredTarget, "Len"),
						[]) : GoExpr.GoCall(GoExpr.GoIdent("len"), [loweredTarget]);
				} else {
					GoExpr.GoSelector(loweredTarget, normalizeIdent(name));
				};
				{
					expr: dynamicExpr,
					isStringLike: false
				};
			case FClosure(classRef, field):
				var resolved = field.get();
				if (classRef != null) {
					var owner = classRef.c.get();
					if (owner.pack.join(".") == "go" && owner.name == "NativePointer" && resolved.name == "get")
						Context.fatalError("go.NativePointer.get must be called directly; method values are unsupported", resolved.pos);
					if (isNativeChanClassOrImpl(owner))
						Context.fatalError(nativeChanOwnerName(owner) + "." + resolved.name + " must be called directly; method values are unsupported",
							target.pos);
					if (owner.pack.join(".") == "go" && owner.name == "NativeAnyMap")
						Context.fatalError("go.NativeAnyMap." + resolved.name + " must be called directly; method values are unsupported", target.pos);
				}
				if (classRef == null && isAnonymousObjectType(target.t)) {
					return {expr: lowerAnonymousFieldRead(lowerExpr(target).expr, resolved.name, resolved.type), isStringLike: false};
				}
				var loweredTarget = lowerExpr(target).expr;
				if (isSharedArrayElementExpr(target)) {
					loweredTarget = coerceStoredArrayElementExpr(loweredTarget, target.t);
				}
				if (classRef != null && !classRef.c.get().isExtern && isDynamicMethod(resolved)) {
					return {
						expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ReadDynamicFunction"), [GoExpr.GoSelector(loweredTarget, normalizeIdent(resolved.name))]),
						isStringLike: false
					};
				}
				var selector = normalizeIdent(resolved.name);
				if (classRef != null) {
					var classType = classRef.c.get();
					if (classType.isExtern) {
						var externPackage = externClassPackageName(classType);
						if (externPackage != null) {
							noteExternImportPath(classType, externPackage);
						}
						selector = externFieldName(resolved);
						var adapted = lowerImportedExternMethodValue(loweredTarget, classType, resolved, selector);
						if (adapted != null) {
							return {
								expr: adapted,
								isStringLike: false
							};
						}
					}
				}
				{
					expr: classRef != null
					&& !classRef.c.get().isExtern
					&& isOrdinaryMethod(resolved) ? lowerBoundFunctionValue(loweredTarget, classRef.c.get(), resolved.type, resolved.name, selector,
						unwrapFunction(resolved.expr())) : GoExpr.GoSelector(loweredTarget, selector),
					isStringLike: isStringType(resolved.type)
				};
			case FEnum(enumRef, field):
				var constructor = GoExpr.GoIdent(enumConstructorSymbol(enumRef.get(), field.name));
				var isCallable = switch (Context.follow(field.type)) {
					case TFun(_, _): true;
					case _: false;
				};
				{
					expr: asValue
					&& isCallable ? lowerNamedFunctionValue(enumConstructorSymbol(enumRef.get(), field.name),
						fullEnumName(enumRef.get()) + "." + field.name) : constructor,
					isStringLike: false
				};
		};
	}

	/**
		What: Adapts an imported Go method value to its Haxe function ABI.
		Why: Native strings, errors, callbacks and multiple results have different
		storage from their Haxe carriers, even after a method is stored as a value.
		How: Capture the native method value once, then return a typed Haxe-facing
		closure that imports results and exports arguments at the declared boundary.
	**/
	function lowerImportedExternMethodValue(target:GoExpr, classType:ClassType, field:ClassField, selector:String, ?appliedType:Type):Null<GoExpr> {
		var importPath = externClassImportPath(classType);
		if (importPath == null || readMetadataString(classType.meta, [GoMetadataName.GoImport]) == "hxrt") {
			return null;
		}

		// A native generic declaration must be instantiated before it is a Go value.
		// Recover type arguments from the applied Haxe signature, including results.
		var genericDeclaration = field.params.length > 0 && appliedType != null;
		var value = GoExpr.GoSelector(target, selector);
		if (genericDeclaration) {
			value = instantiateImportedGeneric(value, field, appliedType, field.pos);
		}
		return lowerImportedFunctionValue(value, genericDeclaration ? appliedType : field.type, genericDeclaration, field);
	}

	/**
		What: Imports one native callback into Haxe function storage.
		Why: Native APIs can return callbacks as well as expose method values. Both
		must preserve nullness and use the same typed argument/result conversions.
		How: Capture the native expression once, preserve nil, and wrap its callable
		in a fresh identity carrier. Nested callback results cross this boundary too.
	**/
	function lowerImportedFunctionValue(value:GoExpr, type:Type, nativeGenericDeclaration:Bool = false, ?field:ClassField):Null<GoExpr> {
		return switch (Context.follow(type)) {
			case TFun(args, returnType):
				var methodName = freshTempName("hx_extern_method");
				var params = new Array<GoParam>();
				var callArgs = new Array<GoExpr>();
				for (arg in args) {
					var argName = freshTempName("hx_extern_arg");
					params.push({name: argName, typeName: functionParameterStorageGoType(arg)});
					callArgs.push(normalizeImportedExternMethodValueArg(GoExpr.GoIdent(argName), arg.t));
				}
				var call = GoExpr.GoCall(nativeGenericDeclaration ? value : GoExpr.GoIdent(methodName), callArgs);
				var innerBody = if (isVoidType(returnType)) {
					[GoStmt.GoExprStmt(call)];
				} else if (field != null && hasExternTupleReturnMeta(field)) {
					[GoStmt.GoReturn(lowerTupleReturnValue(field, returnType, call, true, field.pos))];
				} else {
					[GoStmt.GoReturn(normalizeImportedExternMethodValueResult(call, returnType))];
				};
				var wrapper = GoExpr.GoFuncLiteral(params, lowerFunctionResults(returnType), innerBody);
				// Only a compiler-proven static generic declaration bypasses capture/null
				// handling. Native callback expressions still evaluate exactly once.
				nativeGenericDeclaration ? freshFunctionValue(wrapper) : GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(type)], [
					GoStmt.GoVarDecl(methodName, null, value, true),
					GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(methodName), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
					GoStmt.GoReturn(freshFunctionValue(wrapper))
				]), []);
			case _:
				null;
		};
	}

	/** Recover native generic arguments before Haxe's generic storage erases them. */
	function instantiateImportedGeneric(value:GoExpr, field:Null<ClassField>, appliedType:Type, pos:Position):GoExpr {
		if (field == null || field.params.length == 0) {
			return value;
		}
		var arguments = reflaxe.go.compiler.GoExternTypeArguments.resolve(field, appliedType, pos);
		return arguments.length == 0 ? value : GoExpr.GoInstantiate(value, [for (argument in arguments) nativeCallbackStorageType(argument)]);
	}

	function importedExternMethodValueNeedsStringAdapter(type:Type):Bool {
		var nullableInner = nullableInnerType(type);
		return isStringType(type) && !(nullableInner != null && isStringType(nullableInner));
	}

	/**
		What: Describes a native callback payload, recursively through callback slots.
		Why: Native strings, error interfaces and raw functions differ from Haxe carriers.
		How: Map those explicit boundaries recursively; retain other scalar/null storage.
	**/
	function nativeCallbackStorageType(type:Type):GoType {
		if (isGoNativeErrorType(type)) {
			return GoType.parse("hxrt.RawError");
		}
		if (importedExternMethodValueNeedsStringAdapter(type)) {
			return GoType.builtin(GoBuiltinType.StringType);
		}
		return switch (Context.follow(type)) {
			case TFun(args, result):
				GoType.functionType([
					for (arg in args)
						functionParameterStorageGoType(arg) == "any" ? GoType.builtin(GoBuiltinType.AnyType) : nativeCallbackStorageType(arg.t)
				], isVoidType(result) ? [] : [nativeCallbackStorageType(result)]);
			case _: GoType.parse(GoTypeMapper.functionResultStorageGoType(type, classTypeNameForMappedType, enumTypeName));
		};
	}

	/**
		What: Exports a Haxe callback with the exact native signature.
		Why: Unwrapping alone cannot turn pointer-backed strings or nested carriers
		into the value strings and raw functions required by a native Go API.
		How: Capture once, retain nil, import native arguments, and export the result.
		Identical signatures use the existing zero-wrapper payload extraction.
	**/
	function lowerExportedFunctionValue(value:GoExpr, type:Type):GoExpr {
		return switch (Context.follow(type)) {
			case TFun(args, result):
				var nativeType = nativeCallbackStorageType(type);
				if (nativeType.render() == goFunctionType(args, result)) {
					nativeFunctionValue(value);
				} else {
					var sourceName = freshTempName("hx_native_callback");
					var source = GoExpr.GoIdent(sourceName);
					var params = new Array<GoParam>();
					var actuals = new Array<GoExpr>();
					for (arg in args) {
						var name = freshTempName("hx_native_arg");
						var erased = functionParameterStorageGoType(arg) == "any";
						params.push({name: name, typeName: erased ? GoType.builtin(GoBuiltinType.AnyType) : nativeCallbackStorageType(arg.t)});
						actuals.push(erased ? GoExpr.GoIdent(name) : normalizeImportedExternMethodValueResult(GoExpr.GoIdent(name), arg.t));
					}
					var call = GoExpr.GoCall(functionValueCallable(source), actuals);
					var body = isVoidType(result) ? [GoStmt.GoExprStmt(call)] : [GoStmt.GoReturn(normalizeImportedExternMethodValueArg(call, result))];
					var wrapper = GoExpr.GoFuncLiteral(params, isVoidType(result) ? [] : [nativeCallbackStorageType(result)], body);
					GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: sourceName, typeName: typeToGoType(type)}], [nativeType], [
						GoStmt.GoIf(GoExpr.GoBinary("==", source, GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
						GoStmt.GoReturn(wrapper)
					]), [value]);
				}
			case _: value;
		};
	}

	function normalizeImportedExternMethodValueArg(value:GoExpr, type:Type):GoExpr {
		if (isGoNativeErrorType(type)) {
			return exportNativeError(value);
		}
		switch (Context.follow(type)) {
			case TFun(_, _):
				return lowerExportedFunctionValue(value, type);
			case _:
		}
		return importedExternMethodValueNeedsStringAdapter(type) ? GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [value])) : value;
	}

	function normalizeImportedExternMethodValueResult(value:GoExpr, type:Type):GoExpr {
		if (isGoNativeErrorType(type)) {
			return importNativeError(value);
		}
		var callback = lowerImportedFunctionValue(value, type);
		if (callback != null)
			return callback;
		if (isNullablePrimitiveType(type))
			return value;
		if (isIntType(type))
			return GoExpr.GoCall(GoExpr.GoIdent("int"), [value]);
		return importedExternMethodValueNeedsStringAdapter(type) ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [value]) : value;
	}

	function lowerAnonymousFieldRead(targetExpr:GoExpr, fieldName:String, fieldType:Type):GoExpr {
		return lowerNullableAwareTypeAssertExpr(anonymousFieldStorageRead(targetExpr, fieldName), fieldType);
	}

	/** The erased `any` value of one structural field, before any typed recovery. */
	function anonymousFieldStorageRead(targetExpr:GoExpr, fieldName:String):GoExpr {
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnonymousGet"), [targetExpr, GoExpr.GoStringLiteral(fieldName)]);
	}

	/**
		What: Whether a field access has a `Dynamic` receiver that Go cannot select.
		Why: A receiver stored as Go `any` has no fields or methods, so `o.f` must
		take Haxe's dynamic path. Anonymous objects keep their structural boundary,
		and every typed receiver keeps its direct Go selector.
		How: Select only non-structural receivers whose Go storage is `any`.
	**/
	function isDynamicFieldReceiver(target:TypedExpr):Bool {
		return !isAnonymousObjectType(target.t) && typeToGoType(target.t) == "any";
	}

	/**
		What: Reads one field of a `Dynamic` receiver.
		Why: Haxe reads `o.f` on a `Dynamic` value as `Reflect.field(o, "f")`: a
		missing field (or a null receiver) is null, a method is a bound value, and no
		property accessor runs. Calling the staged member keeps one dynamic field path.
		How: Call staged `Reflect.field`, then recover the applied type of the read
		when it is narrower than `Dynamic`.
	**/
	function lowerDynamicFieldRead(targetExpr:GoExpr, fieldName:String, fieldType:Null<Type>, pos:Position):GoExpr {
		var value = reflectSourceCall("field", [targetExpr, lowerConst(TString(fieldName)).expr], pos);
		return fieldType == null ? value : lowerNullableAwareTypeAssertExpr(value, fieldType);
	}

	/**
		What: Whether `target[index]` indexes a `Dynamic` value.
		Why: A `Dynamic` value is Go `any`, which Go cannot index, and Haxe decides
		at run time what the index reads: `--interp` indexes an Array and raises an
		error for any other value.
		How: Select receivers whose Haxe type follows to `Dynamic`; typed Arrays,
		Vectors and native slices keep their own lowerings.
	**/
	function isDynamicIndexTarget(target:TypedExpr):Bool {
		return isDynamicCatchType(target.t);
	}

	/**
		What: Reads `target[index]` on a `Dynamic` value.
		Why: See `isDynamicIndexTarget`; `hxrt.DynamicIndexGet` reads an Array with
		the carrier's rules (null outside the Array) and raises the `--interp`
		error for any other value. Haxe types the read with an unknown type that
		its use decides, whatever the element holds: `"n" + d[0]` makes it a
		String, `var n:Int = d[0]` an Int and `var f:Float = d[0]` a Float.
		How: Call the `dynamic_ops` helper, then read the value as that type the
		way a `Dynamic` operator result is read (`dynamicOperatorResult`): an Int
		element read as a Float is the same number, and an Int element read as a
		String is its text. A `Null<Int>`, `Null<Float>` or `Null<Bool>` keeps the
		nil-capable `any` value. Operators, conditions, `++`, `--` and compound
		assignment do not convert the read: they take it as a `Dynamic` operand
		(see `dynamicIndexOperand`).
	**/
	function lowerDynamicIndexRead(targetExpr:GoExpr, indexExpr:GoExpr, valueType:Type):GoExpr {
		return dynamicReadForUse(GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicIndexGet"), [targetExpr, indexExpr]), valueType);
	}

	/**
		What: Reads the Go `any` value of a `Dynamic` element (see
		`dynamicIndexOperand`) as the type that its use gave it.
		Why: Haxe binds the unknown type of `d[0]`, `d[0].length` or
		`d[0].pop()` from its use, whatever the value holds: `var f:Float =
		d[0].length` makes it a Float and `"n" + d[0]` a String.
		How: Convert as a `Dynamic` operator result (`dynamicOperatorResult`): an
		Int read as a Float is the same number, and an Int read as a String is
		its text. A `Null<Int>`, `Null<Float>` or `Null<Bool>` keeps the
		nil-capable `any` value.
	**/
	function dynamicReadForUse(value:GoExpr, valueType:Type):GoExpr {
		return isNullablePrimitiveType(valueType) ? value : dynamicOperatorResult(value, "any", valueType);
	}

	/**
		What: A `Dynamic` element typed `Dynamic`, or null for any other
		expression. A `Dynamic` element is a read of an index of a `Dynamic`
		value (`d[i]`), a field of one (`d[i].length`, see
		`dynamicStructureField`), or the result of a call of such a field
		(`d[i].pop()`).
		Why: Haxe types `d[i]` with an unknown type that its use binds: `d[0] + 1`
		and `d[0] > 1` make it a Float, `!d[0]` and `if (d[0])` a Bool, and
		`d[0] == 1` an Int. A field access on it binds it to a structure whose
		fields and call results are unknown types too. `--interp` still applies
		the operator to the value that the element holds: `d[0] + 1` of an Int
		element stays an Int, and a null element raises "Invalid operation". So an
		operator must take the read as a `Dynamic` operand, not as the bound type.
		How: Return the read with the `Dynamic` type, without the parentheses and
		metadata around it, so that `isDynamicOperand` selects the `dynamic_ops`
		helpers and lowering keeps the read unconverted.
	**/
	function dynamicIndexOperand(expr:TypedExpr):Null<TypedExpr> {
		return switch (expr.expr) {
			case TArray(target, _) if (isDynamicIndexTarget(target)): {expr: expr.expr, pos: expr.pos, t: TDynamic(null)};
			case TField(_, _) if (dynamicStructureField(expr) != null): {expr: expr.expr, pos: expr.pos, t: TDynamic(null)};
			case TCall(callee, _) if (dynamicStructureField(callee) != null): {expr: expr.expr, pos: expr.pos, t: TDynamic(null)};
			case TParenthesis(inner) | TMeta(_, inner): dynamicIndexOperand(inner);
			case _: null;
		};
	}

	/**
		What: The receiver and the name of a field of a `Dynamic` element
		(`d[0].length`, `d[0].push`, `d[0].inner.name`), or null for any other
		expression.
		Why: Haxe types the element with an unknown type, and a field access on
		it makes that type a structure, whatever the element holds. The
		structural field lowering converts the receiver to an anonymous object
		first, which fails for a String or an Array element (`--interp` reads
		`d[0].length` of both). A `Dynamic` value has no static type to trust, so
		the field takes the `Dynamic` path instead (see
		`lowerDynamicStructureFieldRead` and `lowerDynamicStructureCall`).
		How: Accept a structural or `Dynamic` field access whose receiver is a
		structure that is itself a `Dynamic` element (see
		`isDynamicStructureReceiver`). Typed receivers, also a local that holds
		a `Dynamic` element, keep the structural lowering.
	**/
	function dynamicStructureField(expr:TypedExpr):Null<{target:TypedExpr, name:String}> {
		return switch (expr.expr) {
			case TField(target, FAnon(field)) if (isDynamicStructureReceiver(target)): {target: target, name: field.get().name};
			case TField(target, FDynamic(name)) if (isDynamicStructureReceiver(target)): {target: target, name: name};
			case TParenthesis(inner) | TMeta(_, inner): dynamicStructureField(inner);
			case _: null;
		};
	}

	/** Whether `target` is a `Dynamic` element (see `dynamicIndexOperand`) that Haxe types as a structure. */
	function isDynamicStructureReceiver(target:TypedExpr):Bool {
		return isAnonymousObjectType(target.t) && dynamicIndexOperand(target) != null;
	}

	/**
		What: The receiver of a field of a `Dynamic` element (see
		`dynamicStructureField`), as a `Dynamic` value that is not null.
		Why: Staged `Reflect.field` reads null from a null receiver, but
		`--interp` raises an error for a field of a null structure, and the
		structural lowering raised `Null Access`.
		How: Lower the receiver typed `Dynamic`, so that it is not converted to
		an anonymous object, and pass it through `hxrt.DynamicFieldReceiver`,
		which raises `Null Access` for null.
	**/
	function lowerDynamicStructureReceiver(target:TypedExpr):GoExpr {
		return dynamicStructureReceiverExpr(lowerExpr(asDynamicOperand(target)).expr);
	}

	/** `hxrt.DynamicFieldReceiver(receiver)`, the null check of `lowerDynamicStructureReceiver` for a lowered receiver. */
	function dynamicStructureReceiverExpr(receiver:GoExpr):GoExpr {
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicFieldReceiver"), [receiver]);
	}

	/**
		What: Reads field `name` of a `Dynamic` element (see
		`dynamicStructureField`), as `valueType` when it is not null.
		Why: The element can hold any value, so the read must be the read of a
		field of a `Dynamic` value: `Reflect.field` reads the length of a String
		or an Array, a method as a bound function, and a field of an anonymous
		object, a class instance or a parsed JSON value.
		How: Read through `lowerDynamicFieldRead` from the checked receiver (see
		`lowerDynamicStructureReceiver`), then convert the value as a `Dynamic`
		index read is converted (`dynamicReadForUse`).
	**/
	function lowerDynamicStructureFieldRead(target:TypedExpr, name:String, valueType:Null<Type>, pos:Position):GoExpr {
		var value = lowerDynamicFieldRead(lowerDynamicStructureReceiver(target), name, null, pos);
		return valueType == null ? value : dynamicReadForUse(value, valueType);
	}

	/**
		What: Calls a field of a `Dynamic` element (`d[0].push(x)`,
		`d[0].charAt(1)`, `d[0].f(3)`), or returns null for any other callee.
		Why: Haxe gives the callee a function type from the arguments, so the
		typed call recovers the structural field as a typed function first,
		which fails for a String or an Array element. The element can hold any
		value, so the call must be the call of a field of a `Dynamic` value.
		How: Read the field as `lowerDynamicStructureFieldRead` does, call it with
		the compiler's erased invocation, as a call on a `Dynamic` receiver does
		(`d.push(x)`), with the arguments in order after the receiver, then
		convert the result to the type that its use gave it.
	**/
	function lowerDynamicStructureCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		var member = dynamicStructureField(callee);
		if (member == null)
			return null;
		var method = lowerDynamicStructureFieldRead(member.target, member.name, null, callee.pos);
		var arguments = args.map(arg -> GoCompositeElement.GoCompositeValue(lowerCallArgForParamType(arg, null)));
		var call = valueRecovery.invoke(method, GoExpr.GoCompositeLiteral("[]any", arguments));
		return {
			expr: isVoidType(returnType) ? call : dynamicReadForUse(call, returnType),
			isStringLike: isStringType(returnType)
		};
	}

	/** `expr` as an operator operand: a `Dynamic` element typed `Dynamic` (see `dynamicIndexOperand`), else `expr` itself. */
	function asDynamicOperand(expr:TypedExpr):TypedExpr {
		var operand = dynamicIndexOperand(expr);
		return operand != null ? operand : expr;
	}

	/**
		What: `value` itself, or Haxe's `Null Access` error when it is nil.
		Why: A member call on a null receiver fails in `--interp` with
		`Null Access`, also where the member returns its receiver unchanged
		(`String.toString`). Returning a nil `value` would let the call succeed.
		How: Pass `value` as the argument of a function literal, so that it runs
		once, and throw through `hxrt.Throw` (which Haxe `try`/`catch` handles)
		when it is nil.
	**/
	function lowerNullAccessCheckedExpr(value:GoExpr, goType:String):GoExpr {
		var valueName = freshTempName("hx_receiver");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: goType}], [goType], [
			GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(valueName), GoExpr.GoNil), [
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral("Null Access")])
				]))
			], null),
			GoStmt.GoReturn(GoExpr.GoIdent(valueName))
		]), [value]);
	}

	function lowerNilSafeTypeAssertExpr(expr:GoExpr, assertedType:String):GoExpr {
		var valueName = freshTempName("hx_value");
		var zeroName = freshTempName("hx_zero");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], [assertedType], [
			GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(valueName), GoExpr.GoNil), [
				GoStmt.GoVarDecl(zeroName, assertedType, null, false),
				GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
			], null),
			GoStmt.GoReturn(GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), assertedType))
		]), [expr]);
	}

	/**
		What: Asserts an erased value to `assertedType` and raises Haxe's
		"Invalid operation: null" error when the value is nil.
		Why: Arithmetic on a null `Null<Float>` fails in `--interp`, but
		`lowerNilSafeTypeAssertExpr` would read null as `0`.
		How: Throw through `hxrt.Throw` with the message of
		`hxrt.IntFromNullableAny`, so generated Haxe `try`/`catch` handles it the
		same way; otherwise assert the value.
	**/
	function lowerNilThrowingTypeAssertExpr(expr:GoExpr, assertedType:String):GoExpr {
		var valueName = freshTempName("hx_value");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], [assertedType], [
			GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(valueName), GoExpr.GoNil), [
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoStringLiteral("Invalid operation: null")])
				]))
			], null),
			GoStmt.GoReturn(GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), assertedType))
		]), [expr]);
	}

	/**
		What: Reads an erased `Null<Float>` (or, with `fromInt`, `Null<Int>`)
		value as `float64`, with nil read as NaN.
		Why: An ordered comparison with a null `Null<Float>` or `Null<Int>` is
		`false` in `--interp`, and Go compares NaN as `false` (see
		`floatComparisonOperandExpr`).
		How: Return `0 / zero` for nil, the IEEE 754 NaN. A lowering cannot add
		Go's `math` import to the generated file, and `zero / zero` would trip
		staticcheck's SA4000 check, so the dividend is the constant `0`.
		Otherwise assert `float64`, or for an Int convert the value that
		`hxrt.IntFromNullableAny` reads.
	**/
	function lowerNilNaNFloatAssertExpr(expr:GoExpr, fromInt:Bool = false):GoExpr {
		var valueName = freshTempName("hx_value");
		var zeroName = freshTempName("hx_zero");
		var value = fromInt ? GoExpr.GoCall(GoExpr.GoIdent("float64"), [
			GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [GoExpr.GoIdent(valueName)])
		]) : GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), "float64");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], ["float64"], [
			GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, GoExpr.GoIdent(valueName), GoExpr.GoNil), [
				GoStmt.GoVarDecl(zeroName, "float64", null, false),
				GoStmt.GoReturn(GoExpr.GoBinary(GoBinaryOperator.Divide, GoExpr.GoIntLiteral(0), GoExpr.GoIdent(zeroName)))
			], null),
			GoStmt.GoReturn(value)
		]), [expr]);
	}

	function lowerNilPreservingTypeAssertExpr(expr:GoExpr, assertedType:String):GoExpr {
		var valueName = freshTempName("hx_value");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], ["any"], [
			GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(valueName), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
			GoStmt.GoReturn(GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), assertedType))
		]), [expr]);
	}

	/** Record physical callable producers before any use-site projection changes their type. */
	function freshFunctionValue(callable:GoExpr):GoExpr {
		valueRecovery.noteLiteralSource(callable);
		return createFreshFunctionValue(callable);
	}

	function adaptFunctionValue(source:GoExpr, callable:GoExpr):GoExpr {
		valueRecovery.noteLiteralSource(callable);
		return normalizeFunctionValue(source, callable);
	}

	function lowerNamedFunctionValue(symbol:String, identity:String):GoExpr {
		valueRecovery.noteNamedSource(symbol);
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.NamedFunction"), [GoExpr.GoIdent(symbol), GoExpr.GoStringLiteral(identity)]);
	}

	/**
		Recover physical storage without invoking Dynamic string conversion.

		A class target is the carrier `*N` of a generated class or the interface
		`N` of a source interface. `storedValueClassScan` leaves out each class
		that cannot be the target and whose test could not change compiler state,
		so the loop gives the result and side effects of a test of every project
		class. Its rule depends on the writes of `hasGeneratedVirtualCarrier` and
		`classTypeName`; see `GoStoredValueClassScan`.

		A class that is required while one class is lowered waits in
		`pendingRequiredClassesByName` and joins `projectClasses` only after that
		class is lowered. Mapping the target type is what requires a
		standard-library class, so the target's class is often still waiting there.
		Without it, the recovery became a plain Go type assertion, which panics on
		a subclass value, and the result depended on the order in which classes
		were lowered. The waiting class whose Go name is the target's name is
		therefore tested too. Only that class is tested, so no other waiting class
		gains a side effect.

		Value recovery reuses helpers built with this function while
		`storedValueRecoveryInputs()` is unchanged. A change here that reads more
		compiler state must add that state there.
	**/
	function recoverStoredGoValue(value:GoExpr, target:GoType):GoExpr {
		recoveryAvailability.requireType(target);
		if (target.isBuiltin(GoBuiltinType.AnyType))
			return value;
		if (target.functionCarrierSignature() != null)
			return valueRecovery.recover(value, target);
		if (target.sameRepresentation(GoType.qualified("hxrt", "Anonymous")))
			return structuralObjectLowering.recoverRaw(value);
		for (source in storedValueClassScan.testedClasses(projectClasses, target)) {
			final recovered = recoverStoredClassValue(value, target, source);
			if (recovered != null)
				return recovered;
		}
		final targetName = target.localNominalName();
		if (targetName != null)
			for (source in pendingRequiredClassesByName)
				if (GoStoredValueClassScan.typeName(source) == targetName) {
					final recovered = recoverStoredClassValue(value, target, source);
					if (recovered != null)
						return recovered;
				}
		// The helper parameter is already any: Go boxes concrete arguments there.
		// Keep the assertion inside that interface boundary without reboxing its input.
		return lowerNilSafeTypeAssertExpr(value, target.render());
	}

	/** The recovery of `value` as `source` when `target` is that class's carrier or interface, or null. */
	function recoverStoredClassValue(value:GoExpr, target:GoType, source:ClassType):Null<GoExpr> {
		if (hasGeneratedVirtualCarrier(source) && target.sameRepresentation(GoType.pointer(GoType.named(classTypeName(source)))))
			return nominalValueRecovery.recover(value, source);
		if (source.isInterface && !source.isExtern && target.sameRepresentation(GoType.named(classTypeName(source))))
			return lowerNilSafeTypeAssertExpr(GoExpr.GoCall(GoExpr.GoIdent("hxrt.ObjectSource"), [value]), target.render());
		return null;
	}

	/**
		What: A revision of the compiler facts that value recovery reads through its
		callbacks: `recoverStoredGoValue` and the availability import-path lookup.

		Why: The recovery loop's last pass usually only confirms the previous pass.
		`GoValueRecovery` skips lowering its helpers again when its own inputs, the
		availability facts and this revision are unchanged. The revision must
		therefore change whenever a fact that those callbacks read changes.

		How: `recoverStoredGoValue` scans `projectClasses` and then the waiting
		class with the target's name. Which classes it tests depends only on that
		list, the pending class queue, the target and facts fixed for each class. Its
		class checks read the required source-owned and embedded superclass names,
		the available class and enum tables, and the pending class and enum queues.
		The import-path lookup reads the extern package aliases. The class list, the
		name sets and the tables only grow during a compilation, so their sizes
		identify them. The queues empty between passes and aliases can be replaced,
		so those are listed in full.
	**/
	function storedValueRecoveryInputs():String {
		final byText = (left:String, right:String) -> left < right ? -1 : left > right ? 1 : 0;
		final queuedClasses = [for (name in pendingRequiredClassesByName.keys()) name];
		queuedClasses.sort(byText);
		final queuedEnums = [for (name in pendingRequiredEnumsByName.keys()) name];
		queuedEnums.sort(byText);
		final aliases = [for (path => alias in externImportPackages) path + "=" + alias];
		aliases.sort(byText);
		final sizes = [Std.string(projectClasses.length)];
		for (names in [
			requiredSourceOwnedClassNames.keys(),
			requiredEmbeddedSuperclassClassNames.keys(),
			availableClassesByName.keys(),
			availableEnumsByName.keys()
		]) {
			var size = 0;
			for (_ in names)
				size++;
			sizes.push(Std.string(size));
		}
		return sizes.concat([queuedClasses.join(","), queuedEnums.join(","), aliases.join(",")]).join("|");
	}

	/**
		What: Reads a Float or `Null<Float>` value out of erased (`any`) storage:
		a structure field, an Array element, a callback argument or result, or
		another value that `lowerNullableAwareTypeAssertExpr` recovers. Returns
		null for any other type.
		Why: Erased storage can hold an Int where the static type says Float.
		`haxe.Json.parse` returns an Int for `4`, as Haxe's JsonParser does on
		every target, and `Reflect.setField` or a `Dynamic` field write store
		what they get. Haxe's Int is a subtype of Float, so `--interp` reads such
		an Int as a Float through a typed `{price:Float}` or `Array<Float>`, and
		the static Haxe targets convert it. A plain `.(float64)` assertion
		stopped the program with a Go panic that Haxe `try`/`catch` cannot handle
		(haxe_go-2bge).
		How: Use the `Dynamic` slot helpers through `lowerDynamicSlotExpr`. A
		float64 takes the inlined fast path of `hxrt.DynamicToFloatSlot` (or
		`hxrt.DynamicToNullableFloat`), the same one type test as the assertion;
		an Int is converted, null reads as 0 (or stays null in `Null<Float>`), and
		any other value raises a catchable Haxe error. A Float type whose Go
		storage is not float64 keeps its earlier recovery.
	**/
	function lowerErasedFloatRead(stored:GoExpr, slotType:Type):Null<GoExpr> {
		if (isNullableFloatType(slotType) || (isFloatType(slotType) && typeToGoType(slotType) == "float64"))
			return lowerDynamicSlotExpr(stored, slotType);
		return null;
	}

	function lowerNullableAwareTypeAssertExpr(expr:GoExpr, returnType:Type):GoExpr {
		if (isAnonymousObjectType(returnType))
			return structuralObjectLowering.recover(expr, returnType);
		var expectedType = typeToGoType(returnType);
		if (GoType.parse(expectedType).functionCarrierSignature() != null)
			return valueRecovery.recover(expr, GoType.parse(expectedType));
		if (expectedType == "any") {
			return expr;
		}
		final floatRead = lowerErasedFloatRead(expr, returnType);
		if (floatRead != null)
			return floatRead;
		if (shouldPreserveNilInTypeAssert(returnType, expectedType)) {
			return lowerNilPreservingTypeAssertExpr(expr, expectedType);
		}
		var targetClass = classFromType(returnType);
		if (targetClass != null && hasGeneratedVirtualCarrier(targetClass))
			return nominalValueRecovery.recover(expr, targetClass);
		if (targetClass != null && targetClass.isInterface && !targetClass.isExtern)
			return lowerNilSafeTypeAssertExpr(GoExpr.GoCall(GoExpr.GoIdent("hxrt.ObjectSource"), [expr]), expectedType);
		return lowerNilSafeTypeAssertExpr(expr, expectedType);
	}

	function shouldPreserveNilInTypeAssert(returnType:Type, expectedType:String):Bool {
		if (!isNullablePrimitiveType(returnType)) {
			return false;
		}
		return expectedType == "int" || expectedType == "float64" || expectedType == "bool";
	}

	function lowerCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):LoweredExpr {
		var dynamicStructureCall = lowerDynamicStructureCall(callee, args, returnType);
		if (dynamicStructureCall != null) {
			return dynamicStructureCall;
		}

		// Compiler-owned lowerings below expect typed primitive arguments; the
		// generated-call path after them recovers nullable arguments itself.
		var sourceArgs = args;
		args = intrinsicCallArgs(callee, args);
		var injectedCall = lowerTargetCodeInjectionCall(callee, args, returnType);
		if (injectedCall != null) {
			return injectedCall;
		}

		rejectSyscallAddressOutsideRawSyscall(callee);
		rejectDirectSelectIntrinsicCall(callee);

		var nativePointerCall = lowerNativePointerCall(callee, args, returnType);
		if (nativePointerCall != null) {
			return nativePointerCall;
		}

		var nativeChanCarrierCall = lowerNativeChanCarrierCall(callee, args, returnType);
		if (nativeChanCarrierCall != null) {
			return nativeChanCarrierCall;
		}

		var nativeScalarConversionCall = lowerNativeScalarConversionCall(callee, args, returnType);
		if (nativeScalarConversionCall != null) {
			return nativeScalarConversionCall;
		}

		var nativeAnyCall = lowerNativeAnyCall(callee, args, returnType);
		if (nativeAnyCall != null) {
			return nativeAnyCall;
		}

		var nativeSliceBoundaryCall = lowerNativeSliceBoundaryCall(callee, args, returnType);
		if (nativeSliceBoundaryCall != null) {
			return nativeSliceBoundaryCall;
		}

		var arrayInstanceCall = lowerArrayInstanceCall(callee, args, sourceArgs, returnType);
		if (arrayInstanceCall != null) {
			return arrayInstanceCall;
		}

		var restAbstractCall = lowerRestAbstractCall(callee, args, returnType);
		if (restAbstractCall != null) {
			return restAbstractCall;
		}

		var stringInstanceCall = lowerStringInstanceCall(callee, args, sourceArgs, returnType);
		if (stringInstanceCall != null) {
			return stringInstanceCall;
		}

		var externReceiverCall = lowerExternReceiverCall(callee, args, returnType);
		if (externReceiverCall != null) {
			return externReceiverCall;
		}

		var lambdaSourceCall = lowerLambdaSourceCallAdapter(callee, args, returnType);
		if (lambdaSourceCall != null) {
			return lambdaSourceCall;
		}

		var lambdaFunctionValueCall = lowerLambdaFunctionValueCall(callee, args, returnType);
		if (lambdaFunctionValueCall != null) {
			return lambdaFunctionValueCall;
		}

		var dsSortHelperCall = lowerDsSortHelperCall(callee, args, returnType);
		if (dsSortHelperCall != null) {
			return dsSortHelperCall;
		}

		var nativeChanCall = lowerTypedGoChanCall(callee, args, returnType);
		if (nativeChanCall != null) {
			return nativeChanCall;
		}

		var nativeSliceCall = lowerTypedGoSliceCall(callee, args, returnType);
		if (nativeSliceCall != null) {
			return nativeSliceCall;
		}

		var nativeMapCall = lowerTypedGoMapCall(callee, args, returnType);
		if (nativeMapCall != null) {
			return nativeMapCall;
		}

		var nativeResultCall = lowerTypedGoResultCall(callee, args, returnType);
		if (nativeResultCall != null) {
			return nativeResultCall;
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanMake")) {
			requireStdlibShimGroup("go_concurrency");
			var buffer = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoIntLiteral(0);
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_makeChan"), [buffer]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanSend")) {
			requireStdlibShimGroup("go_concurrency");
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			var value = args.length > 1 ? lowerExpr(args[1]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_send"), [channel, value]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanRecv")) {
			requireStdlibShimGroup("go_concurrency");
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			var rawRecv = GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_recv"), [channel]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(rawRecv, returnType),
				isStringLike: isStringType(returnType)
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanTrySend")) {
			requireStdlibShimGroup("go_concurrency");
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			var value = args.length > 1 ? lowerExpr(args[1]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_trySend"), [channel, value]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanRecvOr")) {
			requireStdlibShimGroup("go_concurrency");
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			var defaultValue = args.length > 1 ? lowerExpr(args[1]).expr : GoExpr.GoNil;
			var rawRecvOr = GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_recvOr"), [channel, defaultValue]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(rawRecvOr, returnType),
				isStringLike: isStringType(returnType)
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanTryRecv")) {
			requireStdlibShimGroup("go_concurrency");
			requiresGoChanTryRecvShims = true;
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_tryRecv"), [channel]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__chanClose")) {
			requireStdlibShimGroup("go_concurrency");
			var channel = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_close"), [channel]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Go", ["go"], "__goSpawn")) {
			requireStdlibShimGroup("go_concurrency");
			var fn = args.length > 0 ? nativeFunctionValue(lowerExpr(args[0]).expr) : GoExpr.GoFuncLiteral([], [], []);
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__concurrency_spawn"), [fn]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Std", [], "string")) {
			var arg = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [arg]),
				isStringLike: true
			};
		}

		if (isStaticCall(callee, "String", [], "fromCharCode")) {
			var code = args.length > 0 ? recoverErasedInt(args[0], lowerExpr(args[0]).expr) : GoExpr.GoIntLiteral(0);
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromCharCode"), [code]),
				isStringLike: true
			};
		}

		if (isStaticCall(callee, "Std", [], "isOfType")) {
			return lowerStdIsOfTypeCall(args);
		}

		args = sourceArgs;
		var functionInfo = resolveFunctionInfo(callee);
		var loweredArgs = new Array<GoExpr>();
		final rawSyscall = isRawSyscallExternCall(callee);
		var admittedSyscallAddress = false;
		for (index in 0...args.length) {
			var arg = args[index];
			final syscallBuffer = rawSyscall ? syscallAddressBuffer(arg) : null;
			if (syscallBuffer != null) {
				loweredArgs.push(lowerSyscallAddressArgument(syscallBuffer));
				admittedSyscallAddress = true;
				continue;
			}
			var paramType = callParamType(callee.t, index);
			var variadicPack = lowerExternVariadicRestArg(callee, arg, paramType, index);
			if (variadicPack != null) {
				loweredArgs.push(variadicPack);
				continue;
			}
			var defaultedArg = lowerNullableCallArgForDefault(callee, functionInfo, index, arg);
			if (defaultedArg != null) {
				loweredArgs.push(defaultedArg);
				continue;
			}
			var emittedParamType = emittedCallParamType(callee, index);
			var loweredArg = lowerCallArgForParamType(arg, paramType, declaredCallParamStorage(callee, index, emittedParamType, paramType));
			// Generated Haxe generic parameters erase to their declared storage. Imported
			// Go generics instead infer the applied native signature; erasing first would
			// feed a different callback type into the native export adapter below.
			if (emittedParamType != null && (!isGoImportExternCall(callee) || isHxrtImportExternCall(callee))) {
				// Optional callable arguments already crossed the applied parameter ABI
				// in lowerCallArgExprForExpectedType; do not adapt the original type twice.
				var loweredArgType = paramType != null && functionTypeHasOptionalArgs(paramType) ? paramType : arg.t;
				loweredArg = isAnonymousObjectType(emittedParamType) ? upcastIfNeeded(loweredArg, paramType == null ? arg.t : paramType,
					emittedParamType) : adaptErasedFunctionCallArg(loweredArg, loweredArgType, emittedParamType);
			}
			loweredArg = normalizeExternCallArg(callee, loweredArg, paramType, index, arg.t);
			loweredArgs.push(loweredArg);
		}
		if (functionInfo != null && shouldApplySourceDefaultArgPadding(callee) && loweredArgs.length < functionInfo.defaults.length) {
			for (i in loweredArgs.length...functionInfo.defaults.length) {
				var defaultValue = functionInfo.defaults[i];
				if (defaultValue == null) {
					Context.fatalError("Missing required argument at position " + i, callee.pos);
				}
				loweredArgs.push(lowerExpr(defaultValue).expr);
			}
		} else if (functionInfo == null) {
			var carrierArgs = typedFunctionArgs(callee.t);
			for (i in loweredArgs.length...carrierArgs.length) {
				if (!carrierArgs[i].opt) {
					Context.fatalError("Missing required function argument at position " + i, callee.pos);
				}
				// The selected interface implementation or stored function value owns
				// the effective default. Nil is the portable missing-argument token.
				loweredArgs.push(GoExpr.GoNil);
			}
		}

		var loweredCallee = lowerDirectCallee(callee);
		if (isGoImportExternCall(callee) && !isHxrtImportExternCall(callee)) {
			loweredCallee = instantiateImportedGeneric(loweredCallee, externCallField(callee), callee.t, callee.pos);
		}
		var erasedCall = typeToGoType(callee.t) == "any";
		// Backstop for isRawSyscallExternCall: these call shapes copy each argument
		// into a temporary or a slice, which would separate the conversion from
		// the system call.
		if (admittedSyscallAddress && (erasedCall || isFunctionValueCall(callee) || isImportedExternVariadicCall(callee)))
			Context.fatalError(SYSCALL_ADDRESS_POSITION_ERROR, callee.pos);
		var callExpr:GoExpr = erasedCall ? valueRecovery.invoke(loweredCallee,
			GoExpr.GoCompositeLiteral("[]any",
				[for (argument in loweredArgs) GoCompositeElement.GoCompositeValue(argument)])) : isFunctionValueCall(callee) ? lowerFunctionValueCall(loweredCallee,
				loweredArgs,
				callee.t) : (isImportedExternVariadicCall(callee) ? GoExpr.GoVariadicCall(loweredCallee, loweredArgs) : GoExpr.GoCall(loweredCallee, loweredArgs));
		if (isExternValueErrorCall(callee, returnType)) {
			requireExternValueErrorResultShim(returnType);
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent("go__result_fromValueError"), [callExpr]),
				isStringLike: false
			};
		}
		var tupleReturnExpr = lowerExternTupleReturnExpr(callee, returnType, callExpr);
		if (tupleReturnExpr != null) {
			return {
				expr: tupleReturnExpr,
				isStringLike: false
			};
		}
		callExpr = normalizeExternValueCallResult(callee, returnType, callExpr);
		callExpr = normalizeExternErrorCallResult(callee, returnType, callExpr);
		var appliedIterator = adaptStructuralIteratorCall(callee, callExpr, returnType);
		var appliedCallback = adaptGenericCallbackResult(callee, callExpr, returnType);
		if (appliedIterator != null) {
			callExpr = appliedIterator;
		} else if (appliedCallback != null) {
			callExpr = appliedCallback;
		} else if (shouldAssertGenericCallResult(callee, returnType)) {
			callExpr = lowerNullableAwareTypeAssertExpr(callExpr, returnType);
		}
		callExpr = normalizeExternStringCallResult(callee, returnType, callExpr);
		if (isGoImportExternCall(callee) && !isHxrtImportExternCall(callee)) {
			var callback = lowerImportedFunctionValue(callExpr, returnType);
			if (callback != null)
				callExpr = callback;
		}

		return {
			expr: callExpr,
			isStringLike: isStringType(returnType)
		};
	}

	/**
		What: Finds a generated instance method whose applied result is the
		canonical structural iterator shape.

		Why: The declared method owns the concrete or erased result representation, while the
		call expression carries Haxe's concrete type substitution. Both are required
		to bridge the result without guessing from downstream field names or schemas.

		How: Adapt a concrete cursor first, then compare declared and applied generic
		callable types through the iterable lowering owner. Interface dispatch is
		excluded because its selected implementation can already store a concrete
		closure. Transparent expression wrappers preserve the same authority.
	**/
	function adaptStructuralIteratorCall(callee:TypedExpr, callExpr:GoExpr, returnType:Type):Null<GoExpr> {
		return switch (callee.expr) {
			case TField(_, FInstance(classRef, _, fieldRef)) | TField(_, FStatic(classRef, fieldRef)) if (!classRef.get().isExtern):
				switch (Context.follow(fieldRef.get().type)) {
					case TFun(_, declared): structuralObjectLowering.coerce(callExpr, declared, returnType);
					case _: null;
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): adaptStructuralIteratorCall(inner, callExpr, returnType);
			case _: null;
		};
	}

	/**
		What: Recognize invocation through a stored first-class function value.

		Why: Function values can cross locals, fields, containers, and casts and can be
		null. Direct Go invocation of a nil function produces a native panic, which is
		intentionally outside Haxe catch semantics.

		How: Keep ordinary method declarations and native extern calls direct; all
		stored callables use the same argument-first invocation boundary.
	**/
	/** Classify stored function invocation separately from direct declaration calls. */
	function isFunctionValueCall(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TMeta(_, inner) | TParenthesis(inner): isFunctionValueCall(inner);
			case TCast(_, _): switch (Context.follow(callee.t)) {
					case TFun(_, _): true;
					case _: false;
				}
			case TField(_, FStatic(_, field)) | TField(_, FInstance(_, _, field)):
				switch (field.get().kind) {
					case FMethod(MethDynamic) | FVar(_, _): true;
					case _: false;
				}
			case TField(target, FAnon(field)): isAnonymousObjectType(target.t) || !isOrdinaryMethod(field.get());
			case TField(_, FEnum(_, _)): false;
			case _: switch (Context.follow(callee.t)) {
					case TFun(_, _): true;
					case _: false;
				}
		};
	}

	/**
		What: Invoke a first-class function value with a portable null guard.

		Why: A null function call is a Haxe runtime failure and must cross `hxrt.Throw`
		so a surrounding Haxe `try/catch` can observe it; a raw Go nil-function panic
		would bypass that contract.

		How: Capture the callee and each argument in separate ordered statements.
		Go does not order mutable reads against neighboring calls in an argument list.
		Only after those captures, test the function value and invoke it.
	**/
	function lowerFunctionValueCall(calleeExpr:GoExpr, args:Array<GoExpr>, calleeType:Type):GoExpr {
		return switch (Context.follow(calleeType)) {
			case TFun(functionArgs, functionReturn) if (functionArgs.length == args.length):
				var calleeName = freshTempName("hx_callable");
				var body:Array<GoStmt> = [
					GoStmt.GoVarDecl(calleeName, GoType.parse(typeToGoType(calleeType)), calleeExpr, false)
				];
				var forwarded = new Array<GoExpr>();
				for (index in 0...args.length) {
					var name = freshTempName("hx_argument");
					body.push(GoStmt.GoVarDecl(name, GoType.parse(functionParameterStorageGoType(functionArgs[index])), args[index], false));
					forwarded.push(GoExpr.GoIdent(name));
				}
				var call = GoExpr.GoCall(functionValueCallable(GoExpr.GoIdent(calleeName)), forwarded);
				body.push(isVoidType(functionReturn) ? GoStmt.GoExprStmt(call) : GoStmt.GoReturn(call));
				var results = lowerFunctionResults(functionReturn);
				GoExpr.GoCall(GoExpr.GoFuncLiteral([], results, body), []);
			case _:
				GoExpr.GoCall(calleeExpr, args);
		};
	}

	/**
		What
		Adapts direct `haxe.ds.ArraySort` and `haxe.ds.ListSort` calls to Go-compatible
		entrypoints.

		Why
		These upstream helper modules are source-owned, but their generic public
		entrypoints currently erase to `[]any` / `func(any, any) int` on `haxe.go`.
		Without a call-site bridge, direct typed calls fail even though the underlying
		sort implementations are valid.

		How
		For a shared Haxe Array, call the staged helper with the carrier directly. For
		native slice-shaped collections, box to `[]any`, invoke the helper, and copy
		sorted values back. For `ListSort`, adapt the comparator to erased `any`
		parameters and type-assert the returned head to the expected node type.
	**/
	function lowerDsSortHelperCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (isStaticCall(callee, "ArraySort", ["haxe", "ds"], "sort")) {
			if (args.length != 2) {
				Context.fatalError("haxe.ds.ArraySort.sort expects exactly 2 arguments", callee.pos);
			}
			noteSourceOwnedStdlibStaticCall(callee);
			var arrayType = args[0].t;
			if (!isArrayType(arrayType)) {
				return null;
			}
			var sliceExpr = lowerExpr(args[0]).expr;
			var comparatorExpr = lowerExpr(args[1]).expr;
			if (isHaxeArrayType(arrayType)) {
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent("haxe__ds__ArraySort_sort"), [sliceExpr, lowerTypedComparatorToAny(comparatorExpr, arrayType)]),
					isStringLike: false
				};
			}
			var sliceType = typeToGoType(arrayType);
			var rawSliceName = freshTempName("hx_sort_raw");
			var sourceName = freshTempName("hx_sort_src");
			var body = new Array<GoStmt>();
			body.push(GoStmt.GoVarDecl(rawSliceName, "[]any", lowerTypedArrayToAnyCoerce(GoExpr.GoIdent(sourceName), arrayType), true));
			body.push(GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("haxe__ds__ArraySort_sort"), [
				GoExpr.GoIdent(rawSliceName),
				lowerTypedComparatorToAny(comparatorExpr, arrayType)
			])));
			body = body.concat(lowerAnyArrayCopyBack(GoExpr.GoIdent(rawSliceName), GoExpr.GoIdent(sourceName), arrayType));
			return {
				expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: sourceName, typeName: sliceType}], [], body), [sliceExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "ListSort", ["haxe", "ds"], "sort")
			|| isStaticCall(callee, "ListSort", ["haxe", "ds"], "sortSingleLinked")) {
			if (args.length != 2) {
				Context.fatalError("haxe.ds.ListSort direct calls expect exactly 2 arguments", callee.pos);
			}
			noteSourceOwnedStdlibStaticCall(callee);
			var loweredTarget = lowerExpr(args[0]).expr;
			var loweredComparator = lowerExpr(args[1]).expr;
			var rawCall = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [loweredTarget, lowerTypedComparatorToAny(loweredComparator, args[0].t)]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(rawCall, returnType),
				isStringLike: false
			};
		}

		return null;
	}

	function noteSourceOwnedStdlibStaticCall(callee:TypedExpr):Void {
		switch (callee.expr) {
			case TField(_, FStatic(classRef, _)):
				noteSourceOwnedStdlibUsage(classRef.get());
			case TMeta(_, inner):
				noteSourceOwnedStdlibStaticCall(inner);
			case TParenthesis(inner):
				noteSourceOwnedStdlibStaticCall(inner);
			case TCast(inner, _):
				noteSourceOwnedStdlibStaticCall(inner);
			case _:
		}
	}

	function lowerTypedArrayToAnyCoerce(typedSliceExpr:GoExpr, sourceArrayType:Type):GoExpr {
		if (isHaxeArrayType(sourceArrayType)) {
			return GoExpr.GoCall(GoExpr.GoSelector(typedSliceExpr, "Values"), []);
		}
		if (!isArrayType(sourceArrayType) || arrayElementGoType(sourceArrayType) == "any") {
			return typedSliceExpr;
		}
		return lowerTypedSliceToAnyByGoType(typedSliceExpr, arrayElementGoType(sourceArrayType));
	}

	/** Boxes a typed native slice into the carrier's deliberately erased storage. */
	function lowerTypedSliceToAnyByGoType(typedSliceExpr:GoExpr, elementGoType:String):GoExpr {
		if (elementGoType == "any") {
			return typedSliceExpr;
		}
		var sourceName = freshTempName("hx_sort_src");
		var itemName = freshTempName("hx_sort_item");
		var outName = freshTempName("hx_sort_out");
		var sourceType = "[]" + elementGoType;
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: sourceName, typeName: sourceType}], ["[]any"], [
			GoStmt.GoVarDecl(outName, "[]any",
				GoExpr.GoMakeSlice("any", GoExpr.GoIntLiteral(0), GoExpr.GoCall(GoExpr.GoIdent("len"), [GoExpr.GoIdent(sourceName)])), true),
			GoStmt.GoRangeStmt(null, itemName, GoExpr.GoIdent(sourceName), true, [
				GoStmt.GoAssign(GoExpr.GoIdent(outName), GoExpr.GoCall(GoExpr.GoIdent("append"), [GoExpr.GoIdent(outName), GoExpr.GoIdent(itemName)]))
			]),
			GoStmt.GoReturn(GoExpr.GoIdent(outName))
		]), [typedSliceExpr]);
	}

	/**
		What: Creates and reads the admitted native pointer carriers: `*int`,
		`*string`, `*bool` and `*map[string]any`.
		Why: Variadic Go APIs mutate destinations by pointer, and Go decoders such
		as `json.Unmarshal` fill a `*map[string]any`; ordinary Haxe values are
		boxed by value and cannot receive those writes.
		How: Copy the initial native value into an addressable Go parameter and
		return its escaping pointer. Reads dereference it; String reads copy into
		a new Haxe string carrier so later native writes do not mutate snapshots.
		A native map is a reference, so its pointer starts with the same map.
	**/
	function isNativeChanClassOrImpl(classType:ClassType):Bool {
		var pack = classType.pack.join(".");
		return (pack == "go" && classType.name == "NativeChan")
			|| (pack == "go._NativeRecvChan" && classType.name == "NativeRecvChan_Impl_")
			|| (pack == "go._NativeSendChan" && classType.name == "NativeSendChan_Impl_");
	}

	function nativeChanOwnerName(classType:ClassType):String {
		var pack = classType.pack.join(".");
		return if (pack == "go._NativeRecvChan") {
			"go.NativeRecvChan";
		} else if (pack == "go._NativeSendChan") {
			"go.NativeSendChan";
		} else {
			"go.NativeChan";
		};
	}

	function matchNativeChanSend(callee:TypedExpr, args:Array<TypedExpr>):Null<{channel:TypedExpr, value:TypedExpr}> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field))
				if (GoTypeMapper.declarationPath(classRef) == "go.NativeChan"
					&& GoTypeMapper.referencedFieldName(field) == "send"
					&& args.length == 1):
				{channel: target, value: args[0]};
			case TField(_, FStatic(classRef, field))
				if (GoTypeMapper.declarationPath(classRef) == "go._NativeSendChan.NativeSendChan_Impl_"
					&& GoTypeMapper.referencedFieldName(field) == "send"
					&& args.length == 2):
				{channel: args[0], value: args[1]};
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				matchNativeChanSend(inner, args);
			case _:
				null;
		};
	}

	function lowerNativeChanSendStmt(callee:TypedExpr, args:Array<TypedExpr>):Array<GoStmt> {
		var matched = matchNativeChanSend(callee, args);
		if (matched == null) {
			Context.fatalError("go.NativeChan.send expects a channel and one value", callee.pos);
		}
		var info = GoTypeMapper.nativeChanTypeInfo(matched.channel.t);
		if (info == null) {
			Context.fatalError("go.NativeChan.send requires a native Go channel receiver", callee.pos);
		}
		var loweredCh = lowerExprWithPrefix(matched.channel);
		var loweredVal = lowerReturnedExprWithExpectedType(matched.value, info.elementType);
		var sendValue:GoExpr = switch (info.valueKind) {
			case NativeValueString:
				nativeGoStringValue(loweredVal.expr);
			case NativeValueExtern:
				GoExpr.GoUnary(GoUnaryOperator.Dereference, loweredVal.expr);
			case Ordinary:
				loweredVal.expr;
		};
		return loweredCh.prefix.concat(loweredVal.prefix).concat([GoStmt.GoSendStmt(loweredCh.expr, sendValue)]);
	}

	/**
		What: Lowers direct calls on `go.NativeChan<T>`, `go.NativeRecvChan<T>`,
		and `go.NativeSendChan<T>` (`make`, `send`, `recv`, `close`,
		`fromNativeChan`, `asSendOnly`, `asRecvOnly`).

		Why: Native Go channels have no Go methods and allocate via `make(chan T[, n])`.

		How: Emit structured `GoMakeChan`, `GoSendStmt`, `GoRecvExpr`, and `close(...)`
		with automatic `go.NativeValue<T>` adaptation and zero-overhead directional
		conversions.
	**/
	function lowerNativeChanCarrierCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (isStaticCall(callee, "NativeChan", ["go"], "make")) {
			if (args.length > 1) {
				Context.fatalError("go.NativeChan.make expects 0 or 1 buffer argument", callee.pos);
			}
			var info = GoTypeMapper.nativeChanTypeInfo(returnType);
			if (info == null) {
				Context.fatalError("go.NativeChan.make requires a concrete native channel result type", callee.pos);
			}
			var elemGoType = GoTypeMapper.nativeChanElementGoType(info, classTypeName, enumTypeName);
			if (args.length == 0 || isNullLiteralExpr(args[0])) {
				return {
					expr: GoExpr.GoMakeChan(GoType.parse(elemGoType), null),
					isStringLike: false
				};
			}
			var loweredBuf = lowerExprWithPrefix(args[0]);
			return materializeExprWithPrefix({
				prefix: loweredBuf.prefix,
				expr: GoExpr.GoMakeChan(GoType.parse(elemGoType), recoverErasedInt(args[0], loweredBuf.expr)),
				isStringLike: false
			}, returnType);
		}

		var sendMatch = matchNativeChanSend(callee, args);
		if (sendMatch != null) {
			return {
				expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], lowerNativeChanSendStmt(callee, args)), []),
				isStringLike: false
			};
		}

		return switch (callee.expr) {
			case TField(_, FStatic(classRef, field))
				if ((GoTypeMapper.declarationPath(classRef) == "go._NativeRecvChan.NativeRecvChan_Impl_"
					|| GoTypeMapper.declarationPath(classRef) == "go._NativeSendChan.NativeSendChan_Impl_")
					&& GoTypeMapper.referencedFieldName(field) == "fromNativeChan"):
				if (args.length != 1) {
					Context.fatalError("Native channel conversion expects one channel argument", callee.pos);
				}
				lowerExpr(args[0]);
			case TField(_, FStatic(classRef, field))
				if (GoTypeMapper.declarationPath(classRef) == "go._NativeRecvChan.NativeRecvChan_Impl_"
					&& GoTypeMapper.referencedFieldName(field) == "recv"):
				if (args.length != 1) {
					Context.fatalError("go.NativeRecvChan.recv expects no arguments", callee.pos);
				}
				lowerNativeChanRecvExpr(args[0], returnType, callee.pos);
			case TField(_, FStatic(classRef, field))
				if (GoTypeMapper.declarationPath(classRef) == "go._NativeSendChan.NativeSendChan_Impl_"
					&& GoTypeMapper.referencedFieldName(field) == "close"):
				if (args.length != 1) {
					Context.fatalError("go.NativeSendChan.close expects no arguments", callee.pos);
				}
				var lowered = lowerExprWithPrefix(args[0]);
				materializeExprWithPrefix({
					prefix: lowered.prefix,
					expr: GoExpr.GoCall(GoExpr.GoIdent("close"), [lowered.expr]),
					isStringLike: false
				}, returnType);
			case TField(target, FInstance(classRef, _, field)) if (GoTypeMapper.declarationPath(classRef) == "go.NativeChan"):
				switch (GoTypeMapper.referencedFieldName(field)) {
					case "recv":
						if (args.length != 0) {
							Context.fatalError("go.NativeChan.recv expects no arguments", callee.pos);
						}
						lowerNativeChanRecvExpr(target, returnType, callee.pos);
					case "close":
						if (args.length != 0) {
							Context.fatalError("go.NativeChan.close expects no arguments", callee.pos);
						}
						var lowered = lowerExprWithPrefix(target);
						materializeExprWithPrefix({
							prefix: lowered.prefix,
							expr: GoExpr.GoCall(GoExpr.GoIdent("close"), [lowered.expr]),
							isStringLike: false
						}, returnType);
					case "asSendOnly" | "asRecvOnly":
						if (args.length != 0) {
							Context.fatalError("go.NativeChan directional view expects no arguments", callee.pos);
						}
						lowerExpr(target);
					case _:
						null;
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerNativeChanCarrierCall(inner, args, returnType);
			case _:
				null;
		};
	}

	function lowerNativeChanRecvExpr(channelExpr:TypedExpr, returnType:Type, pos:Position):LoweredExpr {
		var info = GoTypeMapper.nativeChanTypeInfo(channelExpr.t);
		if (info == null) {
			Context.fatalError("Native channel receive requires a native Go channel receiver", pos);
		}
		var lowered = lowerExprWithPrefix(channelExpr);
		var rawRecv = GoExpr.GoRecvExpr(lowered.expr);
		var adapted:GoExpr = switch (info.valueKind) {
			case NativeValueString:
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [rawRecv]);
			case NativeValueExtern:
				var valueName = freshTempName("hx_native_chan_value");
				GoExpr.GoCall(GoExpr.GoFuncLiteral([], [GoType.parse(typeToGoType(info.elementType))], [
					GoStmt.GoVarDecl(valueName, null, rawRecv, true),
					GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(valueName)))
				]), []);
			case Ordinary:
				rawRecv;
		};
		return materializeExprWithPrefix({
			prefix: lowered.prefix,
			expr: adapted,
			isStringLike: info.valueKind == GoNativeChanValueKind.NativeValueString || isStringType(returnType)
		}, returnType);
	}

	function lowerNativePointerCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (isStaticCall(callee, "NativePointer", ["go"], "of")) {
			if (args.length != 1)
				Context.fatalError("go.NativePointer.of expects one value", callee.pos);
			final elementType = GoTypeMapper.nativePointerElementType(returnType);
			final nativeType = elementType == null ? null : GoTypeMapper.nativePointerElementGoType(elementType);
			if (nativeType == null)
				Context.fatalError(GoTypeMapper.NATIVE_POINTER_ELEMENT_ERROR, callee.pos);
			final lowered = lowerExprWithPrefix(args[0]);
			final input = nativeType == "string" ? GoExpr.GoUnary(GoUnaryOperator.Dereference,
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [lowered.expr])) : lowered.expr;
			final valueName = freshTempName("hx_native_pointer_value");
			final allocated = GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: nativeType}], ["*" + nativeType], [
				GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(valueName)))
			]), [input]);
			return materializeExprWithPrefix({prefix: lowered.prefix, expr: allocated, isStringLike: false}, returnType);
		}
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				final classType = classRef.get();
				if (classType.pack.join(".") != "go" || classType.name != "NativePointer" || field.get().name != "get") {
					null;
				} else {
					if (args.length != 0)
						Context.fatalError("go.NativePointer.get expects no arguments", callee.pos);
					final elementType = GoTypeMapper.nativePointerElementType(target.t);
					final nativeType = elementType == null ? null : GoTypeMapper.nativePointerElementGoType(elementType);
					if (nativeType == null)
						Context.fatalError(GoTypeMapper.NATIVE_POINTER_ELEMENT_ERROR, callee.pos);
					final lowered = lowerExprWithPrefix(target);
					final nativeValue = GoExpr.GoUnary(GoUnaryOperator.Dereference, lowered.expr);
					final result = nativeType == "string" ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [nativeValue]) : nativeValue;
					materializeExprWithPrefix({prefix: lowered.prefix, expr: result, isStringLike: nativeType == "string"}, returnType);
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerNativePointerCall(inner, args, returnType);
			case _:
				null;
		};
	}

	/**
		What: Lowers the `go.NativeAny` constructors and reads, and the
		`go.NativeAnyMap` methods `set`, `get` and `exists`.
		Why: Go APIs that read data through reflection, such as text/template and
		encoding/json, must see the Go values that Go code would store in its
		`map[string]any`, not Haxe carriers such as `*string`. Go decoders fill
		such a map, and Haxe code reads it back the way Go code does.
		How: `NativeAny` is an abstract over `Any`, so its value is a Go `any`.
		`ofString` stores the Go string (`*hxrt.StdString(x)`), `ofFloat` a
		`float64`, also for an untyped integer constant, `ofValue` the Go value
		behind a pointer-backed `@:go.struct` or `@:go.valueType` extern carrier
		(`*t`), and `nil` the nil interface; the other constructors already hold
		their Go value. `ofValue` accepts any Haxe type, so its argument type is
		checked here. `asString` and `asMap` are Go type assertions (see
		`lowerNativeAnyRead`). `set` in an expression position assigns inside a
		function literal; a statement `set` is lowered by `lowerNativeAnyMapSet`
		directly. `get` and `exists` are Go map index reads (see
		`lowerNativeAnyMapRead`).
	**/
	function lowerNativeAnyCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		final mapCall = nativeAnyMapCall(callee);
		if (mapCall != null) {
			return switch (mapCall.method) {
				case "set":
					{
						expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], lowerNativeAnyMapSet(callee, args)), []),
						isStringLike: false
					};
				case "get" | "exists":
					lowerNativeAnyMapRead(mapCall.target, mapCall.method, args, returnType, callee.pos);
				case _:
					null;
			};
		}
		final constructor = nativeAnyConstructorName(callee);
		if (constructor == null) {
			return null;
		}
		if (constructor == "asString" || constructor == "asMap") {
			return lowerNativeAnyRead(constructor, args, returnType, callee.pos);
		}
		if (constructor == "nil") {
			if (args.length != 0)
				Context.fatalError("go.NativeAny.nil expects no arguments", callee.pos);
			return {expr: GoExpr.GoNil, isStringLike: false};
		}
		if (args.length != 1)
			Context.fatalError("go.NativeAny." + constructor + " expects exactly one value", callee.pos);
		if (constructor == "ofValue" && (nullableInnerType(args[0].t) != null || !isNativeGoValueExternType(args[0].t)))
			Context.fatalError("go.NativeAny.ofValue expects a non-null value of a @:go.struct or @:go.valueType extern class, such as time.Time; got "
				+ haxe.macro.TypeTools.toString(args[0].t),
				args[0].pos);
		final value = lowerCallArgForParamType(args[0], constructor == "ofValue" ? args[0].t : callParamType(callee.t, 0));
		return {
			expr: switch (constructor) {
				case "ofString":
					nativeGoStringValue(value);
				case "ofValue":
					nativeGoValueOfCarrier(value);
				case "ofFloat":
					switch (value) {
						case GoExpr.GoFloatLiteral(_) | GoExpr.GoCall(GoExpr.GoIdent("float64"), _): value;
						case _: GoExpr.GoCall(GoExpr.GoIdent("float64"), [value]);
					}
				case _:
					value;
			},
			isStringLike: false
		};
	}

	/**
		What: The Go value behind one lowered pointer-backed extern value carrier.
		Why: `go.NativeAny.ofValue` must store `time.Time`, not the `*time.Time`
		carrier, and a carrier built from a Go value already names that value.
		How: Unwrap `&x` to `x`, and the native value-result and value-field
		carrier `func() *T { v := e; return &v }()` (see
		`normalizeExternValueCallResult`) to `e`, which evaluates `e` once as
		before. Dereference anything else (`*t`), which copies the value.
	**/
	function nativeGoValueOfCarrier(value:GoExpr):GoExpr {
		return switch (value) {
			case GoExpr.GoUnary(GoUnaryOperator.AddressOf, inner):
				inner;
			case GoExpr.GoCall(GoExpr.GoFuncLiteral([], [_], [
				GoStmt.GoVarDecl(name, null, captured, true),
				GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(returned)))
			]), []) if (captured != null && name == returned):
				captured;
			case _:
				GoExpr.GoUnary(GoUnaryOperator.Dereference, value);
		};
	}

	/**
		What: The Go `string` value of one lowered Haxe string.
		Why: `*hxrt.StdString(x)` is the general projection (null becomes
		"null"), but a literal already is its Go string, and map keys are usually
		literals.
		How: Unwrap `hxrt.StringFromLiteral("...")` to the Go literal; project
		anything else through `hxrt.StdString`.
	**/
	function nativeGoStringValue(value:GoExpr):GoExpr {
		return switch (value) {
			case GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [literal = GoExpr.GoStringLiteral(_)]): literal;
			case _: GoExpr.GoUnary(GoUnaryOperator.Dereference, GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [value]));
		};
	}

	/** Names the `go.NativeAny` constructor that `callee` calls directly, or null. */
	function nativeAnyConstructorName(callee:TypedExpr):Null<String> {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, field)) if (GoTypeMapper.declarationPath(classRef) == "go._NativeAny.NativeAny_Impl_"):
				GoTypeMapper.referencedFieldName(field);
			case TMeta(_, inner) | TParenthesis(inner):
				nativeAnyConstructorName(inner);
			case _:
				null;
		};
	}

	function isNativeAnyImplClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "go._NativeAny" && classType.name == "NativeAny_Impl_";
	}

	/** Returns the map and the method name of a direct `go.NativeAnyMap` method call, or null. */
	function nativeAnyMapCall(callee:TypedExpr):Null<{target:TypedExpr, method:String}> {
		return switch (callee.expr) {
			case TField(target, FInstance(_, _, field)) if (GoTypeMapper.isNativeAnyMapType(target.t)):
				{target: target, method: field.get().name};
			case TMeta(_, inner) | TParenthesis(inner):
				nativeAnyMapCall(inner);
			case _:
				null;
		};
	}

	/** Returns the map of a direct `go.NativeAnyMap.set` call, or null. */
	function nativeAnyMapSetTarget(callee:TypedExpr):Null<TypedExpr> {
		final call = nativeAnyMapCall(callee);
		return call != null && call.method == "set" ? call.target : null;
	}

	/**
		What: Lowers the map, the Go string key and, for `set`, the value of one
		`go.NativeAnyMap` call, with the statements that must run before them.
		Why: Haxe evaluates the receiver and the arguments in source order. When a
		later operand needs statements first, an earlier operand read after those
		statements could see a changed value.
		How: Lower the operands in source order. When a later operand has
		statements, bind the earlier operands to locals before those statements.
	**/
	function lowerNativeAnyMapOperands(target:TypedExpr, key:TypedExpr, value:Null<TypedExpr>):{
		prefix:Array<GoStmt>,
		map:GoExpr,
		key:GoExpr,
		value:Null<GoExpr>
	} {
		final map = lowerExprWithPrefix(target);
		final loweredKey = lowerExprWithPrefix(key);
		final loweredValue = value == null ? null : lowerExprWithPrefix(value);
		final valuePrefix = loweredValue == null ? [] : loweredValue.prefix;
		final statements = map.prefix.copy();
		var mapExpr = map.expr;
		var keyExpr = nativeGoStringValue(loweredKey.expr);
		if (loweredKey.prefix.length > 0 || valuePrefix.length > 0) {
			final mapName = freshTempName("hx_native_map");
			statements.push(GoStmt.GoVarDecl(mapName, "map[string]any", mapExpr, true));
			mapExpr = GoExpr.GoIdent(mapName);
		}
		for (statement in loweredKey.prefix)
			statements.push(statement);
		if (valuePrefix.length > 0) {
			final keyName = freshTempName("hx_native_key");
			statements.push(GoStmt.GoVarDecl(keyName, "string", keyExpr, true));
			keyExpr = GoExpr.GoIdent(keyName);
		}
		for (statement in valuePrefix)
			statements.push(statement);
		return {
			prefix: statements,
			map: mapExpr,
			key: keyExpr,
			value: loweredValue == null ? null : loweredValue.expr
		};
	}

	/**
		What: Lowers `map.set(key, value)` on a `go.NativeAnyMap` to the Go map
		assignment `map[key] = value`, with the key as a Go string.
		Why: Go has no map-set call, and an assignment is a statement, so the
		ordinary call lowering cannot express it.
		How: Lower the operands in source order (`lowerNativeAnyMapOperands`),
		then assign.
	**/
	function lowerNativeAnyMapSet(callee:TypedExpr, args:Array<TypedExpr>):Array<GoStmt> {
		final target = nativeAnyMapSetTarget(callee);
		if (target == null || args.length != 2)
			Context.fatalError("go.NativeAnyMap.set expects one key and one value", callee.pos);
		final operands = lowerNativeAnyMapOperands(target, args[0], args[1]);
		return operands.prefix.concat([GoStmt.GoAssign(GoExpr.GoIndex(operands.map, operands.key), operands.value)]);
	}

	/**
		What: Lowers `map.get(key)` and `map.exists(key)` on a `go.NativeAnyMap`.
		Why: A Go map has no methods. Go code reads an entry with the index
		expression `map[key]`, which gives the nil interface for an absent key,
		and tests presence with the comma-ok form `_, ok := map[key]`, which is a
		statement. A stored nil and an absent key read the same value, so only
		the comma-ok form tells them apart.
		How: `get` is the index expression. `exists` passes the map and the key to
		a function literal that runs the comma-ok read and returns `ok`. Both read
		a nil map as an empty map, as Go does.
	**/
	function lowerNativeAnyMapRead(target:TypedExpr, method:String, args:Array<TypedExpr>, returnType:Type, pos:Position):LoweredExpr {
		if (args.length != 1)
			Context.fatalError("go.NativeAnyMap." + method + " expects one key", pos);
		final operands = lowerNativeAnyMapOperands(target, args[0], null);
		final read = if (method == "get") {
			GoExpr.GoIndex(operands.map, operands.key);
		} else {
			final mapName = freshTempName("hx_native_map");
			final keyName = freshTempName("hx_native_key");
			final foundName = freshTempName("hx_native_found");
			GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: mapName, typeName: "map[string]any"}, {name: keyName, typeName: "string"}], ["bool"], [
				GoStmt.GoMultiAssign(["_", foundName], GoExpr.GoIndex(GoExpr.GoIdent(mapName), GoExpr.GoIdent(keyName)), true),
				GoStmt.GoReturn(GoExpr.GoIdent(foundName))
			]), [operands.map, operands.key]);
		};
		return materializeExprWithPrefix({prefix: operands.prefix, expr: read, isStringLike: false}, returnType);
	}

	/**
		What: Lowers the `go.NativeAny` reads `value.asString()` and
		`value.asMap()`.
		Why: Go code narrows an `any` with a type assertion such as
		`s, ok := val.(string)`. Haxe has no such assertion for a Go value, and a
		Haxe String is a `*string` carrier, not a Go `string`.
		How: Pass the value to a function literal that runs the comma-ok
		assertion. `asString` returns the address of a copy of the Go string, which
		is a Haxe String, or nil when the value is not a Go `string`. `asMap`
		returns the asserted `map[string]any`, or the nil map, which is Haxe null;
		the map is the stored map itself, not a copy.
	**/
	function lowerNativeAnyRead(method:String, args:Array<TypedExpr>, returnType:Type, pos:Position):LoweredExpr {
		if (args.length != 1)
			Context.fatalError("go.NativeAny." + method + " expects no arguments", pos);
		final value = lowerExprWithPrefix(args[0]);
		final valueName = freshTempName("hx_native_any");
		final read = if (method == "asString") {
			final textName = freshTempName("hx_native_string");
			final okName = freshTempName("hx_native_ok");
			GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], ["*string"], [
				GoStmt.GoMultiAssign([textName, okName], GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), "string"), true),
				GoStmt.GoIf(GoExpr.GoUnary(GoUnaryOperator.LogicalNot, GoExpr.GoIdent(okName)), [GoStmt.GoReturn(GoExpr.GoNil)], null),
				GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(textName)))
			]), [value.expr]);
		} else {
			final mapName = freshTempName("hx_native_map");
			GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], ["map[string]any"], [
				GoStmt.GoMultiAssign([mapName, "_"], GoExpr.GoTypeAssert(GoExpr.GoIdent(valueName), "map[string]any"), true),
				GoStmt.GoReturn(GoExpr.GoIdent(mapName))
			]), [value.expr]);
		};
		return materializeExprWithPrefix({prefix: value.prefix, expr: read, isStringLike: method == "asString"}, returnType);
	}

	/**
		What: Lowers the explicit `toInt` and `fromInt` conversions of the unsigned
		`go.Native*` scalar carriers (`NativeUintptr`, `NativeUint32`,
		`NativeUint16` and `NativeUint`).
		Why: Go has no implicit conversion between `int` and these types, and the
		carriers deliberately have no Haxe `from`/`to` casts, so ports such as
		`term.GetSize(int(os.Stdout.Fd()))` or `unix.Open(path, mode, perm)` need
		one visible conversion point.
		How: Emit the Go conversion `int(x)` or `T(n)` over the typed argument. Go
		conversion semantics apply: out-of-range values wrap (see
		`nativeUnsignedFromInt` for constant arguments).
	**/
	function lowerNativeScalarConversionCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		final conversion = switch (callee.expr) {
			case TField(_, FStatic(classRef, field)):
				final fieldName = GoTypeMapper.referencedFieldName(field);
				final classType = classRef.get();
				final goType = fieldName == "toInt"
					|| fieldName == "fromInt" ? GoTypeMapper.nativeScalarCarrierClassGoType(classType) : null;
				goType == null ? null : {carrier: classType.name, goType: goType, toInt: fieldName == "toInt"};
			case _:
				null;
		};
		if (conversion == null)
			return null;
		if (args.length != 1)
			Context.fatalError("go." + conversion.carrier + " conversions expect exactly one value", callee.pos);
		final lowered = lowerExprWithPrefix(args[0]);
		return materializeExprWithPrefix({
			prefix: lowered.prefix,
			expr: conversion.toInt ? GoExpr.GoCall(GoExpr.GoIdent("int"), [lowered.expr]) : nativeUnsignedFromInt(conversion.goType, lowered.expr),
			isStringLike: false
		}, returnType);
	}

	/** The diagnostic for `go.NativeUintptr.syscallAddress` outside a raw system call's argument list. */
	static final SYSCALL_ADDRESS_POSITION_ERROR = "go.NativeUintptr.syscallAddress must be a direct argument of a raw system call:"
		+ " a static extern method bound to Syscall or RawSyscall (4 arguments) or Syscall6 or RawSyscall6 (7 arguments)"
		+ " of package syscall or golang.org/x/sys/unix, called directly."
		+ " Go keeps the buffer alive only during that call, so the address cannot be stored, returned, or passed elsewhere";

	/**
		What: Refuses a `go.NativeUintptr.syscallAddress` call that `lowerCall`
		reaches as an ordinary call.
		Why: The admitted position, a whole argument of a raw system call, is
		lowered by the argument loop of `lowerCall` and never arrives here. Every
		other position would store or pass a plain number that no longer keeps the
		buffer alive.
		How: Stop compilation at the call with the position diagnostic.
	**/
	function rejectSyscallAddressOutsideRawSyscall(callee:TypedExpr):Void {
		if (isStaticCall(callee, "NativeUintptr", ["go"], "syscallAddress"))
			Context.fatalError(SYSCALL_ADDRESS_POSITION_ERROR, callee.pos);
	}

	/**
		What: The buffer of a direct `go.NativeUintptr.syscallAddress(buffer)` call,
		or null for any other expression.
		Why: The address is admitted only as a whole argument of a raw system call;
		parentheses and metadata do not change that position, so they are skipped.
		How: Unwrap `TParenthesis` and `TMeta` only. A cast, block or condition is a
		separate expression and stays refused.
	**/
	function syscallAddressBuffer(arg:TypedExpr):Null<TypedExpr> {
		return switch (arg.expr) {
			case TParenthesis(inner) | TMeta(_, inner): syscallAddressBuffer(inner);
			case TCall(callee, [buffer]) if (isStaticCall(callee, "NativeUintptr", ["go"], "syscallAddress")): buffer;
			case _: null;
		};
	}

	/**
		What: True for a direct call to a static extern method that is a raw Go
		system call (`GoTypeMapper.isRawSyscallFunction`).
		Why: Only such a call keeps a buffer alive through a pointer converted to
		`uintptr` in its argument list. A `static var` of function type or a
		`dynamic` function with the same Go name is a function value: Go calls it
		through a variable, and this compiler first copies each argument into a
		temporary (`lowerFunctionValueCall`). The argument count separates the Unix
		declarations from the Windows `Syscall(trap, nargs, a1, a2, a3)`.
		How: Require an ordinary method that is not called as a function value,
		then check the extern class's `@:go.import` path, the field's Go name and
		its declared argument count.
	**/
	function isRawSyscallExternCall(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, fieldRef)): isRawSyscallMethod(classRef.get(), fieldRef.get()) && !isFunctionValueCall(callee);
			case _:
				false;
		};
	}

	/** True when `field` of `classType` is an ordinary static extern method bound to an admitted raw system call. */
	function isRawSyscallMethod(classType:ClassType, field:ClassField):Bool {
		final importPath = classType.isExtern ? externClassImportPath(classType) : null;
		if (importPath == null || !isOrdinaryMethod(field))
			return false;
		final argumentCount = switch (Context.follow(field.type)) {
			case TFun(declared, _): declared.length;
			case _: -1;
		};
		return GoTypeMapper.isRawSyscallFunction(importPath, externFieldName(field), argumentCount);
	}

	/**
		What: Lowers the buffer of `go.NativeUintptr.syscallAddress` to the Go
		argument `uintptr(unsafe.Pointer(unsafe.SliceData(buffer)))`.
		Why: Rule 4 of Go's `unsafe.Pointer` rules: the conversion must be written
		in the system call's argument list, never through a temporary.
		`unsafe.SliceData` gives address 0 for a nil slice instead of the index
		panic of `&buffer[0]`.
		How: The caller places the result directly in the call's arguments. Only
		the buffer expression is lowered; it may be any `[]byte` expression.
	**/
	function lowerSyscallAddressArgument(buffer:TypedExpr):GoExpr {
		externImportPaths.set("unsafe", true);
		final unsafeCall = (name:String, value:GoExpr) -> GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent("unsafe"), name), [value]);
		return GoExpr.GoCall(GoExpr.GoIdent("uintptr"), [unsafeCall("Pointer", unsafeCall("SliceData", lowerExpr(buffer).expr))]);
	}

	/**
		What: Converts one lowered Haxe `Int` to an unsigned Go carrier type.
		Why: Go wraps a negative or too-wide `int` variable at run time, but it
		rejects the same conversion of a constant at build time: `uint32(-1)` is
		"constant -1 overflows uint32". Haxe hex literals above `0x7FFFFFFF`, such
		as `0xFFFFFFFF`, are negative `Int` constants, so they hit this too.
		How: A non-constant value keeps the plain conversion `T(n)`. An integer
		literal is wrapped here to the value that Go gives the same variable:
		`uint16(n & 0xFFFF)` for the 16-bit type, and `^T(-n - 1)` for a negative
		literal of a type with 32 or more bits (`^uint32(0)` for -1). The second
		form is exact for the platform-width `uint` and `uintptr` too.
	**/
	static function nativeUnsignedFromInt(goType:String, value:GoExpr):GoExpr {
		final literal:Null<Int> = switch (value) {
			case GoIntLiteral(n): n;
			case GoUnary(GoUnaryOperator.Negate, GoIntLiteral(n)): -n;
			case _: null;
		};
		final convert = (operand:GoExpr) -> GoExpr.GoCall(GoExpr.GoIdent(goType), [operand]);
		if (literal == null)
			return convert(value);
		if (goType == "uint16")
			return convert(GoExpr.GoIntLiteral(literal & 0xFFFF));
		return literal < 0 ? GoExpr.GoUnary(GoUnaryOperator.BitwiseNot, convert(GoExpr.GoIntLiteral(~literal))) : convert(GoExpr.GoIntLiteral(literal));
	}

	/**
		What: Lowers the two explicit portable/native slice copy operations.
		Why: A Go slice and a Haxe Array have incompatible identity and growth
		contracts, so neither direction may be disguised as a no-op cast.
		How: Reuse the typed expected-value bridge, which copies values and restores
		the statically known element type at the boundary.
	**/
	function lowerNativeSliceBoundaryCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (isStaticCall(callee, "NativeSlice", ["go"], "fromArray") || isStaticCall(callee, "NativeStringSlice", ["go"], "fromArray")) {
			if (args.length != 1) {
				Context.fatalError("native slice fromArray expects exactly one Array", callee.pos);
			}
			return materializeExprWithPrefix(lowerExprWithExpectedUpcast(args[0], returnType), returnType);
		}
		if (isStaticCall(callee, "NativeSlice", ["go"], "append")) {
			if (args.length != 2) {
				Context.fatalError("go.NativeSlice.append expects one slice and one value", callee.pos);
			}
			var loweredTarget = lowerExprWithPrefix(args[0]);
			var loweredValue = lowerExprWithPrefix(args[1]);
			var targetName = freshTempName("hx_native_slice");
			var appended = GoExpr.GoCall(GoExpr.GoIdent("append"), [GoExpr.GoIdent(targetName), loweredValue.expr]);
			return materializeExprWithPrefix({
				prefix: loweredTarget.prefix.concat([GoStmt.GoVarDecl(targetName, typeToGoType(args[0].t), loweredTarget.expr, true)])
					.concat(loweredValue.prefix),
				expr: appended,
				isStringLike: false
			}, returnType);
		}

		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				if (classType.pack.join(".") == "go" && classType.name == "NativeSlice" && field.get().name == "toArray") {
					if (args.length != 0) {
						Context.fatalError("go.NativeSlice.toArray expects no arguments", callee.pos);
					}
					var lowered = lowerExprWithPrefix(target);
					var adapted = upcastIfNeeded(lowered.expr, target.t, returnType, target);
					materializeExprWithPrefix({prefix: lowered.prefix, expr: adapted, isStringLike: false}, returnType);
				} else {
					null;
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerNativeSliceBoundaryCall(inner, args, returnType);
			case _:
				null;
		};
	}

	function lowerAnyArrayCopyBack(rawSliceExpr:GoExpr, targetSliceExpr:GoExpr, targetArrayType:Type):Array<GoStmt> {
		if (isHaxeArrayType(targetArrayType)) {
			return [];
		}
		var targetElementType = arrayElementType(targetArrayType);
		var targetElementGoType = arrayElementGoType(targetArrayType);
		if (targetElementType == null || targetElementGoType == "any") {
			return [];
		}
		var rawName = freshTempName("hx_sort_raw");
		var targetName = freshTempName("hx_sort_dst");
		var indexName = freshTempName("hx_sort_i");
		var itemName = freshTempName("hx_sort_item");
		var convertedItemExpr = lowerNullableAwareTypeAssertExpr(GoExpr.GoIdent(itemName), targetElementType);
		return [
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoFuncLiteral([
				{name: rawName, typeName: "[]any"},
				{name: targetName, typeName: typeToGoType(targetArrayType)}
			], [], [
				GoStmt.GoRangeStmt(indexName, itemName, GoExpr.GoIdent(rawName), true, [
					GoStmt.GoAssign(GoExpr.GoIndex(GoExpr.GoIdent(targetName), GoExpr.GoIdent(indexName)), convertedItemExpr)
				])
			]), [rawSliceExpr, targetSliceExpr]))
		];
	}

	/**
		What: Adapts one Haxe comparator to shared collection element storage.
		Why: The sorting algorithm must reuse the supplied callback, not reevaluate
		its factory for every comparison or discard its identity and null state.
		How: Capture once and retain the carrier identity while narrowing each element
		at invocation. Both staged sorting and the Haxe array runtime consume carriers.
	**/
	function lowerTypedComparatorToAny(comparatorExpr:GoExpr, sourceType:Type):GoExpr {
		var targetType = arrayElementType(sourceType);
		if (targetType == null) {
			targetType = sourceType;
		}
		var targetGoType = GoTypeMapper.functionResultStorageGoType(targetType, classTypeNameForMappedType, enumTypeName);
		if (targetGoType == "any") {
			return comparatorExpr;
		}
		var leftName = freshTempName("hx_cmp_left");
		var rightName = freshTempName("hx_cmp_right");
		var sourceName = freshTempName("hx_comparator");
		var source = GoExpr.GoIdent(sourceName);
		var leftExpr = lowerNullableAwareTypeAssertExpr(GoExpr.GoIdent(leftName), targetType);
		var rightExpr = lowerNullableAwareTypeAssertExpr(GoExpr.GoIdent(rightName), targetType);
		var wrapper = GoExpr.GoFuncLiteral([{name: leftName, typeName: "any"}, {name: rightName, typeName: "any"}], ["int"], [
			GoStmt.GoReturn(GoExpr.GoCall(functionValueCallable(source), [leftExpr, rightExpr]))
		]);
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([
			{name: sourceName, typeName: "*hxrt.Function[func(" + targetGoType + ", " + targetGoType + ") int]"}
		], ["*hxrt.Function[func(any, any) int]"],
			[GoStmt.GoReturn(adaptFunctionValue(source, wrapper))]), [comparatorExpr]);
	}

	function lowerTypedGoChanCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (!useTypedGoConcurrencySpecialization()) {
			return null;
		}

		if (isStaticCall(callee, "Go", ["go"], "newChan")) {
			noteLoweringAttempt("go.concurrency.typed", "go_chan_new", callee.pos, "Attempt typed go.Go.newChan specialization.");
			var elementEligibility = goChanElementEligibility(returnType, "Could not resolve go.Go.newChan return type for native specialization.");
			if (!elementEligibility.eligible) {
				noteProvenConcurrencyFastpathFallback(callee.pos);
				noteLoweringFallback("go.concurrency.typed", "go_chan_new_unmorphable", callee.pos,
					withEligibilityReason("Could not monomorphize go.Go.newChan return type for native specialization.", elementEligibility));
				return null;
			}
			var elementGoType = elementEligibility.goType;
			if (elementGoType == null) {
				noteProvenConcurrencyFastpathFallback(callee.pos);
				noteLoweringFallback("go.concurrency.typed", "go_chan_new_unmorphable", callee.pos,
					"Could not monomorphize go.Go.newChan return type for native specialization.");
				return null;
			}
			requireStdlibShimGroup("go_concurrency");
			registerNativeChanElementGoType(elementGoType);
			noteProvenConcurrencyFastpathHit(callee.pos);
			noteLoweringSuccess("go.concurrency.typed", "go_chan_new", callee.pos,
				'Applied typed go.Go.newChan specialization (element type: ' + elementGoType + ").");
			var buffer = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoIntLiteral(0);
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_newChan", elementGoType)), [buffer]),
				isStringLike: false
			};
		}

		var methodCall = asGoChanMethodCall(callee);
		if (methodCall == null) {
			return null;
		}
		var methodKind = "go_chan_method_" + methodCall.methodName;
		noteLoweringAttempt("go.concurrency.typed", methodKind, callee.pos, "Attempt typed go.Chan method specialization.");

		var elementEligibility = nativeTypeEligibility(methodCall.elementType, GoNativeEligibilityRole.ChanElement,
			"Could not resolve go.Chan method element type for native specialization.");
		if (!elementEligibility.eligible) {
			noteProvenConcurrencyFastpathFallback(callee.pos);
			noteLoweringFallback("go.concurrency.typed", "go_chan_method_unmorphable", callee.pos,
				withEligibilityReason("Could not monomorphize go.Chan method call for native specialization.", elementEligibility));
			return null;
		}
		var elementGoType = elementEligibility.goType;
		if (elementGoType == null) {
			noteProvenConcurrencyFastpathFallback(callee.pos);
			noteLoweringFallback("go.concurrency.typed", "go_chan_method_unmorphable", callee.pos,
				"Could not monomorphize go.Chan method call for native specialization.");
			return null;
		}

		requireStdlibShimGroup("go_concurrency");
		registerNativeChanElementGoType(elementGoType);
		noteProvenConcurrencyFastpathHit(callee.pos);
		noteLoweringSuccess("go.concurrency.typed", methodKind, callee.pos,
			'Applied typed go.Chan method specialization (element type: ' + elementGoType + ").");

		var channel = lowerExpr(methodCall.target).expr;
		var channelNative = GoExpr.GoSelector(channel, "__hx_native");

		switch (methodCall.methodName) {
			case "send":
				var value = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				if (args.length > 0 && elementGoType != "any" && exprBackedByAny(args[0])) {
					value = GoExpr.GoTypeAssert(value, elementGoType);
				}
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_send", elementGoType)), [channelNative, value]),
					isStringLike: false
				};
			case "trySend":
				var value = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				if (args.length > 0 && elementGoType != "any" && exprBackedByAny(args[0])) {
					value = GoExpr.GoTypeAssert(value, elementGoType);
				}
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_trySend", elementGoType)), [channelNative, value]),
					isStringLike: false
				};
			case "recv":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_recv", elementGoType)), [channelNative]),
					isStringLike: isStringType(returnType)
				};
			case "recvOr":
				var defaultValue = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				if (args.length > 0 && elementGoType != "any" && exprBackedByAny(args[0])) {
					defaultValue = GoExpr.GoTypeAssert(defaultValue, elementGoType);
				}
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_recvOr", elementGoType)), [channelNative, defaultValue]),
					isStringLike: isStringType(returnType)
				};
			case "tryRecv":
				requiresGoChanTryRecvShims = true;
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_tryRecv", elementGoType)), [channelNative]),
					isStringLike: false
				};
			case "close":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_close", elementGoType)), [channelNative]),
					isStringLike: false
				};
			case "__hx_setBuffer":
				var buffer = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoIntLiteral(0);
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeChanShimName("go__concurrency_setBuffer", elementGoType)), [channel, buffer]),
					isStringLike: false
				};
			case _:
				return null;
		}
	}

	function lowerTypedGoSliceCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (!useTypedGoCollectionsSpecialization()) {
			return null;
		}

		var methodCall = asGoSliceMethodCall(callee);
		if (methodCall == null) {
			return null;
		}
		var methodKind = "go_slice_method_" + methodCall.methodName;
		noteLoweringAttempt("go.collections.typed", methodKind, callee.pos, "Attempt typed go.Slice method specialization.");

		var elementEligibility = goSliceElementEligibility(methodCall.target.t, "Could not resolve go.Slice element type for native specialization.");
		if (!elementEligibility.eligible) {
			noteLoweringFallback("go.collections.typed", "go_slice_method_unmorphable", callee.pos,
				withEligibilityReason("Could not monomorphize go.Slice element type for native specialization.", elementEligibility));
			return null;
		}
		var elementGoType = elementEligibility.goType;
		if (elementGoType == null) {
			noteLoweringFallback("go.collections.typed", "go_slice_method_unmorphable", callee.pos,
				"Could not monomorphize go.Slice element type for native specialization.");
			return null;
		}

		requireStdlibShimGroup("go_collections");
		registerNativeSliceElementGoType(elementGoType);
		noteLoweringSuccess("go.collections.typed", methodKind, callee.pos,
			'Applied typed go.Slice method specialization (element type: ' + elementGoType + ").");
		var sliceExpr = lowerExpr(methodCall.target).expr;

		switch (methodCall.methodName) {
			case "push":
				var value = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeSliceShimName("go__slice_push", elementGoType)), [sliceExpr, value]),
					isStringLike: false
				};
			case "set":
				var index = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoIntLiteral(0);
				var value = args.length > 1 ? lowerExpr(args[1]).expr : GoExpr.GoNil;
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeSliceShimName("go__slice_set", elementGoType)), [sliceExpr, index, value]),
					isStringLike: false
				};
			case "get":
				var index = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoIntLiteral(0);
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeSliceShimName("go__slice_get", elementGoType)), [sliceExpr, index]),
					isStringLike: isStringType(returnType)
				};
			case "get_length":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeSliceShimName("go__slice_length", elementGoType)), [sliceExpr]),
					isStringLike: false
				};
			case "toArray":
				var typedSlice = GoExpr.GoCall(GoExpr.GoIdent(nativeSliceShimName("go__slice_toArray", elementGoType)), [sliceExpr]);
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArrayFromValues"), [lowerTypedSliceToAnyByGoType(typedSlice, elementGoType)]),
					isStringLike: false
				};
			case _:
				return null;
		}
	}

	function lowerTypedGoMapCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (!useTypedGoCollectionsSpecialization()) {
			return null;
		}

		var methodCall = asGoMapMethodCall(callee);
		if (methodCall == null) {
			return null;
		}
		var methodKind = "go_map_method_" + methodCall.methodName;
		noteLoweringAttempt("go.collections.typed", methodKind, callee.pos, "Attempt typed go.Map method specialization.");

		var pair = goMapTypePair(methodCall.target.t);
		if (pair == null) {
			noteLoweringFallback("go.collections.typed", "go_map_method_unmorphable", callee.pos,
				"Could not monomorphize go.Map key/value types for native specialization.");
			return null;
		}
		var keyEligibility = nativeTypeEligibility(pair.keyType, GoNativeEligibilityRole.MapKey,
			"Could not resolve go.Map key type for native specialization.");
		if (!keyEligibility.eligible) {
			noteLoweringFallback("go.collections.typed", "go_map_method_unmorphable", callee.pos,
				withEligibilityReason("Could not monomorphize go.Map key/value types for native specialization.", keyEligibility));
			return null;
		}
		var valueEligibility = nativeTypeEligibility(pair.valueType, GoNativeEligibilityRole.MapValue,
			"Could not resolve go.Map value type for native specialization.");
		if (!valueEligibility.eligible) {
			noteLoweringFallback("go.collections.typed", "go_map_method_unmorphable", callee.pos,
				withEligibilityReason("Could not monomorphize go.Map key/value types for native specialization.", valueEligibility));
			return null;
		}
		var keyGoType = keyEligibility.goType;
		var valueGoType = valueEligibility.goType;
		if (keyGoType == null || valueGoType == null) {
			noteLoweringFallback("go.collections.typed", "go_map_method_unmorphable", callee.pos,
				"Could not monomorphize go.Map key/value types for native specialization.");
			return null;
		}

		requireStdlibShimGroup("go_collections");
		registerNativeMapTypePair(keyGoType, valueGoType);
		noteLoweringSuccess("go.collections.typed", methodKind, callee.pos,
			'Applied typed go.Map method specialization (key: '
			+ keyGoType
			+ ", value: "
			+ valueGoType
			+ ").");
		var mapExpr = lowerExpr(methodCall.target).expr;

		switch (methodCall.methodName) {
			case "set":
				var keyExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				var valueExpr = args.length > 1 ? lowerExpr(args[1]).expr : GoExpr.GoNil;
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeMapShimName("go__map_set", keyGoType, valueGoType)), [mapExpr, keyExpr, valueExpr]),
					isStringLike: false
				};
			case "get":
				var keyExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				var rawCall = GoExpr.GoCall(GoExpr.GoIdent(nativeMapShimName("go__map_get", keyGoType, valueGoType)), [mapExpr, keyExpr]);
				return {
					expr: lowerNullableAwareTypeAssertExpr(rawCall, returnType),
					isStringLike: isStringType(returnType)
				};
			case "exists":
				var keyExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeMapShimName("go__map_exists", keyGoType, valueGoType)), [mapExpr, keyExpr]),
					isStringLike: false
				};
			case _:
				return null;
		}
	}

	function lowerTypedGoResultCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (!useTypedGoResultSpecialization()) {
			return null;
		}

		var returnElementEligibility = goResultElementEligibility(returnType, "Could not resolve go.Result<T> return type for native specialization.");

		if (isStaticCall(callee, "Result", ["go"], "ok") || isStaticCall(callee, "Go", ["go"], "ok")) {
			noteLoweringAttempt("go.result.typed", "go_result_static_ok", callee.pos, "Attempt typed go.Result.ok specialization.");
			if (!returnElementEligibility.eligible || returnElementEligibility.goType == null) {
				noteLoweringFallback("go.result.typed", "go_result_static_ok_unmorphable", callee.pos,
					withEligibilityReason("Could not monomorphize go.Result<T>.ok return type for native specialization.", returnElementEligibility));
				return null;
			}
			var returnElementGoType = returnElementEligibility.goType;
			requireStdlibShimGroup("go_result");
			registerNativeResultElementGoType(returnElementGoType);
			noteLoweringSuccess("go.result.typed", "go_result_static_ok", callee.pos,
				'Applied typed go.Result.ok specialization (element type: ' + returnElementGoType + ").");
			var value = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_ok", returnElementGoType)), [value]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Result", ["go"], "failure") || isStaticCall(callee, "Go", ["go"], "fail")) {
			noteLoweringAttempt("go.result.typed", "go_result_static_failure", callee.pos, "Attempt typed go.Result.failure specialization.");
			if (!returnElementEligibility.eligible || returnElementEligibility.goType == null) {
				noteLoweringFallback("go.result.typed", "go_result_static_failure_unmorphable", callee.pos,
					withEligibilityReason("Could not monomorphize go.Result<T>.failure return type for native specialization.", returnElementEligibility));
				return null;
			}
			var returnElementGoType = returnElementEligibility.goType;
			requireStdlibShimGroup("go_result");
			registerNativeResultElementGoType(returnElementGoType);
			noteLoweringSuccess("go.result.typed", "go_result_static_failure", callee.pos,
				'Applied typed go.Result.failure specialization (element type: ' + returnElementGoType + ").");
			var message = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoNil;
			return {
				expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_failure", returnElementGoType)), [message]),
				isStringLike: false
			};
		}

		var methodCall = asGoResultMethodCall(callee);
		if (methodCall == null) {
			return null;
		}
		var methodKind = "go_result_method_" + methodCall.methodName;
		noteLoweringAttempt("go.result.typed", methodKind, callee.pos, "Attempt typed go.Result method specialization.");

		var receiverEligibility = goResultElementEligibility(methodCall.target.t,
			"Could not resolve go.Result<T> method receiver type for native specialization.");
		if (!receiverEligibility.eligible || receiverEligibility.goType == null) {
			noteLoweringFallback("go.result.typed", "go_result_method_unmorphable", callee.pos,
				withEligibilityReason("Could not monomorphize go.Result<T> method receiver for native specialization.", receiverEligibility));
			return null;
		}
		var elementGoType = receiverEligibility.goType;

		requireStdlibShimGroup("go_result");
		registerNativeResultElementGoType(elementGoType);
		noteLoweringSuccess("go.result.typed", methodKind, callee.pos, 'Applied typed go.Result method specialization (element type: ' + elementGoType + ").");
		var resultExpr = lowerExpr(methodCall.target).expr;

		switch (methodCall.methodName) {
			case "isOk":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_isOk", elementGoType)), [resultExpr]),
					isStringLike: false
				};
			case "isErr":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_isErr", elementGoType)), [resultExpr]),
					isStringLike: false
				};
			case "unwrap":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_unwrap", elementGoType)), [resultExpr]),
					isStringLike: isStringType(returnType)
				};
			case "error":
				return {
					expr: GoExpr.GoCall(GoExpr.GoIdent(nativeResultShimName("go__result_error", elementGoType)), [resultExpr]),
					isStringLike: true
				};
			case _:
				return null;
		}
	}

	function lowerExternReceiverCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, fieldRef)):
				var classType = classRef.get();
				var field = fieldRef.get();
				if (!classType.isExtern || !hasExternReceiverMeta(field)) {
					null;
				} else if (args.length == 0) {
					Context.fatalError("Extern @:go.receiver call requires a receiver argument", callee.pos);
					null;
				} else {
					var externPackage = externClassPackageName(classType);
					if (externPackage != null) {
						noteExternImportPath(classType, externPackage);
					}
					var loweredReceiver = lowerExpr(args[0]).expr;
					var loweredArgs = new Array<GoExpr>();
					for (index in 1...args.length) {
						var arg = args[index];
						var paramType = callParamType(callee.t, index);
						var widened = paramType == null ? null : lowerIntToFloatSlot(arg, paramType, paramType);
						var loweredArg = widened == null ? lowerCallArgExpr(arg) : materializeExprWithPrefix(widened, paramType).expr;
						if (paramType != null && widened == null) {
							loweredArg = upcastIfNeeded(loweredArg, arg.t, paramType, arg);
						}
						loweredArg = normalizeExternCallArg(callee, loweredArg, paramType, index, arg.t);
						loweredArgs.push(loweredArg);
					}

					var callExpr = GoExpr.GoCall(GoExpr.GoSelector(loweredReceiver, externFieldName(field)), loweredArgs);
					if (isExternValueErrorCall(callee, returnType)) {
						requireExternValueErrorResultShim(returnType);
						callExpr = GoExpr.GoCall(GoExpr.GoIdent("go__result_fromValueError"), [callExpr]);
						return {
							expr: callExpr,
							isStringLike: false
						};
					}
					var tupleReturnExpr = lowerExternTupleReturnExpr(callee, returnType, callExpr);
					if (tupleReturnExpr != null) {
						return {
							expr: tupleReturnExpr,
							isStringLike: false
						};
					}
					callExpr = normalizeExternValueCallResult(callee, returnType, callExpr);
					callExpr = normalizeExternErrorCallResult(callee, returnType, callExpr);
					if (shouldAssertGenericCallResult(callee, returnType)) {
						callExpr = lowerNullableAwareTypeAssertExpr(callExpr, returnType);
					}
					callExpr = normalizeExternStringCallResult(callee, returnType, callExpr);
					if (isGoImportExternCall(callee) && !isHxrtImportExternCall(callee)) {
						var callback = lowerImportedFunctionValue(callExpr, returnType);
						if (callback != null)
							callExpr = callback;
					}

					{
						expr: callExpr,
						isStringLike: isStringType(returnType)
					};
				}
			case TMeta(_, inner):
				lowerExternReceiverCall(inner, args, returnType);
			case TParenthesis(inner):
				lowerExternReceiverCall(inner, args, returnType);
			case TCast(inner, _):
				lowerExternReceiverCall(inner, args, returnType);
			case _:
				null;
		};
	}

	/**
		What: Lowers the compiler-owned `String` instance methods to `hxrt`
		helpers.
		Why: Haxe String methods count code points, not Go bytes, and the typed
		helpers keep that rule in one runtime place.
		How: `args` are the call arguments as `intrinsicCallArgs` retyped them;
		`sourceArgs` are the same arguments as Haxe typed them. The optional Int
		argument of `substr`, `substring`, `indexOf` and `lastIndexOf` is read
		from `sourceArgs` (see `classifyOptionalIntArg`), so that a null value
		reads as omitted. A required Int position, such as the `Null<Int>` of
		another `charCodeAt`, goes through `recoverErasedInt`. `toString` needs
		no helper: Haxe returns the receiver
		itself, so the call is the receiver with a null check.
	**/
	function lowerStringInstanceCall(callee:TypedExpr, args:Array<TypedExpr>, sourceArgs:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var resolvedField = field.get();
				if (classType.pack.length != 0 || classType.name != "String") {
					null;
				} else {
					var loweredTarget = lowerExpr(target).expr;
					if (isSharedArrayElementExpr(target)) {
						loweredTarget = coerceStoredArrayElementExpr(loweredTarget, target.t);
					}
					var useTypedHelpers = useStringFastpath();
					switch (resolvedField.name) {
						case "charAt":
							var indexExpr = args.length > 0 ? recoverErasedInt(args[0], lowerExpr(args[0]).expr) : GoExpr.GoIntLiteral(0);
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								"hxrt.StringCharAtStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								"hxrt.StringCharAt";
							};
							{
								expr: GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, indexExpr]),
								isStringLike: true
							};
						case "charCodeAt":
							var indexExpr = args.length > 0 ? recoverErasedInt(args[0], lowerExpr(args[0]).expr) : GoExpr.GoIntLiteral(0);
							var useIntReturn = isIntType(returnType) && !isNullableIntType(returnType);
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								useIntReturn ? "hxrt.StringCharCodeAtStringPtr" : "hxrt.StringCharCodeAtAnyStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								useIntReturn ? "hxrt.StringCharCodeAt" : "hxrt.StringCharCodeAtAny";
							};
							{
								expr: GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, indexExpr]),
								isStringLike: false
							};
						case "substring":
							var startExpr = args.length > 0 ? recoverErasedInt(args[0], lowerExpr(args[0]).expr) : GoExpr.GoIntLiteral(0);
							var lengthHelper = useTypedHelpers ? "hxrt.StringLengthStringPtr" : "hxrt.StringLength";
							var substringHelper = useTypedHelpers ? "hxrt.StringSubstringStringPtr" : "hxrt.StringSubstring";
							var optionalHelper = useTypedHelpers ? "hxrt.StringSubstringOptionalStringPtr" : "hxrt.StringSubstringOptional";
							if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
							}
							var callExpr = switch (classifyOptionalIntArg(args, sourceArgs, 1)) {
								case Plain(end):
									GoExpr.GoCall(GoExpr.GoIdent(substringHelper), [loweredTarget, startExpr, lowerExpr(end).expr]);
								// An omitted end is the receiver's length. Read a local receiver twice;
								// pass any other receiver once, so that a call runs only once.
								case Omitted if (loweredTarget.match(GoExpr.GoIdent(_))):
									GoExpr.GoCall(GoExpr.GoIdent(substringHelper), [
										loweredTarget,
										startExpr,
										GoExpr.GoCall(GoExpr.GoIdent(lengthHelper), [loweredTarget])
									]);
								case Omitted:
									GoExpr.GoCall(GoExpr.GoIdent(optionalHelper), [loweredTarget, startExpr, GoExpr.GoNil]);
								case Nullable(end):
									GoExpr.GoCall(GoExpr.GoIdent(optionalHelper), [loweredTarget, startExpr, lowerExpr(end).expr]);
							};
							{
								expr: callExpr,
								isStringLike: true
							};
						case "substr":
							var posExpr = args.length > 0 ? recoverErasedInt(args[0], lowerExpr(args[0]).expr) : GoExpr.GoIntLiteral(0);
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								"hxrt.StringSubstrStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								"hxrt.StringSubstr";
							};
							var callExpr = switch (classifyOptionalIntArg(args, sourceArgs, 1)) {
								case Omitted:
									GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, posExpr, GoExpr.GoIntLiteral(0), GoExpr.GoBoolLiteral(false)]);
								case Plain(len):
									GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, posExpr, lowerExpr(len).expr, GoExpr.GoBoolLiteral(true)]);
								case Nullable(len):
									GoExpr.GoCall(GoExpr.GoIdent(useTypedHelpers ? "hxrt.StringSubstrOptionalStringPtr" : "hxrt.StringSubstrOptional"),
										[loweredTarget, posExpr, lowerExpr(len).expr]);
							};
							{
								expr: callExpr,
								isStringLike: true
							};
						case "indexOf" | "lastIndexOf":
							var searchExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"),
								[GoExpr.GoStringLiteral("")]);
							var forward = resolvedField.name == "indexOf";
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								forward ? "hxrt.StringIndexOfStringPtr" : "hxrt.StringLastIndexOfStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								forward ? "hxrt.StringIndexOf" : "hxrt.StringLastIndexOf";
							};
							var optionalHelper = if (useTypedHelpers) {
								forward ? "hxrt.StringIndexOfOptionalStringPtr" : "hxrt.StringLastIndexOfOptionalStringPtr";
							} else {
								forward ? "hxrt.StringIndexOfOptional" : "hxrt.StringLastIndexOfOptional";
							};
							var callExpr = switch (classifyOptionalIntArg(args, sourceArgs, 1)) {
								case Omitted:
									GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, searchExpr, GoExpr.GoIntLiteral(0), GoExpr.GoBoolLiteral(false)]);
								case Plain(start):
									GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, searchExpr, lowerExpr(start).expr, GoExpr.GoBoolLiteral(true)]);
								case Nullable(start):
									GoExpr.GoCall(GoExpr.GoIdent(optionalHelper), [loweredTarget, searchExpr, lowerExpr(start).expr]);
							};
							{
								expr: callExpr,
								isStringLike: false
							};
						case "split":
							var delimiterExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"),
								[GoExpr.GoStringLiteral("")]);
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								"hxrt.StringSplitStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								"hxrt.StringSplit";
							};
							var nativeParts = GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget, delimiterExpr]);
							{
								expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArrayFromValues"), [lowerTypedSliceToAnyByGoType(nativeParts, "*string")]),
								isStringLike: false
							};
						case "toLowerCase":
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								"hxrt.StringToLowerCaseStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								"hxrt.StringToLowerCase";
							};
							{
								expr: GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget]),
								isStringLike: true
							};
						case "toUpperCase":
							var helper = if (useTypedHelpers) {
								compilationContext.optimizerStringInstanceTypedLowerings++;
								"hxrt.StringToUpperCaseStringPtr";
							} else {
								compilationContext.optimizerStringInstanceLegacyLowerings++;
								"hxrt.StringToUpperCase";
							};
							{
								expr: GoExpr.GoCall(GoExpr.GoIdent(helper), [loweredTarget]),
								isStringLike: true
							};
						// Haxe returns the receiver itself; a null receiver raises
						// `Null Access`, as in `--interp`.
						case "toString" if (args.length == 0):
							{
								expr: lowerNullAccessCheckedExpr(loweredTarget, "*string"),
								isStringLike: true
							};
						case _:
							null;
					}
				}
			case TMeta(_, inner):
				lowerStringInstanceCall(inner, args, sourceArgs, returnType);
			case TParenthesis(inner):
				lowerStringInstanceCall(inner, args, sourceArgs, returnType);
			case TCast(inner, _):
				lowerStringInstanceCall(inner, args, sourceArgs, returnType);
			case _:
				null;
		};
	}

	/**
		What: Classifies the optional Int argument at `index` of a String or
		Array method call (see `OptionalIntArg`).
		Why: Haxe (`--interp`, neko and python) reads a null optional argument
		as omitted: `s.substr(1, n)` and `a.indexOf(x, n)` with a null `n` are
		`s.substr(1)` and `a.indexOf(x)`. `intrinsicCallArgs` reads a `?x:Int`
		or `x:Null<Int>` parameter at the plain Int type for these lowerings, so
		a null parameter failed the Go assertion `x.(int)` with an uncaught
		panic. In the String lowerings, other `Null<Int>` values (locals,
		fields, Array elements, call results) and `Dynamic` values stayed Go
		`any`, and Go rejected them in the `int` slot.
		How: A missing argument or a `null` constant is `Omitted` at compile
		time. The argument as Haxe typed it (`sourceArgs`) is `Nullable` when
		it is a `Null<Int>` read from `any` storage (not a narrowed or proven
		non-null local) or a `Dynamic` value. Any other argument is `Plain` and
		comes from `args` as before, so Int values and constants keep their
		typed code with no extra check. The caller lowers the argument.
	**/
	function classifyOptionalIntArg(args:Array<TypedExpr>, sourceArgs:Array<TypedExpr>, index:Int):OptionalIntArg {
		if (index >= args.length) {
			return Omitted;
		}
		var source = sourceArgs[index];
		if (isNullLiteralExpr(source)) {
			return Omitted;
		}
		if ((isNullableIntType(source.t) && isErasedNullablePrimitiveExpr(source)) || isAnyLikeType(source.t)) {
			return Nullable(source);
		}
		return Plain(args[index]);
	}

	/**
		What: The arguments that compiler-owned call lowerings (String methods,
		`go.*` helpers, typed externs and similar) receive. A nil-capable
		primitive parameter (`?x:Int`, `x:Null<Float>`) passed where the callee
		parameter is a Go `int`, `float64` or `bool` is read at its plain
		primitive type.
		Why: Such a parameter is stored as Go `any`, and its `Null<Int>`-typed
		read keeps that storage so that it can be null. Haxe adds no cast when the
		value is passed to an `Int` parameter, and these lowerings put the
		argument straight into typed Go code such as
		`hxrt.StringCharAtStringPtr(s, index)`. Before reads kept the storage,
		every parameter read asserted its primitive, so this keeps their output
		at these boundaries. Generated calls instead recover the value in
		`lowerCallArgForParamType`. `Null<T>` locals keep their existing read:
		some lowerings (typed `go.Chan` sends) assert such a local themselves.
		How: Retype only a direct parameter read (through parentheses and
		metadata) whose callee parameter maps to a Go primitive, so the read
		asserts the stored value. Other arguments, `Dynamic` parameters and type
		parameters are returned unchanged, and the input array is reused when
		nothing changes.
	**/
	function intrinsicCallArgs(callee:TypedExpr, args:Array<TypedExpr>):Array<TypedExpr> {
		var out:Null<Array<TypedExpr>> = null;
		for (index in 0...args.length) {
			var paramType = callParamType(callee.t, index);
			var retyped = paramType == null ? null : nullablePrimitiveLocalAtPrimitiveType(args[index], typeToGoType(paramType));
			if (retyped != null) {
				if (out == null) {
					out = args.copy();
				}
				out[index] = retyped;
			}
		}
		return out == null ? args : out;
	}

	/** Retypes a nil-capable primitive parameter read as its plain primitive when `slotGoType` is a Go primitive; null otherwise. */
	function nullablePrimitiveLocalAtPrimitiveType(arg:TypedExpr, slotGoType:String):Null<TypedExpr> {
		if (slotGoType != "int" && slotGoType != "float64" && slotGoType != "bool") {
			return null;
		}
		return switch (arg.expr) {
			case TLocal(variable) if (isNullablePrimitiveType(arg.t) && registeredOptionalPrimitiveParamGoType(variable) != null):
				var plainType = switch (nullablePrimitiveValueGoType(arg.t)) {
					case "int": intType();
					case "float64": Context.getType("Float");
					case "bool": Context.getType("Bool");
					case _: null;
				};
				plainType == null ? null : {expr: arg.expr, pos: arg.pos, t: plainType};
			case TParenthesis(inner) | TMeta(_, inner):
				nullablePrimitiveLocalAtPrimitiveType(inner, slotGoType);
			case _:
				null;
		};
	}

	function lowerCallArgExpr(expr:TypedExpr):GoExpr {
		if (!isVoidType(expr.t)) {
			return lowerExpr(expr).expr;
		}

		var lowered = lowerExprWithPrefix(expr);
		var body = lowered.prefix.copy();
		if (!isNilExpr(lowered.expr)) {
			body.push(GoStmt.GoExprStmt(lowered.expr));
		}
		body.push(GoStmt.GoReturn(GoExpr.GoNil));
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["any"], body), []);
	}

	/**
		What: Lowers a possibly-null Int, Float or Bool argument for an optional
		parameter that has a default value. Returns null to keep the ordinary
		argument lowering.

		Why: Haxe applies a parameter's default whenever the argument is null, not
		only when it is omitted: `f(maybeNull)` for `function f(x:Float = 1.5)`
		gives 1.5. Generated named functions, methods and constructors keep a plain
		Go parameter (`x float64`) for such a parameter, so a null argument became
		0 or false (an Int raised the null error), and a `null` passed to a
		`?x:Float = 1.5` or `x:Null<Int> = 9` parameter did not compile.

		How: Only a `null` literal or a nullable primitive value that is not proven
		non-null takes this path. When `receivesNil` says the Go parameter is an
		`any` carrier, pass the raw value: the called implementation applies its own
		default (`lowerParameterDefaultPrelude`), so an override keeps its default.
		Otherwise read the value, and select `defaultValue` (lowered by
		`lowerDefault`) when it is nil. Defaults are constants in Haxe, so selecting
		one at the call cannot reorder effects.
	**/
	function lowerNullablePrimitiveArgForDefault(arg:TypedExpr, typedArg:Null<{name:String, opt:Bool, t:Type}>, receivesNil:Bool,
			defaultValue:Null<TypedExpr>, lowerDefault:TypedExpr->GoExpr):Null<GoExpr> {
		if (typedArg == null || !typedArg.opt) {
			return null;
		}
		var goType = nullablePrimitiveValueGoType(typedArg.t);
		if (goType == null || scalarGoType(typedArg.t) != goType) {
			return null;
		}
		var nullLiteral = isNullLiteralExpr(arg);
		var argGoType = nullablePrimitiveValueGoType(arg.t);
		// A `Null<Int>` argument may fill a Float parameter; it is widened after the nil test.
		var widensInt = argGoType == "int" && goType == "float64";
		if (!nullLiteral
			&& (!isNullablePrimitiveType(arg.t) || nonNullPrimitiveExprGoType(arg) != null || (argGoType != goType && !widensInt))) {
			return null;
		}
		if (receivesNil) {
			if (nullLiteral) {
				return GoExpr.GoNil;
			}
			var raw = lowerCallArgForParamType(arg, arg.t);
			return widensInt ? widenIntToFloat(raw, true, true, false) : raw;
		}
		if (defaultValue == null || isGoNilDefaultValue(defaultValue)) {
			return null;
		}
		var fallback = lowerDefault(defaultValue);
		if (nullLiteral) {
			return fallback;
		}
		var valueName = freshTempName("hx_value");
		var value = GoExpr.GoIdent(valueName);
		var read = argGoType == "int" ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [value]) : GoExpr.GoTypeAssert(value, goType);
		if (widensInt) {
			read = GoExpr.GoCall(GoExpr.GoIdent("float64"), [read]);
		}
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], [goType], [
			GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, value, GoExpr.GoNil), [GoStmt.GoReturn(fallback)], null),
			GoStmt.GoReturn(read)
		]), [lowerCallArgForParamType(arg, arg.t)]);
	}

	/**
		What: Applies `lowerNullablePrimitiveArgForDefault` to one ordinary call
		argument.
		Why: The receiving Go parameter decides who applies the default. Function
		values and interface method families take optional primitives in `any`, so
		their implementation sees the nil; other declarations take a plain scalar.
		How: Take the default from the stable declaration that already pads
		omitted arguments (`functionInfo`), and leave imported Go externs alone.
	**/
	function lowerNullableCallArgForDefault(callee:TypedExpr, functionInfo:Null<FunctionInfo>, index:Int, arg:TypedExpr):Null<GoExpr> {
		if (isGoImportExternCall(callee)) {
			return null;
		}
		var typedArgs = typedFunctionArgs(callee.t);
		if (index >= typedArgs.length) {
			return null;
		}
		var typedArg = typedArgs[index];
		var defaultValue = functionInfo != null
			&& shouldApplySourceDefaultArgPadding(callee)
			&& index < functionInfo.defaults.length ? functionInfo.defaults[index] : null;
		return lowerNullablePrimitiveArgForDefault(arg, typedArg, callArgReceivesNilCarrier(callee, typedArg), defaultValue, value -> lowerExpr(value).expr);
	}

	/** True when the Go parameter receiving `typedArg` in a call to `callee` is the nil-capable `any` carrier. */
	function callArgReceivesNilCarrier(callee:TypedExpr, typedArg:{name:String, opt:Bool, t:Type}):Bool {
		if (isFunctionValueCall(callee)) {
			return functionParameterStorageGoType(typedArg) == "any";
		}
		return switch (callee.expr) {
			case TField(_, FInstance(classRef, _, field)):
				methodReceivesNilCarrier(classRef.get(), field.get().name);
			case TMeta(_, inner) | TParenthesis(inner):
				callArgReceivesNilCarrier(inner, typedArg);
			case _:
				false;
		};
	}

	/** True when a generated interface method, or a class method of an interface family, takes optional primitives in `any`. */
	function methodReceivesNilCarrier(owner:ClassType, methodName:String):Bool {
		return !owner.isExtern && (owner.isInterface || methodUsesCarrierOptionalAbi(owner, methodName));
	}

	/**
		What: Lowers one call argument and adapts it to the Haxe type of the
		parameter that receives it.
		Why: Ordinary arguments and the values packed into an imported extern's
		`Rest<T>` must cross the same boundary: nullable storage, upcasts, and
		recovery from `any` all depend on the receiving type, not on the argument.
		How: Convert an Int argument for a Float parameter first (`declaredStorage`
		is the parameter's declared type; see `lowerIntToFloatSlot`). Otherwise keep
		nullable primitive storage when the parameter is nullable, lower the value
		against callable expectations, then upcast and coerce it to the parameter
		type. A null parameter type leaves the plain lowering unchanged.
	**/
	function lowerCallArgForParamType(arg:TypedExpr, paramType:Null<Type>, ?declaredStorage:Type):GoExpr {
		if (paramType != null) {
			var widened = lowerIntToFloatSlot(arg, paramType, declaredStorage);
			if (widened != null) {
				return materializeExprWithPrefix(widened, paramType).expr;
			}
		}
		var nullablePrimitiveArg = paramType != null && isNullablePrimitiveType(paramType) ? lowerNullablePrimitiveStorageExpr(arg) : null;
		var loweredArg = nullablePrimitiveArg == null ? (paramType == null ? lowerCallArgExpr(arg) : lowerCallArgExprForExpectedType(arg,
			paramType)) : nullablePrimitiveArg;
		if (paramType != null) {
			loweredArg = upcastIfNeeded(loweredArg, arg.t, paramType, arg);
			// A `Dynamic` argument is converted for its parameter, also for a
			// `Null<Float>` or `Null<Bool>` parameter (see `lowerDynamicSlotExpr`).
			var dynamicArg = isDynamicValueType(arg.t) ? lowerDynamicSlotExpr(loweredArg, paramType) : null;
			if (dynamicArg != null) {
				loweredArg = dynamicArg;
			} else if (!isNullablePrimitiveType(paramType)) {
				var argKnownNonNullPrimitive = nonNullPrimitiveExprGoType(arg) != null;
				if (!argKnownNonNullPrimitive && isSharedArrayElementExpr(arg)) {
					loweredArg = coerceStoredArrayElementExpr(loweredArg, paramType);
				} else {
					loweredArg = coerceAnyExprToType(loweredArg, arg.t, paramType, !argKnownNonNullPrimitive && (exprBackedByAny(arg)
						|| shouldForceAnyCoerce(arg.t, paramType)));
				}
			}
		}
		return loweredArg;
	}

	/**
		What: Lowers one call argument against the callable type expected by its
		parameter.

		Why: An immutable local or direct literal can intentionally keep an idiomatic
		typed Go signature, but passing it to an optional Haxe function parameter needs
		the same nil-capable carrier adapter used by fields, locals, and returns.

		How: Route only optional callable parameters through stored-value adaptation,
		materializing any capture prefix inside an expression. All other call arguments
		retain the established lowering path.
	**/
	function lowerCallArgExprForExpectedType(expr:TypedExpr, paramType:Type):GoExpr {
		if (!functionTypeHasOptionalArgs(paramType)) {
			return lowerCallArgExpr(expr);
		}
		return materializeExprWithPrefix(lowerStoredExprWithExpectedType(expr, paramType), paramType).expr;
	}

	/** Preserve a nullable local or parameter's raw storage at a nullable destination. */
	function lowerNullablePrimitiveStorageExpr(expr:TypedExpr):Null<GoExpr> {
		return switch (expr.expr) {
			case TLocal(variable):
				// Proven non-null reads must use ordinary lowering so a newly inferred
				// scalar local receives an actual scalar, not the old boxed storage.
				nonNullPrimitiveExprGoType(expr) != null ? null : (registeredOptionalPrimitiveParamGoType(variable) != null
					|| valueStorageGoType(variable.t) == "any") ? GoExpr.GoIdent(localVarName(variable)) : null;
			case TMeta(_, inner):
				lowerNullablePrimitiveStorageExpr(inner);
			case TParenthesis(inner):
				lowerNullablePrimitiveStorageExpr(inner);
			case TCast(inner, _): // `cast d` of a `Dynamic` value converts it for a `Null<Float>` or
				// `Null<Bool>` slot (see `lowerDynamicSlotExpr`); the raw storage could
				// hold an Int where `Null<Float>` storage promises a float64.
				isDynamicValueType(inner.t) && !isDynamicValueType(expr.t) && dynamicSlotHelper(expr.t) != null ? null : lowerNullablePrimitiveStorageExpr(inner);
			case _:
				null;
		};
	}

	function haxeDsListElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (classType.pack.join(".") == "haxe.ds" && classType.name == "List" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case TAbstract(abstractRef, params):
				var abstractType = abstractRef.get();
				if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					haxeDsListElementType(params[0]);
				} else {
					null;
				}
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : haxeDsListElementType(resolved);
			case _:
				null;
		};
	}

	function arrayElementType(type:Type):Null<Type> {
		if (isNativeStringSliceType(type)) {
			return Context.getType("String");
		}
		var nativeSliceElement = nativeSliceElementType(type);
		if (nativeSliceElement != null) {
			return nativeSliceElement;
		}
		var restElement = restElementType(type);
		if (restElement != null) {
			return restElement;
		}
		var vectorElement = vectorElementType(type);
		if (vectorElement != null) {
			return vectorElement;
		}
		var readOnlyElement = readOnlyArrayElementType(type);
		if (readOnlyElement != null) {
			return readOnlyElement;
		}
		return switch (Context.follow(type)) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (classType.pack.length == 0 && classType.name == "Array" && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case _:
				null;
		};
	}

	function lowerLambdaFunctionValueCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (args.length < 2) {
			return null;
		}
		var alias = lambdaIterableLowering.functionAliasName(callee);
		if (alias == null || !isFunctionValueCall(callee)) {
			return null;
		}
		var callbackType = callParamType(callee.t, 1);
		if (callbackType == null)
			return null;

		// Function-value Lambda.map alias call path.
		if (alias == "map") {
			if (args.length != 2) {
				Context.fatalError("Lambda.map expects exactly 2 arguments", callee.pos);
			}
			var calleeExpr = lowerDirectCallee(callee);
			var dynamicSourceExpr = lambdaIterableLowering.dynamicIterableSource(args[0]);
			var mapperExpr = materializeExprWithPrefix(lowerStoredExprWithExpectedType(args[1], callbackType), callbackType).expr;
			var mappedAnyExpr = lowerFunctionValueCall(calleeExpr, [dynamicSourceExpr, mapperExpr], callee.t);
			return {
				expr: mappedAnyExpr,
				isStringLike: false
			};
		}

		// Function-value Lambda.fold alias call path.
		if (alias == "fold") {
			if (args.length != 3) {
				Context.fatalError("Lambda.fold expects exactly 3 arguments", callee.pos);
			}
			var calleeExpr = lowerDirectCallee(callee);
			var dynamicSourceExpr = lambdaIterableLowering.dynamicIterableSource(args[0]);
			var folderExpr = materializeExprWithPrefix(lowerStoredExprWithExpectedType(args[1], callbackType), callbackType).expr;
			var initExpr = lowerExpr(args[2]).expr;
			var foldedAnyExpr = lowerFunctionValueCall(calleeExpr, [dynamicSourceExpr, folderExpr, initExpr], callee.t);
			return {
				expr: foldedAnyExpr,
				isStringLike: false
			};
		}

		return null;
	}

	/**
		What
		- Adapts direct calls to the staged `Lambda` source entrypoints.

		Why
		- Go slices, the staged list carrier, and concrete iterator classes do not
		  implement the erased `map[string]any` shape generated for Haxe's structural
		  `Iterable<T>` parameter. Typed callbacks and generic results have the same
		  Go invariance mismatch. Calling the source functions without a bridge would
		  therefore reject valid portable Haxe programs.

		How
		- Wrap the input in the manual iterator protocol and adapt only callback
		  parameters. Array-producing staged functions already return the shared
		  Haxe Array carrier, so this bridge preserves that result without an extra
		  conversion. The staged Haxe function still owns every loop, comparison,
		  early exit, allocation, and algorithmic decision.
	**/
	function lowerLambdaSourceCallAdapter(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		if (isStaticCall(callee, "Lambda", [], "array") || lambdaIterableLowering.isGeneratedCall(callee, "array")) {
			if (args.length != 1) {
				Context.fatalError("Lambda.array expects exactly 1 argument", callee.pos);
			}
			var arrayExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0])]);
			return {
				expr: arrayExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "list") || lambdaIterableLowering.isGeneratedCall(callee, "list")) {
			if (args.length != 1) {
				Context.fatalError("Lambda.list expects exactly 1 argument", callee.pos);
			}
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0])]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "mapi") || lambdaIterableLowering.isGeneratedCall(callee, "mapi")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.mapi expects exactly 2 arguments", callee.pos);
			}
			var mapperExpr = lambdaIterableLowering.indexedMapperAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var mappedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), mapperExpr]);
			return {
				expr: mappedExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "flatten") || lambdaIterableLowering.isGeneratedCall(callee, "flatten")) {
			if (args.length != 1) {
				Context.fatalError("Lambda.flatten expects exactly 1 argument", callee.pos);
			}
			requireSourceOwnedStdlibModule("Lambda");
			var flattenedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicNestedIterableSource(args[0])]);
			return {
				expr: flattenedExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "flatMap") || lambdaIterableLowering.isGeneratedCall(callee, "flatMap")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.flatMap expects exactly 2 arguments", callee.pos);
			}
			requireSourceOwnedStdlibModule("Lambda");
			var mapperExpr = lambdaIterableLowering.iterableMapperAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var mappedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), mapperExpr]);
			return {
				expr: mappedExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "count") || lambdaIterableLowering.isGeneratedCall(callee, "count")) {
			if (args.length < 1 || args.length > 2) {
				Context.fatalError("Lambda.count expects 1 or 2 arguments", callee.pos);
			}
			var predicateExpr = GoExpr.GoNil;
			if (args.length == 2 && !isNullLiteralExpr(args[1])) {
				predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			}
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "empty") || lambdaIterableLowering.isGeneratedCall(callee, "empty")) {
			if (args.length != 1) {
				Context.fatalError("Lambda.empty expects exactly 1 argument", callee.pos);
			}
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0])]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "exists") || lambdaIterableLowering.isGeneratedCall(callee, "exists")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.exists expects exactly 2 arguments", callee.pos);
			}
			var predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "foreach") || lambdaIterableLowering.isGeneratedCall(callee, "foreach")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.foreach expects exactly 2 arguments", callee.pos);
			}
			var predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "has") || lambdaIterableLowering.isGeneratedCall(callee, "has")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.has expects exactly 2 arguments", callee.pos);
			}
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), lowerExpr(args[1]).expr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "iter") || lambdaIterableLowering.isGeneratedCall(callee, "iter")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.iter expects exactly 2 arguments", callee.pos);
			}
			var consumerExpr = lambdaIterableLowering.consumerAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), consumerExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "filter") || lambdaIterableLowering.isGeneratedCall(callee, "filter")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.filter expects exactly 2 arguments", callee.pos);
			}
			var predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var filteredExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]);
			return {
				expr: filteredExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "map") || lambdaIterableLowering.isGeneratedCall(callee, "map")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.map expects exactly 2 arguments", callee.pos);
			}
			var mapperExpr = lambdaIterableLowering.mapperAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var mappedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), mapperExpr]);
			return {
				expr: mappedExpr,
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "fold") || lambdaIterableLowering.isGeneratedCall(callee, "fold")) {
			if (args.length != 3) {
				Context.fatalError("Lambda.fold expects exactly 3 arguments", callee.pos);
			}
			var folderExpr = lambdaIterableLowering.folderAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var foldedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [
				lambdaIterableLowering.dynamicIterableSource(args[0]),
				folderExpr,
				lowerExpr(args[2]).expr
			]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(foldedExpr, returnType),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "foldi") || lambdaIterableLowering.isGeneratedCall(callee, "foldi")) {
			if (args.length != 3) {
				Context.fatalError("Lambda.foldi expects exactly 3 arguments", callee.pos);
			}
			var folderExpr = lambdaIterableLowering.indexedFolderAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var foldedExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [
				lambdaIterableLowering.dynamicIterableSource(args[0]),
				folderExpr,
				lowerExpr(args[2]).expr
			]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(foldedExpr, returnType),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "indexOf") || lambdaIterableLowering.isGeneratedCall(callee, "indexOf")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.indexOf expects exactly 2 arguments", callee.pos);
			}
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), lowerExpr(args[1]).expr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "find") || lambdaIterableLowering.isGeneratedCall(callee, "find")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.find expects exactly 2 arguments", callee.pos);
			}
			var predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			var foundExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]);
			return {
				expr: lowerNullableAwareTypeAssertExpr(foundExpr, returnType),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "findIndex") || lambdaIterableLowering.isGeneratedCall(callee, "findIndex")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.findIndex expects exactly 2 arguments", callee.pos);
			}
			var predicateExpr = lambdaIterableLowering.predicateAnyAdapter(lowerExpr(args[1]).expr, args[1].t);
			return {
				expr: GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [lambdaIterableLowering.dynamicIterableSource(args[0]), predicateExpr]),
				isStringLike: false
			};
		}

		if (isStaticCall(callee, "Lambda", [], "concat") || lambdaIterableLowering.isGeneratedCall(callee, "concat")) {
			if (args.length != 2) {
				Context.fatalError("Lambda.concat expects exactly 2 arguments", callee.pos);
			}
			var concatExpr = GoExpr.GoCall(lowerSpecializedCallableTarget(callee), [
				lambdaIterableLowering.dynamicIterableSource(args[0]),
				lambdaIterableLowering.dynamicIterableSource(args[1])
			]);
			return {
				expr: concatExpr,
				isStringLike: false
			};
		}

		return null;
	}

	function lowerStdIsOfTypeCall(args:Array<TypedExpr>):LoweredExpr {
		if (args.length != 2) {
			Context.fatalError("Std.isOfType expects exactly 2 arguments", Context.currentPos());
		}

		var targetType = stdIsOfTypeTargetType(args[1]);
		if (targetType == null) {
			return {
				expr: lowerDynamicStdIsOfTypeExpr(lowerExpr(args[0]).expr, lowerExpr(args[1]).expr),
				isStringLike: false
			};
		}

		var loweredValue = lowerExprWithPrefix(args[0]);
		var loweredCheck = lowerStdIsOfTypeExpr(loweredValue.expr, args[0], targetType);
		if (loweredValue.prefix.length == 0) {
			return {
				expr: loweredCheck,
				isStringLike: false
			};
		}

		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["bool"], loweredValue.prefix.concat([GoStmt.GoReturn(loweredCheck)])), []),
			isStringLike: false
		};
	}

	/** The generated `func(value any, token any) bool` that tests a value against a runtime class or enum token. */
	static final runtimeTypeTokenTestSymbol = "hx_is_of_type_token";

	/**
		What: Lower the source-owned `Std` aliases and downcast helper when their
		type token arrives through a typed function parameter instead of a literal.

		Why: Direct `Std.isOfType(value, Type)` calls retain the smaller compile-time
		specialization, but ordinary Haxe implementations of `Std.is`, `downcast`, and
		`instance` necessarily forward a runtime `Class<T>` value. Rejecting that value
		forces public library behavior back into separate compiler rewrites.

		The test must know every class and enum of the finished program. A test built
		here, while one class is lowered, knows only the types queued so far. Classes
		are lowered in name order, and a standard-library type joins the program only
		when something lowered before needs it: `haxe.exceptions.PosException`, for
		example, joins when its subclass `NotImplementedException` is lowered or when
		a stored-value recovery first tests that subclass. A queued enum joins only
		after every class is lowered. A token test built early therefore returned
		false for values of those types, and the result depended on lowering order.

		How: Return a call to one shared helper and mark it as required.
		`lowerRuntimeTypeTokenTestDecls` declares the helper in the closure loop of
		`compileResolvedTypes`, from the finished class and enum lists. Core tokens use
		exact Go representation switches; project classes and enums use the same final
		reachable type-name plans as the literal intrinsic. Unknown or null tokens fail
		closed.
	**/
	function lowerDynamicStdIsOfTypeExpr(valueExpr:GoExpr, targetExpr:GoExpr):GoExpr {
		requiresTypeValueSupport = true;
		requiresRuntimeTypeTokenTest = true;
		recoveryAvailability.noteHelper(runtimeTypeTokenTestSymbol, GoType.functionType([GoType.parse("any"), GoType.parse("any")], [GoType.parse("bool")]));
		recoveryAvailability.requireHelper(runtimeTypeTokenTestSymbol);
		return GoExpr.GoCall(GoExpr.GoIdent(runtimeTypeTokenTestSymbol), [valueExpr, targetExpr]);
	}

	/**
		What: Declare the runtime-token type test that `lowerDynamicStdIsOfTypeExpr`
		calls, or nothing when no lowered code calls it.

		Why: The test's cases must name the finished set of generated classes and
		enums, so that the set and the result do not depend on the order in which
		classes were lowered or recoveries were built.

		How: Each pass of the closure loop builds the helper again from the current
		`projectClasses` and `projectEnums`. Every class and enum in those lists has
		been lowered when a pass starts. A pass that queues another class or enum, or
		demands another nominal test, changes `recoveryRequirementCount`, so the loop
		runs again and the last pass builds the helper from the final lists. Cases
		are sorted by Haxe name, so the order in which types were queued does not
		change the output.
	**/
	function lowerRuntimeTypeTokenTestDecls():Array<GoDecl> {
		if (!requiresRuntimeTypeTokenTest)
			return [];
		var classCases = dynamicStdClassTypeCases();
		var enumCases = dynamicStdEnumTypeCases();
		var classMarker = GoType.pointer(GoType.named("hxrt__TypeClassValue"));
		var enumMarker = GoType.pointer(GoType.named("hxrt__TypeEnumValue"));
		var markerName = GoExpr.GoSelector(GoExpr.GoIdent("hx_type_marker"), "name");

		function markerBody(cases:Array<GoSwitchCase>):Array<GoStmt> {
			return [
				GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, GoExpr.GoIdent("hx_type_marker"), GoExpr.GoNil),
					[GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))], null),
				GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, markerName, GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))], null),
				GoStmt.GoSwitch(GoExpr.GoUnary(GoUnaryOperator.Dereference, markerName), cases, [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))])
			];
		}

		return [
			GoDecl.GoFuncDecl(runtimeTypeTokenTestSymbol, null, [
				{name: "hx_value", typeName: GoType.builtin(GoBuiltinType.AnyType)},
				{name: "hx_type", typeName: GoType.builtin(GoBuiltinType.AnyType)}
			], [GoType.builtin(GoBuiltinType.Bool)], [
				GoStmt.GoTypeSwitch(GoExpr.GoIdent("hx_type"), "hx_type_marker", [
					{typeName: classMarker, body: markerBody(classCases)},
					{typeName: enumMarker, body: markerBody(enumCases)}
				], [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))])
			])
		];
	}

	/**
		What: Build the closed runtime-token cases for Haxe class values.
		Why: Source-owned `Std` aliases pass `Class<T>` as a value, so their target is
		not always available as a compile-time type literal.
		How: Reuse the compiler's final generated carriers and exact core
		representations, sorted by canonical Haxe name for deterministic output.
		Only `lowerRuntimeTypeTokenTestDecls` calls this, after every class is lowered.
	**/
	function dynamicStdClassTypeCases():Array<GoSwitchCase> {
		var specs = new Map<String, Array<String>>();
		var generatedClassSpecs = new Map<String, ClassType>();
		specs.set("Array", stdIsOfTypeArrayTypeNames());
		specs.set("Bool", ["bool"]);
		specs.set("Class", ["*hxrt__TypeClassValue"]);
		specs.set("Enum", ["*hxrt__TypeEnumValue"]);
		specs.set("Float", [
			"int",
			"int8",
			"int16",
			"int32",
			"int64",
			"uint",
			"uint8",
			"uint16",
			"uint32",
			"uint64",
			"uintptr",
			"float32",
			"float64"
		]);
		specs.set("String", ["*string", "string"]);

		for (classType in projectClasses) {
			if (classType.isExtern
				|| buildConstrainedClassNames.exists(fullClassName(classType))
				|| specs.exists(fullClassName(classType))) {
				continue;
			}
			if (hasGeneratedVirtualCarrier(classType)) {
				generatedClassSpecs.set(fullClassName(classType), classType);
				continue;
			}
			var typeNames = stdIsOfTypeClassTypeNames(classType);

			typeNames.sort(function(a, b) return Reflect.compare(a, b));
			if (typeNames.length > 0) {
				specs.set(fullClassName(classType), typeNames);
			}
		}

		var names = [for (name in specs.keys()) name];
		for (name in generatedClassSpecs.keys()) {
			names.push(name);
		}
		names.push("Dynamic");
		names.push("Int");
		names.sort(function(a, b) return Reflect.compare(a, b));
		var cases = new Array<GoSwitchCase>();
		for (name in names) {
			var body = if (name == "Dynamic") {
				[
					GoStmt.GoReturn(GoExpr.GoBinary(GoBinaryOperator.NotEqual, GoExpr.GoIdent("hx_value"), GoExpr.GoNil))
				];
			} else if (name == "Int") {
				// A Float with an Int value is an Int too; see `stdIsOfTypeIntExpr`.
				[GoStmt.GoReturn(stdIsOfTypeIntExpr(GoExpr.GoIdent("hx_value"), TDynamic(null)))];
			} else if (generatedClassSpecs.exists(name)) {
				[
					GoStmt.GoReturn(nominalTypeTest.matches(GoExpr.GoIdent("hx_value"), generatedClassSpecs.get(name)))
				];
			} else {
				[
					GoStmt.GoReturn(stdIsOfTypeTypeSwitch(GoExpr.GoIdent("hx_value"), specs.get(name)))
				];
			};
			cases.push({values: [GoExpr.GoStringLiteral(name)], body: body});
		}
		return cases;
	}

	/**
		What: Build the closed runtime-token cases for reachable generated enums.
		Why: A forwarded `Enum<T>` value must retain the same nominal test as a direct
		`Std.isOfType(value, MyEnum)` call.
		How: Match each canonical enum token name to its already-planned generated
		pointer type, in deterministic name order.
	**/
	function dynamicStdEnumTypeCases():Array<GoSwitchCase> {
		var enums = [
			for (enumType in projectEnums)
				if (!buildConstrainedEnumNames.exists(fullEnumName(enumType))) enumType
		];
		enums.sort(function(a, b) return Reflect.compare(fullEnumName(a), fullEnumName(b)));
		return [
			for (enumType in enums)
				{
					values: [GoExpr.GoStringLiteral(fullEnumName(enumType))],
					body: [
						GoStmt.GoReturn(stdIsOfTypeTypeSwitch(GoExpr.GoIdent("hx_value"), ["*" + enumTypeName(enumType)]))
					]
				}
		];
	}

	function stdIsOfTypeTargetType(expr:TypedExpr):Null<Type> {
		return switch (expr.expr) {
			case TTypeExpr(moduleType):
				moduleTypeTestType(moduleType);
			case TMeta(_, inner):
				stdIsOfTypeTargetType(inner);
			case TParenthesis(inner):
				stdIsOfTypeTargetType(inner);
			case TCast(inner, _):
				stdIsOfTypeTargetType(inner);
			case _:
				null;
		};
	}

	/**
		What: The type that a run-time type test of `moduleType` compares a value
		against, as in `Std.isOfType(value, T)` and a checked `cast(value, T)`.

		Why: A type test names a declaration, not an applied type, so the
		declaration's type parameters stay empty. The test lowering reads only
		the declaration: a class, an enum, a run-time-value abstract such as Int,
		or the type a typedef names.

		How: Build the bare type of the declaration; follow a typedef to the type
		it names.
	**/
	function moduleTypeTestType(moduleType:ModuleType):Type {
		return switch (moduleType) {
			case TClassDecl(classRef):
				TInst(classRef, []);
			case TEnumDecl(enumRef):
				TEnum(enumRef, []);
			case TTypeDecl(typeRef):
				Context.follow(TType(typeRef, []));
			case TAbstract(abstractRef):
				TAbstract(abstractRef, []);
		};
	}

	function lowerStdIsOfTypeExpr(valueExpr:GoExpr, valueTypedExpr:TypedExpr, targetType:Type):GoExpr {
		if (isDynamicCatchType(targetType)) {
			if (isNullLiteralExpr(valueTypedExpr)) {
				return GoExpr.GoBoolLiteral(false);
			}
			if (isDefinitelyNonNullableType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(true);
			}
			return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
		}

		if (isStdClassMetaType(targetType)) {
			if (isStdClassMetaType(valueTypedExpr.t)) {
				return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
			}
			if (!isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeTypeSwitch(valueExpr, ["*hxrt__TypeClassValue"]);
		}

		if (isStdEnumMetaType(targetType)) {
			if (isStdEnumMetaType(valueTypedExpr.t)) {
				return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
			}
			if (!isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeTypeSwitch(valueExpr, ["*hxrt__TypeEnumValue"]);
		}

		if (isBoolType(targetType)) {
			if (isBoolType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(true);
			}
			if (!isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeTypeSwitch(valueExpr, ["bool"]);
		}

		if (isIntType(targetType)) {
			if (isIntType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(true);
			}
			if (isBoolType(valueTypedExpr.t) || isStringType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			if (!isFloatType(valueTypedExpr.t) && !isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeIntExpr(valueExpr, valueTypedExpr.t);
		}

		if (isFloatType(targetType)) {
			if (isIntType(valueTypedExpr.t) || isFloatType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(true);
			}
			if (isBoolType(valueTypedExpr.t) || isStringType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			if (!isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeTypeSwitch(valueExpr, [
				"int",
				"int8",
				"int16",
				"int32",
				"int64",
				"uint",
				"uint8",
				"uint16",
				"uint32",
				"uint64",
				"uintptr",
				"float32",
				"float64"
			]);
		}

		if (isStringType(targetType)) {
			if (isStringType(valueTypedExpr.t)) {
				return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
			}
			if (!isAnyLikeType(valueTypedExpr.t)) {
				return GoExpr.GoBoolLiteral(false);
			}
			return stdIsOfTypeTypeSwitch(valueExpr, ["*string", "string"]);
		}

		if (isArrayType(targetType)) {
			if (isArrayType(valueTypedExpr.t)) {
				return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
			}
			if (isAnyLikeType(valueTypedExpr.t)) {
				return stdIsOfTypeTypeSwitch(valueExpr, stdIsOfTypeArrayTypeNames());
			}
			return GoExpr.GoBoolLiteral(false);
		}

		var targetClass = classFromType(targetType);
		if (targetClass != null) {
			return stdIsOfTypeClassExpr(valueExpr, valueTypedExpr.t, targetClass);
		}

		var targetEnum = switch (Context.follow(targetType)) {
			case TEnum(enumRef, _):
				enumRef.get();
			case _:
				null;
		};
		if (targetEnum != null) {
			return stdIsOfTypeEnumExpr(valueExpr, valueTypedExpr.t, targetEnum);
		}

		// For unresolved runtime-value abstract targets (for example @:runtimeValue @:coreType),
		// align with Haxe runtime behavior by returning false instead of hard-failing compilation.
		return stdIsOfTypeUnknownTargetExpr(valueExpr, valueTypedExpr.t, targetType);
	}

	/**
		What: The test `Std.isOfType(value, Int)` for a value typed Float, or
		`Dynamic`, `Any` or `Null<Float>`: a call of `hxrt.FloatIsInt` for a Go
		float64 and of `hxrt.IsInt` for any other value.

		Why: Haxe has no run-time Int for a Float with an Int value, so
		`--interp`, neko, JS, Java, Python and PHP answer `Std.isOfType(4.0, Int)`
		with true. `--interp`, JS and Python accept a Float that is integral and
		within the 32-bit range, as `hxrt.FloatIsInt` does; `Type.typeof` still
		reports `TFloat`. A Go type switch over the integer types answered false
		for every Float (haxe_go-jxxd), and a value typed Float gave the constant
		false.

		How: A value typed Float (not `Null<Float>`, which is stored as `any`)
		is a Go float64 and needs only the range and fraction test. Any other
		value goes to `hxrt.IsInt`, which tests a Go int first and then a
		float64, so an Int stays as cheap as the type switch was. A checked
		`cast(value, Int)` shares this test.
	**/
	function stdIsOfTypeIntExpr(valueExpr:GoExpr, valueType:Type):GoExpr {
		final plainFloat = isFloatType(valueType) && !isNullableFloatType(valueType) && typeToGoType(valueType) == "float64";
		return GoExpr.GoCall(GoExpr.GoIdent(plainFloat ? "hxrt.FloatIsInt" : "hxrt.IsInt"), [valueExpr]);
	}

	function stdIsOfTypeUnknownTargetExpr(valueExpr:GoExpr, valueType:Type, targetType:Type):GoExpr {
		var targetGoType = typeToGoType(targetType);
		if (targetGoType == "any") {
			return GoExpr.GoBoolLiteral(false);
		}

		if (!isAnyLikeType(valueType)) {
			return GoExpr.GoBoolLiteral(false);
		}

		return stdIsOfTypeTypeSwitch(valueExpr, [targetGoType]);
	}

	/**
		What: Lower a test of a value against a class or interface named by a type
		literal: `Std.isOfType(value, C)` and the test of a typed `catch`.

		Why: The answer depends on the finished program: on every generated
		subclass of `C`, and on whether `C` itself is generated. Classes are lowered
		in name order, and a standard-library class joins the program only when
		something needs it. A test built while an early class is lowered therefore
		saw only part of the program. It tested a `Dynamic` value against the
		subclasses known so far, a value of a base class only against `C` itself,
		and a value of an interface type not at all. It returned false, for
		example, for a `NotImplementedException` tested against `haxe.Exception` or
		`PosException` when a later class created it.

		How: Every test of a non-extern class or interface calls the nominal test
		`hx_is_nominal_<C>`. `GoNominalTypeTest` builds that helper in the closure
		loop of `compileResolvedTypes`, from the final class list, so it matches
		every generated class that declares `C` as an ancestor. Two tests of a
		value of a class type stay inline because their answers are fixed: a value
		whose class extends `C` is a `C` when it is not null, and a value whose
		class neither extends `C` nor is extended by it is never a `C`. Extern
		targets keep their direct Go type switch. No standard-library class extends
		an extern class, so the subclasses of an extern are user classes, and every
		user class is in the list before lowering starts.
	**/
	function stdIsOfTypeClassExpr(valueExpr:GoExpr, valueType:Type, targetClass:ClassType):GoExpr {
		if (!targetClass.isExtern && (targetClass.isInterface || hasGeneratedVirtualCarrier(targetClass)))
			return nominalTypeTest.matches(valueExpr, targetClass);
		var valueClass = classFromType(valueType);
		if (valueClass != null) {
			if (inheritancePath(valueClass, targetClass) != null) {
				return GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil);
			}

			if (!targetClass.isExtern && (valueClass.isInterface || inheritancePath(targetClass, valueClass) != null))
				return nominalTypeTest.matches(valueExpr, targetClass);

			if (inheritancePath(targetClass, valueClass) != null) {
				var valueTypeName = "*" + classTypeName(valueClass);
				var targetPointerType = GoType.pointer(GoType.named(classTypeName(targetClass)));
				return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "hx_value", typeName: valueTypeName}], ["bool"], [
					GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("hx_value"), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))], null),
					GoStmt.GoMultiAssign(["_", "ok"], GoExpr.GoTypeAssert(GoExpr.GoSelector(GoExpr.GoIdent("hx_value"), "__hx_this"), targetPointerType), true),
					GoStmt.GoReturn(GoExpr.GoIdent("ok"))
				]), [valueExpr]);
			}

			return GoExpr.GoBoolLiteral(false);
		}

		if (!isAnyLikeType(valueType) && !isAnonymousObjectType(valueType)) {
			return GoExpr.GoBoolLiteral(false);
		}
		// The nominal test reads the source of structural storage itself.
		if (!targetClass.isExtern)
			return nominalTypeTest.matches(valueExpr, targetClass);
		// Structural storage can retain a generated class. Type observation must
		// inspect its source, not reject the anonymous static view or wrapper.
		valueExpr = GoExpr.GoCall(GoExpr.GoIdent("hxrt.ObjectSource"), [valueExpr]);
		return stdIsOfTypeTypeSwitch(valueExpr, stdIsOfTypeClassTypeNames(targetClass));
	}

	function stdIsOfTypeEnumExpr(valueExpr:GoExpr, valueType:Type, targetEnum:EnumType):GoExpr {
		var valueEnum = switch (Context.follow(valueType)) {
			case TEnum(enumRef, _):
				enumRef.get();
			case _:
				null;
		};

		if (valueEnum != null) {
			return fullEnumName(valueEnum) == fullEnumName(targetEnum) ? GoExpr.GoBinary("!=", valueExpr, GoExpr.GoNil) : GoExpr.GoBoolLiteral(false);
		}

		if (!isAnyLikeType(valueType)) {
			return GoExpr.GoBoolLiteral(false);
		}

		return stdIsOfTypeTypeSwitch(valueExpr, ["*" + enumTypeName(targetEnum)]);
	}

	function stdIsOfTypeTypeSwitch(valueExpr:GoExpr, typeNames:Array<String>):GoExpr {
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "hx_value", typeName: "any"}], ["bool"], [
			GoStmt.GoTypeSwitch(GoExpr.GoIdent("hx_value"), null, [
				for (typeName in typeNames)
					{
						typeName: typeName,
						body: [GoStmt.GoReturn(GoExpr.GoBoolLiteral(true))]
					}
			], [GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))])
		]), [valueExpr]);
	}

	/**
		The Go types of the values that are instances of a class without a
		generated carrier: its own pointer type when it has an instance layout, the
		pointer types of the classes in `projectClasses` that extend it, and the
		runtime type-token markers for `Class` and `Enum`.

		The list reads `projectClasses`, which is final only in the closure loop of
		`compileResolvedTypes`. `dynamicStdClassTypeCases` calls it there. While
		classes are lowered, only `stdIsOfTypeClassExpr` calls it, for an extern
		class, whose subclasses are user classes that are in the list from the start.
	**/
	function stdIsOfTypeClassTypeNames(targetClass:ClassType):Array<String> {
		var seen = new Map<String, Bool>();
		var out = new Array<String>();
		for (candidate in projectClasses) {
			if (!hasInstanceLayout(candidate)) {
				continue;
			}
			if (inheritancePath(candidate, targetClass) != null) {
				var typeName = "*" + classTypeName(candidate);
				if (!seen.exists(typeName)) {
					seen.set(typeName, true);
					out.push(typeName);
				}
			}
		}

		var targetTypeName = "*" + classTypeName(targetClass);
		if (hasInstanceLayout(targetClass) && !seen.exists(targetTypeName)) {
			out.push(targetTypeName);
		}

		var targetPack = targetClass.pack.join(".");
		if (targetPack == "" && targetClass.name == "Class") {
			var classMarker = "*hxrt__TypeClassValue";
			if (!seen.exists(classMarker)) {
				seen.set(classMarker, true);
				out.push(classMarker);
			}
		}
		if (targetPack == "" && targetClass.name == "Enum") {
			var enumMarker = "*hxrt__TypeEnumValue";
			if (!seen.exists(enumMarker)) {
				seen.set(enumMarker, true);
				out.push(enumMarker);
			}
		}

		out.sort(function(a, b) return Reflect.compare(a, b));
		return out;
	}

	function stdIsOfTypeArrayTypeNames():Array<String> {
		return ["*hxrt.Array"];
	}

	function hasInstanceLayout(classType:ClassType):Bool {
		if (classType.isInterface) {
			return false;
		}

		if (projectSuperClass(classType) != null) {
			return true;
		}
		if (requiredEmbeddedSuperclassClassNames.exists(fullClassName(classType))) {
			return true;
		}

		if (declaresInstanceMembers(classType)) {
			return true;
		}

		return classType.constructor != null;
	}

	/** True when a class declares an instance variable or an instance method other than `new`. */
	function declaresInstanceMembers(classType:ClassType):Bool {
		final key = GoTypeMapper.uniqueClassPath(classType);
		if (key != null) {
			final cached = instanceMemberDeclarations.get(key);
			if (cached != null)
				return cached;
		}
		var declares = false;
		for (field in classType.fields.get()) {
			switch (field.kind) {
				case FVar(_, _):
					declares = true;
				case FMethod(_):
					declares = field.name != "new";
			}
			if (declares)
				break;
		}
		if (key != null)
			instanceMemberDeclarations.set(key, declares);
		return declares;
	}

	/**
		What: Identify a class whose ordinary generated struct owns `__hx_this`.
		Why: Compiler-owned, extern, interface, and static-only types do not share that
		layout, so selecting a virtual carrier for them would emit invalid Go.
		How: Mirror class-emission admission and require a real instance layout under
		source-owned project authority.
	**/
	function hasGeneratedVirtualCarrier(classType:ClassType):Bool {
		return !classType.isExtern
			&& !classType.isInterface
			&& isProjectClass(classType)
			&& !GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(classType))
			&& hasInstanceLayout(classType);
	}

	function isStaticCall(callee:TypedExpr, className:String, classPack:Array<String>, fieldName:String):Bool {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, field)): GoTypeMapper.declarationPath(classRef) == (classPack.length == 0 ? className : classPack.join(".")
					+ "." + className) && GoTypeMapper.referencedFieldName(field) == fieldName;
			case _:
				false;
		};
	}

	function useStringFastpath():Bool {
		return compilationContext.selectsStringFastpath();
	}

	function useProvenConcurrencyFastpath():Bool {
		return !compilationContext.buildContext.usesEagerNativeSpecialization()
			&& compilationContext.buildContext.portableConcurrencyFastpathEnabled;
	}

	function useProvenAutoLoweringPlannerMode():Bool {
		return !compilationContext.buildContext.usesEagerNativeSpecialization()
			&& compilationContext.buildContext.autoLoweringMode != GoAutoLoweringMode.Off;
	}

	function useTypedGoConcurrencySpecialization():Bool {
		return compilationContext.buildContext.usesEagerNativeSpecialization() || useProvenConcurrencyFastpath();
	}

	function useTypedGoCollectionsSpecialization():Bool {
		return compilationContext.buildContext.usesEagerNativeSpecialization() || useProvenAutoLoweringPlannerMode();
	}

	function useTypedGoResultSpecialization():Bool {
		return compilationContext.buildContext.usesEagerNativeSpecialization() || useProvenAutoLoweringPlannerMode();
	}

	function noteProvenConcurrencyFastpathHit(pos:haxe.macro.Expr.Position):Void {
		if (!useProvenConcurrencyFastpath()) {
			return;
		}
		if (isFrameworkInternalPos(pos)) {
			return;
		}
		compilationContext.optimizerPortableConcurrencyTypedFastpathHits++;
	}

	function noteProvenConcurrencyFastpathFallback(pos:haxe.macro.Expr.Position):Void {
		if (!useProvenConcurrencyFastpath()) {
			return;
		}
		if (isFrameworkInternalPos(pos)) {
			return;
		}
		compilationContext.optimizerPortableConcurrencyTypedFastpathFallbacks++;
	}

	function noteLoweringAttempt(feature:String, kind:String, pos:haxe.macro.Expr.Position, detail:String):Void {
		noteLoweringDecision(feature, kind, "attempted", pos, detail);
	}

	function noteLoweringSuccess(feature:String, kind:String, pos:haxe.macro.Expr.Position, detail:String):Void {
		noteLoweringDecision(feature, kind, "succeeded", pos, detail);
		noteOptimizerTypedLoweringSuccess(feature);
	}

	function noteLoweringFallback(feature:String, kind:String, pos:haxe.macro.Expr.Position, detail:String):Void {
		if (shouldSuppressProvenInternalFallbackReport(feature, pos)) {
			return;
		}
		noteLoweringDecision(feature, kind, "fallback", pos, detail);
		noteOptimizerTypedLoweringFallback(feature);
		noteNativeFallback(kind, pos, detail);
	}

	function noteOptimizerTypedLoweringSuccess(feature:String):Void {
		switch (feature) {
			case "go.collections.typed":
				compilationContext.optimizerGoCollectionsTypedLowerings++;
			case "go.result.typed":
				compilationContext.optimizerGoResultTypedLowerings++;
			case _:
		}
	}

	function noteOptimizerTypedLoweringFallback(feature:String):Void {
		switch (feature) {
			case "go.collections.typed":
				compilationContext.optimizerGoCollectionsTypedFallbacks++;
			case "go.result.typed":
				compilationContext.optimizerGoResultTypedFallbacks++;
			case _:
		}
	}

	function shouldSuppressProvenInternalFallbackReport(feature:String, pos:haxe.macro.Expr.Position):Bool {
		if (!useProvenConcurrencyFastpath()) {
			return false;
		}
		if (feature != "go.concurrency.typed") {
			return false;
		}
		return isFrameworkInternalPos(pos);
	}

	function noteLoweringDecision(feature:String, kind:String, outcome:String, pos:haxe.macro.Expr.Position, detail:String):Void {
		var metadata = loweringDecisionMetadata(pos);
		compilationContext.loweringDecisionLedger.push({
			feature: feature,
			kind: kind,
			outcome: outcome,
			detail: detail,
			location: metadata.location,
			module: metadata.moduleName,
			inNativeBoundary: metadata.inNativeBoundary
		});
	}

	function noteNativeFallback(kind:String, pos:haxe.macro.Expr.Position, detail:String):Void {
		var metadata = loweringDecisionMetadata(pos);
		var violation = {
			kind: kind,
			detail: detail,
			location: metadata.location,
			module: metadata.moduleName,
			inNativeBoundary: metadata.inNativeBoundary
		};
		compilationContext.nativeFallbackEvents.push(violation);
		var hardError = compilationContext.buildContext.requiresNativeFallbackError() && !isFrameworkInternalPos(pos);
		if (hardError) {
			Context.error("Native specialization fallback is not allowed by `-D reflaxe_go_native_fallback=error`: "
				+ detail
				+ " Use `-D reflaxe_go_native_fallback=allow` to permit the semantics-safe fallback. "
				+ "The legacy `-D reflaxe_go_metal_allow_fallback` alias remains available for metal compatibility builds.",
				pos);
		}
	}

	function loweringDecisionMetadata(pos:haxe.macro.Expr.Position):{moduleName:String, inNativeBoundary:Bool, location:String} {
		var moduleName = sourceModuleRegistry.sourceModuleForPos(pos);
		var inNativeBoundary = compilationContext.buildContext.nativeBoundaryModules.indexOf(moduleName) != -1;
		var location = fallbackLocationLabel(pos, moduleName);
		return {
			moduleName: moduleName,
			inNativeBoundary: inNativeBoundary,
			location: location
		};
	}

	function fallbackLocationLabel(pos:haxe.macro.Expr.Position, moduleName:String):String {
		var line = 1;
		var location = PositionTools.toLocation(pos);
		if (location != null && location.range != null && location.range.start != null && location.range.start.line > 0) {
			line = location.range.start.line;
		}
		return normalizeModuleLabel(moduleName) + ":" + line;
	}

	function isFrameworkInternalPos(pos:haxe.macro.Expr.Position):Bool {
		var file = normalizeSourcePath(Context.getPosInfos(pos).file);
		return file.indexOf("/std/") != -1
			|| file.indexOf("/src/go/") != -1
			|| file.indexOf("/src/reflaxe/") != -1
			|| StringTools.startsWith(file, "std/")
			|| StringTools.startsWith(file, "src/go/")
			|| StringTools.startsWith(file, "src/reflaxe/");
	}

	static function normalizeSourcePath(value:String):String {
		return value == null ? "" : value.split("\\").join("/");
	}

	static function normalizeModuleLabel(value:Null<String>):String {
		if (value == null) {
			return "<unknown>";
		}
		var trimmed = StringTools.trim(value);
		return trimmed == "" ? "<unknown>" : trimmed;
	}

	function isGoChanClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "go" && classType.name == "Chan";
	}

	function isGoSliceClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "go" && classType.name == "Slice";
	}

	function isGoMapClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "go" && classType.name == "Map";
	}

	function isGoResultClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "go" && classType.name == "Result";
	}

	function goChanElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (isGoChanClass(classType) && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case TAbstract(abstractRef, params):
				var abstractType = abstractRef.get();
				if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					goChanElementType(params[0]);
				} else {
					null;
				}
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : goChanElementType(resolved);
			case _:
				null;
		};
	}

	function goSliceElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (isGoSliceClass(classType) && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case TAbstract(abstractRef, params):
				var abstractType = abstractRef.get();
				if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					goSliceElementType(params[0]);
				} else {
					null;
				}
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : goSliceElementType(resolved);
			case _:
				null;
		};
	}

	function goMapTypePair(type:Type):Null<{keyType:Type, valueType:Type}> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (isGoMapClass(classType) && params.length == 2) {
					{
						keyType: params[0],
						valueType: params[1]
					};
				} else {
					null;
				}
			case TAbstract(abstractRef, params):
				var abstractType = abstractRef.get();
				if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					goMapTypePair(params[0]);
				} else {
					null;
				}
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : goMapTypePair(resolved);
			case _:
				null;
		};
	}

	function goResultElementType(type:Type):Null<Type> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, params):
				var classType = classRef.get();
				if (isGoResultClass(classType) && params.length == 1) {
					params[0];
				} else {
					null;
				}
			case TAbstract(abstractRef, params):
				var abstractType = abstractRef.get();
				if (abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1) {
					goResultElementType(params[0]);
				} else {
					null;
				}
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : goResultElementType(resolved);
			case _:
				null;
		};
	}

	function isMonomorphizableNativeElementType(elementGoType:String):Bool {
		return elementGoType != null && elementGoType != "" && elementGoType != "any";
	}

	function isMonomorphizableNativeChanElementType(elementGoType:String):Bool {
		return isMonomorphizableNativeElementType(elementGoType);
	}

	function goChanElementEligibility(type:Type, missingMessage:String):GoNativeTypeEligibilityResult {
		return nativeTypeEligibility(goChanElementType(type), GoNativeEligibilityRole.ChanElement, missingMessage);
	}

	function goChanElementGoType(type:Type):Null<String> {
		var eligibility = goChanElementEligibility(type, "Could not resolve go.Chan element type for native specialization.");
		return eligibility.eligible ? eligibility.goType : null;
	}

	function goSliceElementEligibility(type:Type, missingMessage:String):GoNativeTypeEligibilityResult {
		return nativeTypeEligibility(goSliceElementType(type), GoNativeEligibilityRole.SliceElement, missingMessage);
	}

	function goSliceElementGoType(type:Type):Null<String> {
		var eligibility = goSliceElementEligibility(type, "Could not resolve go.Slice element type for native specialization.");
		return eligibility.eligible ? eligibility.goType : null;
	}

	function goMapTypePairGoTypes(type:Type):Null<NativeMapTypePair> {
		var pair = goMapTypePair(type);
		if (pair == null) {
			return null;
		}
		var keyEligibility = nativeTypeEligibility(pair.keyType, GoNativeEligibilityRole.MapKey,
			"Could not resolve go.Map key type for native specialization.");
		if (!keyEligibility.eligible || keyEligibility.goType == null) {
			return null;
		}
		var valueEligibility = nativeTypeEligibility(pair.valueType, GoNativeEligibilityRole.MapValue,
			"Could not resolve go.Map value type for native specialization.");
		if (!valueEligibility.eligible || valueEligibility.goType == null) {
			return null;
		}
		return {
			keyGoType: keyEligibility.goType,
			valueGoType: valueEligibility.goType
		};
	}

	function goResultElementEligibility(type:Type, missingMessage:String):GoNativeTypeEligibilityResult {
		return nativeTypeEligibility(goResultElementType(type), GoNativeEligibilityRole.ResultElement, missingMessage);
	}

	function goResultElementGoType(type:Type):Null<String> {
		var eligibility = goResultElementEligibility(type, "Could not resolve go.Result<T> element type for native specialization.");
		return eligibility.eligible ? eligibility.goType : null;
	}

	function nativeTypeEligibility(type:Null<Type>, role:GoNativeEligibilityRole, missingMessage:String):GoNativeTypeEligibilityResult {
		if (type == null) {
			return {
				eligible: false,
				goType: null,
				reasonCode: "missing_type",
				reason: missingMessage
			};
		}
		return GoNativeTypeEligibility.resolve(type, role, classTypeName, enumTypeName);
	}

	function withEligibilityReason(base:String, eligibility:GoNativeTypeEligibilityResult):String {
		var reason = eligibility.reason;
		if (reason == null || StringTools.trim(reason) == "") {
			return base;
		}
		var prefix = StringTools.endsWith(base, ".") ? base.substr(0, base.length - 1) : base;
		return prefix + ": " + reason;
	}

	function registerNativeChanElementGoType(elementGoType:String):Void {
		if (!useTypedGoConcurrencySpecialization()) {
			return;
		}
		if (!isMonomorphizableNativeChanElementType(elementGoType)) {
			return;
		}
		requiredNativeChanElementTypes.set(elementGoType, true);
	}

	function registerNativeSliceElementGoType(elementGoType:String):Void {
		if (!useTypedGoCollectionsSpecialization()) {
			return;
		}
		if (!isMonomorphizableNativeElementType(elementGoType)) {
			return;
		}
		requiredNativeSliceElementTypes.set(elementGoType, true);
	}

	function registerNativeMapTypePair(keyGoType:String, valueGoType:String):Void {
		if (!useTypedGoCollectionsSpecialization()) {
			return;
		}
		if (!isMonomorphizableNativeElementType(keyGoType) || !isMonomorphizableNativeElementType(valueGoType)) {
			return;
		}
		var signature = nativeMapTypeSignature(keyGoType, valueGoType);
		requiredNativeMapTypePairs.set(signature, {
			keyGoType: keyGoType,
			valueGoType: valueGoType
		});
	}

	function registerNativeResultElementGoType(elementGoType:String):Void {
		if (!useTypedGoResultSpecialization()) {
			return;
		}
		if (!isMonomorphizableNativeElementType(elementGoType)) {
			return;
		}
		requiredNativeResultElementTypes.set(elementGoType, true);
	}

	function nativeTypeHash(value:String):String {
		var hash = 0x811C9DC5;
		for (index in 0...value.length) {
			hash ^= value.charCodeAt(index);
			hash *= 0x01000193;
		}
		return StringTools.hex(hash, 8).toLowerCase();
	}

	function nativeTypeSuffix(typeKey:String):String {
		var normalized = GoNaming.normalizeIdent(typeKey);
		if (normalized == "" || normalized == "hx_tmp") {
			normalized = "t";
		}
		return normalized + "_" + nativeTypeHash(typeKey);
	}

	function nativeMapTypeSignature(keyGoType:String, valueGoType:String):String {
		return keyGoType + "__" + valueGoType;
	}

	function nativeChanShimName(base:String, elementGoType:String):String {
		return base + "__" + nativeTypeSuffix(elementGoType);
	}

	function nativeSliceShimName(base:String, elementGoType:String):String {
		return base + "__" + nativeTypeSuffix(elementGoType);
	}

	function nativeMapShimName(base:String, keyGoType:String, valueGoType:String):String {
		return base + "__" + nativeTypeSuffix(nativeMapTypeSignature(keyGoType, valueGoType));
	}

	function nativeResultShimName(base:String, elementGoType:String):String {
		return base + "__" + nativeTypeSuffix(elementGoType);
	}

	/**
		What: Adapts a generic method's returned callback to its applied signature.
		Why: Go function carriers with erased and concrete signatures are distinct
		types; asserting one as the other panics even for valid Haxe substitutions.
		How: Use the declaration's emitted signature and retain identity through the
		shared typed adapter. Native and interface boundaries retain their own owners.
	**/
	function adaptGenericCallbackResult(callee:TypedExpr, callExpr:GoExpr, returnType:Type):Null<GoExpr> {
		if (isFunctionValueCall(callee) && !isGoImportExternCall(callee))
			return null;
		return switch (callee.expr) {
			case TField(_, FInstance(classRef, _, field)) | TField(_, FStatic(classRef, field)):
				var owner = classRef.get();
				if (owner.isInterface || owner.isExtern) null; else switch ([Context.follow(field.get().type), Context.follow(returnType)]) {
					case [TFun(_, declared), TFun(_, _)]: switch (Context.follow(declared)) {
							case TFun(_, _): adaptErasedFunctionCallArg(callExpr, declared, returnType);
							case _: null;
						}
					case _: null;
				}
			case TMeta(_, inner) | TParenthesis(inner): adaptGenericCallbackResult(inner, callExpr, returnType);
			case _: null;
		};
	}

	function shouldAssertGenericCallResult(callee:TypedExpr, returnType:Type):Bool {
		// Imported APIs own their native result ABI. Haxe generic storage recovery
		// must not assert a native string (or other concrete result) as a carrier.
		if (isGoImportExternCall(callee) && !isHxrtImportExternCall(callee))
			return false;
		if (isFunctionValueCall(callee) && !isGoImportExternCall(callee))
			return false;
		if (typeToGoType(returnType) == "any") {
			return false;
		}

		return switch (callee.expr) {
			case TField(_, FStatic(owner, field)) if (!owner.get().isExtern):
				switch (Context.follow(field.get().type)) {
					case TFun(_, declared): typeToGoType(declared) == "any";
					case _: false;
				}

			case TField(_, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var pack = classType.pack.join(".");
				var fieldName = field.get().name;
				if (classType.params.length > 0) {
					true;
				} else if (pack == "haxe.ds") {
					if ((classType.name == "IntMap" || classType.name == "StringMap" || classType.name == "ObjectMap" || classType.name == "EnumValueMap")
						&& fieldName == "get") {
						true;
					} else if (classType.name == "List" && (fieldName == "pop" || fieldName == "first" || fieldName == "last")) {
						true;
					} else {
						false;
					}
				} else if (pack == "go"
					&& classType.name == "Chan"
					&& (fieldName == "recv" || fieldName == "recvOr" || fieldName == "tryRecv")) {
					true;
				} else {
					false;
				}
			case _:
				false;
		};
	}

	/**
		What: Adapts imported Go string results to haxe.go's pointer-backed string carrier.
		Why: Ordinary Go APIs return non-nullable string values, but framework externs
		may explicitly return `Null<String>` as an already pointer-backed value. Passing
		that nullable result through `Std.string` would turn native nil into `"null"`.
		How: Preserve explicit nullable-string results unchanged and normalize only the
		non-nullable imported Go string surface.
	**/
	function normalizeExternStringCallResult(callee:TypedExpr, returnType:Type, callExpr:GoExpr):GoExpr {
		if (!isStringType(returnType)) {
			return callExpr;
		}
		if (!isGoImportExternCall(callee)) {
			return callExpr;
		}
		var nullableInner = nullableInnerType(returnType);
		if (nullableInner != null && isStringType(nullableInner)) {
			return callExpr;
		}
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [callExpr]);
	}

	/**
		What: Gives one package-level extern read of an exact scalar carrier its Go type.
		Why: Such a field is often a Go untyped constant, such as
		`windows.LOCKFILE_FAIL_IMMEDIATELY` or `math.MaxUint32`. A Go short variable
		declaration gives an untyped constant its default type `int`, so
		`flags := windows.LOCKFILE_FAIL_IMMEDIATELY` could not pass as a `uint32`,
		and an `any` box would hold an `int` that the carrier type assertion rejects.
		How: Convert the read to the carrier's Go type, as in
		`uint32(math.MaxUint32)`. The conversion is a no-op for a typed Go variable.
		Assignment targets lower without this read path and keep the bare selector.
	**/
	static function typeNativeScalarPackageRead(field:ClassField, read:GoExpr):GoExpr {
		final carrier = GoTypeMapper.nativeScalarCarrierName(field.type);
		return carrier == null ? read : GoExpr.GoCall(GoExpr.GoIdent(GoTypeMapper.nativeScalarCarrierGoType(carrier)), [read]);
	}

	/**
		What: Imports native field and package-variable values into their declared
		Haxe carriers.
		Why: Strings and marked named values are stored by value in Go. Named-value
		reads must copy the field so a later write cannot mutate the earlier result.
		A Go package variable, such as io.EOF, is the same kind of native storage;
		reading it as a bare `error` broke every `go.NativeError` use.
		How: Read a marked selector once into a local and return its address. Keep
		unmarked native pointers unchanged and preserve string/error conversions.
	**/
	function normalizeImportedExternFieldRead(classType:ClassType, field:ClassField, fieldExpr:GoExpr):GoExpr {
		if (!isImportedGoExternClass(classType) || isHxrtExternClass(classType)) {
			return fieldExpr;
		}
		var fieldType = field.type;
		if (isNativeGoValueField(field)) {
			var valueName = freshTempName("hx_native_field");
			return GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(fieldType)], [
				GoStmt.GoVarDecl(valueName, null, fieldExpr, true),
				GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(valueName)))
			]), []);
		}
		if (isGoNativeErrorType(fieldType)) {
			return importNativeError(fieldExpr);
		}
		if (!isStringType(fieldType)) {
			return fieldExpr;
		}
		var nullableInner = nullableInnerType(fieldType);
		if (nullableInner != null && isStringType(nullableInner)) {
			return fieldExpr;
		}
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [fieldExpr]);
	}

	/**
		What: Validates an explicit native field-value ABI declaration.
		Why: One Haxe extern type represents both Go T and *T; its type alone cannot
		distinguish those fields. Value fields require a non-null carrier, just like
		@:go.valueArgs. Null must not be silently converted to a native zero value.
		How: Accept the marker only on a non-null named value extern field.
	**/
	function isNativeGoValueField(field:ClassField):Bool {
		if (!hasMetadata(field.meta, [GoMetadataName.GoValueField]))
			return false;
		if (nullableInnerType(field.type) != null || !isNativeGoValueExternType(field.type))
			Context.fatalError("@:go.valueField requires a non-null native named value extern field", field.pos);
		return true;
	}

	/**
		What: Converts Haxe carriers before assignment to typed native Go storage.
		Why: Imported strings and marked named-value fields store Go values, while
		Haxe carries pointers. Unmarked pointer fields must retain pointer identity.
		A writable Go package variable is the same storage as a struct field.
		How: Dereference only marked named values and proven native string storage.
	**/
	function normalizeNativeStorageAssignment(target:TypedExpr, valueExpr:GoExpr):GoExpr {
		return switch (target.expr) {
			case TArray(slice, _) if (isNativeStringSliceType(slice.t)):
				GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [valueExpr]));
			case TField(_, FInstance(classRef, _, fieldRef)) | TField(_, FStatic(classRef, fieldRef)):
				var classType = classRef.get();
				var field = fieldRef.get();
				var fieldType = field.type;
				if (!isImportedGoExternClass(classType) || isHxrtExternClass(classType)) {
					valueExpr;
				} else if (isNativeGoValueField(field)) {
					GoExpr.GoUnary(GoUnaryOperator.Dereference, valueExpr);
				} else if (isGoNativeErrorType(fieldType)) {
					exportNativeError(valueExpr);
				} else if (!isStringType(fieldType)) {
					valueExpr;
				} else {
					var nullableInner = nullableInnerType(fieldType);
					nullableInner != null
					&& isStringType(nullableInner) ? valueExpr : GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [valueExpr]));
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				normalizeNativeStorageAssignment(inner, valueExpr);
			case _:
				valueExpr;
		};
	}

	/**
		What: Converts a value returned by a typed native-storage assignment.
		Why: Go fields and native string-slice slots retain value strings after a write,
		but the Haxe assignment expression observes its pointer-backed carrier.
		How: Reuse the field-read boundary or native-slice normalization before return.
	**/
	function normalizeNativeStorageAssignmentResult(target:TypedExpr, fieldExpr:GoExpr):GoExpr {
		return switch (target.expr) {
			case TArray(slice, _) if (isNativeStringSliceType(slice.t)):
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [fieldExpr]);
			case TField(_, FInstance(classRef, _, fieldRef)) | TField(_, FStatic(classRef, fieldRef)):
				normalizeImportedExternFieldRead(classRef.get(), fieldRef.get(), fieldExpr);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				normalizeNativeStorageAssignmentResult(inner, fieldExpr);
			case _:
				fieldExpr;
		};
	}

	function isImportedGoExternClass(classType:ClassType):Bool {
		return classType.isExtern && externClassImportPath(classType) != null;
	}

	function isHxrtExternClass(classType:ClassType):Bool {
		return readMetadataString(classType.meta, [GoMetadataName.GoImport]) == "hxrt";
	}

	/**
		What: Converts Haxe-owned call arguments to the native shapes declared by
		an imported Go extern.
		Why: Haxe `String` is pointer-backed in generated code, while a non-nullable
		native Go string parameter is a value. This applies to ordinary extern calls
		as well as tuple and value/error calls; limiting conversion to special return
		shapes made valid static `Void` externs fail Go type checking.
		How: Normalize non-nullable strings at native imported extern boundaries. Keep
		explicit `Null<String>` parameters and the staged `hxrt` ABI pointer-backed so
		nil and runtime-owned string carriers remain observable. Export both Haxe
		error carriers as Go `error` interface values, with null as a nil interface.
		A parameter whose Go type is `any` (`Dynamic`, `Any`) receives a value whose
		static type `argType` is a Haxe string carrier (String, or an abstract over
		String) as a Go `string`, as upstream Go code would pass it. Before, Go APIs
		such as text/template saw the private `*string` carrier: `%T` printed
		`*string` and `eq . "x"` failed. A null String becomes "null", as it does
		for a Go `string` parameter. The rule follows the static type, so a string
		held in a `Dynamic` value keeps its Haxe carrier; build Go data with
		`go.NativeAny` instead.
	**/
	function normalizeExternCallArg(callee:TypedExpr, argExpr:GoExpr, paramType:Null<Type>, paramIndex:Int, argType:Null<Type>):GoExpr {
		if (paramType != null && isGoImportExternCall(callee)) {
			switch (Context.follow(paramType)) {
				case TFun(_, _):
					return isHxrtImportExternCall(callee) ? nativeFunctionValue(argExpr) : lowerExportedFunctionValue(argExpr, paramType);
				case _:
			}
		}
		if (paramType == null || !isGoImportExternCall(callee) || isHxrtImportExternCall(callee)) {
			return argExpr;
		}
		if (isGoNativeErrorType(paramType)) {
			return exportNativeError(argExpr);
		}
		if (isGoErrorType(paramType)) {
			return exportLegacyError(argExpr);
		}
		if (isNativeGoValueExternType(paramType) && externCallMetadataContainsIndex(callee, GoMetadataName.GoValueArgs, paramIndex)) {
			return GoExpr.GoUnary(GoUnaryOperator.Dereference, argExpr);
		}
		var nullableInner = nullableInnerType(paramType);
		if (nullableInner != null && isStringType(nullableInner)) {
			return argExpr;
		}
		if (isStringType(paramType)) {
			return GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [argExpr]));
		}
		if (argType != null && isStringCarrierType(argType) && typeToGoType(paramType) == "any") {
			return GoExpr.GoUnary(GoUnaryOperator.Dereference, GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [argExpr]));
		}
		return argExpr;
	}

	/**
		What: Lowers the final argument of an imported Go extern declared with
		`Rest<T>` into the exact slice that Go's `...T` parameter accepts.
		Why: Haxe types a variadic call as one packed `Rest<T>` value, and that
		value's Go carrier holds Haxe element storage, such as `[]*string` for
		`String`. Go requires a slice of the declared native element instead. The
		typer packs simple values directly, but a nested call makes it hoist the
		literal into a temporary first, and a spread passes an existing Array.
		Handling only the direct literal left those calls with the Haxe storage
		slice, which Go rejects (`[]*string` is not `[]string`).
		Error carriers have the same problem: `go.Error` and `go.NativeError` are
		stored as pointers, but Go's `...error` needs `[]error`.
		How: For a direct or hoisted literal pack, lower each value as an ordinary
		argument of the declared element type and build the native slice literal;
		Go evaluates its elements left to right, as Haxe evaluated the pack. An
		error element is typed `hxrt.RawError`, Go's `error` under a name that a
		local cannot shadow. For any other packed value, lower it normally, then
		copy a Haxe string slice into `[]string` and export a slice of error
		carriers into `[]error`; other element types already store their native Go
		value. Returns null for every argument that is not such a final `Rest<T>`.
	**/
	function lowerExternVariadicRestArg(callee:TypedExpr, source:TypedExpr, paramType:Null<Type>, paramIndex:Int):Null<GoExpr> {
		if (!isImportedExternVariadicCall(callee)) {
			return null;
		}
		final parameters = externCallParameters(callee);
		if (paramIndex != parameters.length - 1) {
			return null;
		}
		final elementType = restElementType(parameters[paramIndex].t);
		if (elementType == null) {
			return null;
		}
		final exportError = errorCarrierExportFunction(elementType);
		final values = restPackValues(source);
		if (values == null) {
			final packed = normalizeExternCallArg(callee, lowerCallArgForParamType(source, paramType), paramType, paramIndex, source.t);
			if (isStringType(elementType)) {
				return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringSlice"), [packed]);
			}
			return exportError == null ? packed : GoExpr.GoCall(GoExpr.GoIdent("hxrt.ExportErrors"), [packed, exportError]);
		}
		final elementGoType = isStringType(elementType) ? "string" : exportError != null ? "hxrt.RawError" : scalarGoType(elementType);
		return GoExpr.GoCompositeLiteral(GoType.slice(GoType.parse(elementGoType)), [
			for (value in values)
				GoCompositeElement.GoCompositeValue(lowerExternVariadicValue(callee, value, elementType, paramIndex))
		]);
	}

	/**
		What: Lowers one value of a variadic pack to the declared native element.
		Why: A packed value can be narrower than the element, such as an abstract
		over `String` returned by a nested call, so converting by the value's own
		type left Haxe string pointers inside a Go `[]string`. Erased `...any`
		parameters still need Haxe strings as Go string values.
		How: Treat the declared element as this value's parameter type and the
		value's own type as the argument type, reusing the ordinary argument
		conversion, which also projects a Haxe string into an erased element.
	**/
	function lowerExternVariadicValue(callee:TypedExpr, value:TypedExpr, elementType:Type, paramIndex:Int):GoExpr {
		return normalizeExternCallArg(callee, lowerCallArgForParamType(value, elementType), elementType, paramIndex, value.t);
	}

	function isImportedExternVariadicCall(callee:TypedExpr):Bool {
		if (!isGoImportExternCall(callee) || isHxrtImportExternCall(callee)) {
			return false;
		}
		final parameters = externCallParameters(callee);
		return parameters.length > 0 && restElementType(parameters[parameters.length - 1].t) != null;
	}

	function externCallParameters(callee:TypedExpr):Array<{name:String, opt:Bool, t:Type}> {
		final field = externCallField(callee);
		return typedFunctionArgs(field == null ? callee.t : field.type);
	}

	/**
		What: Returns the values of the array literal that the typer packed into a
		`Rest<T>` argument, or null when the argument is not such a literal.
		Why: `haxe.Rest.of` inlines to `{var this1; this1 = [a, b]; this1}` for
		simple values. When a value is a call, the inliner first binds the literal
		to a temporary: `{var array = [a, f()]; var this1; this1 = array; this1}`.
		Both forms evaluate exactly the literal's values, in order.
		How: Accept only declarations, the one assignment, and the final read. The
		assigned value is the literal itself or the temporary bound to it. Any other
		statement may have effects, so return null and keep the packed value.
	**/
	function restPackValues(expr:TypedExpr):Null<Array<TypedExpr>> {
		return switch expr.expr {
			case TBlock(exprs) if (exprs.length > 0):
				final hoisted = new Map<Int, Array<TypedExpr>>();
				var found:Null<Array<TypedExpr>> = null;
				for (index in 0...exprs.length - 1) {
					final entry = exprs[index];
					switch entry.expr {
						case TVar(_, null):
						case TVar(temp, init):
							final literal = arrayDeclValues(init);
							if (literal == null) {
								return null;
							}
							hoisted.set(temp.id, literal);
						case TBinop(OpAssign, {expr: TLocal(_)}, right) if (found == null):
							found = arrayDeclValues(right);
							if (found == null) {
								switch unwrapRestPackValue(right).expr {
									case TLocal(temp) if (hoisted.exists(temp.id)):
										found = hoisted.get(temp.id);
									case _:
										return null;
								}
							}
						case _:
							return null;
					}
				}
				switch unwrapRestPackValue(exprs[exprs.length - 1]).expr {
					case TLocal(_): found;
					case _: null;
				}
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): restPackValues(inner);
			case _: null;
		};
	}

	function arrayDeclValues(expr:TypedExpr):Null<Array<TypedExpr>> {
		return switch unwrapRestPackValue(expr).expr {
			case TArrayDecl(values): values;
			case _: null;
		};
	}

	/** Peels the compile-time wrappers the typer puts around a rest pack's values. */
	function unwrapRestPackValue(expr:TypedExpr):TypedExpr {
		return switch expr.expr {
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, null): unwrapRestPackValue(inner);
			case _: expr;
		};
	}

	function lowerExternTupleReturnExpr(callee:TypedExpr, returnType:Type, callExpr:GoExpr):Null<GoExpr> {
		if (!isExternTupleReturnCall(callee, returnType)) {
			return null;
		}
		return lowerTupleReturnValue(externCallField(callee), returnType, callExpr, isGoImportExternCall(callee) && !isHxrtImportExternCall(callee),
			callee.pos);
	}

	/**
		What: Imports native multiple results into one typed Haxe tuple carrier.
		Why: Direct calls and stored extern functions must apply identical slot
		conversions, including callbacks and native errors, without repeating a call.
		How: Capture each Go result once and construct the applied source carrier.
	**/
	function lowerTupleReturnValue(field:Null<ClassField>, returnType:Type, callExpr:GoExpr, nativeBoundary:Bool, pos:Position):GoExpr {
		var carrier = tupleReturnCarrierClass(returnType);
		if (carrier == null) {
			Context.fatalError("@:go.tupleReturn extern calls must return a concrete Haxe carrier class", pos);
			return null;
		}
		var constructorArgs = tupleReturnCarrierConstructorArgTypes(carrier, returnType, pos);
		if (constructorArgs == null || constructorArgs.length == 0) {
			Context.fatalError("@:go.tupleReturn carrier must have a constructor with one parameter per Go result value", pos);
			return null;
		}

		var tempNames = [for (_ in constructorArgs) freshTempName("hx_tuple")];
		var body = new Array<GoStmt>();
		body.push(GoStmt.GoMultiAssign(tempNames, callExpr, true));

		var loweredArgs = new Array<GoExpr>();
		for (index in 0...constructorArgs.length) {
			loweredArgs.push(coerceExternTupleReturnValue(field, nativeBoundary, index, GoExpr.GoIdent(tempNames[index]), constructorArgs[index]));
		}
		body.push(GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent(constructorSymbol(carrier)), loweredArgs)));
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(returnType)], body), []);
	}

	function tupleReturnCarrierClass(returnType:Type):Null<ClassType> {
		return switch (Context.follow(returnType)) {
			case TInst(classRef, _):
				classRef.get();
			case _:
				null;
		};
	}

	function tupleReturnCarrierConstructorArgTypes(carrier:ClassType, returnType:Type, pos:haxe.macro.Expr.Position):Null<Array<Type>> {
		if (carrier.constructor == null) {
			return [];
		}
		var ctor = carrier.constructor.get();
		// Tuple adapters need the applied slot types, including Null<T>, before
		// deciding which native values must be imported into Haxe carriers.
		var constructorType = switch (Context.follow(returnType)) {
			case TInst(_, arguments): haxe.macro.TypeTools.applyTypeParameters(ctor.type, carrier.params, arguments);
			case _: ctor.type;
		};
		return switch (Context.follow(constructorType)) {
			case TFun(args, _):
				[for (arg in args) arg.t];
			case _:
				Context.fatalError("@:go.tupleReturn carrier constructor must be a function", pos);
				null;
		};
	}

	function coerceExternTupleReturnValue(field:Null<ClassField>, nativeBoundary:Bool, resultIndex:Int, value:GoExpr, targetType:Type):GoExpr {
		if (isGoNativeErrorType(targetType) && nativeBoundary) {
			return importNativeError(value);
		}
		if (isNativeGoValueExternType(targetType)
			&& externFieldMetadataContainsIndex(field, GoMetadataName.GoTupleValueResults, resultIndex)) {
			return GoExpr.GoUnary(GoUnaryOperator.AddressOf, value);
		}
		if (isStringType(targetType)) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [value]);
		}
		if (isGoErrorType(targetType)) {
			return coerceNativeGoError(value);
		}
		if (nativeBoundary) {
			// Tuple elements cross the same typed callback import boundary as a
			// standalone return, before entering the Haxe result carrier.
			var callback = lowerImportedFunctionValue(value, targetType);
			if (callback != null) {
				return callback;
			}
		}
		return value;
	}

	/**
		What: Converts one native Go `error` result to its declared Haxe error carrier.
		Why: Imported externs return the Go interface value, while ordinary Haxe code
		expects either the legacy message snapshot or the explicit lossless carrier.
		How: Preserve nil; retain the root for NativeError and copy text for go.Error.
	**/
	function normalizeExternErrorCallResult(callee:TypedExpr, returnType:Type, callExpr:GoExpr):GoExpr {
		if (!isGoImportExternCall(callee) || isHxrtImportExternCall(callee)) {
			return callExpr;
		}
		if (isGoNativeErrorType(returnType)) {
			return importNativeError(callExpr);
		}
		return isGoErrorType(returnType) ? coerceNativeGoError(callExpr) : callExpr;
	}

	/** Retains native identity without formatting or introducing an error wrapper. */
	function importNativeError(value:GoExpr):GoExpr {
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.ImportNativeError"), [value]);
	}

	/**
		What: Exports the saved native root, evaluating the Haxe carrier exactly once.
		Why: A native value that goes straight to another native slot, such as
		`errors.Is(err, io.EOF)`, would otherwise be put in a new carrier and taken
		out again. That costs an allocation on every call.
		How: Export of a just-imported value returns the inner Go error, because
		import keeps the exact root and nil stays nil. Every export goes to a Go
		`error` slot, so Go converts the inner value the same way as before.
	**/
	function exportNativeError(value:GoExpr):GoExpr {
		return switch (value) {
			case GoExpr.GoCall(GoExpr.GoIdent("hxrt.ImportNativeError"), [native]): native;
			case _: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ExportNativeError"), [value]);
		};
	}

	/**
		What: Exports one `go.Error` value as a Go `error`.
		Why: The generated `go.Error` class pointer has no `Error` method, and a
		null pointer stored in an `error` would be a typed nil that Go treats as a
		present error.
		How: The runtime helper copies the text from `toString()` (the generated
		`String()` method) into a new error and returns a nil interface for null.
		A literal `nil` stays as is: it already is a nil interface, and the generic
		helper could not infer a type from it.
	**/
	function exportLegacyError(value:GoExpr):GoExpr {
		return switch (value) {
			case GoExpr.GoNil: GoExpr.GoNil;
			case _: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ExportLegacyError"), [value]);
		};
	}

	/**
		What: Returns the runtime function value that exports one Haxe error carrier
		as a Go `error`, or null when the type is not an error carrier.
		Why: A spread passes an existing Haxe slice of carriers, so each element
		must cross with the same export as a single argument.
		How: `go.NativeError` uses its root export. The `go.Error` export is generic
		over the generated class pointer, so instantiate it with that type.
	**/
	function errorCarrierExportFunction(type:Type):Null<GoExpr> {
		if (isGoNativeErrorType(type)) {
			return GoExpr.GoIdent("hxrt.ExportNativeError");
		}
		if (isGoErrorType(type)) {
			return GoExpr.GoInstantiate(GoExpr.GoIdent("hxrt.ExportLegacyError"), [GoType.parse(typeToGoType(type))]);
		}
		return null;
	}

	/**
		What: Emits the shared native-error-to-Haxe-error adapter.
		Why: A Haxe local can be named `error`, so generated signatures must not rely
		on Go's shadowable predeclared `error` identifier.
		How: Accept the equivalent structural Error method interface and preserve nil.
	**/
	function coerceNativeGoError(value:GoExpr):GoExpr {
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "err", typeName: "interface { Error() string }"}], ["*go___Error"], [
			GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent("err"), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
			GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("New_go___Error"), [
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"), [GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent("err"), "Error"), [])])
			]))
		]), [value]);
	}

	/**
		What: Converts one Go named value result to its Haxe extern carrier.
		Why: `@:go.struct` and `@:go.valueType` externs are pointer-backed, so leaving a native value unaddressed
		would make its later use depend on whether it first touched a local variable.
		How: Capture the call once in an inferred Go local and return its address only
		when goextern recorded `@:go.valueReturn` on a matching extern result.
	**/
	function normalizeExternValueCallResult(callee:TypedExpr, returnType:Type, callExpr:GoExpr):GoExpr {
		final field = externCallField(callee);
		if (field == null || !hasMetadata(field.meta, [GoMetadataName.GoValueReturn]) || !isNativeGoValueExternType(returnType))
			return callExpr;
		final valueName = freshTempName("hx_extern_value");
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(returnType)], [
			GoStmt.GoVarDecl(valueName, null, callExpr, true),
			GoStmt.GoReturn(GoExpr.GoUnary(GoUnaryOperator.AddressOf, GoExpr.GoIdent(valueName)))
		]), []);
	}

	function isNativeGoValueExternType(type:Type):Bool {
		return switch Context.follow(type) {
			case TInst(classRef, _): isNativeGoValueExtern(classRef.get());
			case _: false;
		};
	}

	/**
		What: Reads one comma-separated zero-based ABI index set from an extern method.
		Why: Haxe uses one pointer-backed class for both `T` and `*T`, while generated
		bindings must preserve which Go parameters and tuple results are values.
		How: goextern emits the metadata from go/types; lowering validates it and
		adapts only marked native value externs at the named boundary positions.
	**/
	function externCallMetadataContainsIndex(callee:TypedExpr, name:GoMetadataName, expected:Int):Bool {
		return externFieldMetadataContainsIndex(externCallField(callee), name, expected);
	}

	/** Shares native ABI index validation between direct calls and stored methods. */
	function externFieldMetadataContainsIndex(field:Null<ClassField>, name:GoMetadataName, expected:Int):Bool {
		if (field == null)
			return false;
		final source = readMetadataString(field.meta, [name]);
		if (source == null || source == "")
			return false;
		for (part in source.split(",")) {
			final candidate = StringTools.trim(part);
			if (!isDecimalIndex(candidate))
				Context.fatalError("@" + name + " requires comma-separated non-negative decimal indexes", field.pos);
			final parsed = Std.parseInt(candidate);
			if (parsed == expected)
				return true;
		}
		return false;
	}

	function externCallField(callee:TypedExpr):Null<ClassField> {
		return switch callee.expr {
			case TField(_, FStatic(_, fieldRef)) | TField(_, FInstance(_, _, fieldRef)): fieldRef.get();
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): externCallField(inner);
			case _: null;
		};
	}

	function isDecimalIndex(value:String):Bool {
		if (value == "")
			return false;
		for (index in 0...value.length) {
			final code = value.charCodeAt(index);
			if (code < 48 || code > 57)
				return false;
		}
		return true;
	}

	function isExternValueErrorCall(callee:TypedExpr, returnType:Type):Bool {
		if (goResultElementType(returnType) == null) {
			return false;
		}
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, fieldRef)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null && hasExternValueErrorMeta(fieldRef.get());
			case TField(_, FInstance(classRef, _, fieldRef)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null && hasExternValueErrorMeta(fieldRef.get());
			case TMeta(_, inner):
				isExternValueErrorCall(inner, returnType);
			case TParenthesis(inner):
				isExternValueErrorCall(inner, returnType);
			case TCast(inner, _):
				isExternValueErrorCall(inner, returnType);
			case _:
				false;
		};
	}

	/** Register the shared value/error adapter and any result-carrier conversion its typed return requires. */
	function requireExternValueErrorResultShim(returnType:Type):Void {
		requireStdlibShimGroup("go_result");
		var elementType = goResultElementType(returnType);
		if (elementType != null && isStringType(elementType)) {
			requiresStringValueErrorResultNormalization = true;
		}
	}

	function isExternTupleReturnCall(callee:TypedExpr, returnType:Type):Bool {
		if (tupleReturnCarrierClass(returnType) == null) {
			return false;
		}
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, fieldRef)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null && hasExternTupleReturnMeta(fieldRef.get());
			case TField(_, FInstance(classRef, _, fieldRef)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null && hasExternTupleReturnMeta(fieldRef.get());
			case TMeta(_, inner):
				isExternTupleReturnCall(inner, returnType);
			case TParenthesis(inner):
				isExternTupleReturnCall(inner, returnType);
			case TCast(inner, _):
				isExternTupleReturnCall(inner, returnType);
			case _:
				false;
		};
	}

	function isGoImportExternCall(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, _)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null;
			case TField(_, FInstance(classRef, _, _)): var classType = classRef.get(); classType.isExtern && externClassImportPath(classType) != null;
			case TMeta(_, inner):
				isGoImportExternCall(inner);
			case TParenthesis(inner):
				isGoImportExternCall(inner);
			case TCast(inner, _):
				isGoImportExternCall(inner);
			case _:
				false;
		};
	}

	function isHxrtImportExternCall(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TField(_, FStatic(classRef, _)) | TField(_, FInstance(classRef, _, _)): var classType = classRef.get(); classType.isExtern && readMetadataString(classType.meta,
					[GoMetadataName.GoImport]) == "hxrt";
			case TMeta(_, inner):
				isHxrtImportExternCall(inner);
			case TParenthesis(inner):
				isHxrtImportExternCall(inner);
			case TCast(inner, _):
				isHxrtImportExternCall(inner);
			case _:
				false;
		};
	}

	function isSuperCtorCall(callee:TypedExpr):Bool {
		return switch (callee.expr) {
			case TConst(TSuper):
				true;
			case TMeta(_, inner):
				isSuperCtorCall(inner);
			case TParenthesis(inner):
				isSuperCtorCall(inner);
			case TCast(inner, _):
				isSuperCtorCall(inner);
			case _:
				false;
		};
	}

	function isSuperTarget(target:TypedExpr):Bool {
		return switch (target.expr) {
			case TConst(TSuper):
				true;
			case TMeta(_, inner):
				isSuperTarget(inner);
			case TParenthesis(inner):
				isSuperTarget(inner);
			case TCast(inner, _):
				isSuperTarget(inner);
			case _:
				false;
		};
	}

	function isMethodField(field:ClassField):Bool {
		return switch (field.kind) {
			case FMethod(MethDynamic):
				false;
			case FMethod(_):
				true;
			case _:
				false;
		};
	}

	/**
		What: Decide whether an instance access must use the generated Haxe virtual
		receiver.

		Why: A field inherited from source-owned std can be resolved against its base
		declaration even when a future concrete receiver has an individually approved
		compiler authority. Such a synthetic carrier may not have `__hx_this`, so
		classifying only the declaring class could emit invalid Go.

		How: Give concrete compiler-owned receiver authority precedence, then apply the
		ordinary source-class, method, and global leaf checks.
	**/
	function shouldUseVirtualDispatch(classType:ClassType, field:ClassField, receiverType:Type):Bool {
		switch (Context.follow(receiverType)) {
			case TInst(receiverRef, _):
				if (GoStdlibOwnership.isCompilerOwnedAuthority(fullClassName(receiverRef.get()))) {
					return false;
				}
			case _:
		}
		if (!isProjectClass(classType)) {
			return false;
		}
		var className = fullClassName(classType);
		if (GoStdlibOwnership.isCompilerOwnedAuthority(className)) {
			return false;
		}
		if (!isMethodField(field)) {
			return false;
		}
		if (globalLeafReceiverTypes.exists("*" + classTypeName(classType))) {
			return false;
		}
		return field.name != "new";
	}

	function callParamType(calleeType:Type, index:Int):Null<Type> {
		var followed = Context.follow(calleeType);
		return switch (followed) {
			case TFun(args, _): index >= 0 && index < args.length ? args[index].t : null;
			case _:
				null;
		};
	}

	/**
		What: The declared type of one call parameter, for an Int constant passed to
		a Float parameter.
		Why: A generic parameter applied as `Float` is still erased to `any` in the
		generated declaration, so an untyped Int constant there would store an
		`int`. Enum constructors are declared functions too, but have no class field.
		How: Prefer the emitted class method parameter, then the enum constructor's
		declared argument, and otherwise trust the applied parameter type.
	**/
	function declaredCallParamStorage(callee:TypedExpr, index:Int, emittedParamType:Null<Type>, paramType:Null<Type>):Null<Type> {
		if (emittedParamType != null) {
			return emittedParamType;
		}
		return switch (callee.expr) {
			case TField(_, FEnum(_, enumField)): callParamType(enumField.type, index);
			case TMeta(_, inner) | TParenthesis(inner): declaredCallParamStorage(inner, index, null, paramType);
			case _: paramType;
		};
	}

	/**
		What
		- Finds the parameter type used by the emitted class method declaration before
		  Haxe substitutes concrete receiver type arguments at the call site.

		Why
		- Haxe permits `List<Int>.filter(Int -> Bool)`, while the shared Go method is
		  emitted as `filter(func(any) bool)`. Go function types are invariant, so the
		  otherwise valid typed callback needs a small representation bridge.

		How
		- Read the original instance or static field signature and leave anonymous or
		  dynamic calls alone because they do not have a shared nominal declaration.
	**/
	function emittedCallParamType(callee:TypedExpr, index:Int):Null<Type> {
		// Stored callables are recovered to the applied signature before invocation.
		// Only direct declaration calls still use their erased parameter ABI.
		if (isFunctionValueCall(callee) && !isGoImportExternCall(callee))
			return null;
		return switch (callee.expr) {
			case TField(_, FInstance(_, _, fieldRef)) | TField(_, FStatic(_, fieldRef)):
				callParamType(fieldRef.get().type, index);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				emittedCallParamType(inner, index);
			case _:
				null;
		};
	}

	/**
		What: Convert a callable to its declaration's physical storage signature.
		Why: Applied generic signatures differ from shared Go declarations, and
		wrapping an earlier projection would grow invocation depth at each crossing.
		How: Recover from the normalized source through the shared typed planner.
	**/
	function adaptErasedFunctionCallArg(expr:GoExpr, concreteType:Type, emittedType:Type):GoExpr {
		var source = GoType.parse(typeToGoType(concreteType));
		var target = GoType.parse(typeToGoType(emittedType));
		return source.functionCarrierSignature() != null
			&& target.functionCarrierSignature() != null ? valueRecovery.convert(expr, source, target) : expr;
	}

	/**
		What: Lowers one Haxe binary operation with representation-aware operands.
		Why: Go's operators do not preserve every Haxe rule: erased generic values can
		contain pointer-backed strings or non-comparable carriers, and direct interface
		equality can therefore return the wrong answer or panic.
		How: Keep statically typed operations native, select the established string/null/
		numeric paths, and route only erased equality through `hxrt.HaxeEqual`.
	**/
	function lowerBinop(op:Binop, left:TypedExpr, right:TypedExpr, resultType:Type):LoweredExpr {
		// A `Dynamic` element is a `Dynamic` operand, whatever type its use gave it.
		left = asDynamicOperand(left);
		right = asDynamicOperand(right);
		var leftLowered = lowerExpr(left);
		var rightLowered = lowerExpr(right);
		var leftStoredArrayElement = isSharedArrayElementExpr(left);
		var rightStoredArrayElement = isSharedArrayElementExpr(right);
		var stringMode = leftLowered.isStringLike || rightLowered.isStringLike || isStringType(left.t) || isStringType(right.t);
		var leftIsNull = isNullLiteralExpr(left) || isNilExpr(leftLowered.expr);
		var rightIsNull = isNullLiteralExpr(right) || isNilExpr(rightLowered.expr);
		var nullComparison = leftIsNull || rightIsNull;
		var impossiblePrimitiveNullComparison = nullComparison
			&& ((leftIsNull && isDefinitelyNonNullableType(right.t)) || (rightIsNull && isDefinitelyNonNullableType(left.t)));
		var optionalPrimitiveLocalNullComparison = nullComparison
			&& ((leftIsNull && isOptionalPrimitiveLocalExpr(right)) || (rightIsNull && isOptionalPrimitiveLocalExpr(left)));
		if (optionalPrimitiveLocalNullComparison) {
			if (leftIsNull) {
				var rawRight = lowerOptionalPrimitiveNilComparisonExpr(right);
				if (rawRight != null) {
					rightLowered = {expr: rawRight, isStringLike: rightLowered.isStringLike};
				}
			}
			if (rightIsNull) {
				var rawLeft = lowerOptionalPrimitiveNilComparisonExpr(left);
				if (rawLeft != null) {
					leftLowered = {expr: rawLeft, isStringLike: leftLowered.isStringLike};
				}
			}
		}
		var coerceNullableOperands = switch (op) {
			case OpEq | OpNotEq:
				false;
			case _:
				!nullComparison;
		};
		var leftExprForOperator = leftStoredArrayElement
			&& coerceNullableOperands ? coerceStoredArrayElementExpr(leftLowered.expr,
				left.t) : (coerceNullableOperands ? coerceNullablePrimitiveOperandForUse(leftLowered.expr, left) : leftLowered.expr);
		var rightExprForOperator = rightStoredArrayElement
			&& coerceNullableOperands ? coerceStoredArrayElementExpr(rightLowered.expr,
				right.t) : (coerceNullableOperands ? coerceNullablePrimitiveOperandForUse(rightLowered.expr, right) : rightLowered.expr);
		// Abstracts over String use String's pointer carrier without being String,
		// so equality must still compare contents when both sides use that carrier.
		var stringCarrierEquality = isEqualityBinop(op) && !nullComparison && !leftStoredArrayElement && !rightStoredArrayElement
			&& isStringCarrierType(left.t) && isStringCarrierType(right.t);
		var useStringEquality = stringCarrierEquality
			|| (stringMode && (!nullComparison || isStringType(left.t) || isStringType(right.t)));
		var typedStringOps = isStringType(left.t) && isStringType(right.t) && !leftStoredArrayElement && !rightStoredArrayElement;
		var typedStringEquality = typedStringOps || stringCarrierEquality;
		var equalityOp = isEqualityBinop(op);
		var storedArrayEquality = equalityOp && (leftStoredArrayElement || rightStoredArrayElement);
		var leftClass = classFromType(left.t);
		var rightClass = classFromType(right.t);
		// Different generated storage views can still name the same Haxe object.
		var mixedClassViews = leftClass != null
			&& rightClass != null
			&& hasGeneratedVirtualCarrier(leftClass)
			&& hasGeneratedVirtualCarrier(rightClass)
			&& typeToGoType(left.t) != typeToGoType(right.t);
		var erasedEquality = equalityOp
			&& !nullComparison
			&& (mixedClassViews || isAnonymousObjectType(left.t) || isAnonymousObjectType(right.t) || isAnyLikeType(left.t) || isAnyLikeType(right.t)
				|| (switch (Context.follow(left.t)) {
					case TFun(_, _): true;
					case _: false;
				}) || (switch (Context.follow(right.t)) {
					case TFun(_, _): true;
					case _: false;
				}));
		var anyNullComparison = nullComparison
			&& (isAnyLikeType(left.t) || isAnyLikeType(right.t) || isErasedFieldRead(left) || isErasedFieldRead(right));
		var floatMode = isFloatType(left.t) || isFloatType(right.t) || isFloatType(resultType) || isNullableFloatType(left.t)
			|| isNullableFloatType(right.t) || isNullableFloatType(resultType);
		var int32Mode = isInt32SemanticType(left.t, left.pos)
			|| isInt32SemanticType(right.t, right.pos)
			|| isInt32SemanticType(resultType, left.pos);
		if (floatMode) {
			int32Mode = false;
		}
		var leftNullableNumber = isErasedNullableNumberExpr(left);
		var rightNullableNumber = isErasedNullableNumberExpr(right);
		// Two null-capable operands need the both-null rule. In an Int comparison,
		// one null-capable operand next to an Int needs a nil check too. A Float
		// comparison with one such operand reads null as NaN instead.
		var nullableOrderedComparison = (leftNullableNumber && rightNullableNumber && (floatMode || int32Mode))
			|| (int32Mode
				&& ((leftNullableNumber && isInt32SemanticType(right.t)) || (rightNullableNumber && isInt32SemanticType(left.t))));
		// An operator with a `Dynamic` operand takes the run-time rules of `--interp`.
		var dynamicOperands = isDynamicOperand(left) || isDynamicOperand(right);
		var dynamicHelper = dynamicOperands ? dynamicBinopHelper(op) : null;

		return switch (op) {
			case OpAdd if (stringMode):
				var leftStringExpr = leftStoredArrayElement ? lowerSharedArrayElementStorageExpr(left) : leftLowered.expr;
				var rightStringExpr = rightStoredArrayElement ? lowerSharedArrayElementStorageExpr(right) : rightLowered.expr;
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent(typedStringOps ? "hxrt.StringConcatStringPtr" : "hxrt.StringConcatAny"),
						[leftStringExpr, rightStringExpr]),
					isStringLike: true
				};
			case _ if (dynamicHelper != null):
				{
					expr: lowerDynamicBinopExpr(op, left, leftLowered.expr, right, rightLowered.expr, resultType),
					isStringLike: false
				};
			case OpBoolAnd | OpBoolOr if (dynamicOperands):
				{
					expr: GoExpr.GoBinary(binopSymbol(op), isDynamicOperand(left) ? dynamicTruthExpr(leftLowered.expr) : leftExprForOperator,
						isDynamicOperand(right) ? dynamicTruthExpr(rightLowered.expr) : rightExprForOperator),
					isStringLike: false
				};
			case OpEq if (useStringEquality):
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent(typedStringEquality ? "hxrt.StringEqualStringPtr" : "hxrt.StringEqualAny"),
						[leftLowered.expr, rightLowered.expr]),
					isStringLike: false
				};
			case OpNotEq if (useStringEquality):
				{
					expr: GoExpr.GoUnary("!",
						GoExpr.GoCall(GoExpr.GoIdent(typedStringEquality ? "hxrt.StringEqualStringPtr" : "hxrt.StringEqualAny"),
							[leftLowered.expr, rightLowered.expr])),
					isStringLike: false
				};
			case OpLt if (typedStringOps):
				lowerOrderedStringComparison("<", leftLowered.expr, rightLowered.expr);
			case OpLte if (typedStringOps):
				lowerOrderedStringComparison("<=", leftLowered.expr, rightLowered.expr);
			case OpGt if (typedStringOps):
				lowerOrderedStringComparison(">", leftLowered.expr, rightLowered.expr);
			case OpGte if (typedStringOps):
				lowerOrderedStringComparison(">=", leftLowered.expr, rightLowered.expr);
			case OpEq if (impossiblePrimitiveNullComparison):
				{
					expr: GoExpr.GoBoolLiteral(false),
					isStringLike: false
				};
			case OpNotEq if (impossiblePrimitiveNullComparison):
				{
					expr: GoExpr.GoBoolLiteral(true),
					isStringLike: false
				};
			case OpEq if (anyNullComparison):
				if (leftIsNull && rightIsNull) {
					{
						expr: GoExpr.GoBoolLiteral(true),
						isStringLike: false
					};
				} else {
					var targetExpr = leftIsNull ? rightLowered.expr : leftLowered.expr;
					{
						expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnyEqualsNull"), [targetExpr]),
						isStringLike: false
					};
				}
			case OpNotEq if (anyNullComparison):
				if (leftIsNull && rightIsNull) {
					{
						expr: GoExpr.GoBoolLiteral(false),
						isStringLike: false
					};
				} else {
					var targetExpr = leftIsNull ? rightLowered.expr : leftLowered.expr;
					{
						expr: GoExpr.GoUnary("!", GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnyEqualsNull"), [targetExpr])),
						isStringLike: false
					};
				}
			case OpEq if (erasedEquality):
				requiresEqualitySurface = true;
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [leftLowered.expr, rightLowered.expr]),
					isStringLike: false
				};
			case OpNotEq if (erasedEquality):
				requiresEqualitySurface = true;
				{
					expr: GoExpr.GoUnary("!", GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [leftLowered.expr, rightLowered.expr])),
					isStringLike: false
				};
			case OpEq if (storedArrayEquality):
				requiresEqualitySurface = true;
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [leftLowered.expr, rightLowered.expr]),
					isStringLike: false
				};
			case OpNotEq if (storedArrayEquality):
				requiresEqualitySurface = true;
				{
					expr: GoExpr.GoUnary("!", GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [leftLowered.expr, rightLowered.expr])),
					isStringLike: false
				};
			case OpAdd | OpSub | OpMult | OpDiv if (floatMode):
				{
					expr: GoExpr.GoBinary(binopSymbol(op), floatOperandExpr(leftExprForOperator, left.t, left),
						floatOperandExpr(rightExprForOperator, right.t, right)),
					isStringLike: false
				};
			case OpMod if (floatMode):
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.FloatMod"), [
						floatOperandExpr(leftExprForOperator, left.t, left),
						floatOperandExpr(rightExprForOperator, right.t, right)
					]),
					isStringLike: false
				};
			case OpLt | OpLte | OpGt | OpGte if (nullableOrderedComparison):
				// Like the Float case below, a null-capable operand takes the plain
				// read, not the operator's `Null<Int>` coercion, which raises an
				// error on null.
				{
					expr: lowerNullableOrderedComparisonExpr(op,
						leftNullableNumber ? (leftStoredArrayElement ? leftExprForOperator : leftLowered.expr) : leftExprForOperator, leftNullableNumber,
						rightNullableNumber ? (rightStoredArrayElement ? rightExprForOperator : rightLowered.expr) : rightExprForOperator,
						rightNullableNumber, floatMode),
					isStringLike: false
				};
			case OpLt | OpLte | OpGt | OpGte if (floatMode):
				// The comparison reads `Null<Int>` storage itself (null compares
				// false), so it takes the plain read rather than the operator's
				// `Null<Int>` coercion, which raises an error on null.
				{
					expr: GoExpr.GoBinary(binopSymbol(op), floatComparisonOperandExpr(leftStoredArrayElement ? leftExprForOperator : leftLowered.expr, left),
						floatComparisonOperandExpr(rightStoredArrayElement ? rightExprForOperator : rightLowered.expr, right)),
					isStringLike: false
				};
			case OpEq | OpNotEq if (!nullComparison && isIntFloatMix(left.t, right.t)):
				{
					expr: GoExpr.GoBinary(binopSymbol(op), floatEqualityOperandExpr(leftLowered.expr, left, right),
						floatEqualityOperandExpr(rightLowered.expr, right, left)),
					isStringLike: false
				};
			case OpUShr if (int32Mode):
				var int32Left = coerceNullableIntOperandExpr(leftExprForOperator, left.t, left);
				var int32Right = coerceNullableIntOperandExpr(rightExprForOperator, right.t, right);
				{
					expr: lowerHaxeInt32BinopExpr(op, int32Left, int32Right),
					isStringLike: false
				};
			case OpAdd | OpSub | OpMult | OpMod | OpAnd | OpOr | OpXor | OpShl | OpShr if (int32Mode):
				var int32Left = coerceNullableIntOperandExpr(leftExprForOperator, left.t, left);
				var int32Right = coerceNullableIntOperandExpr(rightExprForOperator, right.t, right);
				{
					expr: lowerHaxeInt32BinopExpr(op, int32Left, int32Right),
					isStringLike: false
				};
			case OpUShr:
				var ushrInner = GoExpr.GoBinary(">>", GoExpr.GoCall(GoExpr.GoIdent("uint32"), [leftLowered.expr]),
					GoExpr.GoCall(GoExpr.GoIdent("uint"), [rightLowered.expr]));
				var ushrCast = scalarGoType(resultType) == "int32" ? "int32" : "int";
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent(ushrCast), [ushrInner]),
					isStringLike: false
				};
			case _:
				{
					expr: GoExpr.GoBinary(binopSymbol(op), leftExprForOperator, rightExprForOperator),
					isStringLike: isStringType(resultType)
				};
		};
	}

	function lowerOrderedStringComparison(comparisonOperator:String, left:GoExpr, right:GoExpr):LoweredExpr {
		return {
			expr: GoExpr.GoBinary(comparisonOperator, GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringCompareStringPtr"), [left, right]), GoExpr.GoIntLiteral(0)),
			isStringLike: false
		};
	}

	function lowerAssignOpExpr(op:Binop, leftExpr:GoExpr, rightExpr:GoExpr, leftType:Type, rightType:Type, ?sourcePos:haxe.macro.Expr.Position,
			?rightUsesErasedArrayStorage:Bool = false):GoExpr {
		var int32Operands = (isInt32SemanticType(leftType, sourcePos) || isInt32SemanticType(rightType, sourcePos))
			&& !isFloatType(leftType)
			&& !isFloatType(rightType)
			&& !isNullableFloatType(leftType)
			&& !isNullableFloatType(rightType);
		var floatOperands = isFloatType(leftType) || isNullableFloatType(leftType) || isFloatType(rightType) || isNullableFloatType(rightType);

		return switch (op) {
			case OpAssign:
				rightExpr;
			case OpAdd if (isStringType(leftType) || isStringType(rightType)):
				var typedStringOps = isStringType(leftType) && isStringType(rightType) && !rightUsesErasedArrayStorage;
				GoExpr.GoCall(GoExpr.GoIdent(typedStringOps ? "hxrt.StringConcatStringPtr" : "hxrt.StringConcatAny"), [leftExpr, rightExpr]);
			case _ if ((isDynamicCatchType(leftType) || isDynamicCatchType(rightType)) && dynamicBinopHelper(op) != null):
				// `d += 1` stores the run-time result; a typed target (`i += d`) reads it back as its own type.
				var helper = dynamicBinopHelper(op);
				dynamicOperatorResult(GoExpr.GoCall(GoExpr.GoIdent(helper.name), [
					dynamicOperandGoExpr(leftExpr, leftType),
					dynamicOperandGoExpr(rightExpr, rightType)
				]), helper.goType, leftType);
			case OpAdd | OpSub | OpMult | OpMod | OpAnd | OpOr | OpXor | OpShl | OpShr | OpUShr if (int32Operands):
				var int32Left = coerceNullableIntOperandExpr(leftExpr, leftType);
				var int32Right = coerceNullableIntOperandExpr(rightExpr, rightType);
				lowerHaxeInt32BinopExpr(op, int32Left, int32Right);
			case OpAdd | OpSub | OpMult | OpDiv if (floatOperands):
				GoExpr.GoBinary(binopSymbol(op), floatOperandExpr(leftExpr, leftType), floatOperandExpr(rightExpr, rightType));
			case OpMod if (floatOperands):
				GoExpr.GoCall(GoExpr.GoIdent("hxrt.FloatMod"), [floatOperandExpr(leftExpr, leftType), floatOperandExpr(rightExpr, rightType)]);
			case OpUShr:
				var ushrInner = GoExpr.GoBinary(">>", GoExpr.GoCall(GoExpr.GoIdent("uint32"), [leftExpr]), GoExpr.GoCall(GoExpr.GoIdent("uint"), [rightExpr]));
				var ushrCast = scalarGoType(leftType) == "int32" ? "int32" : "int";
				GoExpr.GoCall(GoExpr.GoIdent(ushrCast), [ushrInner]);
			case _:
				GoExpr.GoBinary(binopSymbol(op), leftExpr, rightExpr);
		};
	}

	/**
		Why: `Binop` has a recursive `OpAssignOp` constructor, so direct enum equality
		is unsafe and Haxe 4.3.7 warns even when comparing argument-free cases.

		What: identifies the exact addition operator used by string-specialization
		guards without comparing enum values.

		How: use typed pattern matching so a future parameterized operator cannot be
		mistaken for `OpAdd`.
	**/
	function isAdditionBinop(op:Binop):Bool {
		return switch (op) {
			case OpAdd: true;
			case _: false;
		};
	}

	/**
		Why: equality specialization needs the same safe handling as addition because
		`Binop` contains an argument-carrying constructor.

		What: identifies the two equality operators used by erased-value lowering.

		How: match only `OpEq` and `OpNotEq`; all other operators return false.
	**/
	function isEqualityBinop(op:Binop):Bool {
		return switch (op) {
			case OpEq | OpNotEq: true;
			case _: false;
		};
	}

	function lowerHaxeInt32BinopExpr(op:Binop, leftExpr:GoExpr, rightExpr:GoExpr):GoExpr {
		return GoExprOperatorOps.lowerHaxeInt32BinopExpr(op, leftExpr, rightExpr);
	}

	function coerceNullableIntOperandExpr(expr:GoExpr, operandType:Type, ?operand:TypedExpr):GoExpr {
		if (!isNullableIntType(operandType)) {
			return expr;
		}
		if (operand != null && (exprUsesNarrowedPrimitiveStorage(operand) || nonNullPrimitiveExprGoType(operand) != null)) {
			return expr;
		}
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [expr]);
	}

	/**
		What: Gives a binary operator (other than `==` and `!=`) a typed operand
		when the operand is a `Null<Int>` or `Null<Bool>` value held in Go `any`.
		A `Null<Float>` operand is returned unchanged.
		Why: A null `Null<Float>` must raise an error in arithmetic but compare as
		`false`, so its read depends on the operator. Reading it here as well
		would read the storage twice.
		How: The operator reads a `Null<Float>` itself: arithmetic through
		`floatOperandExpr`, ordered comparisons through
		`floatComparisonOperandExpr`. A Float ordered comparison does not use
		this read for a `Null<Int>` either, because null compares `false` there.
	**/
	function coerceNullablePrimitiveOperandForUse(expr:GoExpr, operand:TypedExpr):GoExpr {
		if (!isNullablePrimitiveType(operand.t)) {
			return expr;
		}
		if (isNullableIntType(operand.t)) {
			return coerceNullableIntOperandExpr(expr, operand.t, operand);
		}
		if (isNullableBoolType(operand.t)) {
			if (exprUsesNarrowedPrimitiveStorage(operand) || nonNullPrimitiveExprGoType(operand) != null) {
				return expr;
			}
			return lowerNilSafeTypeAssertExpr(expr, "bool");
		}
		return expr;
	}

	function shouldForceAnyCoerce(fromType:Type, toType:Type):Bool {
		if (!isNullablePrimitiveType(fromType) || isNullablePrimitiveType(toType)) {
			return false;
		}
		return typeToGoType(toType) != "any";
	}

	/**
		What: Reports whether an `Int` (or `Null<Int>`) value enters a `Float` (or
		`Null<Float>`) slot. An abstract over Int counts as an Int value, and an
		abstract over Float as a Float slot (haxe_go-gjqe).
		Why: Haxe unifies Int with Float implicitly. The typed AST keeps the value's
		Int type and adds no cast node, so only the slot's expected type shows that
		Go needs a `float64` conversion. Go never converts `int` to `float64` by
		itself. Haxe stores an abstract's value as its underlying type, so an
		abstract over Int entering a Float slot (`var f:Float = count`) and an Int
		entering an abstract over Float (`var m:Meters = 7`) need the same
		conversion.
		How: Compare the Haxe types only (`GoTypeMapper.isIntType` and
		`isFloatType`, which follow abstracts to their underlying types). Both
		predicates follow `Null<T>`, so nullable values and slots are included; they
		do not map types to Go, so the check has no side effects at the many
		boundaries that call it.
	**/
	function isIntToFloatWidening(sourceType:Type, targetType:Type):Bool {
		return isFloatType(targetType) && isIntType(sourceType);
	}

	/**
		What: Finds the Int value that the typer presents as a Float: the value
		behind an unsafe `cast` it inserted, or the Int literal behind a Float
		constant spelled as a whole number.
		Why: Haxe adds `cast value` (with no target type) when it inlines a call
		with a Float parameter or types a structure field against a Float field.
		For a field initializer such as `var rate:Null<Float> = 2` it instead
		rewrites the literal as the Float constant `2`, which Go reads as an
		untyped integer constant: a declared float64 slot converts it, but `any`
		storage (a `Null<Float>` field) would hold a Go `int`. Seeing the Int value
		lets the receiving slot decide how the constant is written, so
		already-correct output keeps its plain constants.
		An enum abstract constant such as `Level.High` is typed as `cast 3` to
		the abstract; its value is that Int, so a Float slot can still write the
		constant `3.0`.
		How: Match a direct `TCast(value, null)` from Int to Float, or a Float
		constant whose text is exactly a 32-bit Int, which becomes that Int
		literal. An unsafe cast of an Int to an abstract over Int is looked
		through. Return the expression itself otherwise.
	**/
	function implicitIntToFloatSource(source:TypedExpr):TypedExpr {
		return switch (source.expr) {
			case TCast(inner, null) if (isIntToFloatWidening(inner.t, source.t)): inner;
			case TCast(inner,
				null) if (GoTypeMapper.isScalarAbstractType(source.t)
					&& isIntType(source.t)
					&& isIntType(inner.t)): implicitIntToFloatSource(inner);
			case TConst(TFloat(text)) if (isFloatType(source.t)): wholeFloatConstantAsInt(source, text);
			case _: source;
		};
	}

	/** Retypes a Float constant spelled as a 32-bit Int (`2`) as that Int literal; returns `source` otherwise. */
	function wholeFloatConstantAsInt(source:TypedExpr, text:String):TypedExpr {
		var whole = Std.parseInt(text);
		if (whole == null || Std.string(whole) != text) {
			return source;
		}
		return {expr: TConst(TInt(whole)), pos: source.pos, t: intType()};
	}

	/**
		What: Lowers an Int value that enters a Float slot, returning null when the
		value is not an Int or the slot is not a Float. Abstracts over Int and
		Float count as Int values and Float slots (see `isIntToFloatWidening`).
		Why: This is the one conversion point for every typed slot that receives a
		value: returns, assignments, locals, call and constructor arguments,
		collection writes, structure fields, value branches and casts. Without it
		Go rejects `int` where `float64` is required, or an erased slot stores an
		`int` that a later `float64` read rejects at run time.
		How: Lower the value at its own Int type first, so existing storage recovery
		(for example an erased Array element) still applies, then widen it with
		`widenIntToFloat`. A `Null<Float>` slot (also `Null<T>` of an abstract over
		Float) keeps null. Pass `declaredStorage` only when the destination is
		declared with an explicit Go type (a return, a plain assignment, a typed
		parameter): Go converts an untyped Int constant there, so the constant
		stays as written. Otherwise (`:=` and `any` storage) a constant becomes a
		Float constant. An abstract over Int or Float is stored as Go `int` or
		`float64` like its underlying type (haxe_go-5yxq), so it takes the same
		path as an Int value or a Float slot.
	**/
	function lowerIntToFloatSlot(source:TypedExpr, targetType:Type, ?declaredStorage:Type):Null<LoweredExprWithPrefix> {
		var value = implicitIntToFloatSource(source);
		if (!isIntToFloatWidening(value.t, targetType)) {
			return null;
		}
		if (isNullablePrimitiveType(targetType)) {
			var stored = lowerExprWithExpectedUpcast(value, value.t);
			var erased = isNullablePrimitiveType(value.t) && nonNullPrimitiveExprGoType(value) == null;
			return {prefix: stored.prefix, expr: widenIntToFloat(stored.expr, erased, true, false), isStringLike: false};
		}
		var intType = Context.follow(value.t);
		var lowered = lowerExprWithExpectedUpcast(value, intType);
		var erased = !isSharedArrayElementExpr(value)
			&& nonNullPrimitiveExprGoType(value) == null
			&& (exprBackedByAny(value) || shouldForceAnyCoerce(value.t, intType));
		var typedSlot = declaredStorage != null && isFloatType(declaredStorage) && !isNullablePrimitiveType(declaredStorage);
		return {prefix: lowered.prefix, expr: widenIntToFloat(lowered.expr, erased, false, typedSlot), isStringLike: false};
	}

	/**
		What: Converts one lowered Int value to the Go storage of a Float slot.
		Why: Keeping the conversion rules in one place keeps every slot consistent:
		which values need `float64(...)`, how null is handled and how constants
		are written.
		How: An erased value (Go `any`) is first recovered with
		`hxrt.IntFromNullableAny`, which raises Haxe's null error like an Int slot
		does. A `Null<Float>` slot keeps null instead. A typed Int value gets
		`float64(...)`. An Int constant stays an untyped Go constant only in a
		declared float64 slot (`typedSlot`); elsewhere it becomes a Float constant
		such as `1.0`, so `:=` and `any` storage hold a float64.
	**/
	function widenIntToFloat(value:GoExpr, erased:Bool, nullableSlot:Bool, typedSlot:Bool):GoExpr {
		if (erased) {
			if (!nullableSlot) {
				return GoExpr.GoCall(GoExpr.GoIdent("float64"), [GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [value])]);
			}
			var valueName = freshTempName("hx_value");
			return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], ["any"], [
				GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, GoExpr.GoIdent(valueName), GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
				GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("float64"), [
					GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [GoExpr.GoIdent(valueName)])
				]))
			]), [value]);
		}
		var constant = intConstantText(value);
		if (constant != null) {
			return typedSlot && !nullableSlot ? value : GoExpr.GoFloatLiteral(constant + ".0");
		}
		return GoExpr.GoCall(GoExpr.GoIdent("float64"), [value]);
	}

	/** Returns the decimal text of an Int constant (`7`, `-7`), or null for other expressions. */
	function intConstantText(value:GoExpr):Null<String> {
		return switch (value) {
			case GoIntLiteral(number): Std.string(number);
			case GoUnary(op, GoIntLiteral(number)) if (op == GoUnaryOperator.Negate): "-" + number;
			case _: null;
		};
	}

	/**
		What: Reports whether Haxe types a value as `Dynamic` or `Any`, so that
		only its run-time value says what it holds.
		Why: Such a value can enter an Int, Float, Bool or String slot with no
		cast from the typer, and `lowerDynamicSlotExpr` must convert it there.
		Typed values (also `Null<T>` and type parameters, which are Go `any`
		too) keep their own recovery, so their generated Go does not change.
		How: Follow the type to `Dynamic`, or to the `Any` abstract.
	**/
	function isDynamicValueType(type:Type):Bool {
		return isDynamicCatchType(type) || switch (Context.follow(type)) {
			case TAbstract(abstractRef, _): var abstractType = abstractRef.get(); abstractType.pack.length == 0 && abstractType.name == "Any";
			case _: false;
		};
	}

	/**
		What: Converts a `Dynamic` value (see `isDynamicValueType`) for an Int,
		Float, Bool or String slot, or a `Null<Float>` or `Null<Bool>` slot.
		Returns null for every other slot, which keeps its own recovery.
		Why: Haxe adds no conversion when a `Dynamic` value enters a typed slot,
		and `--interp` keeps the value unchanged. haxe.go asserted the Go `any`
		to `float64` or `bool`, so an Int in a Float slot (`var f:Float = d`
		with `d = 3`) stopped the program with a Go panic that Haxe `try`/`catch`
		cannot handle, and the general String conversion turned null into the
		text "null".
		How: Call the slot helpers of `runtime/hxrt/dynamic_ops.go` (see
		`DynamicToFloatSlot` there) and `hxrt.DynamicToString`, which
		`runtime/hxrt/string.go` owns so that baseline std code (the Map key
		bridges) does not need the `dynamic_ops` slice: an Int becomes a Float,
		null stays null in `Null<Float>`, `Null<Bool>` and String slots, and a
		value that the slot cannot hold raises a Haxe error. An Int slot keeps
		`hxrt.IntFromNullableAny`, and a `Null<Int>` slot keeps the value. A
		value that this function already converted for the same slot is
		returned unchanged, because a value can pass more than one boundary
		(an Array element read, then its local).
	**/
	function lowerDynamicSlotExpr(expr:GoExpr, slotType:Type):Null<GoExpr> {
		var helper = dynamicSlotHelper(slotType);
		if (helper == null)
			return null;
		return switch (expr) {
			case GoCall(GoIdent(name), [_]) if (name == helper): expr;
			case _: GoExpr.GoCall(GoExpr.GoIdent(helper), [expr]);
		};
	}

	/** The runtime helper that `lowerDynamicSlotExpr` calls for `slotType`, or null. */
	function dynamicSlotHelper(slotType:Type):Null<String> {
		if (isNullableFloatType(slotType))
			return "hxrt.DynamicToNullableFloat";
		if (isNullableBoolType(slotType))
			return "hxrt.DynamicToNullableBool";
		if (isNullablePrimitiveType(slotType))
			return null;
		if (isIntType(slotType) && typeToGoType(slotType) == "int")
			return "hxrt.IntFromNullableAny";
		if (isFloatType(slotType))
			return "hxrt.DynamicToFloatSlot";
		if (isBoolType(slotType))
			return "hxrt.DynamicToBool";
		if (isStringType(slotType) && typeToGoType(slotType) == "*string")
			return "hxrt.DynamicToString";
		return null;
	}

	/**
		What: Converts a Go `any` value for a Float or `Null<Float>` slot when the
		value's static type does not prove that it holds a Go float64: a type
		parameter or another erased type. Returns null when the slot is not a
		Float, or when the static type (Float, an abstract over Float, or
		`Null<T>` of either) proves the storage.
		Why: Haxe adds no conversion when `cast value` reads a type parameter
		holding an Int as a Float. `--interp` keeps that Int and reads it as a
		Float. A Go `.(float64)` assertion stopped the program with a panic that
		Haxe `try`/`catch` cannot handle (haxe_go-gjqe). Every Int that enters a
		Float or `Null<Float>` slot, also one of an abstract over Float, is
		converted when it is written (see `lowerIntToFloatSlot` and
		`lowerDynamicSlotExpr`), so those reads keep the plain assertion and pay
		no type switch.
		How: Use the `Dynamic` slot helpers through `lowerDynamicSlotExpr`:
		`hxrt.DynamicToFloatSlot` reads a float64 or an Int (null reads as 0, as
		the plain assertion did), and `hxrt.DynamicToNullableFloat` keeps null.
		Any other value raises a catchable Haxe error.
	**/
	function lowerUnprovenFloatRead(expr:GoExpr, fromType:Type, slotType:Type):Null<GoExpr> {
		if (isFloatType(fromType) || !isFloatType(slotType)) {
			return null;
		}
		return lowerDynamicSlotExpr(expr, slotType);
	}

	function coerceAnyExprToType(expr:GoExpr, fromType:Type, toType:Type, ?fromAnyOverride:Bool = false):GoExpr {
		// An Int value entering a Float slot was already recovered and converted by
		// lowerIntToFloatSlot; recovering it again as an erased float64 would be wrong.
		if (isIntToFloatWidening(fromType, toType)) {
			return expr;
		}
		if (isDynamicValueType(fromType)) {
			var converted = lowerDynamicSlotExpr(expr, toType);
			if (converted != null)
				return converted;
		}
		if (isAnonymousObjectType(toType) && (fromAnyOverride || typeToGoType(fromType) == "any"))
			return structuralObjectLowering.recover(expr, toType);
		var fromGoType = typeToGoType(fromType);
		var toGoType = typeToGoType(toType);
		if ((!fromAnyOverride && fromGoType != "any") || toGoType == "any") {
			return expr;
		}
		// A nullable primitive destination uses `any` storage so Go nil can survive.
		// Non-null primitive destinations still use nil-safe coercion below.
		if (isNullablePrimitiveType(toType)) {
			return expr;
		}
		if (isIntType(toType) || isHaxeInt32Type(toType)) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [expr]);
		}
		if (isFloatType(toType) || isNullableFloatType(toType)) {
			var unprovenRead = lowerUnprovenFloatRead(expr, fromType, toType);
			return unprovenRead != null ? unprovenRead : lowerNilSafeTypeAssertExpr(expr, "float64");
		}
		if (isBoolType(toType) || isNullableBoolType(toType)) {
			return lowerNilSafeTypeAssertExpr(expr, "bool");
		}
		if (isStringType(toType)) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [expr]);
		}
		// Reference destinations need real typed storage too. In particular, class
		// recovery retains the canonical subclass rather than asserting its base pointer.
		return recoverStoredGoValue(expr, GoType.parse(toGoType));
	}

	/**
		What: Recovers one statically known value from the portable Array's erased,
		nil-capable element storage.
		Why: Generic `any -> String` conversion would turn a stored nil into the text
		`"null"`, and leaving class/interface elements erased would produce invalid Go
		selectors. Array reads need assertions, not general Dynamic conversion.
		How: Read Float and `Null<Float>` elements through `lowerErasedFloatRead`, since
		an element written through `Dynamic` (or parsed from JSON) can be an Int.
		Preserve other nullable primitives as `any`, use the existing numeric/bool
		coercions when a concrete scalar is required, and nil-safely assert every other
		concrete Go type.
	**/
	function coerceStoredArrayElementExpr(expr:GoExpr, targetType:Type):GoExpr {
		final floatRead = lowerErasedFloatRead(expr, targetType);
		if (floatRead != null) {
			return floatRead;
		}
		if (isNullablePrimitiveType(targetType)) {
			return expr;
		}
		if (isIntType(targetType) || isHaxeInt32Type(targetType)) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [expr]);
		}
		if (isFloatType(targetType)) {
			return lowerNilSafeTypeAssertExpr(expr, "float64");
		}
		if (isBoolType(targetType)) {
			return lowerNilSafeTypeAssertExpr(expr, "bool");
		}
		if (typeToGoType(targetType) == "any") {
			return expr;
		}
		return lowerNullableAwareTypeAssertExpr(expr, targetType);
	}

	/**
		What: Restores Haxe string semantics after indexing a native Go string slice.
		Why: `go.NativeStringSlice` stores `string` values for exact `[]string`
		extern compatibility, while ordinary Haxe expressions consume `*string`.
		How: Normalize only an index whose receiver is the explicit native-slice
		boundary with a statically known String element.
	**/
	function normalizeNativeSliceElementRead(target:TypedExpr, indexed:GoExpr):GoExpr {
		return isNativeStringSliceType(target.t) ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [indexed]) : indexed;
	}

	function wrapInt32Expr(expr:GoExpr):GoExpr {
		return GoExprOperatorOps.wrapInt32Expr(expr);
	}

	/**
		What: The `float64` operand of a Float `+`, `-`, `*`, `/` or `%`, in a
		binary operation or a compound assignment. An Int operand becomes
		`float64(...)`.
		Why: A `Null<Float>` operand is Go `any`. Arithmetic on a null
		`Null<Float>` raises an error in `--interp`, neko and python, so its read
		must not turn null into `0`. An operand of an abstract over Int
		(`price * count` with `abstract Count(Int)`) is a Go `int` like an Int.
		How: Keep an operand already proven non-null (a narrowed local or a
		non-null fact). Otherwise read the storage with
		`nullableNumericStorageRead`, the read of `++`, `--` and unary `-`.
	**/
	function floatOperandExpr(expr:GoExpr, operandType:Type, ?operand:TypedExpr):GoExpr {
		if (isNullableFloatType(operandType)) {
			if (operand != null && (exprUsesNarrowedPrimitiveStorage(operand) || nonNullPrimitiveExprGoType(operand) != null)) {
				return expr;
			}
			return nullableNumericStorageRead(expr, operandType);
		}
		return GoExprOperatorOps.floatOperandExpr(expr, isFloatType(operandType));
	}

	/**
		What: The `float64` operand of a Float `<`, `<=`, `>` or `>=`. A
		`Null<Float>` or `Null<Int>` operand is read with null as NaN, and an
		Int operand becomes `float64(...)`. Float operands and Int constants are
		returned unchanged.
		Why: Haxe types a comparison of a Float with an Int as Float, and Go
		compares only operands of one type. `--interp`, neko and the JVM target
		give `false` for an ordered comparison with one null operand and raise
		no error. Go gives `false` for every ordered comparison with NaN, so the
		comparison stays one Go operator and both operands still run in source
		order. Two operands that can both be null take
		`lowerNullableOrderedComparisonExpr` instead.
		How: Keep an operand already proven non-null (a narrowed local or a
		non-null fact). Otherwise read nullable storage with
		`lowerNilNaNFloatAssertExpr`. Go converts an untyped Int constant to
		`float64` itself, so a constant stays as written.
	**/
	function floatComparisonOperandExpr(expr:GoExpr, operand:TypedExpr):GoExpr {
		if (isErasedNullablePrimitiveExpr(operand)) {
			if (isNullableFloatType(operand.t)) {
				return lowerNilNaNFloatAssertExpr(expr);
			}
			if (isNullableIntType(operand.t)) {
				return lowerNilNaNFloatAssertExpr(expr, true);
			}
		}
		if (isInt32SemanticType(operand.t) && intConstantText(expr) == null) {
			return GoExpr.GoCall(GoExpr.GoIdent("float64"), [expr]);
		}
		return expr;
	}

	/**
		What: Reports whether one operand is an Int (`Int`, `UInt`, `haxe.Int32`
		or `Null<Int>`) and the other a Float or `Null<Float>`.
		Why: Haxe types `==` and `!=` between them as Float, so the Int operand
		must be converted before Go compares the two values.
		How: Compare the Haxe types only; both predicates follow `Null<T>`.
	**/
	function isIntFloatMix(leftType:Type, rightType:Type):Bool {
		return (isInt32SemanticType(leftType) && isFloatType(rightType)) || (isFloatType(leftType) && isInt32SemanticType(rightType));
	}

	/**
		What: One operand of `==` or `!=` between a Float and an Int. The Int
		operand is converted to Float; the Float operand is returned unchanged.
		Why: Go rejects `float64 == int`. A `Null<Float>` or `Null<Int>` operand
		is Go `any`, and Go compares `any` values by type and value, so a
		`float64` never equals an `int` there: `Null<Float>` 2.0 compared with
		the constant `2` was `false`. Haxe compares the numbers, and two nulls
		are equal.
		How: Convert the Int operand as an Int value entering a Float slot
		(`widenIntToFloat`). An erased `Null<Int>` stays nil or becomes a
		`float64` in `any`. An Int constant compared with `any` becomes a Float
		constant such as `2.0`; compared with a typed `float64` it stays as
		written.
	**/
	function floatEqualityOperandExpr(expr:GoExpr, operand:TypedExpr, other:TypedExpr):GoExpr {
		if (!isInt32SemanticType(operand.t)) {
			return expr;
		}
		var erased = isErasedNullablePrimitiveExpr(operand);
		return widenIntToFloat(expr, erased, erased, !isErasedNullablePrimitiveExpr(other));
	}

	/** Reports whether a `Null<T>` primitive operand is read from Go `any` storage, not from a narrowed or non-null local. */
	function isErasedNullablePrimitiveExpr(operand:TypedExpr):Bool {
		return isNullablePrimitiveType(operand.t)
			&& !exprUsesNarrowedPrimitiveStorage(operand)
			&& nonNullPrimitiveExprGoType(operand) == null;
	}

	/** Reports whether an operand is a `Null<Int>` or `Null<Float>` read from Go `any` storage, so it can be null. */
	function isErasedNullableNumberExpr(operand:TypedExpr):Bool {
		return (isNullableIntType(operand.t) || isNullableFloatType(operand.t)) && isErasedNullablePrimitiveExpr(operand);
	}

	/**
		What: An ordered comparison (`<`, `<=`, `>` or `>=`) with a `Null<Int>`
		or `Null<Float>` operand that can be null: two such operands, or (in an
		Int comparison) one such operand next to an Int. It becomes a call such
		as `hxrt.NullableIntLess(n, 1)` or `hxrt.NullableIntsLessEqual(a, b)`.
		Why: `--interp` and neko give `false` when exactly one operand is null,
		and raise no error. When both operands are null, `<=` and `>=` give
		`true` and `<` and `>` give `false`. The NaN read of a Float comparison
		(`floatComparisonOperandExpr`) gives `false` for both nulls, and an Int
		comparison has no NaN, so `hxrt.IntFromNullableAny` raised an error.
		How: Pass both operands as arguments, so each runs once and in source
		order, to the `runtime/hxrt/nullable_compare.go` helper for this
		operator and operand shape (`nullableOrderedComparisonHelper`). The
		helpers are small enough for the Go compiler to inline, and using one
		packages the `nullable_compare` runtime slice. Comparisons whose operands
		cannot be null never reach this function and keep the Go operator.
	**/
	function lowerNullableOrderedComparisonExpr(op:Binop, left:GoExpr, leftNullable:Bool, right:GoExpr, rightNullable:Bool, floatMode:Bool):GoExpr {
		var operatorName = switch (op) {
			case OpLt: "Less";
			case OpLte: "LessEqual";
			case OpGt: "Greater";
			case _: "GreaterEqual";
		};
		return GoExpr.GoCall(GoExpr.GoIdent(nullableOrderedComparisonHelper(operatorName, leftNullable, rightNullable, floatMode)), [left, right]);
	}

	/**
		What: The name of the `hxrt` helper for one nullable ordered comparison.
		Why: The generated call and the runtime-slice check
		(`NULLABLE_ORDERED_COMPARISON_HELPERS`) must name the same functions.
		How: Two nullable operands in a Float comparison use `NullableFloats*`,
		two in an Int comparison `NullableInts*`, a nullable left operand next to
		an Int `NullableInt*`, and an Int next to a nullable right operand
		`Int*Nullable`.
	**/
	static function nullableOrderedComparisonHelper(operatorName:String, leftNullable:Bool, rightNullable:Bool, floatMode:Bool):String {
		return "hxrt." + (if (floatMode) {
			"NullableFloats" + operatorName;
		} else if (leftNullable && rightNullable) {
			"NullableInts" + operatorName;
		} else if (leftNullable) {
			"NullableInt" + operatorName;
		} else {
			"Int" + operatorName + "Nullable";
		});
	}

	/** Every helper `lowerNullableOrderedComparisonExpr` can call; any of them requires the `nullable_compare` runtime slice. */
	static final NULLABLE_ORDERED_COMPARISON_HELPERS:Array<String> = [
		for (operatorName in ["Less", "LessEqual", "Greater", "GreaterEqual"])
			for (shape in [
				[true, true, true],
				[true, true, false],
				[true, false, false],
				[false, true, false]
			])
				nullableOrderedComparisonHelper(operatorName, shape[0], shape[1], shape[2])
	];

	/**
		What: Whether an operand is a `Dynamic` value, whose operators Haxe
		resolves from the value it holds at run time.
		Why: A `Dynamic` value is Go `any`, and Go defines no operators on `any`.
		`Null<T>` values, type parameters and `Any` are also `any` in Go, but
		they keep their own lowerings: Haxe does not type operators on them as
		`Dynamic` operations. A read of an index of a `Dynamic` value, and a
		field or call result of one, is a `Dynamic` operand whatever type its use
		gave it (see `dynamicIndexOperand`).
		How: Follow the Haxe type to `Dynamic`, or recognize the `Dynamic`
		element.
	**/
	function isDynamicOperand(expr:TypedExpr):Bool {
		return isDynamicCatchType(expr.t) || dynamicIndexOperand(expr) != null;
	}

	/** Every `runtime/hxrt/dynamic_ops.go` helper that lowered code can call; any of them requires the `dynamic_ops` runtime slice. */
	static final DYNAMIC_OPERATOR_HELPERS:Array<String> = [
		"hxrt.DynamicAdd",
		"hxrt.DynamicSub",
		"hxrt.DynamicMul",
		"hxrt.DynamicDiv",
		"hxrt.DynamicMod",
		"hxrt.DynamicAnd",
		"hxrt.DynamicOr",
		"hxrt.DynamicXor",
		"hxrt.DynamicShl",
		"hxrt.DynamicShr",
		"hxrt.DynamicUShr",
		"hxrt.DynamicNeg",
		"hxrt.DynamicComplement",
		"hxrt.DynamicIsTrue",
		"hxrt.DynamicNot",
		"hxrt.DynamicToFloat",
		"hxrt.DynamicLess",
		"hxrt.DynamicLessEqual",
		"hxrt.DynamicGreater",
		"hxrt.DynamicGreaterEqual",
		"hxrt.DynamicIndexGet",
		"hxrt.DynamicIndexSet",
		"hxrt.DynamicToFloatSlot",
		"hxrt.DynamicToNullableFloat",
		"hxrt.DynamicToBool",
		"hxrt.DynamicToNullableBool",
		"hxrt.DynamicFieldReceiver"
	];

	/**
		What: The `runtime/hxrt/dynamic_ops.go` helper for one binary operator
		with a `Dynamic` operand, and the Go type that the helper returns.
		Why: Arithmetic keeps the run-time Int or Float of its result (`any`), a
		division is always a Float, bitwise and shift operators always give an
		Int, and comparisons give a Bool.
		How: `==`, `!=`, `&&`, `||` and assignments have no helper here: equality
		already uses `hxrt.HaxeEqual` or the String equality, and `&&`/`||` read
		each `Dynamic` operand with `dynamicTruthExpr`.
	**/
	static function dynamicBinopHelper(op:Binop):Null<{name:String, goType:String}> {
		return switch (op) {
			case OpAdd: {name: "hxrt.DynamicAdd", goType: "any"};
			case OpSub: {name: "hxrt.DynamicSub", goType: "any"};
			case OpMult: {name: "hxrt.DynamicMul", goType: "any"};
			case OpDiv: {name: "hxrt.DynamicDiv", goType: "float64"};
			case OpMod: {name: "hxrt.DynamicMod", goType: "any"};
			case OpAnd: {name: "hxrt.DynamicAnd", goType: "int"};
			case OpOr: {name: "hxrt.DynamicOr", goType: "int"};
			case OpXor: {name: "hxrt.DynamicXor", goType: "int"};
			case OpShl: {name: "hxrt.DynamicShl", goType: "int"};
			case OpShr: {name: "hxrt.DynamicShr", goType: "int"};
			case OpUShr: {name: "hxrt.DynamicUShr", goType: "int"};
			case OpLt: {name: "hxrt.DynamicLess", goType: "bool"};
			case OpLte: {name: "hxrt.DynamicLessEqual", goType: "bool"};
			case OpGt: {name: "hxrt.DynamicGreater", goType: "bool"};
			case OpGte: {name: "hxrt.DynamicGreaterEqual", goType: "bool"};
			case _: null;
		};
	}

	/**
		What: Converts the result of a `Dynamic` operator helper to the Go type of
		the Haxe expression.
		Why: Haxe types `d + 1` as `Dynamic` but `d - 1`, `-d` and a local's
		`d++` as Float, and `~d` as Int, while the helper returns the run-time
		value. A Float-typed result may hold an Int (`--interp` keeps `7 - 1` an
		Int), which Go reads as the same number.
		How: Keep the helper's value when the Go types match or the expression is
		`Dynamic`; read a Float with `hxrt.DynamicToFloat`, an Int with
		`hxrt.IntFromNullableAny`, and any other type with the ordinary `any`
		recovery.
	**/
	function dynamicOperatorResult(call:GoExpr, callGoType:String, resultType:Type):GoExpr {
		var resultGoType = typeToGoType(resultType);
		if (resultGoType == callGoType || resultGoType == "any")
			return call;
		if (callGoType == "int" && resultGoType == "float64")
			return GoExpr.GoCall(GoExpr.GoIdent("float64"), [call]);
		if (callGoType != "any")
			return call;
		if (resultGoType == "float64")
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicToFloat"), [call]);
		if (resultGoType == "int")
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [call]);
		return coerceAnyExprToType(call, resultType, resultType, true);
	}

	/**
		What: One operand of a `Dynamic` operator helper.
		Why: The helper reads the Go type that the operand holds, and Go stores an
		untyped whole-number constant in `any` as an `int`. A Float constant
		written without a fraction must stay a Float.
		How: Convert such a constant with `float64(...)`; pass every other
		operand as it is.
	**/
	function dynamicOperandExpr(lowered:GoExpr, operand:TypedExpr):GoExpr {
		return dynamicOperandGoExpr(lowered, operand.t);
	}

	/** `dynamicOperandExpr` for an operand known only by its Haxe type. */
	function dynamicOperandGoExpr(lowered:GoExpr, operandType:Type):GoExpr {
		if (!isFloatType(operandType))
			return lowered;
		return switch (lowered) {
			case GoIntLiteral(_): GoExpr.GoCall(GoExpr.GoIdent("float64"), [lowered]);
			case GoFloatLiteral(text) if (!~/[.eE]/.match(text)): GoExpr.GoCall(GoExpr.GoIdent("float64"), [lowered]);
			case _: lowered;
		};
	}

	/** Reads a `Dynamic` operand as a condition: true only for the Bool `true`. */
	function dynamicTruthExpr(lowered:GoExpr):GoExpr {
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicIsTrue"), [lowered]);
	}

	/**
		What: Lowers a binary operator with a `Dynamic` operand to its
		`runtime/hxrt/dynamic_ops.go` helper.
		Why: Haxe evaluates the left operand before the right one. Go evaluates
		the arguments of a call left to right only relative to other calls: it
		may read a plain variable argument after a later argument's call, so in
		`y - (y = 3)` Go would read the new `y`.
		How: Pass both operands as arguments. When the left argument is not a
		call or a constant and the right operand can change it
		(`dynamicLeftNeedsCapture`), read the left operand into a temporary first.
	**/
	function lowerDynamicBinopExpr(op:Binop, left:TypedExpr, leftExpr:GoExpr, right:TypedExpr, rightExpr:GoExpr, resultType:Type):GoExpr {
		var helper = dynamicBinopHelper(op);
		var leftArg = dynamicOperandExpr(leftExpr, left);
		var rightArg = dynamicOperandExpr(rightExpr, right);
		if (!dynamicLeftNeedsCapture(left, leftArg, right))
			return dynamicOperatorResult(GoExpr.GoCall(GoExpr.GoIdent(helper.name), [leftArg, rightArg]), helper.goType, resultType);
		var leftName = freshTempName("hx_dynamic_left");
		var result = dynamicOperatorResult(GoExpr.GoCall(GoExpr.GoIdent(helper.name), [GoExpr.GoIdent(leftName), rightArg]), helper.goType, resultType);
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([], [typeToGoType(resultType)], [GoStmt.GoVarDecl(leftName, null, leftArg, true), GoStmt.GoReturn(result)]),
			[]);
	}

	/**
		What: Whether the left operand of a `Dynamic` operator must be read
		before the right operand runs.
		Why: See `lowerDynamicBinopExpr`. A call or a constant keeps its place in
		Go; a variable or field read does not.
		How: A local that no closure captures can change only through an
		assignment, `++` or `--` in the right operand. Any other read can also
		change through a call or a constructor there.
	**/
	function dynamicLeftNeedsCapture(left:TypedExpr, leftArg:GoExpr, right:TypedExpr):Bool {
		switch (leftArg) {
			case GoCall(_, _) | GoIntLiteral(_) | GoFloatLiteral(_) | GoBoolLiteral(_) | GoStringLiteral(_) | GoNil:
				return false;
			case _:
		}
		return exprMayChange(right, uncapturedLocal(left));
	}

	/** The local that `expr` reads, when no closure captures it. */
	function uncapturedLocal(expr:TypedExpr):Null<TVar> {
		return switch (expr.expr) {
			case TLocal(variable) if (!variable.capture): variable;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): uncapturedLocal(inner);
			case _: null;
		};
	}

	/**
		Whether running `expr` can assign `local` (when given) or change any
		storage (when `local` is null). Function bodies do not run where they
		are declared, so they are skipped.
	**/
	function exprMayChange(expr:TypedExpr, local:Null<TVar>):Bool {
		var found = false;
		function visit(current:TypedExpr):Void {
			if (found)
				return;
			switch (current.expr) {
				case TFunction(_):
					return;
				case TBinop(OpAssign | OpAssignOp(_), target, _) | TUnop(OpIncrement | OpDecrement, _, target):
					if (local == null || exprTargetsVariable(target, local)) {
						found = true;
						return;
					}
				case TCall(_, _) | TNew(_, _, _) if (local == null):
					found = true;
					return;
				case _:
			}
			TypedExprTools.iter(current, visit);
		}
		visit(expr);
		return found;
	}

	/**
		What: Lowers unary `-`, `~` and `!` on a `Dynamic` operand.
		Why: Go has no unary operators on `any`. `--interp` negates an Int with
		32-bit wrap-around or a Float, computes `~x` as `-1 - x`, and reads `!x`
		as true only for `false` and null.
		How: Call `hxrt.DynamicNeg`, `hxrt.DynamicComplement` or
		`hxrt.DynamicNot`, and convert the result to the expression's type.
	**/
	function lowerDynamicUnopExpr(op:Unop, operand:GoExpr, resultType:Type):GoExpr {
		return switch (op) {
			case OpNot: GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicNot"), [operand]);
			case OpNeg: dynamicOperatorResult(GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicNeg"), [operand]), "any", resultType);
			case _: dynamicOperatorResult(GoExpr.GoCall(GoExpr.GoIdent("hxrt.DynamicComplement"), [operand]), "any", resultType);
		};
	}

	/**
		The next value of `++` or `--`. A `Dynamic` value steps through
		`hxrt.DynamicAdd` or `hxrt.DynamicSub`, which keep an Int an Int (with
		32-bit wrap-around), keep a Float a Float, append `1` to a String and
		raise `--interp`'s error for null or a Bool.
	**/
	function unitStepExpr(target:GoExpr, opSymbol:GoBinaryOperator, valueType:Type, ?sourcePos:haxe.macro.Expr.Position):GoExpr {
		if (isDynamicCatchType(valueType))
			return GoExpr.GoCall(GoExpr.GoIdent(opSymbol == GoBinaryOperator.Add ? "hxrt.DynamicAdd" : "hxrt.DynamicSub"), [target, GoExpr.GoIntLiteral(1)]);
		return GoExprOperatorOps.unitStepExpr(target, opSymbol, isInt32SemanticType(valueType, sourcePos));
	}

	/**
		What: The value of `++` or `--` on a `Dynamic` value, as the Go type of
		the Haxe expression.
		Why: The step keeps the value in its `any` storage, but Haxe types
		`d++` on a local, `++o.n` and an `Array<Dynamic>` element step as Float.
		How: Convert with `dynamicOperatorResult`; other operands keep `lowered`.
	**/
	function dynamicUnitResult(lowered:GoExpr, value:TypedExpr, resultType:Type):GoExpr {
		return isDynamicOperand(value) ? dynamicOperatorResult(lowered, "any", resultType) : lowered;
	}

	/**
		What: Reads `Null<Int>` or `Null<Float>` storage as the Go `int` or
		`float64` operand of `++`, `--`, unary `-` or `~`, and (for a Float) of
		binary and compound `+`, `-`, `*`, `/` and `%`. Other types return
		`stored` unchanged.
		Why: These slots are Go `any` so that they can hold null (see
		`valueStorageGoType`), and Go has no arithmetic on `any`. Haxe types the
		operator's result as the plain `Int` or `Float`. On a null operand
		`--interp` (and neko and python) raise an error, so a Float must not use
		the nil-safe zero read of other Float uses.
		How: An Int uses `hxrt.IntFromNullableAny`, the read that compound
		assignment (`+=`) already uses; it raises Haxe's null error. A Float uses
		`lowerNilThrowingTypeAssertExpr`, which raises the same error.
	**/
	function nullableNumericStorageRead(stored:GoExpr, valueType:Type):GoExpr {
		if (isNullableIntType(valueType)) {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [stored]);
		}
		if (isNullableFloatType(valueType)) {
			return lowerNilThrowingTypeAssertExpr(stored, "float64");
		}
		return stored;
	}

	/**
		The operand that a postfix `++`/`--` steps: the typed copy `temp` of
		nullable storage (`nullableNumericStorageRead`), or the target itself for
		other types, so their output stays as before.
	**/
	function unitStepSource(target:GoExpr, temp:String, valueType:Type):GoExpr {
		return isNullablePrimitiveType(valueType) ? GoExpr.GoIdent(temp) : target;
	}

	/**
		What: Gives unary `-`, `~` and `!` a typed operand when the operand is a
		`Null<Int>`, `Null<Float>` or `Null<Bool>` value held in Go `any`.
		Why: Go defines `-`, `^` and `!` only on typed numbers and booleans. Haxe
		reads `!null` as `true`, and `-null` or `~null` raise an error.
		How: Keep operands already proven non-null (narrowed locals, non-null
		facts). A Bool uses the nil-safe read (`null` becomes `false`), as the
		other Bool uses do; numbers use `nullableNumericStorageRead`.
	**/
	function nullableUnaryOperandExpr(lowered:GoExpr, operand:TypedExpr):GoExpr {
		if (!isNullablePrimitiveType(operand.t)
			|| exprUsesNarrowedPrimitiveStorage(operand)
			|| nonNullPrimitiveExprGoType(operand) != null) {
			return lowered;
		}
		return isNullableBoolType(operand.t) ? lowerNilSafeTypeAssertExpr(lowered, "bool") : nullableNumericStorageRead(lowered, operand.t);
	}

	function binopSymbol(op:Binop):GoBinaryOperator {
		return GoExprOperatorOps.binopSymbol(op);
	}

	function unopSymbol(op:Unop):GoUnaryOperator {
		return GoExprOperatorOps.unopSymbol(op);
	}

	function classFromType(type:Type):Null<ClassType> {
		var followed = Context.follow(type);
		return switch (followed) {
			case TInst(classRef, _):
				classRef.get();
			case _:
				null;
		};
	}

	/**
		What
		- Resolves the Go selector declared by an interface receiver's field metadata.

		Why
		- Haxe may retain the concrete implementation in `FInstance` while the
		  receiver expression is statically typed as an interface. Selecting the
		  concrete method name bypasses bridges such as `IMap.setIMap` and produces
		  invalid Go.

		How
		- Inspect the receiver's static class, require an interface, and look up the
		  matching interface field before applying `@:go.name`/`@:native` metadata.
	**/
	function interfaceSelectorForStaticReceiver(receiverType:Type, fieldName:String):Null<String> {
		var receiverClass = classFromType(receiverType);
		if (receiverClass == null || !receiverClass.isInterface) {
			return null;
		}
		for (field in receiverClass.fields.get()) {
			if (field.name == fieldName) {
				return interfaceFieldName(receiverClass, field);
			}
		}
		return null;
	}

	function inheritancePath(fromClass:ClassType, toClass:ClassType):Null<Array<ClassType>> {
		if (fullClassName(fromClass) == fullClassName(toClass)) {
			return [];
		}

		var path = new Array<ClassType>();
		var current = fromClass;
		while (true) {
			var parent = projectSuperClass(current);
			if (parent == null) {
				return null;
			}
			path.push(parent);
			if (fullClassName(parent) == fullClassName(toClass)) {
				return path;
			}
			current = parent;
		}
		return null;
	}

	/**
		What: Lowers a value for a known assignment/return/branch target type.
		Why: A direct array iterator adapter must replace the original inline
		expression and its prefixes; adapting only the final Go expression can leave
		behind erased `ArrayIterator` construction state or duplicate cursor locals.
		How: Convert an Int value entering a Float slot first (`declaredStorage`
		names an explicitly typed destination; see `lowerIntToFloatSlot`). Then ask
		the iterable owner for the pre-lowering array-cursor plan, and fall back to
		ordinary expression lowering plus nominal or concrete-class structural
		upcasting.
	**/
	function lowerExprWithExpectedUpcast(source:TypedExpr, targetType:Type, ?declaredStorage:Type):LoweredExprWithPrefix {
		var widened = lowerIntToFloatSlot(source, targetType, declaredStorage);
		if (widened != null) {
			return widened;
		}
		if (isNullablePrimitiveType(targetType)) {
			var stored = lowerNullablePrimitiveStorageExpr(source);
			if (stored != null) {
				return {prefix: [], expr: stored, isStringLike: false};
			}
		}
		var expectedThrow = lowerExpectedThrowExpr(source, targetType);
		if (expectedThrow != null) {
			return expectedThrow;
		}
		var directNativeLiteral = lowerArrayLiteralForExpectedStorage(source, targetType);
		if (directNativeLiteral != null) {
			return directNativeLiteral;
		}
		var nativeArrayIterator = lambdaIterableLowering.nativeArrayStructuralIteratorCoerce(source, targetType);
		if (nativeArrayIterator != null) {
			return nativeArrayIterator;
		}
		var inlineConcreteIterator = lambdaIterableLowering.inlineConcreteStructuralIteratorCoerce(source, targetType);
		if (inlineConcreteIterator != null) {
			return inlineConcreteIterator;
		}
		var lowered = lowerExprWithPrefix(source);
		var adapted = upcastIfNeeded(lowered.expr, source.t, targetType, source);
		if (isSharedArrayElementExpr(source)) {
			// An `Array<Dynamic>` element holds a `Dynamic` value: convert it as one.
			var dynamicElement = isDynamicValueType(source.t) ? lowerDynamicSlotExpr(adapted, targetType) : null;
			adapted = dynamicElement != null ? dynamicElement : coerceStoredArrayElementExpr(adapted, targetType);
		}
		return {
			prefix: lowered.prefix,
			expr: adapted,
			isStringLike: lowered.isStringLike
		};
	}

	/**
		What: Restores primitive storage at return boundaries (ordinary and
		redirected) and at `=` assignments.
		Why: A nullable local or parameter is Go `any` even when Haxe permits its
		value in an Int, Float or Bool return, local, field or static. Haxe adds no
		cast there, so Go would reject `self.pos = pos` for a `?pos:Int` argument.
		Nullable destinations must keep that storage.
		How: Reuse stored-value lowering, then recover only an erased, non-narrowed
		primitive source when the destination promises a concrete primitive.
		`declaredStorage` marks an explicitly typed destination for Int constants
		entering a Float slot (see `lowerIntToFloatSlot`).
	**/
	function lowerReturnedExprWithExpectedType(source:TypedExpr, targetType:Type, ?declaredStorage:Type):LoweredExprWithPrefix {
		return recoverErasedValueForSlot(source, targetType, lowerStoredExprWithExpectedType(source, targetType, declaredStorage));
	}

	/**
		What: Recovers `source`, already lowered for `targetType`, from Go `any`
		storage at a return, an `=` assignment or a constructor argument. An
		erased, non-narrowed primitive is recovered for a concrete Int, Float or
		Bool slot. A `Dynamic` (or `Any`) source is converted for every slot that
		`lowerDynamicSlotExpr` serves (also String, `Null<Float>` and
		`Null<Bool>`) and recovered for a reference slot: a class, interface,
		enum, Array, Map or function value.

		Why: Haxe adds no cast when a `Dynamic` value enters a typed slot, and a
		call result is Go `any` like a local. Locals, call arguments and value
		branches recover such a value with `coerceAnyExprToType`. Returns,
		assignments and constructor arguments recovered it only for primitive
		slots, so `return haxe.Json.parse(text)` from a function typed
		`Array<Dynamic>` generated Go that did not build (haxe_go-n3y1).

		How: Use `coerceAnyExprToType`, the recovery of a typed local. Three
		`Dynamic` sources keep their lowered value: one for a structure slot,
		which `upcastIfNeeded` recovered, an element of a shared Array, which
		`lowerExprWithExpectedUpcast` recovered, and one that always throws and
		so produces no value.
	**/
	function recoverErasedValueForSlot(source:TypedExpr, targetType:Type, lowered:LoweredExprWithPrefix):LoweredExprWithPrefix {
		var dynamicSource = isDynamicValueType(source.t) && dynamicSlotHelper(targetType) != null;
		var recoverPrimitive = dynamicSource
			|| (!isNullablePrimitiveType(targetType)
				&& (isIntType(targetType) || isFloatType(targetType) || isBoolType(targetType))
				&& !isSharedArrayElementExpr(source)
				&& nonNullPrimitiveExprGoType(source) == null
				&& (exprBackedByAny(source) || shouldForceAnyCoerce(source.t, targetType)));
		var recoverDynamic = isDynamicValueType(source.t) && !isAnonymousObjectType(targetType) && !isSharedArrayElementExpr(source)
			&& !exprAlwaysTerminates(source);
		return {
			prefix: lowered.prefix,
			expr: recoverPrimitive || recoverDynamic ? coerceAnyExprToType(lowered.expr, source.t, targetType, true) : lowered.expr,
			isStringLike: lowered.isStringLike
		};
	}

	/**
		What: Lowers a value that will be written into explicitly typed generated Go
		storage.

		Why: Fields, globals, locals, assignments, returns, arguments, and expression
		branches can all cross a concrete function carrier and therefore require the
		callable ABI to match. Ordinary direct locals may still use Go inference, but an
		explicitly typed optional callable must preserve its nil-capable parameter
		representation.

		How: Apply carrier-aware adapters to function literals, ordinary named methods,
		and stable local functions at every typed crossing, then use ordinary
		expected-type lowering for every other expression. `declaredStorage` marks an
		explicitly typed destination for Int constants entering a Float slot.
	**/
	function lowerStoredExprWithExpectedType(source:TypedExpr, targetType:Type, ?declaredStorage:Type):LoweredExprWithPrefix {
		var expectedFunction = lowerFunctionLiteralForExpectedType(source, targetType);
		if (expectedFunction != null) {
			return expectedFunction;
		}
		var stableFunction = lowerStableFunctionValueForExpectedType(source, targetType);
		if (stableFunction != null) {
			return stableFunction;
		}
		return switch ([Context.follow(source.t), Context.follow(targetType)]) {
			case [TFun(_, _), TFun(_, _)] if (typeToGoType(source.t) != typeToGoType(targetType)):
				// Recover the source carrier before adapting its signature. In particular,
				// an erased array slot must not be asserted as the destination signature.
				var lowered = lowerExprWithExpectedUpcast(source, source.t);
				{
					prefix: lowered.prefix,
					expr: adaptErasedFunctionCallArg(lowered.expr, source.t, targetType),
					isStringLike: false
				};
			case _: lowerExprWithExpectedUpcast(source, targetType, declaredStorage);
		};
	}

	/**
		What: Applies a known callable carrier ABI while lowering a stored function
		literal.

		Why: Haxe's expected field or local type is the source of truth for optional
		parameters on a mutable function value. Ordinary expression lowering sees only
		the literal and can otherwise produce a Go signature that is not assignable to
		the carrier.

		How: Recognize a direct, parenthesized, or metadata-wrapped function literal and
		delegate to `lowerFunctionLiteral` with the followed target function type. Other
		expressions continue through the general upcast pipeline.
	**/
	function lowerFunctionLiteralForExpectedType(source:TypedExpr, targetType:Type):Null<LoweredExprWithPrefix> {
		return switch (Context.follow(targetType)) {
			case TFun(_, _):
				switch (source.expr) {
					case TFunction(func):
						{
							prefix: [],
							expr: lowerFunctionLiteral(func, targetType),
							isStringLike: false
						};
					case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _):
						lowerFunctionLiteralForExpectedType(inner, targetType);
					case _:
						null;
				}
			case _:
				null;
		};
	}

	/**
		What: Adapts a stable named Haxe method or immutable local function to an
		optional callable carrier.

		Why: Direct named methods and immutable local functions intentionally retain
		typed Go parameters, while a stored optional primitive function uses a
		nil-capable `any` parameter. Assigning either value directly to
		`(?Int) -> Int` therefore loses the carrier ABI, and an omitted call must still
		select that implementation's default.

		How: Capture the Go method value once, expose the target carrier signature,
		restore the source method's defaults inside a typed wrapper, and coerce widened
		primitive parameters back to the direct method signature before invocation.
	**/
	function lowerStableFunctionValueForExpectedType(source:TypedExpr, targetType:Type):Null<LoweredExprWithPrefix> {
		var carrierType = typeToGoType(targetType) == "any" ? source.t : targetType;
		if (!functionTypeHasOptionalArgs(carrierType)) {
			return null;
		}
		var func = declaredStableFunctionValue(source);
		if (func == null) {
			return null;
		}
		var targetArgs = typedFunctionArgs(carrierType);
		if (targetArgs.length != func.args.length) {
			return null;
		}

		var loweredSource = lowerExprWithPrefix(source);
		var capturedName = freshTempName("hx_callable");
		var prefix = loweredSource.prefix.concat([GoStmt.GoVarDecl(capturedName, null, loweredSource.expr, true)]);
		var sourceArgs = typedFunctionArgs(source.t);

		pushFunctionVarNameScope();
		var params = lowerFunctionParams(func, targetArgs, true);
		var body = lowerParameterDefaultPrelude(func, targetArgs, params);
		var actuals = new Array<GoExpr>();
		for (index in 0...func.args.length) {
			var funcArg = func.args[index];
			var targetArg = targetArgs[index];
			var sourceArg = index < sourceArgs.length ? sourceArgs[index] : null;
			var actual:GoExpr = GoExpr.GoIdent(localVarName(funcArg.v));
			var targetUsesCarrier = isOptionalPrimitiveFunctionArg(funcArg, targetArg, true);
			var sourceUsesCarrier = isOptionalPrimitiveFunctionArg(funcArg, sourceArg, false)
				|| isNullablePrimitiveParamType(funcArg.v.t, sourceArg);
			if (targetUsesCarrier && !sourceUsesCarrier) {
				actual = isIntToFloatWidening(targetArg.t,
					funcArg.v.t) ? widenIntToFloat(actual, true, false, false) : coerceAnyExprToType(actual, targetArg.t, funcArg.v.t, true);
			}
			actuals.push(actual);
		}
		var call = GoExpr.GoCall(functionValueCallable(GoExpr.GoIdent(capturedName)), actuals);
		// Normalize source defaults without discarding its result. Reflection and
		// Dynamic recovery observe this source even after a typed Void projection.
		var normalizedType:Type = TFun(targetArgs, func.t);
		var results = lowerFunctionResults(func.t);
		if (results.length == 0) {
			body.push(GoStmt.GoExprStmt(call));
		} else {
			body.push(GoStmt.GoReturn(call));
		}
		var wrapper = GoExpr.GoFuncLiteral(params, results, body);
		popFunctionVarNameScope();
		var normalizedName = freshTempName("hx_normalized_callable");
		prefix.push(GoStmt.GoVarDecl(normalizedName, null, adaptFunctionValue(GoExpr.GoIdent(capturedName), wrapper), true));
		return {
			prefix: prefix,
			expr: adaptErasedFunctionCallArg(GoExpr.GoIdent(normalizedName), normalizedType, targetType),
			isStringLike: false
		};
	}

	/**
		What: Resolves the implementation declaration behind a stable callable value.

		Why: Carrier adaptation needs the implementation's own defaults. A mutable
		callable cannot provide that authority after reassignment, but an ordinary
		method or never-reassigned local literal can.

		How: Read ordinary method declarations directly and recover the registered
		literal for immutable locals. Preserve that decision through transparent
		parentheses, metadata, and casts.
	**/
	function declaredStableFunctionValue(source:TypedExpr):Null<TFunc> {
		return switch (source.expr) {
			case TField(_, FStatic(_, field)) | TField(_, FInstance(_, _, field)) | TField(_, FAnon(field)) | TField(_, FClosure(_, field)):
				var resolved = field.get();
				switch (resolved.kind) {
					case FMethod(MethDynamic):
						null;
					case FMethod(_):
						unwrapFunction(resolved.expr());
					case _:
						null;
				}
			case TLocal(variable):
				if (!localNeverReassigned(variable)) {
					null;
				} else {
					var info = lookupLocalFunction(localVarName(variable));
					info == null ? null : info.func;
				}
			case TParenthesis(inner) | TMeta(_, inner) | TCast(inner, _):
				declaredStableFunctionValue(inner);
			case _:
				null;
		};
	}

	function functionTypeUsesOptionalPrimitiveCarrier(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TFun(args, _):
				var found = false;
				for (arg in args) {
					if (arg.opt && functionParameterStorageGoType(arg) == "any" && scalarGoType(arg.t) != "any") {
						found = true;
						break;
					}
				}
				found;
			case _:
				false;
		};
	}

	/**
		What: Detects whether a callable type exposes any optional parameter.

		Why: Only optional callables need an implementation-owned missing-argument
		carrier. Wrapping ordinary named methods or immutable local functions adds noise,
		changes generated shape, and weakens otherwise idiomatic Go signatures.

		How: Follow the Haxe function type and inspect its declared argument flags without
		changing the argument representation.
	**/
	function functionTypeHasOptionalArgs(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TFun(args, _):
				var found = false;
				for (arg in args) {
					if (arg.opt) {
						found = true;
						break;
					}
				}
				found;
			case _:
				false;
		};
	}

	/**
		What: Lowers a fresh Array literal directly into an expected native slice view.
		Why: Inline abstracts such as `Vector<T>` construct their raw storage through
		a temporary root-Array-typed node; materializing a shared carrier only to copy
		it immediately adds runtime footprint without any observable alias.
		How: Apply this only to a literal with a statically raw array-like destination.
		Every non-literal conversion retains the explicit copying bridge.
	**/
	function lowerArrayLiteralForExpectedStorage(source:TypedExpr, targetType:Type):Null<LoweredExprWithPrefix> {
		if (!isArrayType(targetType) || isHaxeArrayType(targetType)) {
			return null;
		}
		return switch (source.expr) {
			case TArrayDecl(values):
				{
					prefix: [],
					expr: GoExpr.GoCompositeLiteral(GoType.slice(arrayElementGoType(targetType)), [
						for (value in values)
							GoCompositeElement.GoCompositeValue(normalizeNativeSliceStoredElement(targetType, lowerArrayElementValue(value, targetType)))
					]),
					isStringLike: false
				};
			case TMeta(_, inner) | TParenthesis(inner):
				lowerArrayLiteralForExpectedStorage(inner, targetType);
			case _:
				null;
		};
	}

	/**
		What: Lowers one value written into an array element: a literal entry or a
		pushed or inserted value.
		Why: Haxe types `[1, n]` as `Array<Float>` while each entry keeps its Int
		type. The shared Array stores elements as `any`, so an unconverted entry is
		an `int` that a later `float64` read rejects; a typed slice rejects it at
		build time.
		How: Convert an Int value for a Float element (see `lowerIntToFloatSlot`);
		only a typed Go slice counts as declared float64 storage. Other values keep
		the plain lowering.
	**/
	function lowerArrayElementValue(value:TypedExpr, arrayType:Type):GoExpr {
		var widened = lowerIntToFloatArrayElement(value, arrayType);
		return widened == null ? lowerExpr(value).expr : materializeExprWithPrefix(widened, value.t).expr;
	}

	/** Prefix-preserving form of `lowerArrayElementValue` for pushed and inserted values. */
	function lowerArrayElementValueWithPrefix(value:TypedExpr, arrayType:Type):LoweredExprWithPrefix {
		var widened = lowerIntToFloatArrayElement(value, arrayType);
		return widened == null ? lowerExprWithPrefix(value) : widened;
	}

	function lowerIntToFloatArrayElement(value:TypedExpr, arrayType:Type):Null<LoweredExprWithPrefix> {
		var elementType = arrayElementType(arrayType);
		return elementType == null ? null : lowerIntToFloatSlot(value, elementType, isHaxeArrayType(arrayType) ? null : elementType);
	}

	/** Projects one Haxe carrier into the exact element stored by a native slice. */
	function normalizeNativeSliceStoredElement(targetType:Type, value:GoExpr):GoExpr {
		return isNativeStringSliceType(targetType) ? GoExpr.GoUnary("*", GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [value])) : value;
	}

	/**
		What: Adapts one already-lowered value to its Haxe-proven target type.
		Why: Go does not consider a generated class pointer assignable to Haxe's
		anonymous iterator map, while ordinary class inheritance still needs its
		embedded-base selector path.
		How: Prefer source-aware shared-Array/native-slice and inline concrete-tail
		plans when typed
		source is available, then the general concrete iterator adapter, then the
		existing nominal upcast; leave unrelated values unchanged.
	**/
	function upcastIfNeeded(expr:GoExpr, fromType:Type, toType:Type, ?sourceTypedExpr:TypedExpr):GoExpr {
		if (sourceTypedExpr != null) {
			var nativeArrayIterator = lambdaIterableLowering.nativeArrayStructuralIteratorCoerce(sourceTypedExpr, toType);
			if (nativeArrayIterator != null) {
				return materializeExprWithPrefix(nativeArrayIterator, toType).expr;
			}
			var inlineConcreteIterator = lambdaIterableLowering.inlineConcreteStructuralIteratorCoerce(sourceTypedExpr, toType);
			if (inlineConcreteIterator != null) {
				return materializeExprWithPrefix(inlineConcreteIterator, toType).expr;
			}
		}
		if (isAnonymousObjectType(toType)) {
			if (typeToGoType(fromType) == "any")
				return structuralObjectLowering.recover(expr, toType);
			var structural = structuralObjectLowering.coerce(expr, fromType, toType);
			if (structural != null)
				return structural;
		}
		var arrayRepresentation = adaptArrayRepresentation(expr, fromType, toType, sourceTypedExpr);
		if (arrayRepresentation != null) {
			return arrayRepresentation;
		}

		var structuralIterator = lambdaIterableLowering.structuralIteratorCoerce(expr, fromType, toType);
		if (structuralIterator != null) {
			return structuralIterator;
		}

		var structuralIterable = lambdaIterableLowering.structuralIterableCoerce(expr, fromType, toType);
		if (structuralIterable != null)
			return structuralIterable;

		var fromClass = classFromType(fromType);
		var toClass = classFromType(toType);
		if (fromClass == null || toClass == null) {
			return expr;
		}
		var path = inheritancePath(fromClass, toClass);
		if (path == null || path.length == 0) {
			return expr;
		}

		// A Haxe class upcast preserves null. Evaluate the source once before
		// selecting embedded Go bases, which would otherwise dereference nil.
		var value = GoExpr.GoIdent("hx_value");
		var out = value;
		for (classType in path) {
			out = GoExpr.GoSelector(out, classTypeName(classType));
		}
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "hx_value", typeName: typeToGoType(fromType)}], [typeToGoType(toType)], [
			GoStmt.GoIf(GoExpr.GoBinary(GoBinaryOperator.Equal, value, GoExpr.GoNil), [GoStmt.GoReturn(GoExpr.GoNil)], null),
			GoStmt.GoReturn(out)
		]), [expr]);
	}

	/**
		What: Lower a Haxe-proven concrete subclass cast through the canonical object
		that its statically typed base pointer carries.

		Why: Go embedding supports the forward `Child -> Base` selector path but does
		not make `*Base` assignable to `*Child`. The base carrier's `__hx_this` field
		holds the canonical object, but that object can be any subclass of the target.
		With `Leaf extends Mid extends Base`, a `Base` that holds a `Leaf` keeps a
		`*Leaf` there, so an assertion to the exact `*Mid` panicked. Haxe accepts the
		cast, because the runtime value is a `Mid`.

		How: Admit only a generated class-to-descendant relation and call the nominal
		recovery `hx_recover_class_<Target>`. It resolves the canonical object,
		preserves null, returns the target's embedded base for each generated subclass,
		and asserts the exact target pointer for any other value, which panics as
		before. The closure loop builds it from the final class list, so a target that
		joins the program late is recovered in the same way. Interface casts retain
		their separate ordinary Go assertion path.
	**/
	function lowerConcreteClassDowncastExpr(expr:GoExpr, fromType:Type, toType:Type):Null<GoExpr> {
		var fromClass = classFromType(fromType);
		var toClass = classFromType(toType);
		if (fromClass == null || toClass == null || fromClass.isInterface || toClass.isInterface) {
			return null;
		}
		if (!hasGeneratedVirtualCarrier(fromClass) || inheritancePath(toClass, fromClass) == null) {
			return null;
		}
		if (fullClassName(fromClass) == fullClassName(toClass)) {
			return null;
		}
		return nominalValueRecovery.recover(expr, toClass);
	}

	/**
		What: The Go type of the value that lowering `expr` produces when `expr`
		only views a value as an interface, or the mapped Go type of `expr`
		otherwise.

		Why: An unchecked cast to an interface keeps its operand's Go value: the
		`TCast` branch of `lowerExpr` leaves a typed (not `any`) operand unchanged
		when the cast type is an interface. Haxe inlines `Map.copy()`
		(`cast this.copy()`) as `cast (cast names.copy() : IMap) : Map`, so the
		operand of the outer cast from `IMap` to the selected map is still the
		`*haxe__ds__StringMap` that `copy` returned. A Go type assertion on that
		value is invalid, because it is not an interface (haxe_go-mfa1).

		How: Look through metadata, parentheses and unchecked casts to an
		interface whose operand and cast types are not `any` in Go, and map the
		type of the first other expression.
	**/
	function interfaceViewSourceGoType(expr:TypedExpr):String {
		return switch (expr.expr) {
			case TMeta(_, inner) | TParenthesis(inner):
				interfaceViewSourceGoType(inner);
			case TCast(inner, null) if (isInterfaceType(expr.t) && typeToGoType(expr.t) != "any" && typeToGoType(inner.t) != "any"):
				interfaceViewSourceGoType(inner);
			case _:
				typeToGoType(expr.t);
		};
	}

	/**
		What: Converts explicitly different portable/native array representations at
		a typed assignment, argument, return, or inline-abstract boundary.
		Why: Root Haxe Array and ReadOnlyArray now have shared identity, while
		fixed, Vector, Rest, and explicit native
		array-like APIs intentionally remain Go slices; allowing Go inference to pick
		the source representation produces invalid or semantically hidden conversions.
		How: Copy a shared carrier's erased values into the target typed slice, or copy
		a typed slice into a new shared carrier. Equal representations pass through.
	**/
	function adaptArrayRepresentation(expr:GoExpr, fromType:Type, toType:Type, ?sourceTypedExpr:TypedExpr):Null<GoExpr> {
		if (!isArrayType(fromType) || !isArrayType(toType)) {
			return null;
		}
		var sourceStorageType = sourceTypedExpr == null ? fromType : arrayStorageType(sourceTypedExpr);
		var fromShared = sourceTypedExpr != null && isRestPackExpr(sourceTypedExpr) ? false : isHaxeArrayType(sourceStorageType);
		var toShared = isHaxeArrayType(toType);
		if (fromShared == toShared) {
			return null;
		}
		if (fromShared) {
			var valuesMethod = arrayElementGoType(toType) == "any" ? "ValuesCopy" : "Values";
			return lambdaIterableLowering.anyArrayCoerce(GoExpr.GoCall(GoExpr.GoSelector(expr, valuesMethod), []), toType);
		}
		return GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArrayFromValues"), [lowerTypedArrayToAnyCoerce(expr, sourceStorageType)]);
	}

	/** Recognizes the typer-generated raw slice block used to pack rest arguments. */
	function isRestPackExpr(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TBlock(exprs):
				var found = false;
				for (entry in exprs) {
					switch (entry.expr) {
						case TBinop(OpAssign, _, right):
							switch (right.expr) {
								case TArrayDecl(_): found = true;
								case _:
							}
						case _:
					}
				}
				found;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				isRestPackExpr(inner);
			case _:
				false;
		};
	}

	function typeToGoType(type:Type):String {
		var mapped = GoTypeMapper.typeToGoType(type, classTypeNameForMappedType, enumTypeName);
		recoveryAvailability.requireMappedType(mapped);
		return mapped;
	}

	/**
		What: The Go storage type of a Haxe value slot: locals, expression temps and
		generated class variables (instance and static).
		Why: `Null<Int>`, `Null<Float>` and `Null<Bool>` slots must be able to hold
		Go nil. Field reads, writes and null comparisons already treat these fields
		as erased `any` storage (see `isErasedFieldRead`), so a field declared with
		the scalar type rejected `null` and broke Go type checking.
		How: Use `any` for nullable primitives and keep the broader type mapper
		unchanged otherwise, so signatures and eligibility stay stable.
	**/
	function valueStorageGoType(type:Type):String {
		return isNullablePrimitiveType(type) ? "any" : typeToGoType(type);
	}

	function isStringType(type:Type):Bool {
		return GoTypeMapper.isStringType(type);
	}

	/**
		What: Reports whether a value is stored in the Haxe string pointer carrier.
		Why: String and ordinary abstracts over String share the `*string` carrier.
		Go `==` on that carrier compares pointers, but Haxe `==` compares contents.
		How: Accept String directly. For an abstract, ask the type mapper which
		carrier it selected, so this check cannot drift from the storage rule.
	**/
	function isStringCarrierType(type:Type):Bool {
		if (isStringType(type)) {
			return true;
		}
		return switch (Context.follow(type)) {
			case TAbstract(_, _): typeToGoType(type) == "*string";
			case _: false;
		};
	}

	function isGoErrorType(type:Type):Bool {
		var inner = nullableInnerType(type);
		if (inner != null) {
			return isGoErrorType(inner);
		}
		return switch (Context.follow(type)) {
			case TInst(classRef, _): var classType = classRef.get(); classType.pack.length == 1 && classType.pack[0] == "go" && classType.name == "Error";
			case _:
				false;
		};
	}

	/** Recognizes only the SDK's lossless native error boundary, including Null. */
	function isGoNativeErrorType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TInst(classRef, _): final classType = classRef.get(); classType.pack.length == 1 && classType.pack[0] == "go" && classType.name == "NativeError";
			case _: false;
		};
	}

	function nullableInnerType(type:Type):Null<Type> {
		return switch (type) {
			case TAbstract(abstractRef, params): var abstractType = abstractRef.get(); abstractType.pack.length == 0 && abstractType.name == "Null" && params.length == 1 ? params[0] : null;
			case TMono(ref):
				var resolved = ref.get();
				resolved == null ? null : nullableInnerType(resolved);
			case TType(_, _):
				nullableInnerType(haxe.macro.TypeTools.follow(type, true));
			case TLazy(f):
				nullableInnerType(f());
			case _:
				null;
		};
	}

	function isInterfaceType(type:Type):Bool {
		return GoTypeMapper.isInterfaceType(type);
	}

	function isBoolType(type:Type):Bool {
		return GoTypeMapper.isBoolType(type);
	}

	function isIntType(type:Type):Bool {
		return GoTypeMapper.isIntType(type);
	}

	function isNullableIntType(type:Type):Bool {
		return GoTypeMapper.isNullableIntType(type);
	}

	function isNullableFloatType(type:Type):Bool {
		return GoTypeMapper.isNullableFloatType(type);
	}

	function isNullableBoolType(type:Type):Bool {
		return GoTypeMapper.isNullableBoolType(type);
	}

	function isNullablePrimitiveType(type:Type):Bool {
		return GoTypeMapper.isNullablePrimitiveType(type);
	}

	function isHaxeInt32Type(type:Type):Bool {
		return GoTypeMapper.isHaxeInt32Type(type);
	}

	function isInt32SemanticType(type:Type, ?sourcePos:haxe.macro.Expr.Position):Bool {
		return GoTypeMapper.isInt32SemanticType(type);
	}

	function isInt32StdlibPosition(pos:Null<haxe.macro.Expr.Position>):Bool {
		if (pos == null) {
			return false;
		}

		var file = Std.string(PositionTools.toLocation(pos).file);
		if (file == null || file == "") {
			return false;
		}

		var normalized = StringTools.replace(file, "\\", "/");
		return StringTools.contains(normalized, "/std/haxe/Int32.hx")
			|| StringTools.contains(normalized, "/std/haxe/Int64.hx")
			|| StringTools.contains(normalized, "/std/haxe/Int64Helper.hx");
	}

	function isFloatType(type:Type):Bool {
		return GoTypeMapper.isFloatType(type);
	}

	function isAnyLikeType(type:Type):Bool {
		return isDynamicCatchType(type) || typeToGoType(type) == "any";
	}

	function isStdClassMetaType(type:Type):Bool {
		return GoTypeMapper.isStdClassMetaType(type);
	}

	function isStdEnumMetaType(type:Type):Bool {
		return GoTypeMapper.isStdEnumMetaType(type);
	}

	function isDefinitelyNonNullableType(type:Type):Bool {
		return GoTypeMapper.isDefinitelyNonNullableType(type);
	}

	function isNullLiteralExpr(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TConst(TNull):
				true;
			case TMeta(_, inner):
				isNullLiteralExpr(inner);
			case TParenthesis(inner):
				isNullLiteralExpr(inner);
			case TCast(inner, _):
				isNullLiteralExpr(inner);
			case _:
				false;
		};
	}

	function isOptionalPrimitiveLocalExpr(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TLocal(variable): isRegisteredOptionalPrimitiveParam(variable) || valueStorageGoType(variable.t) == "any";
			case TMeta(_, inner):
				isOptionalPrimitiveLocalExpr(inner);
			case TParenthesis(inner):
				isOptionalPrimitiveLocalExpr(inner);
			case TCast(inner, _):
				isOptionalPrimitiveLocalExpr(inner);
			case _:
				false;
		};
	}

	function lowerOptionalPrimitiveNilComparisonExpr(expr:TypedExpr):Null<GoExpr> {
		return switch (expr.expr) {
			case TLocal(variable):
				(isRegisteredOptionalPrimitiveParam(variable)
					|| valueStorageGoType(variable.t) == "any") ? GoExpr.GoIdent(localVarName(variable)) : null;
			case TMeta(_, inner):
				lowerOptionalPrimitiveNilComparisonExpr(inner);
			case TParenthesis(inner):
				lowerOptionalPrimitiveNilComparisonExpr(inner);
			case TCast(inner, _):
				lowerOptionalPrimitiveNilComparisonExpr(inner);
			case _:
				null;
		};
	}

	/**
		What: Recognizes nominal fields whose declaration uses erased storage.
		Why: A concrete applied field type can still hold a typed nil inside Go
		`any`; direct interface comparison then disagrees with Haxe null equality.
		How: Consult the source declaration, excluding native and method fields.
		Keep this query local to null comparison so other recovery remains owned
		by its existing typed boundary.
	**/
	function isErasedFieldRead(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TField(_, FStatic(owner, field)) | TField(_, FInstance(owner, _, field)): !owner.get()
					.isExtern && !isMethodField(field.get()) && valueStorageGoType(field.get().type) == "any";
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): isErasedFieldRead(inner);
			case _: false;
		};
	}

	function exprBackedByAny(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TLocal(variable): registeredNarrowedPrimitiveStorageGoType(variable) == null && registeredNonNullPrimitiveLocalGoType(variable) == null && valueStorageGoType(variable.t) == "any";
			case TArray(target, _) if (isDynamicIndexTarget(target)): valueStorageGoType(expr.t) == "any";
			// A field or call result of a `Dynamic` element is `any` unless its use typed it.
			case TField(_, _) | TCall(_, _) if (dynamicIndexOperand(expr) != null): valueStorageGoType(expr.t) == "any";
			case TArray(target, _): usesSharedArrayCarrier(target);
			// A `Dynamic` field read returns staged `Reflect.field`'s `any` value.
			case TField(target, FDynamic(_)): isDynamicFieldReceiver(target) && valueStorageGoType(expr.t) == "any";
			case TMeta(_, inner):
				exprBackedByAny(inner);
			case TParenthesis(inner):
				exprBackedByAny(inner);
			case TCast(inner, _) if (castLoweringTypesAnyOperand(expr, inner)):
				false;
			case TCast(inner, _):
				exprBackedByAny(inner);
			case _:
				false;
		};
	}

	/**
		What: Whether the `TCast` branch of `lowerExpr` already turns this cast's
		`any` operand into the cast type's own Go storage.

		Why: `exprBackedByAny` looks through casts to find an erased operand, and
		its callers then recover the value for their typed slot. A cast that has
		recovered its operand is no longer erased, so a typed local recovered it
		twice: `var mid:Mid = cast value` printed
		`hx_recover_class_Mid(hx_recover_class_Mid(value))`, and so did the
		staged `haxe.Exception.catchValue` on every catch of a non-exception value.

		How: mirror the cast lowering. A checked cast that needs a run-time test
		always returns the cast type's storage (`lowerCheckedCastExpr`). Otherwise
		an operand whose Go type is `any`, cast to a different non-`any` Go type,
		is converted (a `Dynamic` value to Int, Float, Bool or String) or recovered
		(classes, interfaces, structures and function values). Two shapes stay
		erased and keep the old answer: a nullable primitive, whose nil-preserving
		assertion still returns `any`, and an Array-to-Array cast, which only views
		the same storage.
	**/
	function castLoweringTypesAnyOperand(castExpr:TypedExpr, inner:TypedExpr):Bool {
		if (isTestedCheckedCast(castExpr))
			return typeToGoType(castExpr.t) != "any";
		if (isNullablePrimitiveType(castExpr.t) || (isArrayType(inner.t) && isArrayType(castExpr.t)))
			return false;
		return typeToGoType(castExpr.t) != "any" && castOperandGoType(castExpr, inner) == "any";
	}

	/**
		What: The Go type of a cast's operand as the cast lowering sees it:
		`any` for a `Null<T>` primitive read from Go `any` storage that a checked
		cast `cast(value, T)` turns into a non-nullable type, and its mapped Go
		type otherwise.
		Why: The type mapper maps `Null<Float>` to `float64`, like Float, so a
		checked cast of an erased `Null<Float>` to Float or to an abstract over
		Float (`cast(quarter, Real)`, `cast(n, Float)`) looked like a cast
		between two equal Go types and kept the `any` value. Go then rejected
		`quarter * 2`. Before abstracts over Float were stored as `float64`
		(haxe_go-5yxq), the abstract's `any` storage hid this for the abstract
		target. An unchecked `cast value` keeps its value unchanged, null
		included, and the slot that receives it recovers the storage.
		How: Only for a checked cast (`checkedCastTestType`), ask
		`isErasedNullablePrimitiveExpr`, so a narrowed or proven non-null operand
		keeps its scalar Go type.
	**/
	function castOperandGoType(castExpr:TypedExpr, inner:TypedExpr):String {
		if (checkedCastTestType(castExpr) != null && isErasedNullablePrimitiveExpr(inner) && !isNullablePrimitiveType(castExpr.t))
			return "any";
		return typeToGoType(inner.t);
	}

	/**
		What: Whether `expr` is a checked cast `cast(value, T)` that needs a
		run-time test of its value.

		Why: Haxe returns the value of a checked cast when it is null or a `T`, and
		otherwise throws a catchable class cast error. An unchecked `cast value`
		has no test. A checked cast whose operand's static type already proves the
		cast (an upcast, or a value of the same Go type) keeps the plain cast
		lowering, so it does not pay for a test whose answer is known.

		How: the test type comes from `checkedCastTestType`. The operand proves
		the cast when its class is the test class or extends it, or when it has
		the test type's own non-`any` Go type. Interfaces that a class implements
		are not followed; such a cast keeps the test, which is still correct.
	**/
	function isTestedCheckedCast(expr:TypedExpr):Bool {
		final testType = checkedCastTestType(expr);
		if (testType == null)
			return false;
		return switch (expr.expr) {
			case TCast(inner, _):
				final sourceClass = classFromType(inner.t);
				final targetClass = classFromType(testType);
				if (sourceClass != null && targetClass != null && inheritancePath(sourceClass, targetClass) != null) {
					false;
				} else {
					final targetGoType = typeToGoType(testType);
					targetGoType == "any" || typeToGoType(inner.t) != targetGoType
					;
				}
			case _:
				false;
		};
	}

	/**
		What: The type that a checked cast `cast(value, T)` tests its value
		against, or null for an unchecked `cast value`.

		Why: The cast's static type is `T`, but the run-time test is the one
		Haxe's typer records as the cast's module type. An abstract has no
		run-time type of its own unless it is marked `@:runtimeValue`, so the
		typer follows it to its underlying type: `cast(n, Integer)` for
		`abstract Integer(Int)` records Int, an abstract over a class records
		the class, and an enum abstract records its underlying Int or String.
		`--interp` and the other targets test that recorded type. Testing the
		static type instead treated `Integer` as an unknown type whose test
		always fails, so every non-null value threw "Class cast error" (Haxe's
		tests/unit Issue2957).

		How: Read the cast's module type as a type-test target.
	**/
	function checkedCastTestType(expr:TypedExpr):Null<Type> {
		return switch (expr.expr) {
			case TCast(_, moduleType):
				moduleType == null ? null : moduleTypeTestType(moduleType);
			case _:
				null;
		};
	}

	/**
		What: Lowers a checked cast `cast(value, T)` that `isTestedCheckedCast`
		says needs a run-time test.

		Why: `--interp` throws the String "Class cast error" when the value is
		neither null nor a `T`, so a `Dynamic` catch receives that String and a
		`haxe.Exception` catch receives a ValueException with it as the message.
		The plain cast lowering recovered the value with a Go type assertion,
		which panicked with a raw Go message ("interface {} is *main.Other, not
		*main.Mid") that no Haxe `catch` could handle.

		How: pass the operand to a function literal as `any`. A value that is not
		null and fails the `Std.isOfType` test for `testType` (from
		`checkedCastTestType`) throws "Class cast error" the way a Haxe `throw`
		statement does. Otherwise the value takes the conversion of a cast of a
		`Dynamic` value to the cast's static type `castType`, which keeps the
		abstract's own storage. The test only reads the operand's static type,
		so it is given a `Dynamic`-typed stand-in for the `any` parameter.
		A null value passes the cast. When `castType` is Int, Float or Bool, or an
		abstract over one of them (stored as that Go scalar since haxe_go-5yxq),
		the cast returns the scalar's zero value for null, as reading a null
		into such a slot does, instead of raising the null error of
		`hxrt.IntFromNullableAny` (`cast(nothing, Integer);` passes in
		`--interp`).
	**/
	function lowerCheckedCastExpr(inner:TypedExpr, testType:Type, castType:Type, pos:Position):GoExpr {
		final valueName = freshTempName("hx_cast");
		final value = GoExpr.GoIdent(valueName);
		final erasedOperand:TypedExpr = {expr: TIdent(valueName), t: TDynamic(null), pos: pos};
		final isNull = GoExpr.GoCall(GoExpr.GoIdent("hxrt.AnyEqualsNull"), [value]);
		final notOfType = GoExpr.GoUnary("!", lowerStdIsOfTypeExpr(value, erasedOperand, testType));
		final error = exceptionSourceCall("thrown", lowerConst(TString("Class cast error")).expr);
		final throwError = GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoIdent("hxrt.Throw"), [error]));
		final converted = lowerDynamicSlotExpr(value, castType);
		final castGoType = typeToGoType(castType);
		final body = if (isDefinitelyNonNullableType(castType)) {
			final zeroName = freshTempName("hx_zero");
			[
				GoStmt.GoIf(isNull, [
					GoStmt.GoVarDecl(zeroName, castGoType, null, false),
					GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
				], null),
				GoStmt.GoIf(notOfType, [throwError], null)
			];
		} else {
			[
				GoStmt.GoIf(GoExpr.GoBinary("&&", GoExpr.GoUnary("!", isNull), notOfType), [throwError], null)
			];
		}
		body.push(GoStmt.GoReturn(converted != null ? converted : lowerNullableAwareTypeAssertExpr(value, castType)));
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: valueName, typeName: "any"}], [castGoType], body), [lowerExpr(inner).expr]);
	}

	/**
		What: Recognizes a value read from the shared Array's erased element storage.
		Why: Haxe inlines iterator and rest-argument reads inside expression blocks; if
		the terminal indexed read is hidden by that block, Go receives `any` where the
		static Haxe element type is required.
		How: Peel compile-time wrappers and expression blocks only through their final
		value, leaving unrelated statements and native-slice reads unchanged.
	**/
	function isSharedArrayElementExpr(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TArray(target, _):
				usesSharedArrayCarrier(target);
			case TBlock(exprs) if (exprs.length > 0):
				isSharedArrayElementExpr(exprs[exprs.length - 1]);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				isSharedArrayElementExpr(inner);
			case _:
				false;
		};
	}

	/**
		What: Gives an Array receiver its static Go type when it was read out of
		another shared Array.
		Why: `*hxrt.Array.Get` returns erased `any`. Field reads, call arguments, and
		locals already recover that value, but the Array lowerings themselves used it
		directly. A nested read such as `grid[row][col]`, a nested write, or an Array
		method on an element such as `rows[i].push(x)` then produced Go that does not
		compile (`type any has no field or method Get`).
		How: Indexed reads and writes and the Array method lowerings pass their
		lowered receiver through here. Only a receiver that `isSharedArrayElementExpr`
		recognizes gets the shared element coercion; any other receiver is returned
		unchanged.
	**/
	function recoverSharedArrayReceiver(receiver:TypedExpr, lowered:GoExpr):GoExpr {
		return isSharedArrayElementExpr(receiver) ? coerceStoredArrayElementExpr(lowered, receiver.t) : lowered;
	}

	/**
		What: Gives an Int value that a compiler-owned lowering puts in a Go `int`
		slot a Go `int` when its lowered value can be erased `any`. The slots are
		an Array, Vector, native slice or `Dynamic` position (an index, a slice
		start, an insert position, a length), a position of the String methods
		`charAt`, `charCodeAt`, `substr` and `substring`, and the character code
		of `String.fromCharCode`.
		Why: Haxe unifies `Null<Int>` and `Dynamic` with Int and adds no cast when
		such a value enters an Int slot. `String.fromCharCode(s.charCodeAt(i))` is
		valid Haxe, and `charCodeAt` returns `Null<Int>`. These lowerings put the
		value straight into typed Go code such as `hxrt.StringFromCharCode(code)`
		or `values.Get(index)`, and Go rejects `any` there, so the generated
		program did not build (haxe_go-su31). An element read such as `order[i]`
		in `counts[order[i]]` also lowers to `any`. Generated calls convert their
		arguments in `lowerCallArgForParamType` instead, and
		`classifyOptionalIntArg` reads an optional Int argument of the String
		and Array methods, where null means omitted.
		How: Convert with `hxrt.IntFromNullableAny`, the conversion of the
		generated-call path and of arithmetic: a shared-element read, an
		`any`-backed local, a `Null<Int>` value that can be null (see
		`isErasedNullablePrimitiveExpr`: a call result, a field or element read,
		a local that is neither narrowed nor proven non-null), and a value whose
		type maps to Go `any` (`Dynamic`, also as a call result). A null value
		raises the catchable Haxe error `Invalid operation: null`; `--interp`
		raises `Null Access`. A `Dynamic` Float truncates, as in `--interp`.
		Any other value is already an `int` and is returned unchanged. So is a
		value that its own lowering already read as an `int`: a `?x:Int`
		parameter that `intrinsicCallArgs` retyped lowers to `x.(int)`, although
		`exprBackedByAny` sees its `any` storage.
	**/
	function recoverErasedInt(value:TypedExpr, lowered:GoExpr):GoExpr {
		switch (lowered) {
			case GoTypeAssert(_, assertedType) if (assertedType.isBuiltin(GoBuiltinType.Int)):
				return lowered;
			case GoCall(GoIdent("hxrt.IntFromNullableAny"), [_]):
				return lowered;
			case _:
		}
		return isSharedArrayElementExpr(value)
			|| exprBackedByAny(value)
			|| (isNullableIntType(value.t) && isErasedNullablePrimitiveExpr(value))
			|| isAnyLikeType(value.t) ? GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [lowered]) : lowered;
	}

	/**
		What: Recovers the carrier's erased value for a shared-Array indexed read.
		Why: Haxe may wrap a non-string element in a String-typed cast while typing
		string concatenation. Lowering that wrapper first would assert that an Int or
		Bool already is `*string`, rather than letting `StringConcatAny` apply Haxe's
		ordinary string conversion.
		How: Peel compile-time wrappers, preserve expression-block statements in an
		`any`-returning closure, and lower the terminal carrier read without a type
		assertion. This helper is used only after shared-element recognition succeeds.
	**/
	function lowerSharedArrayElementStorageExpr(expr:TypedExpr):GoExpr {
		return switch (expr.expr) {
			case TArray(target, index) if (usesSharedArrayCarrier(target)):
				GoExpr.GoCall(GoExpr.GoSelector(recoverSharedArrayReceiver(target, lowerExpr(target).expr), "Get"),
					[recoverErasedInt(index, lowerExpr(index).expr)]);
			case TBlock(exprs) if (exprs.length > 0):
				var prefix = new Array<GoStmt>();
				for (index in 0...exprs.length - 1) {
					prefix = prefix.concat(withoutThrowFallback(function() return lowerToStatements(exprs[index])));
				}
				var value = lowerSharedArrayElementStorageExpr(exprs[exprs.length - 1]);
				prefix.length == 0 ? value : GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["any"], prefix.concat([GoStmt.GoReturn(value)])), []);
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				lowerSharedArrayElementStorageExpr(inner);
			case _:
				lowerExpr(expr).expr;
		};
	}

	function exprUsesNarrowedPrimitiveStorage(expr:TypedExpr):Bool {
		return switch (expr.expr) {
			case TLocal(variable):
				registeredNarrowedPrimitiveStorageGoType(variable) != null;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _):
				exprUsesNarrowedPrimitiveStorage(inner);
			case _:
				false;
		};
	}

	function isAnonymousObjectType(type:Type):Bool {
		return GoTypeMapper.isAnonymousObjectType(type);
	}

	function isArrayType(type:Type):Bool {
		return GoTypeMapper.isArrayType(type);
	}

	function isHaxeArrayType(type:Type):Bool {
		return GoTypeMapper.isHaxeArrayType(type);
	}

	function arrayFieldDeclaredType(access:FieldAccess):Null<Type> {
		return switch (access) {
			case FInstance(_, _, field):
				field.get().type;
			case FStatic(_, field):
				field.get().type;
			case FAnon(field):
				field.get().type;
			case FClosure(_, field):
				field.get().type;
			case _:
				null;
		};
	}

	/** What: Resolves the type of the carrier actually held by an array expression.
		Why: Vector and other inline views expose Array-typed nodes while retaining a
		raw slice, so the outer expression type alone can request the wrong operations.
		How: Peel array-to-array compile-time wrappers, but stop at a block result:
		block lowering has already adapted its terminal value to that result type. **/
	function arrayStorageType(expr:TypedExpr):Type {
		return switch (expr.expr) {
			case TBlock(_):
				// Block lowering adapts its terminal value to the declared result before
				// materializing it. The temporary's original carrier is no longer the
				// storage crossing the enclosing argument or assignment boundary.
				expr.t;
			case TMeta(_, inner) | TParenthesis(inner):
				arrayStorageType(inner);
			case TCast(inner, _) if (isArrayType(inner.t)):
				arrayStorageType(inner);
			case TLocal(variable):
				localArrayStorageOverrides.exists(variable.id) ? localArrayStorageOverrides.get(variable.id) : variable.t;
			case TField(_, access): var declared = arrayFieldDeclaredType(access); declared != null && isArrayType(declared) ? declared : expr.t;
			case _:
				expr.t;
		};
	}

	/**
		What: Finds the root-Array temporary used by an inlined `Vector<T>` constructor.
		Why: Haxe exposes the temporary as `Array<T>` even though the enclosing abstract
		contract retains fixed native-slice storage on this target.
		How: Require a Vector result, a locally declared Array temporary, and that same
		local as the block's terminal value before applying the representation override.
	**/
	function vectorBlockStorageOverride(blockType:Type, exprs:Array<TypedExpr>):Null<{variable:TVar, storageType:Type}> {
		if (vectorElementType(blockType) == null || exprs.length == 0) {
			return null;
		}
		var terminal = terminalLocalVariable(exprs[exprs.length - 1]);
		if (terminal == null || !isHaxeArrayType(terminal.t)) {
			return null;
		}
		for (entry in exprs) {
			switch (entry.expr) {
				case TVar(variable, _) if (variable.id == terminal.id):
					return {variable: variable, storageType: blockType};
				case _:
			}
		}
		return null;
	}

	function terminalLocalVariable(expr:TypedExpr):Null<TVar> {
		return switch (expr.expr) {
			case TLocal(variable): variable;
			case TMeta(_, inner) | TParenthesis(inner) | TCast(inner, _): terminalLocalVariable(inner);
			case _: null;
		};
	}

	/** True when an array expression's actual storage is the shared carrier. **/
	function usesSharedArrayCarrier(expr:TypedExpr):Bool {
		if (isBytesBufferStorageArray(expr)) {
			return false;
		}
		return isHaxeArrayType(arrayStorageType(expr));
	}

	function arrayElementGoType(type:Type):String {
		return GoTypeMapper.arrayElementGoType(type, classTypeNameForMappedType, enumTypeName);
	}

	function scalarGoType(type:Type):String {
		return GoTypeMapper.scalarGoType(type, classTypeNameForMappedType, enumTypeName);
	}

	function isNativeStringSliceType(type:Type):Bool {
		return GoTypeMapper.isNativeStringSliceType(type);
	}

	function goFunctionType(args:Array<{name:String, opt:Bool, t:Type}>, returnType:Type):String {
		return GoTypeMapper.goFunctionType(args, returnType, classTypeNameForMappedType, enumTypeName);
	}

	function functionParameterStorageGoType(arg:{name:String, opt:Bool, t:Type}):String {
		return GoTypeMapper.functionParameterStorageGoType(arg, classTypeNameForMappedType, enumTypeName);
	}

	/**
		What: record a Haxe class whose nominal type is rendered into generated Go.

		Why: static-only classes have no instance layout, but Haxe still permits them
		in type positions. Source-owned std classes may also have been removed by DCE,
		so observing the type must enqueue their staged declaration before emission.

		How: mark the nominal carrier, route known staged std dependencies through the
		existing source-owned planner, then return the ordinary normalized Go name.
	**/
	function classTypeNameForMappedType(classType:ClassType):String {
		requiredNominalClassTypeNames.set(fullClassName(classType), true);
		sourceOwnedStdlibPlanner.requireTypedSourceOwnedStdlibClass(classType);
		noteSourceOwnedStdlibUsage(classType);
		return classTypeName(classType);
	}

	function restElementType(type:Type):Null<Type> {
		return GoTypeMapper.restElementType(type);
	}

	function nativeSliceElementType(type:Type):Null<Type> {
		return GoTypeMapper.nativeSliceElementType(type);
	}

	function vectorElementType(type:Type):Null<Type> {
		return GoTypeMapper.vectorElementType(type);
	}

	function readOnlyArrayElementType(type:Type):Null<Type> {
		return GoTypeMapper.readOnlyArrayElementType(type);
	}

	function restIteratorCtorArg(expr:Null<TypedExpr>):Null<TypedExpr> {
		if (expr == null) {
			return null;
		}

		return switch (expr.expr) {
			case TNew(classRef, _, args):
				var classType = classRef.get();
				if (classType.pack.join(".") == "haxe.iterators" && classType.name == "RestIterator" && args.length == 1) {
					args[0];
				} else {
					null;
				}
			case TMeta(_, inner):
				restIteratorCtorArg(inner);
			case TParenthesis(inner):
				restIteratorCtorArg(inner);
			case TCast(inner, _):
				restIteratorCtorArg(inner);
			case _:
				null;
		};
	}

	function lowerRestIteratorCtor(variableName:String, argsExpr:TypedExpr):Array<GoStmt> {
		return [
			GoStmt.GoVarDecl(variableName + "_args", typeToGoType(argsExpr.t), lowerExpr(argsExpr).expr, true),
			GoStmt.GoVarDecl(variableName + "_current", "int", GoExpr.GoIntLiteral(0), true)
		];
	}

	function lowerRestPackBlock(exprs:Array<TypedExpr>):Null<GoExpr> {
		for (expr in exprs) {
			switch (expr.expr) {
				case TBinop(OpAssign, _, right):
					switch (right.expr) {
						case TArrayDecl(values):
							return GoExpr.GoCompositeLiteral(GoType.slice(arrayElementGoType(right.t)), [
								for (value in values)
									GoCompositeElement.GoCompositeValue(lowerArrayElementValue(value, right.t))
							]);
						case _:
					}
				case _:
			}
		}
		return null;
	}

	function isVoidType(type:Type):Bool {
		return GoTypeMapper.isVoidType(type);
	}

	function isDynamicCatchType(type:Type):Bool {
		return GoTypeMapper.isDynamicCatchType(type);
	}

	function isTypeParameterClass(classType:ClassType):Bool {
		return GoTypeMapper.isTypeParameterClass(classType);
	}

	function isHaxeExceptionClass(classType:ClassType):Bool {
		return GoTypeMapper.isHaxeExceptionClass(classType);
	}

	function isHaxeExceptionFamilyClass(classType:ClassType):Bool {
		if (isHaxeExceptionClass(classType) || isHaxeValueExceptionClass(classType)) {
			return true;
		}
		var cursor = classType.superClass;
		while (cursor != null) {
			var superType = cursor.t.get();
			if (isHaxeExceptionClass(superType) || isHaxeValueExceptionClass(superType)) {
				return true;
			}
			cursor = superType.superClass;
		}
		return false;
	}

	function isHaxeValueExceptionClass(classType:ClassType):Bool {
		return classType.pack.join(".") == "haxe" && classType.name == "ValueException";
	}

	function isHaxeExceptionType(type:Type):Bool {
		return GoTypeMapper.isHaxeExceptionType(type);
	}

	function isHaxeExceptionFamilyType(type:Type):Bool {
		return switch (Context.follow(type)) {
			case TInst(classRef, _):
				isHaxeExceptionFamilyClass(classRef.get());
			case _:
				false;
		};
	}

	function isNilExpr(expr:GoExpr):Bool {
		return switch (expr) {
			case GoNil: true;
			case _: false;
		};
	}

	function requireStdlibShimGroup(group:String):Void {
		requiredStdlibShimGroups.set(group, true);
	}

	function noteStaticStdlibFieldUsage(classType:ClassType, fieldName:String, pos:Position):Void {
		if (classType.pack.length == 0 && classType.name == "Sys" && fieldName == "cpuTime") {
			Context.error("Sys.cpuTime is unsupported on haxe.go: Go's standard library does not expose portable process CPU time. "
				+ "Use an explicit Go-native module/API boundary for platform-specific process accounting.",
				pos);
		}
		if (classType.pack.length == 0 && classType.name == "Reflect") {
			switch (fieldName) {
				case "field", "hasField":
					requireStdlibShimGroup("reflect_metadata");
					requiresReflectTypeFieldMetadata = true;
					requiresGeneratedFieldLookup = true;
					requiresGeneratedMethodLookup = true;
				case "setField":
					requireStdlibShimGroup("reflect_metadata");
					requiresGeneratedFieldLookup = true;
				case "fields":
					requireStdlibShimGroup("reflect_metadata");
					requiresGeneratedFieldLookup = true;
				case "isEnumValue":
					requireStdlibShimGroup("reflect_metadata");
					requiresReflectEnumValueMetadata = true;
				case _:
			}
		}
		// Compare the Haxe owner, before GoNaming escapes the `go` package segment.
		// The generated `go___internal` spelling is not the source package path.
		if (classType.pack.join(".") == "reflaxe.go.internal" && classType.name == "CompilerReflect") {
			requireStdlibShimGroup("reflect_metadata");
			switch (fieldName) {
				case "callMethod":
					valueRecovery.requireInvocation();
				case "typeField", "hasTypeField":
					requiresReflectTypeFieldMetadata = true;
				case "generatedField", "hasGeneratedField", "setGeneratedField", "generatedFields":
					requiresGeneratedFieldLookup = true;
				case "generatedMethod":
					requiresGeneratedMethodLookup = true;
				case "isEnumValue":
					requiresReflectEnumValueMetadata = true;
				case _:
			}
		}
		if (classType.pack.join(".") == "hxrt.reflect" && classType.name == "NativeReflect" && fieldName == "makeVarArgs")
			valueRecovery.noteSource(GoType.parse("*hxrt.Function[func(...any) any]"));
		sourceOwnedStdlibPlanner.noteSourceOwnedStdlibUsage(classType);
	}

	function noteSourceOwnedStdlibUsage(classType:ClassType):Void {
		sourceOwnedStdlibPlanner.noteSourceOwnedStdlibUsage(classType);
	}

	function requireSourceOwnedStdlibClass(className:String):Void {
		sourceOwnedStdlibPlanner.requireSourceOwnedStdlibClass(className);
	}

	/**
		What: enqueue every class/enum emitted from a source-owned stdlib module.

		Why: some upstream std modules, such as `haxe.Template`, rely on private
		module-local enums or helper types that `Context.getType()` cannot resolve by
		name. Requiring only the public class leaves those companions out of the Go
		output and breaks direct module usage.

		How: resolve the module once through `Context.getModule(...)`, cache any class
		or enum declarations it contains, and enqueue them through the existing
		source-owned class/enum pending maps.
	**/
	function requireSourceOwnedStdlibModule(moduleName:String):Void {
		sourceOwnedStdlibPlanner.requireSourceOwnedStdlibModule(moduleName);
	}

	function requireSourceOwnedStdlibEnum(enumName:String):Void {
		sourceOwnedStdlibPlanner.requireSourceOwnedStdlibEnum(enumName);
	}

	function hasLoadedSourceOwnedStdlibClass(className:String):Bool {
		return sourceOwnedStdlibPlanner.hasLoadedSourceOwnedStdlibClass(className);
	}

	function noteStdlibClass(classType:ClassType):Void {
		for (group in GoStdlibShimClassifier.requiredGroupsForClass(classType)) {
			requireStdlibShimGroup(group);
		}
	}

	/**
		What: Route reachable upstream stdlib enums through their declared source or
		exact compiler-capability owner.

		Why: Haxe includes these enum declarations in the typed program without
		necessarily placing them in the ordinary project enum queue. A target-specific
		carrier would duplicate normal enum semantics and hide source provenance.

		How: Enqueue the known source-owned enums through the standard pending enum map,
		then apply only independently registered compiler groups for any remaining exact
		representation capability.
	**/
	function noteStdlibEnum(enumType:EnumType):Void {
		switch (fullEnumName(enumType)) {
			case "haxe.ds.Either":
				requireSourceOwnedStdlibEnum("haxe.ds.Either");
			case "haxe.ds.Option":
				requireSourceOwnedStdlibEnum("haxe.ds.Option");
			case "sys.thread.NextEventTime":
				requireSourceOwnedStdlibEnum("sys.thread.NextEventTime");
			case _:
		}
		for (group in GoStdlibShimClassifier.requiredGroupsForEnum(enumType)) {
			requireStdlibShimGroup(group);
		}
	}

	function sortedRequiredStdlibShimGroups():Array<String> {
		var groups = [for (group in requiredStdlibShimGroups.keys()) group];
		groups.sort(Reflect.compare);
		return groups;
	}

	function inferRuntimeFeatures(requiredShimGroups:Array<String>):GoHxrtFeatureInference {
		var classPathSet = new Map<String, Bool>();
		for (classType in projectClasses)
			classPathSet.set(fullClassName(classType), true);
		for (classPath in usedExternClassPaths.keys())
			classPathSet.set(classPath, true);
		var classPaths = [for (classPath in classPathSet.keys()) classPath];
		classPaths.sort(Reflect.compare);
		var enumPaths = [for (enumType in projectEnums) fullEnumName(enumType)];
		enumPaths.sort(Reflect.compare);
		var inferred = GoHxrtFeatureAnalyzer.inferWithReasons(classPaths, enumPaths, requiredShimGroups, requiresEqualitySurface);
		var features = inferred.features.copy();
		var reasons = inferred.reasons.copy();
		for (feature in compilationContext.surfacePlan.requiredRuntimeFeatures) {
			// The plan names the registered fallback consequence. Array is copied
			// only when retained typed lowering actually materialized that carrier;
			// Rest<T> and similar specialized storage can observe an Array source
			// shape without emitting `hxrt.Array`.
			if (feature == GoHxrtFeatureAnalyzer.FEATURE_ARRAY && !requiresSharedArrayRuntime) {
				continue;
			}
			features.push(feature);
			reasons.push({
				feature: feature,
				sourceKind: "surface_plan",
				source: GoSurfacePlanner.AUTHORITY
			});
		}
		if (requiresSharedArrayRuntime && features.indexOf(GoHxrtFeatureAnalyzer.FEATURE_ARRAY) < 0) {
			features.push(GoHxrtFeatureAnalyzer.FEATURE_ARRAY);
			reasons.push({
				feature: GoHxrtFeatureAnalyzer.FEATURE_ARRAY,
				sourceKind: "surface_plan",
				source: "lowered_go_ast:hxrt.Array"
			});
		}
		return GoHxrtFeatureAnalyzer.expandWithReasons(features, reasons);
	}

	function requireGeneratedRuntimeFeature(feature:String, source:String):Void {
		if (compilationContext.inferredHxrtFeatures.indexOf(feature) < 0) {
			compilationContext.inferredHxrtFeatures.push(feature);
		}
		for (reason in compilationContext.inferredHxrtFeatureReasons) {
			if (reason.feature == feature && reason.sourceKind == "compiler_surface" && reason.source == source) {
				return;
			}
		}
		compilationContext.inferredHxrtFeatureReasons.push({
			feature: feature,
			sourceKind: "compiler_surface",
			source: source
		});
	}

	function resetExternImportPaths():Void {
		for (path in externImportPaths.keys()) {
			externImportPaths.remove(path);
		}
		for (path in externImportPackages.keys()) {
			externImportPackages.remove(path);
		}
		for (classPath in usedExternClassPaths.keys()) {
			usedExternClassPaths.remove(classPath);
		}
	}

	function resetRequiredNativeChanElementTypes():Void {
		for (elementType in requiredNativeChanElementTypes.keys()) {
			requiredNativeChanElementTypes.remove(elementType);
		}
	}

	function resetRequiredNativeSliceElementTypes():Void {
		for (elementType in requiredNativeSliceElementTypes.keys()) {
			requiredNativeSliceElementTypes.remove(elementType);
		}
	}

	function resetRequiredNativeMapTypePairs():Void {
		for (signature in requiredNativeMapTypePairs.keys()) {
			requiredNativeMapTypePairs.remove(signature);
		}
	}

	function resetRequiredNativeResultElementTypes():Void {
		for (elementType in requiredNativeResultElementTypes.keys()) {
			requiredNativeResultElementTypes.remove(elementType);
		}
	}

	/**
		What: Record one typed extern import and the class whose lowered use required it.

		Why: staged inline methods can disappear from emitted class output while their
		typed runtime extern call remains. Selective runtime inference must still see
		that surviving authority or it can omit the runtime file that defines the call.

		How: retain the existing import-path/package mapping and a deduplicated Haxe
		class path consumed by `GoHxrtFeatureAnalyzer` after lowering completes.
	**/
	function noteExternImportPath(classType:ClassType, packageName:String):Void {
		var path = externClassImportPath(classType);
		if (path == null || path == "") {
			return;
		}
		recoveryAvailability.noteNativeType(path, externClassTypeName(classType), fullClassName(classType), recoveryModuleSelection(classType.module));
		externImportPaths.set(path, true);
		usedExternClassPaths.set(fullClassName(classType), true);
		if (packageName != null && packageName != "") {
			externImportPackages.set(path, packageName);
		}
	}

	function normalizeMetaName(name:String):String {
		return StringTools.startsWith(name, ":") ? name.substr(1) : name;
	}

	function unwrapMetaExpr(expr:Expr):Expr {
		return switch (expr.expr) {
			case EParenthesis(inner):
				unwrapMetaExpr(inner);
			case EMeta(_, inner):
				unwrapMetaExpr(inner);
			case _:
				expr;
		};
	}

	function readConstStringExpr(expr:Expr):Null<String> {
		return switch (unwrapMetaExpr(expr).expr) {
			case EConst(CString(value, _)):
				value;
			case _:
				null;
		};
	}

	function readMetadataString(meta:MetaAccess, names:Array<GoMetadataName>):Null<String> {
		if (meta == null) {
			return null;
		}
		for (entry in meta.get()) {
			var matches = false;
			for (name in names) {
				if (name.matches(entry.name)) {
					matches = true;
					break;
				}
			}
			if (!matches) {
				continue;
			}
			if (entry.params == null || entry.params.length == 0) {
				Context.fatalError("@" + normalizeMetaName(entry.name) + " requires a string parameter", entry.pos);
				return null;
			}
			var value = readConstStringExpr(entry.params[0]);
			if (value == null) {
				Context.fatalError("@" + normalizeMetaName(entry.name) + " requires a compile-time string parameter", entry.pos);
				return null;
			}
			return StringTools.trim(value);
		}
		return null;
	}

	function hasMetadata(meta:MetaAccess, names:Array<GoMetadataName>):Bool {
		if (meta == null) {
			return false;
		}
		for (entry in meta.get()) {
			for (name in names) {
				if (name.matches(entry.name)) {
					return true;
				}
			}
		}
		return false;
	}

	function externClassImportPath(classType:ClassType):Null<String> {
		var value = readMetadataString(classType.meta, [GoMetadataName.GoImport]);
		if (value == null || value == "") {
			return null;
		}
		// Allow staged stdlib externs to bind to the active runtime import path without
		// hardcoding a module prefix like "snapshot/hxrt".
		if (value == "hxrt") {
			return compilationContext.runtimeImportPath;
		}
		return value;
	}

	function externClassPackageName(classType:ClassType):Null<String> {
		var importPath = externClassImportPath(classType);
		if (importPath == null) {
			return null;
		}

		var packageName = readMetadataString(classType.meta, [GoMetadataName.GoPackage, GoMetadataName.GoPackageAlias]);
		if (packageName == null || packageName == "") {
			var segments = [for (segment in importPath.split("/")) StringTools.trim(segment)];
			var index = segments.length - 1;
			while (index >= 0 && segments[index] == "") {
				index--;
			}
			packageName = index >= 0 ? segments[index] : "";
		}
		if (packageName == null || packageName == "") {
			Context.fatalError('Unable to infer Go package identifier from @:go.import("' + importPath + '")', classType.pos);
			return null;
		}

		return normalizeIdent(packageName);
	}

	function externClassTypeName(classType:ClassType):String {
		var typeName = readMetadataString(classType.meta, [GoMetadataName.GoName, GoMetadataName.NativeName]);
		return typeName == null || typeName == "" ? classType.name : typeName;
	}

	function externFieldName(field:ClassField):String {
		var mapped = readMetadataString(field.meta, [GoMetadataName.GoName, GoMetadataName.NativeName]);
		return mapped == null || mapped == "" ? field.name : mapped;
	}

	function interfaceFieldName(classType:ClassType, field:ClassField):String {
		var mapped = readMetadataString(field.meta, [GoMetadataName.GoName, GoMetadataName.NativeName]);
		if (mapped != null && mapped != "") {
			return normalizeIdent(mapped);
		}
		return normalizeIdent(field.name);
	}

	/**
		What: Compares two elements for `Array.remove` using Haxe `==` semantics.
		Why: Go pointer equality is wrong for Haxe strings, while erased, nullable,
		and non-comparable carriers cannot safely use Go's `==` operator.
		How: Keep typed comparable values native, compare strings by contents, and
		delegate only interface-backed or non-comparable shapes to the narrow runtime
		helper.
	**/
	function lowerArrayElementEqualityExpr(left:GoExpr, right:GoExpr, elementType:Type, elementGoType:String):GoExpr {
		// Abstracts over String store `*string` elements too; compare their contents.
		if (isStringType(elementType) || elementGoType == "*string") {
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringEqualStringPtr"), [left, right]);
		}
		if (elementGoType == "any"
			|| StringTools.startsWith(elementGoType, "[]")
			|| StringTools.startsWith(elementGoType, "map[")
			|| StringTools.startsWith(elementGoType, "func(")) {
			requiresEqualitySurface = true;
			return GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [left, right]);
		}
		return GoExpr.GoBinary("==", left, right);
	}

	/**
		What: Lowers `Array.remove(value)` as a first-match shared-carrier mutation.
		Why: The portable carrier deliberately exposes only representation primitives;
		Haxe equality and first-match policy still need typed compiler lowering.
		How: Evaluate the receiver and value once, range to the first Haxe-equal
		element, then ask the carrier to remove that known slot in place.
	**/
	function lowerArrayRemoveExpr(target:TypedExpr, args:Array<TypedExpr>):LoweredExpr {
		if (args.length != 1) {
			Context.fatalError("Array.remove expects exactly one value", target.pos);
		}
		var site = lowerArrayMutationSite(target);
		var loweredValue = lowerExprWithPrefix(args[0]);
		var valueName = freshTempName("hx_remove_value");
		var indexName = freshTempName("hx_remove_index");
		var elementName = freshTempName("hx_remove_element");
		requiresEqualitySurface = true;
		var indexExpr = GoExpr.GoIdent(indexName);
		var foundBody = [
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "RemoveAt"), [indexExpr])),
			GoStmt.GoReturn(GoExpr.GoBoolLiteral(true))
		];
		var body = site.prefix.concat(loweredValue.prefix).concat([
			GoStmt.GoVarDecl(valueName, "any", loweredValue.expr, false),
			GoStmt.GoVarDecl(indexName, "int", GoExpr.GoIntLiteral(0), true),
			GoStmt.GoWhile(GoExpr.GoBinary("<", indexExpr, GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Len"), [])), [
				GoStmt.GoVarDecl(elementName, "any", GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Get"), [indexExpr]), true),
				GoStmt.GoIf(GoExpr.GoCall(GoExpr.GoIdent("hxrt.HaxeEqual"), [GoExpr.GoIdent(elementName), GoExpr.GoIdent(valueName)]), foundBody, null),
				GoStmt.GoAssign(indexExpr, GoExpr.GoBinary("+", indexExpr, GoExpr.GoIntLiteral(1)))
			]),
			GoStmt.GoReturn(GoExpr.GoBoolLiteral(false))
		]);
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["bool"], body), []),
			isStringLike: false
		};
	}

	/**
		What: Lowers `Array.insert(position, value)` and `Array.unshift(value)` through
		the shared carrier.
		Why: Portable Haxe clamps oversized positions and resolves negative positions
		from the end, behavior owned by the carrier rather than a copied slice header.
		`unshift(value)` is exactly an insertion at position 0, so it reuses this path
		instead of adding a second carrier operation.
		How: Evaluate receiver and arguments once in order, then pass the typed position
		(literal 0 when `position` is null, for `unshift`) and erased value to the
		carrier's in-place insertion operation.
	**/
	function lowerArrayInsertExpr(target:TypedExpr, position:Null<TypedExpr>, value:TypedExpr):LoweredExpr {
		var site = lowerArrayMutationSite(target);
		var positionPrefix = new Array<GoStmt>();
		var positionValue:Null<GoExpr> = null;
		if (position != null) {
			var loweredPosition = lowerExprWithPrefix(position);
			positionPrefix = loweredPosition.prefix;
			positionValue = recoverErasedInt(position, loweredPosition.expr);
		}
		var loweredValue = lowerArrayElementValueWithPrefix(value, target.t);
		var prefix = site.prefix.copy();
		var positionExpr:GoExpr = GoExpr.GoIntLiteral(0);
		if (positionValue != null) {
			var positionName = freshTempName("hx_insert_position");
			prefix = prefix.concat(positionPrefix).concat([GoStmt.GoVarDecl(positionName, "int", positionValue, true)]);
			positionExpr = GoExpr.GoIdent(positionName);
		}
		if (prefix.length == 0 && loweredValue.prefix.length == 0) {
			// `local.unshift(value)` has nothing to evaluate before the call: Go passes
			// the value to the carrier's `any` parameter directly.
			return {
				expr: GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Insert"), [positionExpr, loweredValue.expr]),
				isStringLike: false
			};
		}
		var valueName = freshTempName("hx_insert_value");
		var body = prefix.concat(loweredValue.prefix).concat([
			GoStmt.GoVarDecl(valueName, "any", loweredValue.expr, false),
			GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Insert"), [positionExpr, GoExpr.GoIdent(valueName)]))
		]);
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [], body), []),
			isStringLike: false
		};
	}

	/**
		What: Lowers `Array.shift()` as a first-element removal on the selected
		portable Array representation.
		Why: The shared carrier must mutate one identity for every alias, while the
		native-slice fallback must write its shortened header back to the source site.
		How: Evaluate the receiver once, return the correct empty value, then combine
		the carrier's existing read/removal primitives or a structured native slice.
	**/
	function lowerArrayShiftExpr(target:TypedExpr, returnType:Type):LoweredExpr {
		var site = lowerArrayMutationSite(target);
		var shared = usesSharedArrayCarrier(target);
		var resultType = shared ? valueStorageGoType(returnType) : typeToGoType(returnType);
		var body = if (shared) {
			var valueName = freshTempName("hx_value");
			var shifted = coerceStoredArrayElementExpr(GoExpr.GoIdent(valueName), returnType);
			site.prefix.concat([
				GoStmt.GoVarDecl(valueName, "any", GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Get"), [GoExpr.GoIntLiteral(0)]), true),
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "RemoveAt"), [GoExpr.GoIntLiteral(0)])),
				GoStmt.GoReturn(shifted)
			]);
		} else {
			var lenName = freshTempName("hx_len");
			var valueName = freshTempName("hx_value");
			var zeroName = freshTempName("hx_zero");
			site.prefix.concat([
				GoStmt.GoVarDecl(lenName, "int", GoExpr.GoCall(GoExpr.GoIdent("len"), [site.tempExpr]), true),
				GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(lenName), GoExpr.GoIntLiteral(0)), [
					GoStmt.GoVarDecl(zeroName, resultType, null, false),
					GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
				],
					null),
				GoStmt.GoVarDecl(valueName, resultType, GoExpr.GoIndex(site.tempExpr, GoExpr.GoIntLiteral(0)), true),
				GoStmt.GoAssign(site.tempExpr, GoExpr.GoSlice(site.tempExpr, GoExpr.GoIntLiteral(1), null))
			]).concat(site.writeBack(site.tempExpr)).concat([GoStmt.GoReturn(GoExpr.GoIdent(valueName))]);
		};
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [resultType], body), []),
			isStringLike: isStringType(returnType)
		};
	}

	/**
		What: Lowers portable `Array.slice(start, end)` into a detached Array.
		Why: Haxe permits negative and clamped bounds, while a raw Go slice would
		both panic on those bounds and alias the source storage.
		How: Delegate bound normalization and copying to the shared Array runtime.
		Omitted ends use a typed fast path; explicit ends use the runtime's validated
		`Null<Int>` ABI adapter, which reads a nil end as omitted. That adapter takes
		Go `any`, so the end is lowered as Haxe typed it (`sourceArgs`):
		`intrinsicCallArgs` reads a `?end:Int` parameter as Int, and a null one
		failed the Go assertion `end.(int)`. Native slice representations use
		sibling helpers and are narrowed back into the portable return
		representation when required.
	**/
	function lowerArraySliceExpr(target:TypedExpr, args:Array<TypedExpr>, sourceArgs:Array<TypedExpr>, returnType:Type):LoweredExpr {
		if (args.length < 1 || args.length > 2) {
			Context.fatalError("Array.slice expects a start and optional end", target.pos);
		}
		final targetExpr = recoverSharedArrayReceiver(target, lowerExpr(target).expr);
		final startExpr = recoverErasedInt(args[0], lowerExpr(args[0]).expr);
		final hasEnd = args.length == 2;
		final endExpr = hasEnd ? lowerExpr(sourceArgs[1]).expr : null;
		if (usesSharedArrayCarrier(target)) {
			return {
				expr: GoExpr.GoCall(GoExpr.GoSelector(targetExpr, hasEnd ? "SliceOptional" : "SliceFrom"), hasEnd ? [startExpr, endExpr] : [startExpr]),
				isStringLike: false
			};
		}

		var sliced = GoExpr.GoCall(GoExpr.GoIdent(hasEnd ? "hxrt.SliceValuesOptional" : "hxrt.SliceValuesFrom"),
			hasEnd ? [targetExpr, startExpr, endExpr] : [targetExpr, startExpr]);
		if (isHaxeArrayType(returnType)) {
			sliced = GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArrayFromValues"), [lowerTypedSliceToAnyByGoType(sliced, arrayElementGoType(target.t))]);
		}
		return {expr: sliced, isStringLike: false};
	}

	/**
		What: Lowers portable `Array.concat(other)` into a detached shared carrier.
		Why: A raw selector has no Go implementation, and reusing either operand's
		storage would violate Haxe's non-mutating concat contract.
		How: Evaluate both operands once in source order, copy the receiver, then append
		the other carrier's stored values to that new identity.
	**/
	function lowerArrayConcatExpr(target:TypedExpr, args:Array<TypedExpr>):Null<LoweredExpr> {
		if (args.length != 1) {
			Context.fatalError("Array.concat expects exactly one Array", target.pos);
		}
		if (!usesSharedArrayCarrier(target) || !usesSharedArrayCarrier(args[0])) {
			return null;
		}

		var loweredTarget = lowerExprWithPrefix(target);
		var loweredOther = lowerExprWithPrefix(args[0]);
		var targetName = freshTempName("hx_concat_target");
		var otherName = freshTempName("hx_concat_other");
		var resultName = freshTempName("hx_concat_result");
		var itemName = freshTempName("hx_concat_item");
		var body = loweredTarget.prefix.concat([
			GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
		]).concat(loweredOther.prefix).concat([
			GoStmt.GoVarDecl(otherName, "*hxrt.Array", recoverSharedArrayReceiver(args[0], loweredOther.expr), true),
			GoStmt.GoVarDecl(resultName, "*hxrt.Array", GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent(targetName), "Copy"), []), true),
			GoStmt.GoRangeStmt(null, itemName, GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent(otherName), "Values"), []), true, [
				GoStmt.GoExprStmt(GoExpr.GoCall(GoExpr.GoSelector(GoExpr.GoIdent(resultName), "Push"), [GoExpr.GoIdent(itemName)]))
			]),
			GoStmt.GoReturn(GoExpr.GoIdent(resultName))
		]);
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["*hxrt.Array"], body), []),
			isStringLike: false
		};
	}

	/**
		What: Lowers the portable Array searches `indexOf(value, ?fromIndex)`,
		`lastIndexOf(value, ?fromIndex)`, and `contains(value)` with Haxe equality.
		Why: The shared carrier exposes representation primitives only; Go has no
		matching method, and Go's `==` is wrong for Haxe strings and erased values.
		The value is stored with the element's Go type, so a `null` argument (for
		example `names.contains(null)`) becomes a typed nil instead of an untyped one.
		How: Evaluate the receiver, the value, and the start once, in source order, and
		only then read the length. An omitted or null start searches from the first
		(forward) or last (backward) element. A forward start counts a negative value
		from the end and clamps it to 0. A backward start counts a negative value from
		the end and clamps a start at or past the end to the last element, so a start
		that stays below 0 finds nothing, as the Haxe API documents (the `--interp`
		evaluator instead clamps it to 0; JS, C++, and Python follow the documentation).
		Then scan the typed elements with the common Array equality lowering.
		The start comes from `classifyOptionalIntArg`, which reads it as Haxe typed
		it (`sourceArgs`), so a null `?fromIndex:Int` parameter reaches the nil check
		instead of failing a Go `int` assertion. A start that cannot be null is a Go
		`int` with no check, except an Int read from `any` storage (an `Array<Int>`
		element read past the end is null).
	**/
	function lowerArraySearchExpr(target:TypedExpr, args:Array<TypedExpr>, sourceArgs:Array<TypedExpr>, kind:ArraySearchKind):Null<LoweredExpr> {
		var methodName = switch (kind) {
			case FirstIndex: "indexOf";
			case LastIndex: "lastIndexOf";
			case Membership: "contains";
		};
		var acceptsStart = kind != Membership;
		if (args.length < 1 || args.length > (acceptsStart ? 2 : 1)) {
			Context.fatalError("Array." + methodName + " expects a value" + (acceptsStart ? " and optional start index" : ""), target.pos);
		}
		if (!usesSharedArrayCarrier(target)) {
			return null;
		}
		var elementType = arrayElementType(target.t);
		if (elementType == null) {
			return null;
		}

		var backward = kind == LastIndex;
		var tempPrefix = "hx_" + methodName.toLowerCase();
		var loweredTarget = lowerExprWithPrefix(target);
		var loweredValue = lowerReturnedExprWithExpectedType(args[0], elementType);
		var startArg:Null<TypedExpr> = null;
		var nullableStart = false;
		switch (classifyOptionalIntArg(args, sourceArgs, 1)) {
			case Omitted:
			case Nullable(start):
				startArg = start;
				nullableStart = true;
			case Plain(start):
				startArg = start;
				nullableStart = exprBackedByAny(start);
		}
		var loweredStart = startArg == null ? null : lowerExprWithPrefix(startArg);
		var targetName = freshTempName(tempPrefix + "_target");
		var valueName = freshTempName(tempPrefix + "_value");
		var lengthName = freshTempName(tempPrefix + "_length");
		var indexName = freshTempName(tempPrefix + "_index");
		var elementName = freshTempName(tempPrefix + "_element");
		var elementGoType = valueStorageGoType(elementType);
		var targetExpr = GoExpr.GoIdent(targetName);
		var lengthExpr = GoExpr.GoIdent(lengthName);
		var indexExpr = GoExpr.GoIdent(indexName);
		var defaultStart = backward ? GoExpr.GoBinary("-", lengthExpr, GoExpr.GoIntLiteral(1)) : GoExpr.GoIntLiteral(0);

		var body = loweredTarget.prefix.concat([
			GoStmt.GoVarDecl(targetName, "*hxrt.Array", recoverSharedArrayReceiver(target, loweredTarget.expr), true)
		]).concat(loweredValue.prefix).concat([GoStmt.GoVarDecl(valueName, elementGoType, loweredValue.expr, false)]);
		var lengthDecl = GoStmt.GoVarDecl(lengthName, "int", GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Len"), []), true);
		if (startArg == null || loweredStart == null) {
			body = body.concat([lengthDecl, GoStmt.GoVarDecl(indexName, "int", defaultStart, true)]);
		} else {
			var normalizeStart = backward ? [
				GoStmt.GoIf(GoExpr.GoBinary("<", indexExpr, GoExpr.GoIntLiteral(0)),
					[GoStmt.GoAssign(indexExpr, GoExpr.GoBinary("+", lengthExpr, indexExpr))], null),
				GoStmt.GoIf(GoExpr.GoBinary(">=", indexExpr, lengthExpr), [GoStmt.GoAssign(indexExpr, defaultStart)], null)
			] : [
				GoStmt.GoIf(GoExpr.GoBinary("<", indexExpr, GoExpr.GoIntLiteral(0)),
					[GoStmt.GoAssign(indexExpr, GoExpr.GoBinary("+", lengthExpr, indexExpr))], null),
				GoStmt.GoIf(GoExpr.GoBinary("<", indexExpr, GoExpr.GoIntLiteral(0)), [GoStmt.GoAssign(indexExpr, GoExpr.GoIntLiteral(0))], null)
				];
			body = body.concat(loweredStart.prefix);
			if (nullableStart) {
				// A `Null<Int>` start that holds null at run time means "omitted".
				var startInputName = freshTempName(tempPrefix + "_start");
				var startInput = GoExpr.GoIdent(startInputName);
				body = body.concat([
					GoStmt.GoVarDecl(startInputName, "any", loweredStart.expr, false),
					lengthDecl,
					GoStmt.GoVarDecl(indexName, "int", defaultStart, true),
					GoStmt.GoIf(GoExpr.GoBinary("!=", startInput, GoExpr.GoNil), [
						GoStmt.GoAssign(indexExpr, GoExpr.GoCall(GoExpr.GoIdent("hxrt.IntFromNullableAny"), [startInput]))
					].concat(normalizeStart), null)
				]);
			} else {
				body = body.concat([
					GoStmt.GoVarDecl(indexName, "int", recoverErasedInt(startArg, loweredStart.expr), true),
					lengthDecl
				]).concat(normalizeStart);
			}
		}

		var storedElement = coerceStoredArrayElementExpr(GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Get"), [indexExpr]), elementType);
		var equal = lowerArrayElementEqualityExpr(GoExpr.GoIdent(elementName), GoExpr.GoIdent(valueName), elementType, elementGoType);
		var found:GoExpr = kind == Membership ? GoExpr.GoBoolLiteral(true) : indexExpr;
		var missing:GoExpr = kind == Membership ? GoExpr.GoBoolLiteral(false) : GoExpr.GoIntLiteral(-1);
		body = body.concat([
			GoStmt.GoWhile(backward ? GoExpr.GoBinary(">=", indexExpr, GoExpr.GoIntLiteral(0)) : GoExpr.GoBinary("<", indexExpr, lengthExpr), [
				GoStmt.GoVarDecl(elementName, elementGoType, storedElement, true),
				GoStmt.GoIf(equal, [GoStmt.GoReturn(found)], null),
				GoStmt.GoAssign(indexExpr, GoExpr.GoBinary(backward ? "-" : "+", indexExpr, GoExpr.GoIntLiteral(1)))
			]),
			GoStmt.GoReturn(missing)
		]);
		return {
			expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [kind == Membership ? "bool" : "int"], body), []),
			isStringLike: false
		};
	}

	/**
		What: Lowers portable `Array.splice(pos, len)` through the shared carrier.
		Why: The carrier owns Haxe's splice rules (negative and clamped positions, a
		negative length that removes nothing) and must shorten the one Array identity
		that every alias shares, then return the removed values as a new Array.
		How: Recover a receiver read from another shared Array and erased Int
		positions, then call the carrier's `Splice`. Native slice storage keeps the
		generic path; no Haxe API exposes `splice` on it.
	**/
	function lowerArraySpliceExpr(target:TypedExpr, args:Array<TypedExpr>):Null<LoweredExpr> {
		if (args.length != 2) {
			Context.fatalError("Array.splice expects a position and a length", target.pos);
		}
		if (!usesSharedArrayCarrier(target)) {
			return null;
		}
		return {
			expr: GoExpr.GoCall(GoExpr.GoSelector(recoverSharedArrayReceiver(target, lowerExpr(target).expr), "Splice"), [
				recoverErasedInt(args[0], lowerExpr(args[0]).expr),
				recoverErasedInt(args[1], lowerExpr(args[1]).expr)
			]),
			isStringLike: false
		};
	}

	function lowerArrayInstanceCall(callee:TypedExpr, args:Array<TypedExpr>, sourceArgs:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		var methodCall = asArrayMethodCall(callee);
		if (methodCall == null || !isArrayType(methodCall.target.t)) {
			return null;
		}

		return switch (methodCall.methodName) {
			case "concat":
				lowerArrayConcatExpr(methodCall.target, args);
			case "indexOf":
				lowerArraySearchExpr(methodCall.target, args, sourceArgs, FirstIndex);
			case "lastIndexOf":
				lowerArraySearchExpr(methodCall.target, args, sourceArgs, LastIndex);
			case "contains":
				lowerArraySearchExpr(methodCall.target, args, sourceArgs, Membership);
			case "remove":
				lowerArrayRemoveExpr(methodCall.target, args);
			case "insert":
				if (args.length != 2) {
					Context.fatalError("Array.insert expects a position and value", methodCall.target.pos);
				}
				lowerArrayInsertExpr(methodCall.target, args[0], args[1]);
			case "unshift" if (args.length == 1 && usesSharedArrayCarrier(methodCall.target)):
				lowerArrayInsertExpr(methodCall.target, null, args[0]);
			case "splice":
				lowerArraySpliceExpr(methodCall.target, args);
			// The carrier owns these representation operations directly: in-place
			// reversal, null-extending or truncating resize, and Haxe text through the
			// carrier's fmt.Stringer, which `hxrt.StdString` already uses.
			case "reverse" if (args.length == 0 && usesSharedArrayCarrier(methodCall.target)):
				{
					expr: GoExpr.GoCall(GoExpr.GoSelector(recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr), "Reverse"), []),
					isStringLike: false
				};
			case "resize" if (args.length == 1 && usesSharedArrayCarrier(methodCall.target)):
				{
					expr: GoExpr.GoCall(GoExpr.GoSelector(recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr), "SetLength"),
						[recoverErasedInt(args[0], lowerExpr(args[0]).expr)]),
					isStringLike: false
				};
			case "toString" if (args.length == 0 && usesSharedArrayCarrier(methodCall.target)):
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.StdString"), [recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr)]),
					isStringLike: true
				};
			case "copy" if (args.length == 0):
				var shared = usesSharedArrayCarrier(methodCall.target);
				var receiver = recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr);
				var copied = shared ? GoExpr.GoCall(GoExpr.GoSelector(receiver, "Copy"), []) : cloneArrayExpr(receiver, methodCall.target.t);
				if (!shared && isHaxeArrayType(returnType)) {
					copied = GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArrayFromValues"),
						[lowerTypedSliceToAnyByGoType(copied, arrayElementGoType(methodCall.target.t))]);
				}
				{
					expr: copied,
					isStringLike: false
				};
			case "sort" if (args.length == 1 && usesSharedArrayCarrier(methodCall.target)):
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.ArraySort"), [
						recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr),
						lowerTypedComparatorToAny(lowerExpr(args[0]).expr, methodCall.target.t)
					]),
					isStringLike: false
				};
			case "join":
				var delimiterExpr = args.length > 0 ? lowerExpr(args[0]).expr : GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringFromLiteral"),
					[GoExpr.GoStringLiteral("")]);
				var targetExpr = recoverSharedArrayReceiver(methodCall.target, lowerExpr(methodCall.target).expr);
				var sourceExpr = usesSharedArrayCarrier(methodCall.target) ? GoExpr.GoCall(GoExpr.GoSelector(targetExpr, "Values"),
					[]) : lowerTypedArrayToAnyCoerce(targetExpr, methodCall.target.t);
				{
					expr: GoExpr.GoCall(GoExpr.GoIdent("hxrt.StringJoinAny"), [sourceExpr, delimiterExpr]),
					isStringLike: true
				};
			case "push":
				var site = lowerArrayMutationSite(methodCall.target);
				var shared = usesSharedArrayCarrier(methodCall.target);
				var pushArgs = shared ? [] : [site.tempExpr];
				var shouldMaskToByte = isBytesBufferStorageArray(methodCall.target);
				var prefix = site.prefix.copy();
				for (arg in args) {
					var loweredArg = lowerArrayElementValueWithPrefix(arg, methodCall.target.t);
					prefix = prefix.concat(loweredArg.prefix);
					var appendValue = loweredArg.expr;
					if (shouldMaskToByte) {
						appendValue = GoExpr.GoBinary("&", appendValue, GoExpr.GoIntLiteral(255));
					}
					pushArgs.push(appendValue);
				}
				var body = if (shared) {
					prefix.concat([
						GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Push"), pushArgs))
					]);
				} else {
					prefix.concat([
						GoStmt.GoAssign(site.tempExpr, GoExpr.GoCall(GoExpr.GoIdent("append"), pushArgs))
					]).concat(site.writeBack(site.tempExpr)).concat([GoStmt.GoReturn(GoExpr.GoCall(GoExpr.GoIdent("len"), [site.tempExpr]))]);
				};
				{
					expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], ["int"], body), []),
					isStringLike: false
				};
			case "pop" if (args.length == 0):
				var site = lowerArrayMutationSite(methodCall.target);
				var shared = usesSharedArrayCarrier(methodCall.target);
				var resultType = shared ? valueStorageGoType(returnType) : typeToGoType(returnType);
				var body = if (shared) {
					var popped = coerceStoredArrayElementExpr(GoExpr.GoCall(GoExpr.GoSelector(site.tempExpr, "Pop"), []), returnType);
					site.prefix.concat([GoStmt.GoReturn(popped)]);
				} else {
					var lenName = freshTempName("hx_len");
					var valueName = freshTempName("hx_value");
					var zeroName = freshTempName("hx_zero");
					site.prefix.concat([
						GoStmt.GoVarDecl(lenName, "int", GoExpr.GoCall(GoExpr.GoIdent("len"), [site.tempExpr]), true),
						GoStmt.GoIf(GoExpr.GoBinary("==", GoExpr.GoIdent(lenName), GoExpr.GoIntLiteral(0)), [
							GoStmt.GoVarDecl(zeroName, resultType, null, false),
							GoStmt.GoReturn(GoExpr.GoIdent(zeroName))
						],
							null),
						GoStmt.GoVarDecl(valueName, resultType,
							GoExpr.GoIndex(site.tempExpr, GoExpr.GoBinary("-", GoExpr.GoIdent(lenName), GoExpr.GoIntLiteral(1))), true),
						GoStmt.GoAssign(site.tempExpr,
							GoExpr.GoSlice(site.tempExpr, null, GoExpr.GoBinary("-", GoExpr.GoIdent(lenName), GoExpr.GoIntLiteral(1))))
					]).concat(site.writeBack(site.tempExpr)).concat([GoStmt.GoReturn(GoExpr.GoIdent(valueName))]);
				};
				{
					expr: GoExpr.GoCall(GoExpr.GoFuncLiteral([], [resultType], body), []),
					isStringLike: isStringType(returnType)
				};
			case "shift" if (args.length == 0):
				lowerArrayShiftExpr(methodCall.target, returnType);
			case "slice":
				lowerArraySliceExpr(methodCall.target, args, sourceArgs, returnType);
			case _:
				null;
		};
	}

	function lowerRestAbstractCall(callee:TypedExpr, args:Array<TypedExpr>, returnType:Type):Null<LoweredExpr> {
		var isAppend = isStaticCall(callee, "Rest_Impl_", ["haxe", "_Rest"], "append");
		var isPrepend = isStaticCall(callee, "Rest_Impl_", ["haxe", "_Rest"], "prepend");
		if (!isAppend && !isPrepend) {
			return null;
		}

		if (args.length < 2) {
			Context.fatalError("haxe.Rest helper lowering requires source and value arguments", callee.pos);
			return null;
		}

		var sourceExpr = lowerExpr(args[0]).expr;
		var valueExpr = lowerExpr(args[1]).expr;
		var elementType = restElementType(args[0].t);
		var elementGoType = elementType == null ? arrayElementGoType(returnType) : scalarGoType(elementType);
		var sliceType = "[]" + elementGoType;

		return {
			expr: isAppend ? appendClonedArrayExpr(sourceExpr, valueExpr, sliceType,
				elementGoType) : prependClonedArrayExpr(sourceExpr, valueExpr, sliceType, elementGoType),
			isStringLike: false
		};
	}

	function hasExternReceiverMeta(field:ClassField):Bool {
		return hasMetadata(field.meta, [GoMetadataName.GoReceiver]);
	}

	/**
		What: Identifies an extern that represents a concrete Go struct.
		Why: Go struct zero values use composite literals, not Haxe constructor symbols.
		How: Require both an extern class and the explicit metadata emitted by goextern.
	**/
	function isNativeGoStructExtern(classType:ClassType):Bool {
		return classType.isExtern && hasMetadata(classType.meta, [GoMetadataName.GoStruct]);
	}

	/** Identifies a pointer-backed extern whose corresponding Go type can cross a call boundary by value. */
	function isNativeGoValueExtern(classType:ClassType):Bool {
		return classType.isExtern && hasMetadata(classType.meta, [GoMetadataName.GoStruct, GoMetadataName.GoValueType]);
	}

	/** Builds the qualified structured-AST type used by a native zero-value literal. */
	function nativeGoStructType(classType:ClassType):GoType {
		var packageName = externClassPackageName(classType);
		if (packageName == null) {
			Context.fatalError("Native Go struct extern requires @:go.import metadata", classType.pos);
			return GoType.named(externClassTypeName(classType));
		}
		noteExternImportPath(classType, packageName);
		return GoType.qualified(GoPackageName.named(packageName), externClassTypeName(classType));
	}

	function hasExternValueErrorMeta(field:ClassField):Bool {
		return hasMetadata(field.meta, [GoMetadataName.GoValueError, GoMetadataName.GoValueErrorAlias]);
	}

	function hasExternTupleReturnMeta(field:ClassField):Bool {
		return hasMetadata(field.meta, [GoMetadataName.GoTupleReturn, GoMetadataName.GoTupleReturnAlias]);
	}

	function classTypeName(classType:ClassType):String {
		if (classType.isExtern) {
			var packageName = externClassPackageName(classType);
			if (packageName != null) {
				noteExternImportPath(classType, packageName);
				return packageName + "." + externClassTypeName(classType);
			}
		}
		noteStdlibClass(classType);
		return GoNaming.typeSymbol(classType.pack, classType.name);
	}

	function enumTypeName(enumType:EnumType):String {
		noteStdlibEnum(enumType);
		return GoNaming.typeSymbol(enumType.pack, enumType.name);
	}

	function constructorSymbol(classType:ClassType):String {
		noteStdlibClass(classType);
		return GoNaming.constructorSymbol(classType.pack, classType.name);
	}

	function enumConstructorSymbol(enumType:EnumType, fieldName:String):String {
		return enumTypeName(enumType) + "_" + normalizeIdent(fieldName);
	}

	function staticSymbol(classType:ClassType, fieldName:String):String {
		noteStdlibClass(classType);
		return GoNaming.staticSymbol(classType.pack, classType.name, fieldName, isSelectedMainClass(classType) ? outputIdentity.entrySymbol.value() : null,
			reservedGoNames);
	}

	function normalizeIdent(name:String):String {
		return GoNaming.normalizeIdent(name);
	}

	function cloneArrayExpr(sourceExpr:GoExpr, sourceType:Type):GoExpr {
		var elementGoType = arrayElementGoType(sourceType);
		var sliceType = "[]" + elementGoType;
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "src", typeName: sliceType}], [sliceType], [
			GoStmt.GoRaw("out := append(" + sliceType + "{}, src...)"),
			GoStmt.GoReturn(GoExpr.GoIdent("out"))
		]), [sourceExpr]);
	}

	function appendClonedArrayExpr(sourceExpr:GoExpr, valueExpr:GoExpr, sliceType:String, elementGoType:String):GoExpr {
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "src", typeName: sliceType}, {name: "value", typeName: elementGoType}], [sliceType], [
			GoStmt.GoRaw("out := append(" + sliceType + "{}, src...)"),
			GoStmt.GoRaw("out = append(out, value)"),
			GoStmt.GoReturn(GoExpr.GoIdent("out"))
		]), [sourceExpr, valueExpr]);
	}

	function prependClonedArrayExpr(sourceExpr:GoExpr, valueExpr:GoExpr, sliceType:String, elementGoType:String):GoExpr {
		return GoExpr.GoCall(GoExpr.GoFuncLiteral([{name: "src", typeName: sliceType}, {name: "value", typeName: elementGoType}], [sliceType],
			[GoStmt.GoRaw("return append(" + sliceType + "{value}, src...)")]),
			[sourceExpr, valueExpr]);
	}

	/**
		Lowers one Haxe module with a temporary-name sequence owned by that module.

		Generated temporaries live inside functions or immediately invoked function
		literals, so their names only need to be unique within one generated module.
		Keeping a counter for each module prevents an unrelated module from changing
		the generated bytes while preserving one deterministic sequence when a Haxe
		module contains more than one type.
	**/
	function lowerModuleDecls(moduleName:String, lower:Void->Array<GoDecl>):Array<GoDecl> {
		var previousCounter = tempVarCounter;
		tempVarCounter = tempVarCountersByModule.exists(moduleName) ? tempVarCountersByModule.get(moduleName) : 0;
		var decls = lower();
		tempVarCountersByModule.set(moduleName, tempVarCounter);
		tempVarCounter = previousCounter;
		return decls;
	}

	/**
		Lowers one compiler-owned declaration with its own temporary-name sequence.

		Why: recovery helpers and generated method resolvers are built after module
		lowering. They shared one counter for the whole compilation, which also kept
		counting across discovery passes, so adding one helper renumbered the
		temporaries in every helper built after it.

		What: temporaries inside the built code start again at 1. Callers use it only
		for code that is its own Go function or function literal, because names only
		need to be unique inside one function scope.

		How: like `lowerModuleDecls`, save the shared counter, reset it, build, and
		restore it.
	**/
	function lowerWithLocalTemps<T>(build:Void->T):T {
		var previousCounter = tempVarCounter;
		tempVarCounter = 0;
		var result = build();
		tempVarCounter = previousCounter;
		return result;
	}

	function freshTempName(prefix:String):String {
		tempVarCounter++;
		return prefix + "_" + tempVarCounter;
	}

	/**
		What: Recognizes a call of an Array method on an Array receiver.
		Why: The statement forms of `push` and `pop` and the Array method lowerings
		build Go `append`, slicing or carrier calls on the receiver, which compile
		only for a value that the compiler stores as an Array. A `Dynamic` value, or
		a structure with a `push` or `pop` function field, is Go `any` or
		`hxrt.Anonymous`; it keeps its own call path (staged `Reflect` for
		`Dynamic`, the structure's function field otherwise).
		How: Accept a field of the Array class, and a structure or `Dynamic` field
		access only when the receiver's static type is an Array type.
	**/
	function asArrayMethodCall(callee:TypedExpr):Null<ArrayMethodCall> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				if (classType.pack.length == 0 && classType.name == "Array") {
					{target: target, methodName: field.get().name};
				} else {
					null;
				}
			case TField(target, FAnon(field)) if (isArrayType(target.t)):
				{target: target, methodName: field.get().name};
			case TField(target, FDynamic(name)) if (isArrayType(target.t)):
				{target: target, methodName: name};
			case _:
				null;
		};
	}

	function asGoChanMethodCall(callee:TypedExpr):Null<GoChanMethodCall> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var elementType = goChanElementType(target.t);
				if (isGoChanClass(classType) && elementType != null) {
					{
						target: target,
						methodName: field.get().name,
						elementType: elementType
					};
				} else {
					null;
				}
			case TMeta(_, inner):
				asGoChanMethodCall(inner);
			case TParenthesis(inner):
				asGoChanMethodCall(inner);
			case TCast(inner, _):
				asGoChanMethodCall(inner);
			case _:
				null;
		};
	}

	function asGoSliceMethodCall(callee:TypedExpr):Null<GoSliceMethodCall> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var elementType = goSliceElementType(target.t);
				if (isGoSliceClass(classType) && elementType != null) {
					{
						target: target,
						methodName: field.get().name,
						elementType: elementType
					};
				} else {
					null;
				}
			case TMeta(_, inner):
				asGoSliceMethodCall(inner);
			case TParenthesis(inner):
				asGoSliceMethodCall(inner);
			case TCast(inner, _):
				asGoSliceMethodCall(inner);
			case _:
				null;
		};
	}

	function asGoMapMethodCall(callee:TypedExpr):Null<GoMapMethodCall> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var pair = goMapTypePair(target.t);
				if (isGoMapClass(classType) && pair != null) {
					{
						target: target,
						methodName: field.get().name,
						keyType: pair.keyType,
						valueType: pair.valueType
					};
				} else {
					null;
				}
			case TMeta(_, inner):
				asGoMapMethodCall(inner);
			case TParenthesis(inner):
				asGoMapMethodCall(inner);
			case TCast(inner, _):
				asGoMapMethodCall(inner);
			case _:
				null;
		};
	}

	function asGoResultMethodCall(callee:TypedExpr):Null<GoResultMethodCall> {
		return switch (callee.expr) {
			case TField(target, FInstance(classRef, _, field)):
				var classType = classRef.get();
				var elementType = goResultElementType(target.t);
				if (isGoResultClass(classType) && elementType != null) {
					{
						target: target,
						methodName: field.get().name,
						elementType: elementType
					};
				} else {
					null;
				}
			case TMeta(_, inner):
				asGoResultMethodCall(inner);
			case TParenthesis(inner):
				asGoResultMethodCall(inner);
			case TCast(inner, _):
				asGoResultMethodCall(inner);
			case _:
				null;
		};
	}

	function unsupportedExpr(expr:TypedExpr, message:String):LoweredExpr {
		Context.fatalError(message + " :: " + Std.string(expr.expr), expr.pos);
		return {expr: GoExpr.GoNil, isStringLike: false};
	}
	#end
}
