import eval.luv.File.FileSync;
import reflaxe.go.compiler.GoGeneratedOutputBoundary;
import reflaxe.go.compiler.GoGeneratedOutputBoundary.GoOutputPathError;
import reflaxe.go.compiler.GoGeneratedOutputBoundary.GoOutputPathErrorKind;
import sys.FileSystem;
import sys.io.File;

@:access(reflaxe.go.compiler.GoGeneratedOutputBoundary)
class Main {
	static function assertThat(condition:Bool, message:String):Void {
		if (!condition) {
			throw message;
		}
	}

	static function expectRejected(boundary:GoGeneratedOutputBoundary, path:String, root:String, outside:String):Void {
		try {
			boundary.saveContent(path, "package escaped\n");
		} catch (error:GoOutputPathError) {
			assertThat(error.message.indexOf(root) == -1, "diagnostic leaked the output root");
			assertThat(error.message.indexOf(outside) == -1, "diagnostic leaked the external path");
			assertThat(error.message.indexOf(path) == -1, "diagnostic echoed the rejected path");
			return;
		}
		throw 'expected generated-output path rejection';
	}

	static function expectKind(kind:GoOutputPathErrorKind, label:String, check:() -> Void):Void {
		try {
			check();
		} catch (error:GoOutputPathError) {
			assertThat(error.kind == kind, label + ": expected " + kind + ", got " + error.kind);
			return;
		}
		throw label + ": expected " + kind;
	}

	static function symlink(target:String, link:String):Void {
		switch (FileSync.symlink(target, link)) {
			case Ok(_):
			case Error(_):
				throw "could not create a fixture symbolic link";
		}
	}

	/**
		A boundary checks the filesystem again on every use of a path, also after
		it accepted that path before: a parent that becomes a symbolic link (to an
		external or a contained directory) or a file, and a leaf that becomes a
		directory or a broken symbolic link, are refused on the next use, and the
		path is accepted again once it is safe.
	**/
	static function checkRepeatedUse(boundary:GoGeneratedOutputBoundary, outputRoot:String, outsideRoot:String):Void {
		final parent = outputRoot + "/reused/deep";
		final leaf = "reused/deep/a.go";
		boundary.saveContent(leaf, "package deep\n");
		for (_ in 0...2) {
			boundary.validateDestination(leaf);
			assertThat(boundary.readBytes(leaf).toString() == "package deep\n", "an accepted path could not be read again");
		}
		// A sibling of an accepted file is checked as itself.
		FileSystem.createDirectory(parent + "/c.go");
		expectKind(InvalidDestination, "sibling leaf is a directory", () -> boundary.validateDestination("reused/deep/c.go"));
		FileSystem.deleteDirectory(parent + "/c.go");
		symlink(outsideRoot + "/sibling.go", parent + "/c.go");
		expectKind(SymbolicLink, "sibling leaf is a broken link", () -> boundary.saveContent("reused/deep/c.go", "package deep\n"));
		assertThat(!FileSystem.exists(outsideRoot + "/sibling.go"), "a write followed a sibling leaf that is a symbolic link");
		FileSystem.deleteFile(parent + "/c.go");

		FileSystem.rename(parent, outputRoot + "/reused/real");
		symlink(outsideRoot, parent);
		expectKind(SymbolicLink, "parent linked outside", () -> boundary.validateDestination(leaf));
		expectKind(SymbolicLink, "read through a parent linked outside", () -> boundary.readBytes(leaf));
		expectKind(SymbolicLink, "write through a parent linked outside", () -> boundary.saveContent("reused/deep/b.go", "package deep\n"));
		assertThat(!FileSystem.exists(outsideRoot + "/b.go"), "a write followed a parent that became a symbolic link");

		FileSystem.deleteFile(parent);
		symlink(outputRoot + "/reused/real", parent);
		expectKind(SymbolicLink, "parent linked inside", () -> boundary.validateDestination(leaf));

		FileSystem.deleteFile(parent);
		File.saveContent(parent, "not a directory\n");
		expectKind(InvalidDestination, "parent became a file", () -> boundary.validateDestination(leaf));

		FileSystem.deleteFile(parent);
		FileSystem.createDirectory(outputRoot + "/" + leaf);
		expectKind(InvalidDestination, "leaf became a directory", () -> boundary.validateDestination(leaf));
		expectKind(InvalidDestination, "write to a leaf that became a directory", () -> boundary.saveContent(leaf, "package deep\n"));

		FileSystem.deleteDirectory(outputRoot + "/" + leaf);
		symlink(outsideRoot + "/leaf.go", outputRoot + "/" + leaf);
		expectKind(SymbolicLink, "leaf became a broken link", () -> boundary.saveContent(leaf, "package deep\n"));
		assertThat(!FileSystem.exists(outsideRoot + "/leaf.go"), "a write followed a leaf that became a symbolic link");

		FileSystem.deleteFile(outputRoot + "/" + leaf);
		boundary.saveContent(leaf, "package again\n");
		assertThat(boundary.readBytes(leaf).toString() == "package again\n", "a path that is safe again was refused");
	}

	/**
		The boundary's path spellings, which it computes once, equal the pure
		functions they cache for every destination and resolved path, in any order.
	**/
	static function checkSpellingCaches(boundary:GoGeneratedOutputBoundary, outputRoot:String):Void {
		final destinations = [
			"a.go",
			"nested/ok.go",
			"reused/deep/a.go",
			"reused/deep/c.go",
			"reused/x/a.go",
			"reused/deep"
		];
		final resolved = ["/a/b", "/a/b/", "/a//b/./c", "/a/b/../c", "C:/x/", "C:/x/y/", "/"];
		final forward = [for (index in 0...destinations.length) index];
		final backward = forward.copy();
		backward.reverse();
		for (order in [forward, backward, forward]) {
			for (index in order) {
				final relative = GoGeneratedOutputBoundary.validateRelativePath(destinations[index]);
				final expected:Array<String> = [];
				var current = boundary.outputRoot;
				for (segment in destinations[index].split("/")) {
					current = haxe.io.Path.join([current, segment]);
					expected.push(current);
				}
				final actual = boundary.componentPaths(relative);
				assertThat(actual.join("|") == expected.join("|"), "component paths of a destination differ from Path.join");
			}
			for (index in order) {
				if (index < resolved.length) {
					final path = resolved[index];
					assertThat(boundary.normalizedResolvedPath(path) == GoGeneratedOutputBoundary.normalizeFilesystemPath(path),
						"a normalized resolved path differs from normalizeFilesystemPath");
				}
			}
		}
	}

	static function main():Void {
		var root = Sys.getEnv("GO_OUTPUT_CONFINEMENT_ROOT");
		var outside = Sys.getEnv("GO_OUTPUT_CONFINEMENT_OUTSIDE");
		assertThat(root != null && root != "", "missing generated-output root");
		assertThat(outside != null && outside != "", "missing external fixture root");
		var outputRoot:String = root;
		var outsideRoot:String = outside;
		var boundary = new GoGeneratedOutputBoundary(outputRoot);

		boundary.saveContent("nested/ok.go", "package nested\n");
		assertThat(FileSystem.exists(outputRoot + "/nested/ok.go"), "safe nested write was rejected");

		for (unsafePath in [
			"../escape.go",
			"nested/../../escape.go",
			"/private/escape.go",
			"//server/share/escape.go",
			"C:/escape.go",
			"C:\\escape.go",
			"\\\\server\\share\\escape.go",
			"nested\\escape.go",
			"nested//escape.go",
			"./escape.go",
			"nested/../escape.go",
			"NUL",
			"file.go:stream"
		]) {
			expectRejected(boundary, unsafePath, outputRoot, outsideRoot);
		}

		expectRejected(boundary, "escape-dir/escaped.go", outputRoot, outsideRoot);
		expectRejected(boundary, "escape-file.go", outputRoot, outsideRoot);
		expectRejected(boundary, "broken-file.go", outputRoot, outsideRoot);

		expectRejected(boundary, "inside-link/ok.go", outputRoot, outsideRoot);
		assertThat(!FileSystem.exists(outputRoot + "/inside/ok.go"), "contained output symlink was followed");

		checkRepeatedUse(boundary, outputRoot, outsideRoot);
		checkSpellingCaches(boundary, outputRoot);

		Sys.println("generated-output confinement: OK");
	}
}
