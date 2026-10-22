## ===== 四名干员Boss的可编辑战斗参数（docs/operator_boss_combat.md） =====
## 已确认规则（持续/CD/轮次数/间隔/伤害类型）与本轮用户填齐的测试值都放在这里，
## 演员脚本只读不写；调参改 .tres，不碰 operator_boss.gd。
extends EnemyConfig
class_name OperatorBossConfig

@export var boss_id: String = "exusiai" ## exusiai / texas / eyjafjalla / angelina，决定攻击模组。
@export var display_height: float = 29.25 ## 世界内可见身高（同陈），按64px源身高换算缩放。
@export var muzzle_offset: Vector2 = Vector2(8.0, -14.0) ## 朝右时的出弹点；朝左水平镜像。

@export_group("技能时钟")
@export var first_skill_delay: float = 8.0 ## 战斗开始后首次技能的等待（测试值）。
@export var skill_windup: float = 0.0 ## 起手：生效前的准备时间，不计入持续时间。
@export var skill_duration: float = 10.0 ## 持续时间，半开区间[0,duration)调度。
@export var skill_cooldown: float = 25.0 ## 持续结束后才开始计算的CD。

@export_group("走位")
@export var preferred_min: float = 90.0 ## 远程保持的最近距离。
@export var preferred_max: float = 140.0 ## 远程超出则靠近。

@export_group("普通攻击")
@export var attack_range: float = 180.0 ## 起手射程，也是弹体最远飞行距离。
@export var attack_interval: float = 1.0 ## 相邻两轮起点间隔。
@export var attack_count: int = 4 ## 每轮弹数。
@export var attack_shot_gap: float = 0.0 ## 轮内逐发间隔；0=同时发射。
@export var attack_fan_degrees: float = 0.0 ## 同时多发时的总扇角（均分）。
@export var attack_spread_degrees: float = 0.0 ## 每发随机散布±值。
@export var projectile_damage: float = 1.5
@export var projectile_kind: StringName = &"projectile" ## projectile=物理，spell=法术。
@export var projectile_speed: float = 140.0
@export var projectile_radius: float = 1.5 ## 真实扫掠半径（世界像素）。
@export var projectile_style: StringName = &"sniper" ## sniper / fire / wind，纯外观。

@export_group("技能攻击")
@export var skill_attack_interval: float = 0.5 ## 技能期间相邻轮次起点间隔。
@export var skill_attack_count: int = 7
@export var skill_shot_gap: float = 0.04
@export var skill_fan_degrees: float = 0.0
@export var skill_spread_degrees: float = 3.0
@export var skill_projectile_damage: float = 1.5
@export var skill_projectile_kind: StringName = &"projectile"
@export var windmill_ways: int = 0 ## >0 时技能弹幕为等分N向旋转风车（艾雅法拉）。
@export var windmill_degrees_per_second: float = 90.0 ## 正值=屏幕顺时针。

@export_group("近战与突进")
@export var melee_damage: float = 0.0 ## 0=没有近战。
@export var melee_kind: StringName = &"melee"
@export var melee_reach: float = 26.0
@export var melee_arc_degrees: float = 120.0
@export var melee_hit_time: float = 0.3 ## 攻击动画内实际出刀时刻。
@export var dash_distance: float = 0.0 ## 0=不突进。
@export var dash_seconds: float = 0.25
@export var dash_cooldown: float = 5.0 ## 突进结束后开始计算。
@export var dash_min_range: float = 48.0
@export var dash_max_range: float = 128.0

@export_group("随身领域")
@export var field_radius: float = 0.0 ## 0=没有领域。
@export var sword_rate: float = 10.0 ## 剑雨每秒落剑数（领域内均匀分布，无人也落）。
@export var sword_warning: float = 0.45
@export var sword_fall: float = 0.25
@export var sword_hit_radius: float = 10.0
@export var sword_damage: float = 0.5 ## 法术伤害。
@export var sword_stun: float = 0.5
@export var sword_hit_lockout: float = 0.6 ## 同一单位两次受剑最短间隔。
@export var field_move_multiplier: float = 1.0 ## 安洁莉娜领域内我方移速倍率。
@export var field_damage_bonus: float = 0.0 ## 领域内每次受伤固定加值（防御/法抗后、护盾前）。
