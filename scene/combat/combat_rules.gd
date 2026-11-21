## ===== 暴击与处决的结算口径（单一来源） =====
## 规格来源：docs/gameplay.md 的战斗一节与效果表 docs/effects.md。
##
##   基础暴击率：W 0%、碎骨 0%、弑君者 5%（其余角色只能由效果显式赋予暴击）
##   基础暴击伤害：弑君者 1.15×，W / 碎骨 1.0×（无暴击概念）
##   处决攻击伤害 = 基础攻击 × 破防等级 × 暴击伤害 − 目标防御，且必定暴击
##   处决对 Boss 同样生效；防御下限 0（由调用方 clamp）
##   处决后消耗目标全部破防：存活目标清零，当刀击杀的状态留给击杀回调
##
## 随机数一律由调用方传入 roll（[0,1)），保证探针可复现。
extends RefCounted
class_name CombatRules

const MIN_DAMAGE: float = 0.5 ## 与 enemy._take_damage 的保底一致
const ROLE_W: String = "w"
const ROLE_KINGSLAYER: String = "kingslayer"
const ROLE_SKULL: String = "skull"

const BASE_CRIT_CHANCE: Dictionary = {"w": 0.0, "kingslayer": 0.05, "skull": 0.0}
const BASE_CRIT_DAMAGE: Dictionary = {"w": 1.0, "kingslayer": 1.15, "skull": 1.0}
## 攻击结算用的确定性随机：默认固定种子，同类操作的暴击序列可复现（跑回归时不抖）。
## 想换序列用 set_seed；以后要"每局随机"只需在 reset_run 里 set_seed(Time.get_ticks_usec())。
const DEFAULT_SEED: int = 20261006
static var _rng: RandomNumberGenerator = null
static var _crit_disabled: bool = false ## 测试用：关掉暴击掷骰（断言精确伤害的旧用例）


## 内置 RNG（惰性创建，固定种子）。
static func rng() -> RandomNumberGenerator:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.seed = DEFAULT_SEED
	return _rng


## 换一条暴击序列（测试用，也留给以后"每局随机"）。
static func set_seed(value: int) -> void:
	rng().seed = value


## 用内置 RNG 掷一次暴击。
static func roll_crit(role: String, chance_bonus: float = 0.0) -> bool:
	if _crit_disabled:
		return false ## 测试用开关：断言精确伤害的老用例先关掉暴击
	return rolls_crit(role, rng().randf(), chance_bonus)


## 测试用：临时关闭暴击掷骰（正式流程不会调用，也不影响任何数值口径）。
static func set_crit_disabled(value: bool) -> void:
	_crit_disabled = value


static func crit_disabled() -> bool:
	return _crit_disabled


## 当前暴击率（基础 + 效果加成，上限 1.0）。
static func crit_chance(role: String, bonus: float = 0.0) -> float:
	return clampf(float(BASE_CRIT_CHANCE.get(role, 0.0)) + bonus, 0.0, 1.0)


## 当前暴击伤害倍率（基础 + 效果加成）。
static func crit_damage(role: String, bonus: float = 0.0) -> float:
	var base: float = float(BASE_CRIT_DAMAGE.get(role, 1.0))
	return maxf(1.0, base + bonus)


## 该角色是否具备暴击能力（W / 碎骨 默认没有，只能靠效果赋予）。
static func is_crit_capable(role: String, bonus: float = 0.0) -> bool:
	return crit_chance(role, bonus) > 0.0


## 用外部 roll 判定暴击，roll < 暴击率 即命中。
static func rolls_crit(role: String, roll: float, bonus: float = 0.0) -> bool:
	var chance: float = crit_chance(role, bonus)
	if chance <= 0.0:
		return false
	return roll < chance


## 普通攻击的防御减伤（与 enemy._take_damage 同口径，保底 0.5）。
static func damage_after_defense(amount: float, defense: float) -> float:
	return maxf(MIN_DAMAGE, amount - defense)


## 法术无视防御，只扣法术抗性；不足抗性时为零，无保底伤害。
static func damage_after_magic_resistance(amount: float, resistance: float) -> float:
	return maxf(0.0, amount - maxf(0.0, resistance))


## 处决伤害：必定暴击，未破防时返回 0（没有破防就没有处决）。
static func execution_damage(base_attack: float, break_level: int, crit_multiplier: float,
		target_defense: float) -> float:
	if break_level <= 0:
		return 0.0
	var raw: float = maxf(base_attack, 0.0) * float(break_level) * maxf(crit_multiplier, 0.0)
	return damage_after_defense(raw, target_defense)


## 普通攻击的完整结算：先按 roll 掷暴击，再扣防御。
## 返回 {damage, is_crit, multiplier}，供近战、子弹与 AI 预估共用同一口径。
static func resolve_attack(role: String, base_damage: float, target_defense: float, roll: float,
		crit_chance_bonus: float = 0.0, crit_damage_bonus: float = 0.0,
		ignore_defense: bool = false) -> Dictionary:
	var is_crit: bool = rolls_crit(role, roll, crit_chance_bonus)
	var multiplier: float = crit_damage(role, crit_damage_bonus) if is_crit else 1.0
	var raw: float = base_damage * multiplier
	var final_damage: float = raw if ignore_defense else damage_after_defense(raw, target_defense)
	return {"damage": final_damage, "is_crit": is_crit, "multiplier": multiplier}


## 期望伤害（AI 预估用，不含随机）：暴击按概率加权。
static func expected_attack(role: String, base_damage: float, target_defense: float,
		crit_chance_bonus: float = 0.0, crit_damage_bonus: float = 0.0) -> float:
	var chance: float = crit_chance(role, crit_chance_bonus)
	var multiplier: float = 1.0 + chance * (crit_damage(role, crit_damage_bonus) - 1.0)
	return damage_after_defense(base_damage * multiplier, target_defense)

## 我方最终承受伤害按半点向下取整；浮点误差不吞掉精确半点。
static func floor_party_damage(amount: float) -> float:
	return floorf(maxf(amount, 0.0) * 2.0 + 0.000001) / 2.0
