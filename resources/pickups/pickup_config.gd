extends Resource
class_name PickupConfig

## =============================================================================
## PickupConfig — 道具配置资源
## =============================================================================
## 这是一个"数据类"，不包含逻辑，只定义道具的各种属性。
## 使用 Godot 的 Resource 系统，在编辑器中创建 .tres 文件来配置每种道具。
##
## 【全局思路】
##   每种道具 = 一个 PickupConfig 资源文件。
##   里面记录了：道具类型、叫什么名字、长什么样、能持续多久、
##   加多少移速/射速、是否切换形态。
##   玩家拾取道具时，Pickup 会把 config 传给 Player.apply_pickup()，
##   由 Player 根据这些参数修改自己的属性。
##
## 【关键数据结构：枚举】
##   PickupType   — 道具类型：加速 / 速射 / 螺旋弹幕 / SHIELD
##   PlayFormMode — 玩家形态：普通 / 浮游炮武装
##   ShotPattern  — 射击模式：方向键八向 / 自动螺旋弹幕
##
## 【射速优先级】（在 Player 中实现）
##   形态自带的射速 (form_fire_rate) > 普通射速 Buff (rapid_fire_rate)
##
## 【效果分层】
##   临时移动/射速/形态仍按 duration 到期清除。
##   医疗与护盾立即恢复；伤害升级保存到 GameState 的本局属性层。
## =============================================================================

# ——— 枚举定义 ———
## 道具类型：决定这个道具影响什么属性
enum PickupType {
	SPEED,   # 加速道具 — 临时提升移动速度
	RAPID,   # 速射道具 — 临时提升射击频率
	SPIRAL,  # 状态强化 — 根据角色切换技能形态，枚举名保留兼容
	SHIELD,  # Shield item - grants one shield cell
	MEDKIT, ## Restores missing HP as a short regeneration effect.
	DAMAGE, ## Timed projectile damage upgrade (drops never write run state).
	PIERCE, ## 穿透弹 — 一发子弹额外穿透 N 个敌人（对策纵列群怪）
	SHOCKWAVE, ## 冲击波 — 拾取瞬间对周围敌人结算范围伤害（对策包围圈）
	SLOW_FIELD, ## 滞缓力场 — 生成持续减速区（对策高速群怪）
	ALLY_SHIELD,
	ALLY_HEAL,
	SILENCE_FIELD,
	REINFORCEMENT_BEACON, ## 紧急增援：额外一轮，不重置常规计时。
	TACTICAL_BATTERY, ## 战术电池：拾取者即时增加一格技能。
}
## 玩家形态模式
enum PlayFormMode {
	NORMAL,  # 普通形态 — 基础八向射击
	ARMED,   # 武装形态 — 浮游炮环绕，外观改变
}
## 射击模式
enum ShotPattern {
	NORMAL,  # 普通 — 按方向键确定射击方向
	SPIRAL,  # 螺旋 — 自动旋转发射弹幕，无需手动瞄准
}

# ——— 基础信息 ———
## 道具类型标记（决定应用哪种效果）
@export var pickup_type: PickupType = PickupType.SPEED
## 道具显示名称（用于 UI 提示，如"移速提升"）
@export var display_name: String = "Speed Item"
## 掉落权重（数值越大，随机选择时被选中的概率越高）
@export_range(0.0, 1000.0, 0.1, "or_greater") var drop_weight: float = 1.0

# ——— 显示资源 ———
## 道具在地上的图标纹理（Sprite2D 使用）
@export var icon_texture: Texture2D

# ——— Buff 效果参数 ———
## 临时 Buff 持续时长；医疗/护盾/本局伤害由各自字段决定，独立于此计时器。
@export_range(0.0, 120.0, 0.1, "or_greater") var duration: float = 5.0
## 相对角色常态移动速度的倍率（1.0 = 不变，1.5 = 常态的1.5倍）。
@export_range(0.1, 5.0, 0.05, "or_greater") var move_speed_multiplier: float = 1.0
## 内部射速参数；相对常态倍率需除以Player默认值0.5，过载0.675即1.35倍。
@export_range(0.1, 5.0, 0.05, "or_greater") var fire_rate_multiplier: float = 5.0
## Shield cells granted on pickup (0 = no shield effect)
@export_range(0, 10, 0.5, "or_greater") var shield_cells: float = 0.0

## Instant healing and permanent upgrade layers are independent of timed buffs.
## 掉落道具不再使用 permanent_damage（永久强化只由奖励房发放）；字段保留给
## 未来的奖励类资源复用，掉落池一律改用下面的 temp_damage_bonus。
@export var heal_amount: float = 0.0
@export var permanent_damage: int = 0

# ——— 限时伤害与群怪对策参数（掉落全部为临时效果）———
## 限时伤害加成（+N 伤害，随 duration 到期；不写入 GameState）
@export_range(0, 9, 0.5, "or_greater") var temp_damage_bonus: float = 0.0
## 穿透层数：本发子弹可额外穿透的敌人数（0 = 命中即毁，保持旧行为）
@export_range(0, 8, 1, "or_greater") var pierce_count: int = 0
## 冲击波半径（px，0 = 无冲击波）
@export_range(0.0, 256.0, 1.0, "or_greater") var shockwave_radius: float = 0.0
## 冲击波伤害（0 = 无冲击波）
@export_range(0, 99, 0.5, "or_greater") var shockwave_damage: float = 0.0
## 滞缓力场倍率（1.0 = 不减速；0.4 = 只保留 40% 移速）
@export_range(0.05, 1.0, 0.05) var slow_field_multiplier: float = 1.0
## 滞缓力场半径（px，0 = 无力场）
@export_range(0.0, 256.0, 1.0, "or_greater") var slow_field_radius: float = 0.0
## 滞缓力场持续时间（秒）
@export_range(0.0, 60.0, 0.1, "or_greater") var slow_field_duration: float = 0.0

# ——— 形态与弹幕切换 ———
## 拾取后玩家切换到的形态模式
@export var player_form_mode: PlayFormMode = PlayFormMode.NORMAL
## 拾取后玩家切换到的射击模式
@export var shot_pattern: ShotPattern = ShotPattern.NORMAL

## Nearby teammate range, or silence field radius.
@export var support_radius: float = 160.0
