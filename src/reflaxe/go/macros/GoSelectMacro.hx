package reflaxe.go.macros;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;

/**
	Typed macro front-end for `go.Select.run(...)`.

	Why
	Haxe syntax has no native Go `select` statement with send/receive/comma-ok
	clauses. A narrow macro DSL lets callers write concise, type-checked Go
	select arms while keeping lowering 100% structured (`GoStmt.GoSelect`), with
	no raw `__go__` strings and no `reflect.Select` fallback.

	What
	Validates each clause at macro time (`recv`, `recvOk`, `recvDiscard`, `send`,
	`onDefault`), enforces arity, binder, and single-default rules, evaluates
	every channel and send-value expression once in top-to-bottom source order
	before the `select` (matching the Go specification), and expands into a typed
	marker block using `go.Select.__SelectIntrinsics` so Haxe's own typer checks
	channel element types, send values, lexical arm scoping, and control flow.

	How
	`GoCompiler` intercepts the emitted `__selectBegin()` .. `__selectEnd()`
	block and lowers it directly to `GoStmt.GoSelect(cases)` with nil-safe
	channel extraction and labeled loop-break support.
**/
class GoSelectMacro {
	public static function build(clauses:Array<Expr>):Expr {
		var callPos = Context.currentPos();
		var rawClauses = unwrapClauseList(clauses);
		if (rawClauses.length == 0) {
			Context.error("go.Select.run requires at least one select clause (recv, recvOk, recvDiscard, send, or onDefault)", callPos);
			return macro {};
		}

		var parsed = new Array<ParsedClause>();
		var hasDefault = false;
		for (index in 0...rawClauses.length) {
			var clause = parseClause(rawClauses[index], index);
			if (clause.kind == ClauseDefault) {
				if (hasDefault) {
					Context.error("go.Select.run allows at most one onDefault clause", clause.pos);
				}
				hasDefault = true;
			}
			parsed.push(clause);
		}

		var blockExprs = new Array<Expr>();
		blockExprs.push(intrinsicCall("__selectBegin", [], callPos));

		// Evaluate all channel expressions and send-value expressions once,
		// strictly in source order before entering Go `select`.
		for (clause in parsed) {
			switch (clause.kind) {
				case ClauseRecv | ClauseRecvOk | ClauseRecvDiscard:
					var chVarName = "__hx_sel_ch_" + clause.index;
					blockExprs.push({
						expr: EVars([
							{
								name: chVarName,
								type: null,
								expr: clause.channelExpr
							}
						]),
						pos: clause.channelExpr.pos
					});
				case ClauseSend:
					var chVarName = "__hx_sel_ch_" + clause.index;
					var valVarName = "__hx_sel_val_" + clause.index;
					blockExprs.push({
						expr: EVars([
							{
								name: chVarName,
								type: null,
								expr: clause.channelExpr
							}
						]),
						pos: clause.channelExpr.pos
					});
					blockExprs.push({
						expr: EVars([
							{
								name: valVarName,
								type: null,
								expr: clause.sendValueExpr
							}
						]),
						pos: clause.sendValueExpr.pos
					});
				case ClauseDefault:
			}
		}

		// Build an exhaustive typed `if / else if / else` chain whose conditions
		// carry the clause kind and whose bodies preserve exact Haxe lexical
		// scoping and control flow (`return`, `break`, `continue`). Making the
		// final arm an `else` branch lets Haxe's typer know that `go.Select.run`
		// always executes one arm (so all-returning arms need no dummy `return`).
		var lastClause = parsed[parsed.length - 1];
		var lastBodyExprs = switch (buildArmBody(lastClause).expr) {
			case EBlock(stmts): stmts;
			case _: [buildArmBody(lastClause)];
		};
		var chain:Expr = {
			expr: EBlock([buildArmCondition(lastClause)].concat(lastBodyExprs)),
			pos: lastClause.pos
		};
		var idx = parsed.length - 2;
		while (idx >= 0) {
			var clause = parsed[idx];
			var cond = buildArmCondition(clause);
			var armBody = buildArmBody(clause);
			chain = {
				expr: EIf(cond, armBody, chain),
				pos: clause.pos
			};
			idx--;
		}
		blockExprs.push(chain);

		blockExprs.push(intrinsicCall("__selectEnd", [], callPos));

		return {
			expr: EBlock(blockExprs),
			pos: callPos
		};
	}

	static function intrinsicCall(fieldName:String, args:Array<Expr>, pos:Position):Expr {
		var goIdent:Expr = {expr: EConst(CIdent("go")), pos: pos};
		var selectField:Expr = {expr: EField(goIdent, "Select"), pos: pos};
		var intrinsicsField:Expr = {expr: EField(selectField, "__SelectIntrinsics"), pos: pos};
		var methodField:Expr = {expr: EField(intrinsicsField, fieldName), pos: pos};
		return {expr: ECall(methodField, args), pos: pos};
	}

	static function unwrapClauseList(clauses:Array<Expr>):Array<Expr> {
		if (clauses.length == 1) {
			switch (clauses[0].expr) {
				case EArrayDecl(items):
					return items;
				case _:
			}
		}
		return clauses;
	}

	static function parseClause(expr:Expr, index:Int):ParsedClause {
		switch (expr.expr) {
			case ECall(target, args):
				var name = extractClauseName(target);
				if (name == null) {
					Context.error("Unsupported go.Select clause; expected recv(...), recvOk(...), recvDiscard(...), send(...), or onDefault(...)", expr.pos);
					return dummyClause(index, expr.pos);
				}
				return switch (name) {
					case "recv":
						parseRecvClause(args, index, expr.pos);
					case "recvOk":
						parseRecvOkClause(args, index, expr.pos);
					case "recvDiscard":
						parseRecvDiscardClause(args, index, expr.pos);
					case "send":
						parseSendClause(args, index, expr.pos);
					case "onDefault":
						parseDefaultClause(args, index, expr.pos);
					case _:
						Context.error('Unknown go.Select clause "$name"; expected recv, recvOk, recvDiscard, send, or onDefault', expr.pos);
						dummyClause(index, expr.pos);
				};
			case _:
				Context.error("Invalid go.Select clause; expected a clause call such as recv(ch, v -> ...), recvOk(ch, (v, ok) -> ...), recvDiscard(ch, () -> ...), send(ch, val, () -> ...), or onDefault(() -> ...)",
					expr.pos);
				return dummyClause(index, expr.pos);
		}
	}

	static function extractClauseName(target:Expr):Null<String> {
		return switch (target.expr) {
			case EConst(CIdent(name)):
				name;
			case _:
				null;
		};
	}

	static function parseRecvClause(args:Array<Expr>, index:Int, pos:Position):ParsedClause {
		if (args.length != 2) {
			Context.error("go.Select recv clause requires exactly 2 arguments: recv(channel, value -> body)", pos);
			return dummyClause(index, pos);
		}
		var handler = extractHandler(args[1], 1, "recv");
		var binder = handler.args[0];
		if (binder.name == "_") {
			return {
				index: index,
				kind: ClauseRecvDiscard,
				pos: pos,
				channelExpr: args[0],
				sendValueExpr: null,
				valueBinder: null,
				okBinder: null,
				bodyExpr: handler.body
			};
		}
		return {
			index: index,
			kind: ClauseRecv,
			pos: pos,
			channelExpr: args[0],
			sendValueExpr: null,
			valueBinder: binder,
			okBinder: null,
			bodyExpr: handler.body
		};
	}

	static function parseRecvOkClause(args:Array<Expr>, index:Int, pos:Position):ParsedClause {
		if (args.length != 2) {
			Context.error("go.Select recvOk clause requires exactly 2 arguments: recvOk(channel, (value, ok) -> body)", pos);
			return dummyClause(index, pos);
		}
		var handler = extractHandler(args[1], 2, "recvOk");
		var valueBinder = handler.args[0];
		var okBinder = handler.args[1];
		if (valueBinder.name != "_" && valueBinder.name == okBinder.name) {
			Context.error('Duplicate binder name "${valueBinder.name}" in go.Select recvOk clause', args[1].pos);
		}
		return {
			index: index,
			kind: ClauseRecvOk,
			pos: pos,
			channelExpr: args[0],
			sendValueExpr: null,
			valueBinder: valueBinder,
			okBinder: okBinder,
			bodyExpr: handler.body
		};
	}

	static function parseRecvDiscardClause(args:Array<Expr>, index:Int, pos:Position):ParsedClause {
		if (args.length != 1 && args.length != 2) {
			Context.error("go.Select recvDiscard clause requires 1 or 2 arguments: recvDiscard(channel) or recvDiscard(channel, () -> body)", pos);
			return dummyClause(index, pos);
		}
		var body:Expr = args.length == 2 ? extractHandler(args[1], 0, "recvDiscard").body : {expr: EBlock([]), pos: pos};
		return {
			index: index,
			kind: ClauseRecvDiscard,
			pos: pos,
			channelExpr: args[0],
			sendValueExpr: null,
			valueBinder: null,
			okBinder: null,
			bodyExpr: body
		};
	}

	static function parseSendClause(args:Array<Expr>, index:Int, pos:Position):ParsedClause {
		if (args.length != 2 && args.length != 3) {
			Context.error("go.Select send clause requires 2 or 3 arguments: send(channel, value) or send(channel, value, () -> body)", pos);
			return dummyClause(index, pos);
		}
		var body:Expr = args.length == 3 ? extractHandler(args[2], 0, "send").body : {expr: EBlock([]), pos: pos};
		return {
			index: index,
			kind: ClauseSend,
			pos: pos,
			channelExpr: args[0],
			sendValueExpr: args[1],
			valueBinder: null,
			okBinder: null,
			bodyExpr: body
		};
	}

	static function parseDefaultClause(args:Array<Expr>, index:Int, pos:Position):ParsedClause {
		if (args.length != 1) {
			Context.error("go.Select onDefault clause requires exactly 1 argument: onDefault(() -> body)", pos);
			return dummyClause(index, pos);
		}
		var handler = extractHandler(args[0], 0, "onDefault");
		return {
			index: index,
			kind: ClauseDefault,
			pos: pos,
			channelExpr: null,
			sendValueExpr: null,
			valueBinder: null,
			okBinder: null,
			bodyExpr: handler.body
		};
	}

	static function extractHandler(expr:Expr, expectedArity:Int, clauseName:String):{args:Array<FunctionArg>, body:Expr} {
		switch (expr.expr) {
			case EFunction(kind, fn):
				if (fn.args.length != expectedArity) {
					Context.error('go.Select $clauseName handler must take exactly $expectedArity argument(s), got ${fn.args.length}', expr.pos);
					return {args: dummyArgs(expectedArity), body: {expr: EBlock([]), pos: expr.pos}};
				}
				for (arg in fn.args) {
					if (arg.opt == true || arg.value != null) {
						Context.error('go.Select $clauseName binder "${arg.name}" cannot be optional or have a default value', expr.pos);
					}
				}
				var body = unwrapHandlerBody(kind, fn.expr, expr.pos);
				return {args: fn.args, body: body};
			case _:
				Context.error('go.Select $clauseName clause requires an inline function/arrow handler (e.g. () -> ...)', expr.pos);
				return {args: dummyArgs(expectedArity), body: {expr: EBlock([]), pos: expr.pos}};
		}
	}

	static function unwrapHandlerBody(kind:FunctionKind, body:Null<Expr>, fallbackPos:Position):Expr {
		if (body == null) {
			return {expr: EBlock([]), pos: fallbackPos};
		}
		// Haxe 4 parses arrow functions `args -> body` with an `@:implicitReturn`
		// wrapper (`@:implicitReturn return body`, sometimes inside a 1-element
		// block). Unwrap only the implicit arrow return so explicit user `return`
		// statements inside `{ return x; }` still return from the enclosing
		// function while `() -> { a = 1; }` and `v -> a += v` execute as statements.
		if (kind == FArrow) {
			var unwrapped = unwrapImplicitArrowReturn(body);
			if (unwrapped != null) {
				return unwrapped;
			}
		}
		return body;
	}

	static function unwrapImplicitArrowReturn(expr:Expr):Null<Expr> {
		return switch (expr.expr) {
			case EMeta(meta, inner) if (meta.name == ":implicitReturn"):
				switch (inner.expr) {
					case EReturn(value) if (value != null): value;
					case _: inner;
				}
			case EBlock([single]):
				unwrapImplicitArrowReturn(single);
			case _:
				null;
		};
	}

	static function buildArmCondition(clause:ParsedClause):Expr {
		var chIdent:Null<Expr> = clause.channelExpr != null ? {
			expr: EConst(CIdent("__hx_sel_ch_" + clause.index)),
			pos: clause.pos
		} : null;
		return switch (clause.kind) {
			case ClauseRecv:
				intrinsicCall("__armRecv", [chIdent], clause.pos);
			case ClauseRecvOk:
				intrinsicCall("__armRecvOk", [chIdent], clause.pos);
			case ClauseRecvDiscard:
				intrinsicCall("__armRecvDiscard", [chIdent], clause.pos);
			case ClauseSend:
				var valIdent:Expr = {
					expr: EConst(CIdent("__hx_sel_val_" + clause.index)),
					pos: clause.pos
				};
				intrinsicCall("__armSend", [chIdent, valIdent], clause.pos);
			case ClauseDefault:
				intrinsicCall("__armDefault", [], clause.pos);
		};
	}

	static function buildArmBody(clause:ParsedClause):Expr {
		var stmts = new Array<Expr>();
		var chIdent:Null<Expr> = clause.channelExpr != null ? {
			expr: EConst(CIdent("__hx_sel_ch_" + clause.index)),
			pos: clause.pos
		} : null;
		switch (clause.kind) {
			case ClauseRecv:
				var binder = clause.valueBinder;
				stmts.push({
					expr: EVars([
						{
							name: binder.name,
							type: binder.type,
							expr: intrinsicCall("__recvValue", [chIdent], clause.pos)
						}
					]),
					pos: clause.pos
				});
			case ClauseRecvOk:
				var valueBinder = clause.valueBinder;
				var okBinder = clause.okBinder;
				var valueName = valueBinder.name == "_" ? ("__hx_sel_discard_val_" + clause.index) : valueBinder.name;
				var okName = okBinder.name == "_" ? ("__hx_sel_discard_ok_" + clause.index) : okBinder.name;
				stmts.push({
					expr: EVars([
						{
							name: valueName,
							type: valueBinder.type,
							expr: intrinsicCall("__recvValue", [chIdent], clause.pos)
						}
					]),
					pos: clause.pos
				});
				stmts.push({
					expr: EVars([
						{
							name: okName,
							type: okBinder.type != null ? okBinder.type : TPath({pack: [], name: "Bool"}),
							expr: intrinsicCall("__recvOkFlag", [], clause.pos)
						}
					]),
					pos: clause.pos
				});
			case ClauseRecvDiscard | ClauseSend | ClauseDefault:
		}

		switch (clause.bodyExpr.expr) {
			case EBlock(inner):
				for (stmt in inner) {
					stmts.push(stmt);
				}
			case _:
				stmts.push(clause.bodyExpr);
		}
		return {
			expr: EBlock(stmts),
			pos: clause.pos
		};
	}

	static function dummyArgs(count:Int):Array<FunctionArg> {
		return [
			for (i in 0...count)
				{
					name: "__hx_sel_err_" + i,
					opt: false,
					type: null,
					value: null
				}
		];
	}

	static function dummyClause(index:Int, pos:Position):ParsedClause {
		return {
			index: index,
			kind: ClauseDefault,
			pos: pos,
			channelExpr: null,
			sendValueExpr: null,
			valueBinder: null,
			okBinder: null,
			bodyExpr: {expr: EBlock([]), pos: pos}
		};
	}
}

private enum ClauseKind {
	ClauseRecv;
	ClauseRecvOk;
	ClauseRecvDiscard;
	ClauseSend;
	ClauseDefault;
}

private typedef ParsedClause = {
	final index:Int;
	final kind:ClauseKind;
	final pos:Position;
	final channelExpr:Null<Expr>;
	final sendValueExpr:Null<Expr>;
	final valueBinder:Null<FunctionArg>;
	final okBinder:Null<FunctionArg>;
	final bodyExpr:Expr;
}
#end
