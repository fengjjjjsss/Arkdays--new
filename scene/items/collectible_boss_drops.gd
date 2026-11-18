## ===== Boss专属藏品：战斗计时与跨重试冻结判定 =====
extends RefCounted

const STARTED: StringName = &"collectible_boss_started" ## 解除战前保护才开始。
const ELAPSED: StringName = &"collectible_boss_elapsed" ## 暂停不累计物理时间。

## 真正可交战时开始，重复调用不重置。
static func begin(boss: Node) -> void:
	if not boss.has_meta(STARTED):
		boss.set_meta(STARTED, true)
		boss.set_meta(ELAPSED, 0.0)

## 排除对白、败北与暂停；百夫长由调用方在二阶段启用。
static func advance(boss: Node, delta: float) -> void:
	if not boss.has_meta(STARTED) or bool(boss.get("is_dead")) or boss.get_tree().paused:
		return
	var room: Node = _room(boss)
	var squad: Node = room.get_node_or_null("MainlineSquad") if room != null else null
	if squad != null and (bool(squad.get("cinematic")) or bool(squad.get("failed"))):
		return
	boss.set_meta(ELAPSED, float(boss.get_meta(ELAPSED, 0.0)) + maxf(delta, 0.0))

## 越快击败掉率越高，危机等级另加百分点；配置也不得越过20%至95%硬边界。
static func chance(boss_id: String, seconds: float) -> float:
	var rules: Dictionary = CollectibleCatalog.config().get("boss_drops", {})
	var boss_rules: Dictionary = (rules.get("bosses", {}) as Dictionary).get(boss_id, {})
	var fast: float = maxf(0.0, float(boss_rules.get("fast_seconds", rules.get("fast_seconds", 30.0))))
	var slow: float = maxf(fast + 0.01, float(boss_rules.get("slow_seconds", rules.get("slow_seconds", 180.0))))
	var low: float = clampf(float(rules.get("min_chance", 0.20)), 0.20, 0.95)
	var high: float = clampf(float(rules.get("max_chance", 0.95)), low, 0.95)
	return clampf(lerpf(high, low, clampf((seconds - fast) / (slow - fast), 0.0, 1.0)) + CrisisLevel.boss_drop_bonus(), 0.20, 0.95)

## 成功与失败立即冻结；普通queue_free和未致死的开发调用不结算。
## 独立随机源不扰动其他奖励；测试可传确定性随机源。双Boss战可指定共享计时曲线。
static func settle(boss: Node, boss_id: String, random_source: RandomNumberGenerator = null, timing_boss_id: String = "") -> Dictionary:
	var state: Node = CollectibleCatalog._state()
	if state == null or bool(boss.get("is_dead")) or float(boss.get("current_hp")) > 0.0 or not boss.has_meta(STARTED):
		return {}
	## 首次击败先永久解锁专属藏品；是否当局就参与掉落由 unlocks.json 统一配置。
	var fresh: Array[String] = PermanentUnlocks.on_boss_defeated(boss_id)
	var same_run: bool = PermanentUnlocks.boss_drops_same_run()
	var claims: Dictionary = state.get("collectible_boss_claims")
	if claims.has(boss_id):
		return claims[boss_id]
	var rules: Dictionary = CollectibleCatalog.config().get("boss_drops", {})
	var boss_rules: Dictionary = (rules.get("bosses", {}) as Dictionary).get(boss_id, {})
	if boss_rules.is_empty():
		return {}
	var candidates: Array[String] = []
	var owned: Dictionary = state.get("collectibles")
	for value: Variant in boss_rules.get("collectible_ids", []):
		var id: String = str(value)
		var row: Dictionary = CollectibleCatalog.row(id)
		if not PermanentUnlocks.collectible_available(id) or not CollectibleCatalog.crisis_allowed(id) or (not same_run and fresh.has(PermanentUnlocks.lock_id_of(id))):
			continue
		if bool(row.get("enabled", false)) and str(row.get("acquisition_pool", "")) == "boss" and str(row.get("boss_id", "")) == boss_id and int(owned.get(id, 0)) == 0:
			candidates.append(id)
	var seconds: float = float(boss.get_meta(ELAPSED, 0.0))
	var probability: float = chance(boss_id if timing_boss_id.is_empty() else timing_boss_id, seconds)
	var rng: RandomNumberGenerator = random_source
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var result: Dictionary = {"seconds": seconds, "chance": probability, "collectible_id": "", "granted": false}
	if not candidates.is_empty() and rng.randf() < probability:
		var id: String = candidates[rng.randi_range(0, candidates.size() - 1)]
		result["collectible_id"] = id
		result["granted"] = true
		## 有清场搜刮页的房间先挂起，由搜刮页列出后玩家领取；没有搜刮页时保持直接入手。
		if has_loot_page(boss):
			result["pending_loot"] = true
			var room: Node = _room(boss)
			var room_key: Variant = room.get("loot_key")
			if room_key is String and not (room_key as String).is_empty():
				result["loot_key"] = room_key
		else:
			CollectibleCatalog.grant(id)
			_notice(boss, id)
	claims[boss_id] = result
	return result

## 识别早层共用搜刮页，以及后续房间声明的Boss掉落搜刮页。
static func has_loot_page(boss: Node) -> bool:
	var room: Node = _room(boss)
	if room == null:
		return false
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	if flow != null and flow.get("loot_ui") != null:
		return true
	if room.get_node_or_null("Chapter4LootUI") == null:
		return false
	return room.get_node_or_null("Chapter4Finale") != null or (room.has_method("has_boss_drop_loot") and bool(room.call("has_boss_drop_loot")))

## 兼容敌人位于编队子节点中，定位房间。
static func _room(boss: Node) -> Node:
	var room: Node = boss
	while room.get_parent() != null and room.get_parent() != boss.get_tree().root:
		room = room.get_parent()
	return room

## 沿用共享HUD获得提示，详情由B面板显示。
static func _notice(boss: Node, id: String) -> void:
	var room: Node = _room(boss)
	var ui: Node = room.get_node_or_null("UI") if room != null else null
	var message: String = "获得藏品：" + str(CollectibleCatalog.row(id).get("display_name", id))
	if ui != null and ui.has_method("show_pickup_notice"):
		ui.call_deferred("show_pickup_notice", message)
	elif room != null and room.has_method("_show_notice"):
		room.call_deferred("_show_notice", message)