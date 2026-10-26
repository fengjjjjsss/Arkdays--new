## ===== 编辑器插件：第五层地面材质过渡在编辑器里也显示 =====
## 打开或切换到第五层地图时，用运行时同一套 floor5_ground_blend.gd 现算过渡层挂在场景根下；
## 过渡层不设 owner，保存场景时不会写进 .tscn，场景里仍只有地面瓦片。改动地面瓦片后自动重算。
@tool
extends EditorPlugin

const BLEND: String = "res://scene/chapter5/floor5_ground_blend.gd" ## 与运行时共用的过渡层构建脚本。
const SCENE_DIR: String = "res://scene/chapter5/" ## 只给第五层地图预览。
const PREFIX: String = "GroundBlend_" ## 过渡层节点名前缀（与构建脚本一致）。

var _root: Node = null ## 当前挂着预览的场景根。
var _ground: TileMapLayer = null ## 当前监听改动的地面层。
var _pending: bool = false ## 同一帧内多次改动只重算一次。

## 插件启用：监听切换场景，并给当前已打开的场景补上预览。
func _enter_tree() -> void:
	scene_changed.connect(_on_scene_changed)
	_on_scene_changed(EditorInterface.get_edited_scene_root())

## 插件停用：断开监听并撤掉预览层。
func _exit_tree() -> void:
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)
	_detach()

## 切到另一个场景：撤掉旧场景的监听，再给第五层地图建预览。
func _on_scene_changed(root: Node) -> void:
	_detach()
	if root == null or not root.scene_file_path.begins_with(SCENE_DIR):
		return
	var ground: TileMapLayer = root.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return
	_root = root
	_ground = ground
	_ground.changed.connect(_queue_rebuild)
	_rebuild()

## 地面瓦片改动：推迟到帧末统一重算。
func _queue_rebuild() -> void:
	if _pending:
		return
	_pending = true
	_rebuild.call_deferred()

## 删掉旧预览层，按当前地面瓦片重建。
func _rebuild() -> void:
	_pending = false
	if not is_instance_valid(_root):
		return
	remove_preview(_root)
	load(BLEND).call("build", _root)

## 撤掉监听与预览层（场景已关闭时只清引用）。
func _detach() -> void:
	if is_instance_valid(_ground) and _ground.changed.is_connected(_queue_rebuild):
		_ground.changed.disconnect(_queue_rebuild)
	if is_instance_valid(_root):
		remove_preview(_root)
	_root = null
	_ground = null

## 删掉场景根下没有 owner 的过渡层（场景自己保存的节点都有 owner，不会被误删）。
static func remove_preview(root: Node) -> void:
	for child: Node in root.get_children():
		if String(child.name).begins_with(PREFIX) and child.owner == null:
			root.remove_child(child)
			child.free()
