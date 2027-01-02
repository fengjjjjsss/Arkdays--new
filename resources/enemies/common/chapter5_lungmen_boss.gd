## ===== 第五层陈/星熊独立适配：仅保留自身战斗技能 =====
extends "res://resources/enemies/common/chapter4_boss_actor.gd"

const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd")

## 星熊加入独立空降战后才开始计时，弃置与博士部署的编队不走空降搜刮。
func _physics_process(delta: float) -> void:
	if not has_meta(BOSS_DROPS.STARTED) and not is_centurion_invulnerable() and _is_hoshiguma_airdrop():
		BOSS_DROPS.begin(self)
	BOSS_DROPS.advance(self, delta)
	super._physics_process(delta)

## 先冻结掉落，再发出死亡事件，保证清场搜刮能读到结果。
func _die() -> void:
	if _is_hoshiguma_airdrop():
		BOSS_DROPS.begin(self)
		BOSS_DROPS.settle(self, "hoshiguma")
	super._die()

## 空降编队落地后由调度器标记，且只在提供Boss搜刮页的房间结算。
func _is_hoshiguma_airdrop() -> bool:
	return boss_role == "hoshiguma" and is_instance_valid(controller) and controller.has_meta(&"chapter5_boss_drop") and BOSS_DROPS.has_loot_page(self)

## 独立集团不参加第四层双Boss光环及协同距离约束。
func _ready() -> void:
	super._ready()
	remove_from_group(&"chapter4_dual_boss")

## 第五层一阶段星熊直接索敌；不依赖指挥厅的巡逻标记。
func _central_guard_active() -> bool:
	return phase == 1

## 无中央区域限制，沿真实地面路线接敌；高台目标仍由原规则过滤。
func _nearest_alive(candidates: Array[Node]) -> Node2D:
	var best: Node2D = null
	var distance: float = INF
	for candidate: Node in candidates:
		if not _target_alive(candidate) or _target_on_platform(candidate):
			continue
		var score: float = global_position.distance_squared_to((candidate as Node2D).global_position)
		if score < distance:
			distance = score
			best = candidate as Node2D
	return best

## 普攻独立减半点；不读取房间攻击光环。
func _damage_bonus() -> float:
	return -0.5 + preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(self, &"direct")

## 第五层荆棘独立保持半点法伤，不通过攻击光环结算。
func _thorns_damage() -> float:
	return 0.5

## 只推进剑气、旋盾和荆棘，取消全部还门/锁门/增援/处决技能。
func _tick_skills(delta: float) -> void:
	for key: String in _skill_left:
		_skill_left[key] = maxf(0.0, float(_skill_left[key]) - delta)
	if phase != 2 or get_meta(&"battle_formation", false):
		return
	if boss_role == "hoshiguma" and float(_skill_left.get("secondary", 1.0)) <= 0.0 and not _effect_active("shield"):
		thorns_left = Chapter4BossRules.THORNS_SECONDS
		_skill_left["secondary"] = 16.0
		queue_redraw()
	if float(_skill_left.get("effect", 1.0)) > 0.0:
		return
	if boss_role == "chen":
		if action != &"attack" and not _dragon_pending:
			var target: Node2D = _pick_boss_target()
			if target != null:
				facing = global_position.direction_to(target.global_position)
			_dragon_pending = true
			_begin_swing()
			_skill_left["effect"] = 24.0
	elif thorns_left <= 0.0 and not _effect_active("shield"):
		_skill_left["effect"] = 20.0
		_effect("shield")