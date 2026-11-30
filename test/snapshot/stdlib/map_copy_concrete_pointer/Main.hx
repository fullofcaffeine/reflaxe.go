import haxe.Constraints.IMap;

/**
	`Map.copy()` on a local map. Haxe inlines it as `cast this.copy()`: the
	selected `StringMap` copy is cast to `haxe.IMap` and then back to the
	`Map`. The first cast keeps the `*haxe__ds__StringMap` that `copy`
	returns, so the generated Go must not assert that pointer again
	(haxe_go-mfa1). A map recovered from an explicit `IMap` view still needs
	its Go type assertion.
**/
class Main {
	static function main() {
		var names = new Map<String, Int>();
		names.set("alpha", 1);
		var copied = names.copy();
		copied.set("beta", 2);
		Sys.println(copied.exists("alpha"));
		Sys.println(names.exists("beta"));
		var view:IMap<String, Int> = names;
		var recovered:Map<String, Int> = cast view;
		Sys.println(recovered.get("alpha"));
	}
}
