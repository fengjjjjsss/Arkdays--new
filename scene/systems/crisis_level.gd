## ===== 危机等级：本局固定的难度档位与逐档倍率 =====
## 唯一数据源是 resources/config/crisis_levels.json；本局等级存于 GameState.crisis_level。
## 敌人与子弹脚本会在无 autoload 的上下文编译，这里只动态取 GameState，不静态引用单例。
extends RefCounted
class_name CrisisLevel

const CONFIG_PATH: String = "res://resources/config/crisis_levels.json"
static var _config: Dictionary = {} ## 首次使用时读取。
static var _state_node: Node = null ## 缓存的 GameState；失效或离树时重新查找。

## 读取危机等级配置。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 最高等级（含）。
static func max_level() -> int:
	return int(config().get("max_level", 5))

## 未选择时的默认等级（直达试玩、无存档测试）。
static func default_level() -> int:
	return clamp_level(int(config().get("default_level", 2)))

## 等级限制在 0..max_level。
static func clamp_level(level: int) -> int:
	return clampi(level, 0, max_level())

## 新建档案的初始解锁上限。
static func new_profile_unlocked() -> int:
	return clamp_level(int(config().get("new_profile_unlocked", 0)))

## 本版本之前的老档案（没有危机记录）视为已解锁到的等级。
static func legacy_profile_unlocked() -> int:
	return clamp_level(int(config().get("legacy_profile_unlocked", 2)))

## 运行时取 GameState，不让编辑器上下文预载单例。
static func _state() -> Node:
	if is_instance_valid(_state_node) and _state_node.is_inside_tree():
		return _state_node
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	_state_node = tree.root.get_node_or_null("GameState") if tree != null else null
	return _state_node

## 本局危机等级；没有 GameState 时用默认等级。
static func current() -> int:
	var state: Node = _state()
	if state == null or state.get("crisis_level") == null:
		return default_level()
	return clamp_level(int(state.get("crisis_level")))

## 指定等级的整行配置；level < 0 表示本局等级。
static func row(level: int = -1) -> Dictionary:
	var target: int = current() if level < 0 else clamp_level(level)
	for value: Variant in config().get("levels", []):
		var entry: Dictionary = value as Dictionary
		if int(entry.get("level", -1)) == target:
			return entry
	return {}

## 读一项逐档参数。
static func value(key: String, default: Variant = null, level: int = -1) -> Variant:
	return row(level).get(key, default)

## 浮点倍率，缺省为1。
static func scale_of(key: String, level: int = -1) -> float:
	return maxf(0.0, float(value(key, 1.0, level)))

## 阵营为空或 enemy 才算敌方；援军与友方支援保持原值。
static func is_hostile(team: Variant) -> bool:
	return team == null or str(team) == "enemy"

## 敌方最大生命：倍率不为1时向上取整，至少1。
static func enemy_hp(base: int, team: Variant = null) -> int:
	var factor: float = scale_of("enemy_hp_scale")
	if not is_hostile(team) or is_equal_approx(factor, 1.0):
		return base
	return maxi(1, ceili(float(base) * factor))

## 浮点生命池（共享血池）同样向上取整。
static func enemy_hp_pool(base: float) -> float:
	var factor: float = scale_of("enemy_hp_scale")
	if is_equal_approx(factor, 1.0):
		return base
	return maxf(1.0, ceilf(base * factor))

## 我方受到的敌方攻击：乘倍率后向上取0.5的倍数；倍率为1或非正伤害原样返回。
static func enemy_damage(amount: float) -> float:
	var factor: float = scale_of("enemy_damage_scale")
	if amount <= 0.0 or is_equal_approx(factor, 1.0):
		return amount
	return ceilf(amount * factor * 2.0 - 0.0001) / 2.0

## 普通敌人保留比例（1 = 不减）。
static func enemy_count_scale() -> float:
	return clampf(scale_of("enemy_count_scale"), 0.0, 1.0)

## 关内掉落概率倍率。
static func pickup_drop_scale() -> float:
	return scale_of("pickup_drop_scale")

## 普通源石锭（基础币与据点币）：倍率不为1时四舍五入。
static func scale_ingots(amount: int) -> int:
	var factor: float = scale_of("ingot_scale")
	if is_equal_approx(factor, 1.0):
		return amount
	return maxi(0, roundi(float(amount) * factor))

## 插曲额外源石锭：按危机等级上调，四舍五入。
static func scale_interlude_ingots(amount: int) -> int:
	var factor: float = scale_of("interlude_ingot_scale")
	if is_equal_approx(factor, 1.0):
		return amount
	return maxi(0, roundi(float(amount) * factor))

## Boss专属藏品掉率的额外百分点（0..1）。
static func boss_drop_bonus() -> float:
	return maxf(0.0, float(value("boss_drop_bonus", 0.0)))

## 第四层候选的稀有度4权重；未配置为1。
static func floor4_rarity4_weight(level: int = -1) -> float:
	return maxf(0.0, float(value("floor4_rarity4_weight", 1.0, level)))

## 效果稀有度表：late 为第五层后段；本级表为空时返回 legacy（沿用现行表）。
static func rarity_rates(late: bool, legacy: Dictionary) -> Dictionary:
	var rates: Variant = value("late_rarity_rates" if late else "rarity_rates", {})
	if rates is Dictionary and not (rates as Dictionary).is_empty():
		return rates as Dictionary
	return legacy

## 战斗搜刮额外藏品首件概率（0..1）；第一层、0级与非战斗房为0。
static func extra_collectible_chance(chapter: int, tier: String, level: int = -1) -> float:
	var mapped: String = str((config().get("extra_collectible_tiers", {}) as Dictionary).get(tier, ""))
	if mapped.is_empty():
		return 0.0
	var target: int = current() if level < 0 else clamp_level(level)
	var by_level: Dictionary = (config().get("extra_collectible_chances", {}) as Dictionary).get(str(target), {}) as Dictionary
	var by_floor: Dictionary = by_level.get(str(chapter), {}) as Dictionary
	return clampf(float(by_floor.get(mapped, 0.0)) / 100.0, 0.0, 1.0)

## 额外藏品件数：首件、第二件（首件概率×比例）、第三件各自独立判定。
static func roll_extra_collectibles(chapter: int, tier: String, rng: RandomNumberGenerator) -> int:
	var first: float = extra_collectible_chance(chapter, tier)
	if first <= 0.0:
		return 0
	var count: int = 0
	for ratio: float in [1.0, float(value("second_collectible_ratio", 0.0)), float(value("third_collectible_ratio", 0.0))]:
		if ratio > 0.0 and rng.randf() < first * ratio:
			count += 1
	return count

## 界面描述：0级为“无”，其余为该档相对上一档新增的一句。
static func description(level: int) -> String:
	return str(row(level).get("description", ""))

## 左侧说明：0级为剧情模式的一句说明；1级起先注明战斗模式，再从1级逐档列到 level。
static func description_lines(level: int) -> Array[String]:
	var lines: Array[String] = []
	var target: int = clamp_level(level)
	if target == 0:
		lines.append(description(0))
		return lines
	lines.append(str(config().get("battle_hint", "")))
	for index: int in range(1, target + 1):
		lines.append("危机%d：%s" % [index, description(index)])
	return lines

## 奖励提示（1级起显示）。
static func reward_hint() -> String:
	return str(config().get("reward_hint", ""))

## 界面统一称呼：0级显示为剧情模式。
static func label(level: int) -> String:
	return "剧情模式" if clamp_level(level) == 0 else "危机等级 %d" % clamp_level(level)

## 标题滚轮上的短称呼：0级显示为剧情模式。
static func short_label(level: int) -> String:
	return "剧情模式" if clamp_level(level) == 0 else "危机 %d" % clamp_level(level)
