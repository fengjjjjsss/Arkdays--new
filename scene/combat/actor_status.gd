## ===== 角色与敌人共用状态容器：破防 / 晕眩 / 隐匿 / 虚弱 =====
## 规则来源：docs/gameplay.md 的「战斗、门与援军」一节（已定口径）。
##
##   破防：等级 x → 目标防御 -x（下限 0 由调用方 clamp），持续 5x 秒；
##         再次施加刷新持续时间，提高等级时也刷新；**无等级上限**。
##   晕眩：敌人无法行动；对 Boss 时长按 BOSS_STUN_SCALE 衰减（避免 4 秒震荡锁死 Boss）。
##   隐匿：敌方远程无法选中；近战、爆炸与已在飞行的子弹照常生效；受到伤害时解除。
##   虚弱：攻速 / 弹速 / 移速 / 追速四档乘子，具体数值待实机（这里先给一组默认值）。
##
## 该容器是纯数据 + 纯函数，不持有节点引用，因此可被探针直接构造与断言。
extends RefCounted
class_name ActorStatus

const BREAK_SECONDS_PER_LEVEL: float = 5.0 ## 破防持续时间 = 5 × 等级（秒）
const BOSS_STUN_SCALE: float = 0.3 ## Boss 晕眩时长衰减（待实测）

## 虚弱默认四档（待实测校准：制高/虚弱相关效果都读这里）
const WEAKEN_ATTACK_SCALE: float = 0.7
const WEAKEN_BULLET_SCALE: float = 0.7
const WEAKEN_MOVE_SCALE: float = 0.6
const WEAKEN_CHASE_SCALE: float = 0.7

var break_level: int = 0 ## 破防等级，0 表示未破防
var break_time_left: float = 0.0
var break_frozen: bool = false ## 制高II：虚弱期间破防计时停止流逝（由施加虚弱的一方打开）
var stun_time_left: float = 0.0 ## 晕眩剩余时间，> 0 时敌人无法行动
var last_stun_seconds: float = 0.0 ## 最近一次施加的晕眩总时长（乘危阿尔法"刷新"用）
var stealth_time_left: float = 0.0 ## 隐匿剩余时间，> 0 时敌方远程无法选中
var weaken_time_left: float = 0.0
var weaken_attack_scale: float = 1.0
var weaken_bullet_scale: float = 1.0
var weaken_move_scale: float = 1.0
var weaken_chase_scale: float = 1.0
var is_boss: bool = false ## Boss 晕眩衰减开关（百夫长 / 碎骨）

## 每物理帧推进所有计时；到期的状态自动清空。
func update(delta: float) -> void:
	if break_time_left > 0.0 and not (break_frozen and weaken_time_left > 0.0):
		break_time_left = maxf(break_time_left - delta, 0.0)
		if break_time_left <= 0.0:
			break_level = 0
	stun_time_left = maxf(stun_time_left - delta, 0.0)
	stealth_time_left = maxf(stealth_time_left - delta, 0.0)
	if weaken_time_left > 0.0:
		weaken_time_left = maxf(weaken_time_left - delta, 0.0)
		if weaken_time_left <= 0.0:
			_reset_weaken()


## 施加破防：等级取较大者，持续时间按当前等级刷新（5x 秒）。
func apply_break(level: int) -> void:
	var incoming: int = maxi(level, 0)
	if incoming <= 0:
		return
	break_level = maxi(break_level, incoming)
	break_time_left = break_seconds_for(break_level)


## 破防等级 +1（狼牙II / 骨斩III 这类"已经破防则升级"）；无上限。
func add_break_level(amount: int = 1) -> void:
	if amount <= 0:
		return
	apply_break(break_level + amount)


## 该等级对应的持续时间（探针与 UI 共用同一公式）。
func break_seconds_for(level: int) -> float:
	return BREAK_SECONDS_PER_LEVEL * float(maxi(level, 0))


## 防御降低值；下限由调用方 clamp（敌人防御不得低于 0）。
func defense_reduction() -> int:
	return break_level if break_time_left > 0.0 else 0


## 是否处于破防（用于狼牙I "攻击破防状态的敌人" 这类判定）。
func has_break() -> bool:
	return break_time_left > 0.0 and break_level > 0


## 清除破防（死亡复活、换房或重试时调用）。
func clear_break() -> void:
	break_level = 0
	break_time_left = 0.0


## 施加晕眩；Boss 时长按 BOSS_STUN_SCALE 衰减，取较长者刷新。
func apply_stun(seconds: float) -> void:
	var duration: float = maxf(seconds, 0.0) * (BOSS_STUN_SCALE if is_boss else 1.0)
	if duration <= 0.0:
		return
	last_stun_seconds = maxf(last_stun_seconds, duration)
	stun_time_left = maxf(stun_time_left, duration)


## 把晕眩时间刷回"最近一次的完整时长"（乘危阿尔法：暴击击杀晕眩敌人时刷新附近同类）。
func refresh_stun() -> bool:
	if stun_time_left <= 0.0 or last_stun_seconds <= 0.0:
		return false
	stun_time_left = maxf(stun_time_left, last_stun_seconds)
	return true


## 敌人在晕眩期间无法行动（移动与攻击都停）。
func is_stunned() -> bool:
	return stun_time_left > 0.0


## 施加隐匿；取较长者刷新。
func apply_stealth(seconds: float) -> void:
	var duration: float = maxf(seconds, 0.0)
	if duration <= 0.0:
		return
	stealth_time_left = maxf(stealth_time_left, duration)


## 受伤害时解除隐匿；返回解除前是否处于隐匿（伏击III 用它决定是否抵消这次伤害）。
func break_stealth() -> bool:
	if stealth_time_left <= 0.0:
		return false
	stealth_time_left = 0.0
	return true


func is_stealthed() -> bool:
	return stealth_time_left > 0.0


## 施加虚弱：更强的倍率覆盖，时间取较长者。
func apply_weaken(seconds: float, attack_scale: float = WEAKEN_ATTACK_SCALE,
		bullet_scale: float = WEAKEN_BULLET_SCALE, move_scale: float = WEAKEN_MOVE_SCALE,
		chase_scale: float = WEAKEN_CHASE_SCALE) -> void:
	var duration: float = maxf(seconds, 0.0)
	if duration <= 0.0:
		return
	weaken_attack_scale = minf(weaken_attack_scale, clampf(attack_scale, 0.05, 1.0))
	weaken_bullet_scale = minf(weaken_bullet_scale, clampf(bullet_scale, 0.05, 1.0))
	weaken_move_scale = minf(weaken_move_scale, clampf(move_scale, 0.05, 1.0))
	weaken_chase_scale = minf(weaken_chase_scale, clampf(chase_scale, 0.05, 1.0))
	weaken_time_left = maxf(weaken_time_left, duration)


## 移动 / 追击 / 弹速 / 攻速的当前乘子（无虚弱时恒为 1.0，保证旧行为不变）。
func weaken_move_multiplier() -> float:
	return weaken_move_scale if weaken_time_left > 0.0 else 1.0


func weaken_chase_multiplier() -> float:
	return weaken_chase_scale if weaken_time_left > 0.0 else 1.0


func weaken_bullet_multiplier() -> float:
	return weaken_bullet_scale if weaken_time_left > 0.0 else 1.0


func weaken_attack_multiplier() -> float:
	return weaken_attack_scale if weaken_time_left > 0.0 else 1.0


## 死亡 / 重试 / 换房时清空全部状态。
func clear() -> void:
	break_level = 0
	break_time_left = 0.0
	break_frozen = false
	stun_time_left = 0.0
	stealth_time_left = 0.0
	weaken_time_left = 0.0
	_reset_weaken()


## 供 UI 与探针读取的只读快照。
func snapshot() -> Dictionary:
	return {"break_level": break_level, "break_left": break_time_left,
		"stun_left": stun_time_left, "stealth_left": stealth_time_left,
		"weaken_left": weaken_time_left, "weaken_move": weaken_move_multiplier(),
		"weaken_attack": weaken_attack_multiplier(), "is_boss": is_boss}


func _reset_weaken() -> void:
	weaken_attack_scale = 1.0
	weaken_bullet_scale = 1.0
	weaken_move_scale = 1.0
	weaken_chase_scale = 1.0
	break_frozen = false
