## ===== 第五层陈/星熊独立适配：仅保留自身战斗技能 =====
extends "res://resources/enemies/common/chapter4_boss_actor.gd"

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
	if phase != 2:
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