package reflaxe.go.ast;

/**
	What: One generated Go source file before target printing.
	Why: Package and import identity must remain validated and traversable through
	all AST passes, rather than becoming trusted target text at file assembly.
	How: Lowering supplies typed names/paths, transforms preserve them, and the
	printer owns package/import syntax.
**/
typedef GoFile = {
	final packageName:GoPackageName;
	final imports:Array<GoImportPath>;
	final decls:Array<GoDecl>;
}

/**
	What: A named structural Go type slot reused by parameters, receivers, and
	struct fields.
	Why: Those positions share printing/import behavior even though an empty name
	is meaningful only for embedded fields.
	How: The containing declaration supplies the context; `typeName` is always a
	validated `GoType`.
**/
typedef GoParam = {
	final name:String;
	final typeName:GoType;
}

/**
	What: One method signature carried by a declared Go interface.
	Why: Structural parameter/result types keep method-set imports visible.
	How: The interface printer renders the typed lists in declaration context.
**/
typedef GoInterfaceMethod = {
	final name:String;
	final params:Array<GoParam>;
	final results:Array<GoType>;
}

typedef GoSwitchCase = {
	final values:Array<GoExpr>;
	final body:Array<GoStmt>;
}

/**
	What: One typed case arm in a Go type switch.
	Why: Case types can reference imports and must not bypass type validation.
	How: Transforms preserve the `GoType`; the switch printer owns case syntax.
**/
typedef GoTypeSwitchCase = {
	final typeName:GoType;
	final body:Array<GoStmt>;
}

typedef GoSelectCase = {
	final clause:GoSelectClause;
	final body:Array<GoStmt>;
}

enum GoSelectClause {
	GoSelectSend(channel:GoExpr, value:GoExpr);
	GoSelectRecv(recv:GoExpr);
	GoSelectRecvAssign(target:GoExpr, recv:GoExpr, useShort:Bool);

	/**
		Why: non-blocking channel lowering must distinguish a temporarily empty
		channel from a selected receive on a drained closed channel.
		What: a select receive assignment with both value and comma-ok targets.
		How: the printer emits `case value, received := <-channel:` (or `=` when
		`useShort` is false), and every AST transform rewrites both targets.
	**/
	GoSelectRecvAssignOk(target:GoExpr, okTarget:GoExpr, recv:GoExpr, useShort:Bool);

	GoSelectDefault;
}

enum GoDecl {
	GoInterfaceDecl(name:String, methods:Array<GoInterfaceMethod>);
	GoStructDecl(name:String, fields:Array<GoParam>);
	GoGlobalVarDecl(name:String, typeName:GoType, value:Null<GoExpr>);
	GoFuncDecl(name:String, receiver:Null<GoParam>, params:Array<GoParam>, results:Array<GoType>, body:Array<GoStmt>);
}

enum GoStmt {
	GoVarDecl(name:String, typeName:Null<GoType>, value:Null<GoExpr>, useShort:Bool);

	/**
		What: Assign one multi-result Go expression to two or more named targets.
		Why: Typed runtime boundaries commonly return `(value, error)` or
		`(value, eof, error)`; representing that syntax as `GoRaw` hides expressions
		from import analysis and transform passes.
		How: `useShort` selects `:=` when every name is new in the current scope or
		`=` when every name already exists. The printer emits the comma-separated
		names before the typed value expression; mixed new/existing short declarations
		are intentionally outside this node's contract.
	**/
	GoMultiAssign(names:Array<String>, value:GoExpr, useShort:Bool);

	/**
		What: Assign one value or apply one closed compound-assignment operator.
		Why: Free-form `+=` and related statement text hid both operands from passes.
		How: Omitting `op` preserves the ordinary `=` form used by existing lowering.
	**/
	GoAssign(left:GoExpr, right:GoExpr, ?op:GoAssignmentOperator);

	/**
		What: Apply Go's statement-only `++` or `--` form to a typed target.
		Why: Modeling it as an expression would admit illegal nesting and lose lvalue
		reads during analysis.
		How: `GoIncDecOperator` owns the closed direction and the printer adds the
		postfix token.
	**/
	GoIncDec(target:GoExpr, op:GoIncDecOperator);

	GoExprStmt(expr:GoExpr);
	GoGoStmt(call:GoExpr);
	GoDeferStmt(call:GoExpr);
	GoSendStmt(channel:GoExpr, value:GoExpr);
	GoRaw(code:String);
	GoWhile(cond:GoExpr, body:Array<GoStmt>);

	/**
		What: A classic Go loop with typed initializer, condition, and post slots.
		Why: Counted loops were previously emitted as multi-line `GoRaw` fragments.
		How: `GoSimpleStmt` prevents block-only statements from entering the clause;
		null init/post values also cover condition-only and infinite loops.
	**/
	GoFor(initializer:Null<GoSimpleStmt>, condition:Null<GoExpr>, post:Null<GoSimpleStmt>, body:Array<GoStmt>);

	GoLabeled(label:String, stmt:GoStmt);
	GoRangeStmt(keyName:Null<String>, valueName:Null<String>, source:GoExpr, useShort:Bool, body:Array<GoStmt>);
	GoIf(cond:GoExpr, thenBody:Array<GoStmt>, elseBody:Null<Array<GoStmt>>);
	GoSwitch(value:GoExpr, cases:Array<GoSwitchCase>, defaultBody:Null<Array<GoStmt>>);
	GoTypeSwitch(value:GoExpr, bindingName:Null<String>, cases:Array<GoTypeSwitchCase>, defaultBody:Null<Array<GoStmt>>);
	GoSelect(cases:Array<GoSelectCase>);
	GoBreak(label:Null<String>);
	GoContinue;
	GoReturn(expr:Null<GoExpr>);

	/** Return two or more typed values, including a successful nil result and match flag. */
	GoReturnValues(values:Array<GoExpr>);
}

enum GoExpr {
	GoIdent(name:String);
	GoIntLiteral(value:Int);
	GoFloatLiteral(value:String);
	GoBoolLiteral(value:Bool);
	GoStringLiteral(value:String);
	GoNil;
	GoSelector(target:GoExpr, field:String);
	GoIndex(target:GoExpr, index:GoExpr);

	/** Instantiate a native generic function with structural types, retaining import ownership. */
	GoInstantiate(target:GoExpr, arguments:Array<GoType>);

	GoSlice(target:GoExpr, start:Null<GoExpr>, end:Null<GoExpr>);

	/**
		What: A structural Go struct, map, slice, or array composite literal.
		Why: A slice-only node could not model named structs or distinguish map keys
		from struct field names.
		How: `GoType` owns the literal type and `GoCompositeElement` owns each
		positional or keyed entry; the printer validates known-impossible forms.
	**/
	GoCompositeLiteral(typeName:GoType, elements:Array<GoCompositeElement>);

	/**
		What: A typed Go slice allocation with a required length and optional capacity.
		Why: Boxing native slices should preserve preallocation without hiding the
		element type or size expressions inside `GoRaw`.
		How: The printer emits `make([]T, length)` or `make([]T, length, capacity)`,
		while transforms traverse both size expressions and import analysis traverses
		the structural element type.
	**/
	GoMakeSlice(elementType:GoType, length:GoExpr, capacity:Null<GoExpr>);

	/**
		What: A typed Go channel allocation with an optional buffer capacity.
		Why: Native channel allocation (`go.NativeChan.make`) must preserve the
		element type for import tracking and keep buffer expressions visible to AST
		passes without using `GoRaw`.
		How: The printer emits `make(chan T)` or `make(chan T, buffer)`, while
		transforms traverse `buffer` and import analysis traverses `elementType`.
	**/
	GoMakeChan(elementType:GoType, buffer:Null<GoExpr>);

	GoFuncLiteral(params:Array<GoParam>, results:Array<GoType>, body:Array<GoStmt>);
	GoRaw(code:String);
	GoTypeAssert(expr:GoExpr, typeName:GoType);
	GoRecvExpr(channel:GoExpr);
	GoUnary(op:GoUnaryOperator, expr:GoExpr);
	GoBinary(op:GoBinaryOperator, left:GoExpr, right:GoExpr);
	GoCall(callee:GoExpr, args:Array<GoExpr>);

	/** A Go call whose final slice argument is expanded with `...`. */
	GoVariadicCall(callee:GoExpr, args:Array<GoExpr>);
}
