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

## 固定帧率可以跑得比混音线程快，退出前按真实时间等待音频引用释放。
static func release_test_audio(tree: SceneTree) -> void:
	var audio: Node = tree.root.get_node_or_null("AudioManager")
	if audio == null:
		return
	audio.call("stop_bgm")
	for channel: Node in audio.get_children():
		if channel is AudioStreamPlayer:
			(channel as AudioStreamPlayer).stop()
			(channel as AudioStreamPlayer).stream = null
	var deadline: int = Time.get_ticks_msec() + 220
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
