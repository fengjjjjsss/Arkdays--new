## ===== Shared assertion accounting; fixtures and completion remain in each suite =====
extends SceneTree

var checks: int = 0 ## Executed assertions in this process.
var failures: int = 0 ## Failed assertions, never converted to a successful result.

## Record one assertion with its actual suite path and case label.
func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("TEST_FAIL " + str(get_script().resource_path) + ": " + label)

## Preserve the public check spelling used by older mechanism fixtures.
func check(value: bool, label: String) -> void:
	_check(value, label)
