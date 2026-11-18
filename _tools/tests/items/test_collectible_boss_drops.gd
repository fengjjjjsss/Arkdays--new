## ===== Boss专属藏品：真实Boss接线、时间边界、唯一性与重试冻结 =====
extends "res://_tools/tests/support/test_harness.gd"

const DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd")
var state: Node = null ## 初始化后取autoload。

class SquadStub extends Node:
	var cinematic: bool = false
	var failed: bool = false

## autoload初始化完成后测试。
func _initialize() -> void:
	_run.call_deferred()

## 独立断言，失败不吞掉后续检查。
## 隔离房间关闭自然更新，保留Boss真实ready与死亡路径。
func _room_fixture() -> Node2D:
	var room: Node2D = Node2D.new()
	room.name = "BossDropTestRoom"
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	var squad: Node = SquadStub.new()
	squad.name = "MainlineSquad"
	room.add_child(squad)
	return room

## 按既有资源解析器实例化真实Boss。
func _boss(room: Node2D, key: String) -> Node:
	var boss: Node = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Node
	room.add_child(boss)
	return boss

## 用真实随机实现寻找成功/失败种子，不替换生产算法。
func _rng(success: bool, probability: float) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	for number: int in range(10000):
		rng.seed = number
		if (rng.randf() < probability) == success:
			rng.seed = number
			return rng
	_check(false, "find deterministic random seed")
	return rng

## 对各正式Boss验证计时映射、掉率曲线及获取来源。
func _curves_and_sources() -> void:
	## 曲线边界按0级（不加危机掉率）校验；危机加成见 test_crisis_levels。
	state.set("crisis_level", 0)
	for id: String in ["pompeii", "skullshatterer", "sarkaz_centurion", "rabid_hound_promax"]:
		var previous: float = 1.0
		for second: int in range(0, 1000, 5):
			var probability: float = DROPS.chance(id, float(second))
			_check(probability >= 0.20 and probability <= 0.95, id + " probability bounds")
			_check(probability <= previous, id + " faster defeat never lower probability")
			previous = probability
		_check(is_equal_approx(DROPS.chance(id, 0.0), 0.95), id + " fastest limit")
		_check(is_equal_approx(DROPS.chance(id, 9999.0), 0.20), id + " slowest limit")
		for row: Dictionary in CollectibleCatalog.reward_rows():
			_check(not str(row.get("collectible_id", "")) in ["C034", "C035", "C036", "C037", "C066", "C071", "C072", "C073"], "boss excluded from general")
	_check(bool(CollectibleCatalog.row("C037").get("enabled", false)) and str(CollectibleCatalog.row("C037").get("boss_id", "")) == "sarkaz_sentinel", "broken flag is the sentinel's exclusive drop")
	state.set("crisis_level", CrisisLevel.default_level())

## 队伍对白、暂停与百夫长前置保护不得偷跑计时。
func _timing() -> void:
	state.reset_run()
	var room: Node2D = _room_fixture()
	var boss: Node = _boss(room, "enemy_boss")
	_check(boss.has_meta(DROPS.STARTED), "Pompeii ready starts combat")
	var squad: Node = room.get_node("MainlineSquad")
	DROPS.advance(boss, 7.0)
	_check(is_equal_approx(float(boss.get_meta(DROPS.ELAPSED)), 7.0), "physics delta counts")
	DROPS.begin(boss)
	_check(is_equal_approx(float(boss.get_meta(DROPS.ELAPSED)), 7.0), "begin is idempotent")
	squad.set("cinematic", true)
	DROPS.advance(boss, 99.0)
	squad.set("cinematic", false)
	squad.set("failed", true)
	DROPS.advance(boss, 99.0)
	squad.set("failed", false)
	paused = true
	DROPS.advance(boss, 99.0)
	paused = false
	_check(is_equal_approx(float(boss.get_meta(DROPS.ELAPSED)), 7.0), "cinematic failed pause excluded")
	var centurion: Node = _boss(room, "enemy_sarkaz_centurion")
	DROPS.advance(centurion, 90.0)
	_check(not centurion.has_meta(DROPS.STARTED), "centurion protected phase excluded")
	centurion.call("begin_second_phase")
	DROPS.advance(centurion, 8.0)
	_check(is_equal_approx(float(centurion.get_meta(DROPS.ELAPSED)), 8.0), "centurion starts after shield breaks")
	room.queue_free()
	await process_frame

## 每Boss真实死亡路径授予自身专属藏品，重复调用与重试不可重复授予。
func _settlement() -> void:
	var identities: Array[String] = ["pompeii", "skullshatterer", "sarkaz_centurion", "rabid_hound_promax"]
	var keys: Array[String] = ["enemy_boss", "enemy_skullshatterer", "enemy_sarkaz_centurion", "enemy_reunion_rabid_hound"]
	var ids: Array[String] = ["C034", "C035", "C036", "C072"]
	for index: int in range(identities.size()):
		state.reset_run()
		var room: Node2D = _room_fixture()
		var boss: Node = _boss(room, keys[index])
		if index == 2:
			boss.call("begin_second_phase")
		var early: Dictionary = DROPS.settle(boss, identities[index])
		_check(early.is_empty() and state.collectible_boss_claims.is_empty(), "alive cannot grant " + identities[index])
		boss.set("current_hp", 0.0)
		var result: Dictionary = DROPS.settle(boss, identities[index], _rng(true, DROPS.chance(identities[index], 0.0)))
		_check(bool(result["granted"]) and result["collectible_id"] == ids[index], "corresponding boss exclusive " + identities[index])
		_check(state.collectibles == {ids[index]: 1}, "exactly one team collectible")
		boss.call("_die")
		_check(bool(boss.get("is_dead")) and state.collectibles == {ids[index]: 1}, "actual death does not duplicate and still completes")
		state.capture_room_checkpoint(5.0, 0)
		state.restore_room_checkpoint()
		_check(state.collectible_boss_claims.has(identities[index]), "retry does not erase outcome")
		var duplicate: Node = _boss(room, keys[index])
		if index == 2:
			duplicate.call("begin_second_phase")
		duplicate.set("current_hp", 0.0)
		var repeated: Dictionary = DROPS.settle(duplicate, identities[index], _rng(true, 0.95))
		_check(repeated == result and int(state.collectibles[ids[index]]) == 1, "retry does not reroll or duplicate")
		state.jump_to_level(0)
		_check(state.collectible_boss_claims.has(identities[index]), "developer jump preserves outcome")
		state.reset_run()
		_check(state.collectible_boss_claims.is_empty(), "new run clears outcomes")
		room.queue_free()
		await process_frame

## 掉落失败也冻结；普通释放、未知Boss和重复拥有不能制造奖励。
func _failure_and_cleanup() -> void:
	state.reset_run()
	var room: Node2D = _room_fixture()
	var boss: Node = _boss(room, "enemy_skullshatterer")
	boss.set("current_hp", 0.0)
	var result: Dictionary = DROPS.settle(boss, "skullshatterer", _rng(false, 0.95))
	_check(not bool(result["granted"]) and state.collectibles.is_empty(), "failed independent drop has no other award")
	_check(DROPS.settle(boss, "skullshatterer", _rng(true, 0.95)) == result, "failed roll frozen against retries")
	state.reset_run()
	var cleanup: Node = _boss(room, "enemy_boss")
	cleanup.queue_free()
	await process_frame
	_check(state.collectible_boss_claims.is_empty() and state.collectibles.is_empty(), "developer queue_free has no award")
	state.collectibles["C035"] = 1
	var owned: Dictionary = DROPS.settle(boss, "skullshatterer", _rng(true, 0.95))
	_check(not bool(owned["granted"]) and int(state.collectibles["C035"]) == 1, "already owned never duplicates")
	_check(DROPS.settle(boss, "unimplemented_boss").is_empty(), "unmapped boss cannot grant")
	room.queue_free()
	await process_frame

## 正式伤害入口真实触发死亡，不依赖测试直接调用settle。
func _actual_damage() -> void:
	var identities: Array[String] = ["pompeii", "skullshatterer", "sarkaz_centurion", "rabid_hound_promax"]
	var keys: Array[String] = ["enemy_boss", "enemy_skullshatterer", "enemy_sarkaz_centurion", "enemy_reunion_rabid_hound"]
	for index: int in range(identities.size()):
		state.reset_run()
		var room: Node2D = _room_fixture()
		var boss: Node = _boss(room, keys[index])
		if index == 2:
			boss.call("begin_second_phase")
			boss.set("phase", 3)
		DROPS.advance(boss, 75.0)
		boss.call("_take_damage", 100000.0, null, &"direct", true)
		_check(bool(boss.get("is_dead")), "real damage kills " + identities[index])
		_check(state.collectible_boss_claims.has(identities[index]), "real damage settles " + identities[index])
		var result: Dictionary = state.collectible_boss_claims[identities[index]]
		_check(is_equal_approx(float(result["seconds"]), 75.0), "real death uses elapsed time")
		_check(is_equal_approx(float(result["chance"]), DROPS.chance(identities[index], 75.0)), "real death uses configured time curve")
		if index in [0, 3]:
			await process_frame
			var actual: Array[String] = []
			for child: Node in room.get_children():
				if child.is_in_group(&"pickup"):
					actual.append(str(child.get("config").resource_path.get_file().get_basename()))
			actual.sort()
			_check(actual == ["pickup_rapid", "pickup_shield", "pickup_speed", "pickup_spiral"], identities[index] + " drops all four supplies")
		room.queue_free()
		await process_frame

## 有搜刮页的房间：挂起的Boss掉落并入清场搜刮，只追加一次，经普通领取接口入手。
func _loot_page_drop() -> void:
	state.reset_run()
	var room: Node2D = _room_fixture()
	for name: String in ["Chapter4LootUI", "Chapter4Finale"]:
		var marker: Node = Node.new()
		marker.name = name
		room.add_child(marker)
	var boss: Node = _boss(room, "enemy_hoshiguma")
	DROPS.begin(boss)
	boss.set("current_hp", 0.0)
	var claim: Dictionary = DROPS.settle(boss, "hoshiguma", _rng(true, 0.95), "chen_hoshiguma")
	_check(bool(claim.get("pending_loot", false)) and str(claim.get("collectible_id")) == "C073", "Hoshiguma drops into the loot page after the shared fight")
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var room_key: String = "test:chapter4_boss"
	rewards.call("ensure_loot", room_key, "boss", 0, 0, 7, 4)
	rewards.call("append_boss_drops", room_key)
	rewards.call("append_boss_drops", room_key)
	var drops: Array[Dictionary] = []
	for item: Dictionary in rewards.call("items", room_key):
		if bool(item.get("boss_drop", false)):
			drops.append(item)
	_check(drops.size() == 1 and str(drops[0]["collectible_id"]) == "C073", "pending boss drop joins loot page once")
	_check(int(state.collectibles.get("C073", 0)) == 0, "boss drop waits for loot claim")
	if not drops.is_empty():
		_check(bool(rewards.call("claim_item", room_key, str(drops[0]["id"]))) and int(state.collectibles.get("C073", 0)) == 1, "loot claim grants boss drop")
	_check(not bool(state.collectible_boss_claims["hoshiguma"]["pending_loot"]), "claim record leaves pending state")
	room.queue_free()

## 完成专项并恢复空白局态，退出码代表断言结果。
func _run() -> void:
	state = root.get_node("GameState")
	_curves_and_sources()
	await _timing()
	await _settlement()
	await _failure_and_cleanup()
	await _actual_damage()
	_loot_page_drop()
	state.reset_run()
	## 真实死亡会播放音效，先释放播放流并等待音频线程回收。
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("COLLECTIBLE_BOSS_DROPS: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)