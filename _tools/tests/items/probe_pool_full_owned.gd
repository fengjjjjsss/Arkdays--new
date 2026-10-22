## ===== 只读探针：满效果时奖励池还会不会给"已经不能再授予"的候选？ =====
## 运行: godot --headless --path . --script res://_tools/tests/items/probe_pool_full_owned.gd
##
## 背景：`choose_pool_effect()` 里 `grant_effect()` 失败会直接 return——如果池子给出
## "等级 ≤ 已拥有等级"的候选，玩家点了没反应；极端情况下（所有候选都点不动）会卡在奖励房。
## 本探针把三人挂到全满，然后按奖励房的同一套 request 生成每个池，逐条检查能否授予。
extends SceneTree

var checks: int = 0
var failures: int = 0
var gs: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("POOL_FULL_OWNED_FAIL: " + label)


func _grant_all(role: String) -> int:
	var granted: int = 0
	for series_key: Variant in EffectCatalog.series_ids_for(role):
		var series: String = str(series_key)
		for level: int in range(1, EffectCatalog.max_level(series) + 1):
			if bool(gs.call("grant_effect", EffectCatalog.effect_id(role, series, level))):
				granted += 1
	return granted


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	var granted: int = 0
	for role: String in ["w", "kingslayer", "skull"]:
		granted += _grant_all(role)
	_check(granted > 100, "三人全满挂载成功（%d 个等级）" % granted)

	## 与 floor2_room._resolve_pool 完全同形的一份 request，逐个池类型检查
	var state: Dictionary = gs.get("effect_pool_state")
	for entry: Array in [
		["growth", EffectPoolEngine.POOL_GROWTH, 3],
		["build", EffectPoolEngine.POOL_BUILD, 3],
		["high", EffectPoolEngine.POOL_HIGH, 4],
	]:
		var label: String = str(entry[0])
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash("full-owned|%s" % label)
		var request: Dictionary = {
			"stage": "late",
			"pool_type": str(entry[1]),
			"size": int(entry[2]),
			"unlocked": gs.call("unlocked_roles"),
			"role_effects": gs.call("effect_table"),
			"protection": state.get("protection", {}),
			"lv4_protection": state.get("lv4_protection", {}),
			"starvation": state.get("starvation", {}),
			"lv4_enabled": bool(gs.get("lv4_pools_enabled")),
		}
		var result: Dictionary = EffectPoolEngine.generate(request, rng)
		var ids: Array = result.get("effect_ids", [])
		if ids.is_empty():
			print("[%s] 池子里没有候选（引擎判定已无货可给）" % label)
			_check(true, "%s 池在满效果时返回空候选（不是软锁）" % label)
			continue
		var refused: int = 0
		var details: PackedStringArray = []
		for value: Variant in ids:
			var effect_id: String = str(value)
			var row: Dictionary = EffectCatalog.effect_row(effect_id)
			var series: String = str(row.get("series_id", ""))
			var role: String = str(row.get("character", ""))
			var level: int = int(row.get("level", 0))
			var owned: int = int(gs.call("get_effect_level", role, series))
			## 只读判定：等级 ≤ 已拥有等级 ⇒ 覆盖式只增不减，点了不会有任何变化（死选项）
			if level <= owned:
				refused += 1
				details.append("%s(已拥有%d级)" % [effect_id, owned])
		print("[%s] 候选 %d 个，点不动的 %d 个：%s" % [label, ids.size(), refused, ", ".join(details)])
		_check(refused == 0, "%s 池里没有已经点不动的候选：%s" % [label, ", ".join(details)])

	print("POOL_FULL_OWNED_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(1 if failures > 0 else 0)
