## ===== 从实机台体生成编辑器空置高台预览 =====
extends SceneTree

## 在项目目录运行 godot --headless --script res://_tools/assets/bake_platform_preview.gd。
func _initialize() -> void:
	_bake.call_deferred()

## 等待自动加载完成后再加载依赖角色类型的高台。
func _bake() -> void:
	var deck: Image = load("res://scene/world/tactical_platform.gd").deck_image(Vector2i(32, 32))
	quit(deck.save_png("res://resources/texture/floor5/platform_preview.png"))
