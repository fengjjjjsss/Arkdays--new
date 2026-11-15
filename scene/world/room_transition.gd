## ===== 房间切换统一入口：经 RoomFade 渐黑衔接，缺少该 autoload 时直接换场 =====
## 调用方用 preload(本文件).go(path) 调用，既不引用 autoload 全局名、也不依赖 class_name 全局类缓存：编辑器在新增 autoload 前已打开、
## 或工具脚本先于 autoload 编译时，引用 RoomFade 全局名会报 "Identifier not found"。
extends RefCounted

const FADE_PATH: NodePath = ^"/root/RoomFade"
const RUN_MODE = preload("res://scene/systems/run_mode.gd") ## 战斗模式把目的地换成 scene/battle/ 下的副本。


## 切换到 path：有 RoomFade 走渐黑衔接，否则等价于 change_scene_to_file；战斗模式优先进入对应层的战斗场景。
static func go(path: String) -> Error:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return ERR_UNAVAILABLE
	var target: String = RUN_MODE.scene_for(path)
	var fade: Node = tree.root.get_node_or_null(FADE_PATH)
	if fade != null and fade.has_method("go"):
		return fade.call("go", target) as Error
	return tree.change_scene_to_file(target)
