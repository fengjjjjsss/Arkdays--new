extends Resource
class_name EnemyConfig

## =============================================================================
## EnemyConfig - Enemy config resource
## =============================================================================
## Defines an enemy's static attributes: type, stats, animations, explosion, drops.
## Uses Godot's Resource system; create .tres files in the editor.
##
## Variant examples:
##   - enemy_basic.tres   (BASIC, 3HP, 40 speed)
##   - enemy_shelled.tres (SHELLED, 9HP, slow)
##   - enemy_fast.tres    (FAST_SMALL, 1HP, 150 speed)
##   - enemy_bomber.tres  (BOMBER, 3HP, explodes on death)
## =============================================================================

# ---------- Type Enum ----------
enum EnemyType {
	BASIC,
	SHELLED,
	FAST_SMALL,
	BOMBER,
	BOSS,
	RANGED,
}

# ---------- Basic Info ----------
@export var enemy_type: EnemyType = EnemyType.BASIC
@export var display_name: String = "Base Enemy"
## 猎犬兵种供全队藏品判定使用。
@export var is_hound: bool = false

# ---------- Core Stats ----------
@export_range(1, 999, 1, "or_greater") var max_hp: int = 3
@export_range(1, 999.0, 1.0, "or_greater") var move_speed: float = 40.0
@export_range(1, 256.0, 0.5, "or_greater") var collision_radius: float = 8
## 碰撞伤害（触碰到玩家的扣血量，默认 1，支持半点）
@export_range(0.0, 9.0, 0.5, "or_greater") var touch_damage: float = 1.0
## 基础防御：正数攻击实际扣血 = max(0.5, 伤害 - 防御)。精英仍固定 1（见 enemy.get_defense）。
## 第一/二章与奖励怪的 .tres 不写该字段 → 缺省 0，行为逐位不变。
@export_range(0.0, 9.0, 0.5, "or_greater") var defense: float = 0.0
## 是否参与房间级普通敌人生命倍率（ordinary_enemy_hp_multiplier）。
## 章三自有兵种用绝对值，其 .tres 写 false，避免被房间倍率二次放大（刀兵 7 仍是 7）。
@export var scales_with_room_multiplier: bool = true
## 法术抗性为固定减伤，精英沿用配置值，不套用精英物理防御或伤害倍率。
@export_range(0.0, 9.0, 0.5, "or_greater") var magic_resistance: float = 0.0
## 武器攻击原始伤害：挥砍、弹体、激光或炮弹每次命中的数值，出手时再经敌方攻击倍率结算。
## 只有带独立攻击动作的兵种（萨卡兹步兵）读取；其余兵种缺省 0，仍用 touch_damage。
@export_range(0.0, 99.0, 0.5, "or_greater") var weapon_damage: float = 0.0

# ---------- Animation Resources ----------
## 高密度图集的本体倍率，爆炸动画仍沿用基础显示比例。
@export_range(1.0, 3.0, 0.05) var body_sprite_scale: float = 1.0
@export var enemy_frames: SpriteFrames
@export var move_animation_name: StringName = &"move"
@export var death_animation_name: StringName = &"death"
@export var explode_animation_name: StringName = &"explode"

# ---------- Death Effects ----------
@export var explode_on_death: bool = false
@export_range(0.0, 999.0, 0.5, "or_greater") var explode_damage: float = 0.0
@export_range(0, 256.0, 1.0, "or_greater") var explode_radius: float = 0

# ---------- Boss 阶段（仅 BOSS 类型使用）----------
## HP 比例阈值（0.0~1.0，降序），达到时切换阶段。如 [0.6, 0.3, 0.0] = 3 个阶段
@export var phase_hp_thresholds: Array[float] = []
## 各阶段巡逻路线（W 检查点名序列，运行时解析为坐标）
@export var phase_routes: Array[Array] = []
## 各阶段移动速度倍率（基础 move_speed × 倍率）
@export var phase_speed_multipliers: Array[float] = []
## 各阶段跑完路线后是否转追击玩家
@export var phase_chase_after: Array[bool] = []

# ---------- 精英标记（复用同一角色脚本，仅数值/表现差异化）----------
## 是否精英：决定击败音效、视觉差异化与掉落；false 时以下字段不生效
@export var is_elite: bool = false
## 精英血量倍率（乘在 max_hp 上，生效值写入 Enemy.max_hp）
@export_range(1.0, 10.0, 0.05, "or_greater") var elite_hp_multiplier: float = 2.0
## 精英伤害倍率（乘在 touch_damage / explode_damage 上）
@export_range(1.0, 10.0, 0.05, "or_greater") var elite_damage_multiplier: float = 1.5
## 精英体型倍率（只改精灵缩放，不动碰撞半径，避免卡 1 格窄路）
@export_range(1.0, 2.0, 0.05, "or_greater") var elite_scale: float = 1.18
## 精英染色（写入精灵 modulate，与蓄力用的 self_modulate 相乘而不互相覆盖）
@export var elite_tint: Color = Color(1.25, 0.92, 0.55, 1.0)
## 精英专属击败音效（留空 = 用 AudioManager.SFX_ELITE_DEAD）
## 注意：这个字段必须真实声明。enemy.gd 会读它，而 Godot 里访问不存在的属性是
## **运行时错误并中断整个 _die()** —— 敌人因此不会被释放，波次永不清空，整局卡死。
@export var elite_death_sfx: AudioStream

# ---------- Drops ----------
@export_range(0.0, 1.0, 0.01) var pickup_drop_chance: float = 0.3
@export var pickup_drop_configs: Array[PickupConfig] = [
	preload("res://resources/pickups/pickup_rapid.tres"),
	preload("res://resources/pickups/pickup_speed.tres"),
	preload("res://resources/pickups/pickup_spiral.tres"),
	preload("res://resources/pickups/pickup_shield.tres")
]

## Optional per-enemy weights aligned with pickup_drop_configs; empty preserves shared weights.
@export var pickup_drop_weights: Array[float] = []
