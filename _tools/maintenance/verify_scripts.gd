extends SceneTree

## ===== 全量 GDScript 解析校验 =====
## 为什么需要：check.cmd 的主场景是 tutorial.tscn，它只加载自己依赖的脚本；
## 未被加载的脚本即使有解析错误也检查不出来。2026-10-06 实际踩过：
## scene/squad/mainline_squad.gd 多出一个右括号，check.cmd 仍报 ALL CHECKS PASSED，
## 直到跑剧情测试才暴露。--import 也不全量编译脚本，所以必须在项目上下文里
## 逐个 ResourceLoader.load() 才算数。
##
## 用法：godot --headless --path . --script res://_tools/maintenance/verify_scripts.gd
## 退出码 0 = 全部通过；1 = 有脚本加载/编译失败。
## =============================================================================

const SCAN_DIRS: Array[String] = ["res://scene", "res://resources", "res://_tools"]

var _checked: int = 0
var _failed: Array[String] = []


func _initialize() -> void:
	for dir_path: String in SCAN_DIRS:
		_scan(dir_path)
	print("VERIFY_SCRIPTS checks=%d failures=%d" % [_checked, _failed.size()])
	for path: String in _failed:
		printerr("  FAILED %s" % path)
	if _failed.is_empty():
		print("VERIFY_SCRIPTS_PASS")
		quit(0)
	else:
		print("VERIFY_SCRIPTS_FAIL")
		quit(1)


## 递归扫描目录；跳过隐藏项（.godot / .gdignore 等）与 .uid。
func _scan(dir_path: String) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				_scan(full)
			elif entry.ends_with(".gd"):
				_check(full)
		entry = dir.get_next()
	dir.list_dir_end()


## 判定依据：get_instance_base_type() 为空即编译失败。
##
## 实测（探针，2026-10-06）：
##   正常 scene/actors/player.gd   load()!=null  can_instantiate=true   base_type='CharacterBody2D'
##   坏   故意多一个右括号   load()!=null  can_instantiate=false  base_type=''
## 所以 res == null 判不出来（坏脚本照样返回非 null 的 GDScript）。
##
## 也不能用 GDScript.reload() != OK：reload() 对「有活实例的脚本」会拒绝，
## 导致 4 个 autoload + 4 个已注册 class_name 脚本 + 本脚本自己共 9 个误报。
##
## 用默认缓存模式加载：CACHE_MODE_IGNORE 强制重新解析会让 Godot 4.7.2
## 在遇到 preload 链时崩溃（signal 11，实测），因此不要用。
func _check(path: String) -> void:
	_checked += 1
	if _checked % 25 == 0:
		print("  ...checked %d, at %s" % [_checked, path])
	var res: Variant = load(path)
	if not (res is GDScript) or (res as GDScript).get_instance_base_type().is_empty():
		_failed.append(path)
