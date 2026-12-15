import go.Select;

@:goNative
class Main {
	static function main() {
		Select.run(recv(123, v -> {}));
	}
}
