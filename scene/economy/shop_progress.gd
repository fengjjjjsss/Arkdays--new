## ===== 永久银行：历史累计解锁与可消耗余额独立 =====
extends RefCounted
class_name ShopProgress

const SAVE_PATH: String = "user://shop_progress.cfg"

## 每次读取小文件，确保动态脚本与UI引用立即同步；旧total同时迁移两项。
static func snapshot() -> Dictionary:
	var file: ConfigFile = ConfigFile.new()
	var path: String = get_save_path()
	var error: Error = file.load(path)
	if error != OK:
		return {"lifetime": 0, "balance": 0, "valid": not FileAccess.file_exists(path)}
	var legacy: int = maxi(0, int(file.get_value("bank", "total", 0)))
	var lifetime: int = maxi(0, int(file.get_value("bank", "lifetime", legacy)))
	var balance: int = maxi(0, int(file.get_value("bank", "balance", legacy)))
	return {"lifetime": maxi(lifetime, balance), "balance": balance, "valid": true}

## total兼容旧接口，但现在明确指历史累计量。
static func total() -> int:
	return int(snapshot()["lifetime"])

## 当前可消费存款余额。
static func balance() -> int:
	return int(snapshot()["balance"])

## 临时文件原子替换；失败保留钱包及银行原值。
static func _save(lifetime: int, stored: int) -> bool:
	var file: ConfigFile = ConfigFile.new()
	file.set_value("bank", "total", lifetime)
	file.set_value("bank", "lifetime", lifetime)
	file.set_value("bank", "balance", stored)
	var path: String = get_save_path()
	var temporary: String = path + ".tmp"
	if file.save(temporary) != OK:
		return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path)) == OK

## 银行低层入账，业务限额由Chapter4Shop管理；也供隔离测试布置解锁进度。
static func add(amount: int) -> bool:
	var data: Dictionary = snapshot()
	if amount <= 0 or not bool(data["valid"]):
		return false
	var lifetime: int = int(data["lifetime"])
	var stored: int = int(data["balance"])
	if lifetime > 9223372036854775807 - amount or stored > 9223372036854775807 - amount:
		return false
	return _save(lifetime + amount, stored + amount)

## 提款只扣余额，不撤销历史解锁。
static func take(cost: int) -> bool:
	var data: Dictionary = snapshot()
	if cost <= 0 or not bool(data["valid"]) or int(data["balance"]) < cost:
		return false
	return _save(int(data["lifetime"]), int(data["balance"]) - cost)

## 解锁始终按历史累计计算。
static func features() -> Dictionary:
	var result: Dictionary = {"stock_min": 4, "stock_max": 5, "free_first_refresh": false, "effect5": false, "better": false}
	var progress: int = total()
	for stage: Dictionary in Chapter4Shop.config().get("bank_unlocks", []):
		if progress >= int(stage.get("threshold", 0)):
			result.merge(stage.get("features", {}), true)
	return result

## 兼容旧测试接口；数据不再缓存，调用无需操作。
static func reload() -> void:
	pass

## GameState共享路径覆盖，保证测试不会写真实永久存款。
static func set_save_path(path: String) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node("GameState")
	if path == SAVE_PATH:
		if state.has_meta("shop_progress_test_path"):
			state.remove_meta("shop_progress_test_path")
	else:
		state.set_meta("shop_progress_test_path", path)

## 获取所有动态引用共同使用的保存路径：测试覆盖 > 当前存档槽位的银行 > 无槽位的开发默认文件。
static func get_save_path() -> String:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state != null and state.has_meta("shop_progress_test_path"):
		return str(state.get_meta("shop_progress_test_path"))
	var saves: Node = tree.root.get_node_or_null("SaveManager") if tree != null else null
	if saves != null and int(saves.get("active_slot")) >= 0:
		return str(saves.call("bank_path", int(saves.get("active_slot"))))
	return SAVE_PATH
