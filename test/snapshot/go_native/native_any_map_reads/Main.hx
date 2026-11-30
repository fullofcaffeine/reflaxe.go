import go.NativeAny;
import go.NativeAnyMap;
import go.NativeByte;
import go.NativeError;
import go.NativePointer;
import go.NativeSlice;

/**
	Contract for haxe_go-4etb.1: Haxe reads the Go values that a Go decoder
	stores in a native `map[string]any`.

	`value` is the reduced Go program of the task, line for line:

	```go
	var root map[string]interface{}
	if err := json.Unmarshal(data, &root); err != nil { return "" }
	val, ok := root[key]
	if !ok { return "" }
	if s, ok := val.(string); ok { return s }
	return fmt.Sprintf("%v", val)
	```

	`dotted` is upstream config.GetStringFromDir's walk through nested maps.
	The expected output is what that Go code prints for the same input.
	The other lines pin the edges: a stored nil against an absent key, the
	nil map, identity of a nested map, a decoder that fills a non-nil map,
	and the evaluation order of the receiver and the key.
**/
@:go.import("bytes") @:go.package("bytes") @:go.name("Buffer") @:go.struct
extern class ByteBuffer {
	@:go.name("Bytes") public function bytes():NativeSlice<NativeByte>;
}

@:go.import("bytes") @:go.package("bytes")
extern class ByteBuffers {
	@:go.name("NewBufferString") public static function newBufferString(text:String):ByteBuffer;
}

@:go.import("encoding/json") @:go.package("json")
extern class NativeJson {
	/**
		`json.Unmarshal(data []byte, v any) error`. Go accepts any pointer as
		`v`; this port passes only the address of a native map.
	**/
	@:go.name("Unmarshal") public static function unmarshal(data:NativeSlice<NativeByte>, target:NativePointer<NativeAnyMap>):Null<NativeError>;
}

@:go.import("fmt") @:go.package("fmt")
extern class NativeFmt {
	/** `fmt.Sprint(a ...any) string` with one operand, which it formats with `%v`. */
	@:go.name("Sprint") public static function sprint(value:NativeAny):String;
}

@:goNative
class Main {
	static final DOCUMENT = '{"name":"beads","empty":"","count":3,"ratio":0.5,"large":1e21,"flag":true,"none":null,"list":[1,"a"],"nested":{"prefix":"bd","depth":{"level":2}}}';

	static final log:Array<String> = [];

	static function bytes(text:String):NativeSlice<NativeByte>
		return ByteBuffers.newBufferString(text).bytes();

	static function mapFrom(label:String, map:NativeAnyMap):NativeAnyMap {
		log.push(label);
		return map;
	}

	static function keyFrom(label:String, key:String):String {
		log.push(label);
		return key;
	}

	/** The Go function `value` of haxe_go-4etb.1. */
	static function value(data:NativeSlice<NativeByte>, key:String):String {
		final root:NativePointer<NativeAnyMap> = NativePointer.of(null);
		if (NativeJson.unmarshal(data, root) != null)
			return "";
		final map = root.get();
		if (!map.exists(key))
			return "";
		final found = map.get(key);
		final text = found.asString();
		if (text != null)
			return text;
		return NativeFmt.sprint(found);
	}

	/** Upstream config.GetStringFromDir: each dotted part reads a nested map. */
	static function dotted(data:NativeSlice<NativeByte>, key:String):String {
		final root = NativePointer.of(new NativeAnyMap());
		if (NativeJson.unmarshal(data, root) != null)
			return "";
		var node = root.get();
		final parts = key.split(".");
		final last = parts.pop();
		for (part in parts) {
			if (!node.exists(part))
				return "";
			final nested = node.get(part).asMap();
			if (nested == null)
				return "";
			node = nested;
		}
		if (!node.exists(last))
			return "";
		final found = node.get(last);
		final text = found.asString();
		return text != null ? text : NativeFmt.sprint(found);
	}

	static function main():Void {
		final data = bytes(DOCUMENT);
		for (key in [
			"name", "empty", "count", "ratio", "large", "flag", "none", "list", "nested", "missing"
		])
			Sys.println(key + "=" + value(data, key));
		Sys.println("invalid=" + value(bytes("{"), "name"));
		Sys.println("array=" + value(bytes("[1]"), "name"));
		Sys.println("null-document=" + value(bytes("null"), "name"));
		for (key in [
			"nested.prefix",
			"nested.depth.level",
			"nested.depth",
			"nested.missing",
			"name.prefix",
			"missing.prefix",
			"nested.prefix.more"
		])
			Sys.println(key + "=" + dotted(data, key));

		final root = NativePointer.of((null : NativeAnyMap));
		Sys.println("decoded=" + (NativeJson.unmarshal(data, root) == null));
		final map = root.get();
		final none = map.get("none");
		final absent = map.get("missing");
		Sys.println("stored-nil=" + (map.exists("none") && none == null && none.asString() == null && none.asMap() == null));
		Sys.println("absent=" + (!map.exists("missing") && absent == null && NativeFmt.sprint(absent) == "<nil>"));
		Sys.println("narrow=" + (map.get("count").asString() == null && map.get("name").asMap() == null && map.get("empty").asString() == ""));
		final readName = map.get("name").asString;
		Sys.println("method-value=" + readName());

		// asMap returns the stored map itself, not a copy.
		final nested = map.get("nested").asMap();
		nested.set("added", true);
		Sys.println("identity=" + map.get("nested").asMap().exists("added"));

		// `of` copies the map reference, and a decoder fills a non-nil map in place.
		final existing = new NativeAnyMap();
		existing.set("kept", 1);
		final target = NativePointer.of(existing);
		final merged = NativeJson.unmarshal(bytes('{"added":2}'), target) == null;
		Sys.println("reuse=" + (merged && existing.exists("kept") && existing.exists("added") && target.get().exists("kept")));

		// A JSON null stores the nil map, which has no entries and reads Go nil.
		final empty = NativePointer.of(new NativeAnyMap());
		final cleared = NativeJson.unmarshal(bytes("null"), empty) == null;
		Sys.println("nil-map=" + (cleared && empty.get() == null && !empty.get().exists("name") && empty.get().get("name") == null));

		// The receiver runs before the key, also when the key needs statements first.
		final present = mapFrom("exists-map", map).exists(keyFrom("exists-key", "name"));
		final count = NativeFmt.sprint(mapFrom("get-map", map).get(keyFrom("get-key", "count")));
		final blockPresent = mapFrom("block-exists-map", map).exists({
			log.push("block-exists-key");
			"flag";
		});
		final blockFlag = NativeFmt.sprint(mapFrom("block-get-map", map).get({
			log.push("block-get-key");
			"flag";
		}));
		map.get(keyFrom("statement-get-key", "name"));
		map.exists(keyFrom("statement-exists-key", "name"));
		Sys.println("order=" + (present && count == "3" && blockPresent && blockFlag == "true") + " " + log.join(","));
	}
}
