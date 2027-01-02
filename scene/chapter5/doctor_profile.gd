## ===== 博士构筑画像：开局遍历三人效果与全队藏品得先验，战斗中按博士部队的阵亡来源累计后验，生命≤80%起两者混合 =====
## 六个维度（0..1）：人海、爆破、爆发、制高、机动、坚韧。画像只调权重——态势±0.1、战术×0.75—1.35、配兵角色分±1.2——
## 不加硬过滤、不给博士额外资源；空构筑全为0，此时不改变任何分数。
## 后验来源：博士成员被击杀时的伤害类型与击杀者（无玩家归因视为我方小兵），以及猎杀类编队的扑空／久攻不下。
extends RefCounted
class_name DoctorProfile

const DIMENSIONS: Array[String] = ["horde", "blast", "burst", "vantage", "evasive", "sturdy"] ## 人海 / 爆破 / 爆发 / 制高 / 机动 / 坚韧。
const NAMES: Dictionary = {"horde": "人海", "blast": "爆破", "burst": "爆发", "vantage": "制高", "evasive": "机动", "sturdy": "坚韧"} ## 调试显示名。
const POSTERIOR_HP: int = 80 ## 博士生命降到此值（含）时启用后验；此前只累计不混合。
const POSTERIOR_MIN: float = 0.25 ## 后验启用后的最低混合比例。
const POSTERIOR_MAX: float = 0.6 ## 后验混合比例上限。
const POSTERIOR_SAMPLES: float = 30.0 ## 样本数达到此值时混合比例到上限。
const PRIOR_SCALE: float = 3.0 ## 先验饱和尺度：原始分 r -> 1 - e^(-r/3)，约三件核心效果即接近饱和。
const KILL_SHARE_SCALE: float = 1.6 ## 击杀来源占比放大为维度值的系数（占比约六成即满）。
const MISS_SCALE: float = 2.0 ## 扑空／久攻不下事件的饱和尺度。
const MISS_WEIGHT: float = 3.0 ## 一次猎杀结果折算的样本数。
const QUICK_LOSS: float = 25.0 ## 猎杀编队在此秒数内被击溃且无人倒地算扑空，更久算久攻不下。
const POSTURE_LIMIT: float = 0.1 ## 态势评分偏置上限。
const WEIGHT_MIN: float = 0.75 ## 战术权重下限。
const WEIGHT_MAX: float = 1.35 ## 战术权重上限。
const ROLE_LIMIT: float = 1.2 ## 配兵角色分上限（一个角色匹配值为2）。
const DOMINANT_MIN: float = 0.35 ## 维度值达到此值才算看出主打法（台词与调试）。
const HUNT_PLANS: Array[String] = ["hunt_squad", "decapitate", "snipe", "ambush"] ## 直接针对队员的计划，结果计入机动／坚韧后验。
## 效果系列标签 -> 维度权重；“召唤”标签同时覆盖W的盒子，人海改由下方显式系列表给出。
const TAG_DIMENSIONS: Dictionary = {
	"爆炸": {"blast": 1.0}, "控制": {"blast": 0.4}, "晕眩": {"blast": 0.3},
	"暴击": {"burst": 1.0}, "破防": {"burst": 0.8}, "攻击": {"burst": 0.4},
	"高台": {"vantage": 1.0},
	"隐匿": {"evasive": 1.0}, "翻滚": {"evasive": 0.8}, "位移": {"evasive": 0.8},
	"防御": {"sturdy": 1.0}, "护盾": {"sturdy": 1.0},
}
## 标签不足以说明打法的系列：叠加在标签权重之上。
const SERIES_DIMENSIONS: Dictionary = {
	"w_compatriots": {"horde": 1.5}, "w_mercenary": {"horde": 1.2}, "ks_usurp": {"horde": 1.5}, "ks_raiders": {"horde": 1.2},
	"sk_reunion": {"horde": 1.5}, "sk_rally": {"horde": 1.5},
	"w_shrapnel": {"blast": 1.0}, "w_shapeshift": {"blast": 0.5}, "w_wacky_gun": {"burst": 0.5},
	"w_substitute": {"sturdy": 0.6}, "w_shelter": {"sturdy": 0.8}, "ks_thorns": {"sturdy": 0.8},
}
const KIND_WEIGHT: Dictionary = {"core": 1.5, "mechanic": 1.0, "single": 0.8, "numeric": 0.4} ## 系列类别权重：核心最能代表打法，纯数值最弱。
## 藏品效果类型 -> 维度权重（藏品没有标签，按效果类型对照；数量叠加）。
const COLLECTIBLE_DIMENSIONS: Dictionary = {
	"support_interval_reduction": {"horde": 1.0}, "support_squad_extra_members": {"horde": 1.2}, "natural_support_duplicate": {"horde": 1.0},
	"battle_standard": {"horde": 0.5}, "pickup_tactical": {"horde": 0.3},
	"explosion_radius": {"blast": 1.2}, "secondary_explosion": {"blast": 1.0}, "spreading_burn": {"blast": 0.8}, "stun_shock": {"blast": 0.4},
	"controlled_attack": {"burst": 0.6}, "attack": {"burst": 0.5}, "dual_attack": {"burst": 0.6}, "dual_control": {"burst": 0.6},
	"melee_initial_break": {"burst": 0.8}, "team_resonance": {"burst": 0.5}, "team_mark": {"burst": 0.5}, "team_vulnerability": {"burst": 0.5},
	"sarkaz_sword": {"burst": 0.5}, "switch_attack": {"burst": 0.4}, "elite_weakness": {"burst": 0.4}, "ingot_attack_speed": {"burst": 0.4},
	"dual_attack_speed": {"burst": 0.4},
	"movement": {"evasive": 0.8}, "switch_invulnerability": {"evasive": 0.5}, "hostile_projectile_speed_reduction": {"evasive": 0.5},
	"enemy_move_slow": {"evasive": 0.4},
	"shield_guard": {"sturdy": 0.8}, "shield_capacity": {"sturdy": 0.8}, "health_capacity": {"sturdy": 0.8}, "healing": {"sturdy": 0.5},
	"room_shield": {"sturdy": 0.6}, "riot_vest": {"sturdy": 1.0}, "team_wipe_revive": {"sturdy": 1.0}, "controlled_lethal_guard": {"sturdy": 0.8},
	"health_shield_trade": {"sturdy": 0.6}, "rescue_duration_reduction": {"sturdy": 0.4}, "rescue_revive_health": {"sturdy": 0.4},
	"revive_invulnerability_bonus": {"sturdy": 0.4}, "medkit_overflow_share": {"sturdy": 0.3}, "pickup_medical": {"sturdy": 0.4},
	"downed_alarm": {"sturdy": 0.3}, "clear_heal": {"sturdy": 0.3}, "hard_clear_heal": {"sturdy": 0.3}, "dual_healing": {"sturdy": 0.3},
}
## 维度 -> 态势评分偏置（乘维度值后合计，限±0.1）。
const POSTURE_BIAS: Dictionary = {
	"horde": {"defense": 0.07, "economy": -0.05, "counter": 0.03},
	"blast": {"counter": 0.03, "defense": -0.03},
	"burst": {"counter": -0.07, "economy": 0.04, "defense": 0.03},
	"vantage": {"hunt": -0.05, "counter": 0.03},
	"evasive": {"hunt": -0.09, "defense": 0.05},
	"sturdy": {"hunt": -0.07, "economy": 0.04, "counter": 0.04},
}
## 维度 -> 战术权重增量（1 + Σ值×增量，限0.75—1.35）。
const TACTIC_BIAS: Dictionary = {
	"horde": {"intercept": 0.35, "fire_support": 0.25, "encircle": 0.15, "snipe": -0.1, "economy": -0.15, "hunt_squad": -0.1, "decapitate": -0.1},
	"blast": {"flank": 0.2, "encircle": 0.15, "hunt_squad": 0.1, "push": -0.15, "screen": -0.15, "fortify": -0.1, "last_stand": -0.1},
	"burst": {"counter": -0.3, "all_out": -0.3, "decapitate": -0.15, "red_raid": 0.15, "recapture": 0.1, "intercept": 0.1, "economy": 0.1},
	"vantage": {"snipe": 0.3, "fire_support": 0.25, "push": -0.15, "hunt_squad": -0.15, "ambush": -0.1},
	"evasive": {"hunt_squad": -0.3, "decapitate": -0.3, "snipe": -0.15, "fortify": 0.2, "screen": 0.15, "save_gate": 0.1, "intercept": 0.15},
	"sturdy": {"hunt_squad": -0.2, "decapitate": -0.2, "economy": 0.15, "recapture": 0.15, "red_raid": 0.15, "intercept": 0.15},
}
## 维度 -> 编制角色加分（配兵 value 上加，限±1.2）。
const ROLE_BIAS: Dictionary = {
	"horde": {"artillery": 1.0, "line": 0.5, "cheap": -0.4},
	"blast": {"cheap": -0.6, "air": 0.6, "vehicle": 0.5, "boss": 0.3},
	"burst": {"boss": -0.8, "cheap": 0.5, "fast": 0.3},
	"vantage": {"air": 1.0, "artillery": 0.8, "ranged": 0.4, "melee": -0.4},
	"evasive": {"fast": 0.6, "ranged": 0.3, "artillery": 0.3},
	"sturdy": {"artillery": 0.3, "line": 0.3, "assault": -0.2},
}
const BLAST_CROWD: float = 0.08 ## 爆破维度下编队每多于5人的扣分（大团最怕范围伤害）。

var counter_weights: Dictionary = {} ## 最近30秒实伤带来的编制分数，随战场重建。
var prior: Dictionary = {} ## 先验维度值（开局构筑）。
var observed: Dictionary = {} ## 后验维度值（由击杀与猎杀结果换算）。
var values: Dictionary = {} ## 实际使用的维度值：后验启用前等于先验。
var kill_counts: Dictionary = {} ## 维度 -> 博士成员阵亡归因计数（可为小数）。
var kills: int = 0 ## 已归因的博士成员阵亡数。
var misses: int = 0 ## 猎杀类编队快速覆灭且无人倒地的次数（机动证据）。
var stalls: int = 0 ## 猎杀类编队久攻不下且无人倒地的次数（坚韧证据）。
var posterior_active: bool = false ## 后验已启用（博士生命曾≤80%，此后保持）。
var mix: float = 0.0 ## 当前后验混合比例。

## 新画像全为0。
func _init() -> void:
	for key: String in DIMENSIONS:
		prior[key] = 0.0
		observed[key] = 0.0
		values[key] = 0.0
		kill_counts[key] = 0.0

## 读取本局构筑作为先验：levels 为 role -> {series_id: level}，collectibles 为藏品ID -> 数量。
func read_build(levels: Dictionary, collectibles: Dictionary) -> void:
	var raw: Dictionary = {}
	for key: String in DIMENSIONS:
		raw[key] = 0.0
	for role: Variant in levels:
		var owned: Dictionary = levels[role] as Dictionary
		for series: Variant in owned:
			var series_id: String = str(series)
			var level: int = int(owned[series])
			if level <= 0:
				continue
			var row: Dictionary = EffectCatalog.series_row(series_id)
			var scale: float = float(KIND_WEIGHT.get(str(row.get("kind", "mechanic")), 1.0)) * (1.0 + 0.25 * float(level - 1))
			for tag: Variant in row.get("tags", []) as Array:
				_add(raw, TAG_DIMENSIONS.get(str(tag), {}) as Dictionary, scale)
			_add(raw, SERIES_DIMENSIONS.get(series_id, {}) as Dictionary, scale)
	for item: Variant in collectibles:
		var count: int = int(collectibles[item])
		if count <= 0:
			continue
		var effect_type: String = str(CollectibleCatalog.row(str(item)).get("effect_type", ""))
		_add(raw, COLLECTIBLE_DIMENSIONS.get(effect_type, {}) as Dictionary, float(count))
	set_prior_raw(raw)

## 直接给先验原始分（测试与 read_build 共用），按饱和曲线换算。
func set_prior_raw(raw: Dictionary) -> void:
	for key: String in DIMENSIONS:
		prior[key] = 1.0 - exp(-maxf(0.0, float(raw.get(key, 0.0))) / PRIOR_SCALE)
	_blend()

## 博士成员阵亡归因：kind 为最后伤害类型，role 为击杀角色（空=我方小兵或无归因），elevated 为击杀者是否在高台。
func note_kill(kind: StringName, role: String, elevated: bool) -> void:
	kills += 1
	if role.is_empty():
		kill_counts["horde"] = float(kill_counts["horde"]) + 1.0
	elif kind == &"explosion":
		kill_counts["blast"] = float(kill_counts["blast"]) + 1.0
	elif elevated:
		kill_counts["vantage"] = float(kill_counts["vantage"]) + 1.0
	elif kind == &"spell":
		kill_counts["blast"] = float(kill_counts["blast"]) + 0.5
		kill_counts["burst"] = float(kill_counts["burst"]) + 0.5
	elif role == "kingslayer":
		kill_counts["burst"] = float(kill_counts["burst"]) + 1.0
	else:
		kill_counts["burst"] = float(kill_counts["burst"]) + 0.5
	_blend()

## 猎杀类编队被击溃：期间有人倒地不算；存活短算扑空（机动），存活长算久攻不下（坚韧）。
func note_hunt(plan_type: String, survived: float, downed_during: bool) -> void:
	if plan_type not in HUNT_PLANS or downed_during:
		return
	if survived < QUICK_LOSS:
		misses += 1
	else:
		stalls += 1
	_blend()

## 每轮决策调用：生命首次≤80%时启用后验。返回是否本次刚启用。
func update(hp: int) -> bool:
	if posterior_active or hp > POSTERIOR_HP:
		return false
	posterior_active = true
	_blend()
	return true

## 后验样本数。
func samples() -> float:
	return float(kills) + float(misses + stalls) * MISS_WEIGHT

## 重算后验与混合值。
func _blend() -> void:
	for key: String in ["horde", "blast", "burst", "vantage"]:
		observed[key] = clampf(float(kill_counts[key]) / float(kills) * KILL_SHARE_SCALE, 0.0, 1.0) if kills > 0 else 0.0
	observed["evasive"] = 1.0 - exp(-float(misses) / MISS_SCALE)
	observed["sturdy"] = 1.0 - exp(-float(stalls) / MISS_SCALE)
	mix = clampf(samples() / POSTERIOR_SAMPLES, POSTERIOR_MIN, POSTERIOR_MAX) if posterior_active else 0.0
	for key: String in DIMENSIONS:
		values[key] = lerpf(float(prior[key]), float(observed[key]), mix)

## 最突出的维度；都低于门槛时为空。
func dominant() -> String:
	var best: String = ""
	var best_value: float = DOMINANT_MIN
	for key: String in DIMENSIONS:
		if float(values[key]) >= best_value:
			best_value = float(values[key])
			best = key
	return best

## 某态势的评分偏置。
func posture_bias(posture: String) -> float:
	var total: float = 0.0
	for key: String in DIMENSIONS:
		total += float(values[key]) * float((POSTURE_BIAS.get(key, {}) as Dictionary).get(posture, 0.0))
	return clampf(total, -POSTURE_LIMIT, POSTURE_LIMIT)

## 某战术类型的权重。
func tactic_weight(type: String) -> float:
	var total: float = 1.0
	for key: String in DIMENSIONS:
		total += float(values[key]) * float((TACTIC_BIAS.get(key, {}) as Dictionary).get(type, 0.0))
	return clampf(total, WEIGHT_MIN, WEIGHT_MAX)

## 某编制的配兵加分：按角色与人数。
func role_bonus(roles: Array, members: int) -> float:
	var total: float = 0.0
	for key: String in DIMENSIONS:
		var table: Dictionary = ROLE_BIAS.get(key, {}) as Dictionary
		for role: Variant in roles:
			total += float(values[key]) * float(table.get(str(role), 0.0))
	total -= float(values["blast"]) * BLAST_CROWD * float(maxi(0, members - 5))
	return clampf(total, -ROLE_LIMIT, ROLE_LIMIT)

## 调试行：各维度值与后验比例。
func describe() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key: String in DIMENSIONS:
		parts.append("%s%.2f" % [str(NAMES[key]), float(values[key])])
	return "画像 %s  后验%s %.0f%%（击杀%d 扑空%d 久攻%d）" % [" ".join(parts), "开" if posterior_active else "关", mix * 100.0, kills, misses, stalls]

## 按权重表累加原始分。
func _add(raw: Dictionary, table: Dictionary, scale: float) -> void:
	for key: Variant in table:
		raw[str(key)] = float(raw.get(str(key), 0.0)) + float(table[key]) * scale
