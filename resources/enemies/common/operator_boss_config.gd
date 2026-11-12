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

@export_group("能天使远距离瞄准")
@export var far_mode_distance: float = 0.0 ## 目标距离超过此值时普攻改为瞄准射击；0=不使用。
@export var far_attack_interval: float = 1.4 ## 瞄准射击相邻两轮起点间隔（近距离模式读 attack_interval）。
@export var far_lock_seconds: float = 1.0 ## 方框抖动收拢到锁定的时间，期间跟随目标。
@export var far_fall_seconds: float = 0.25 ## 锁定后落点冻结，长弹下落用时。
@export var far_hit_radius: float = 6.0 ## 每发长弹的落点判定半径；伤害与类型沿用普通弹。
@export var far_marker_spread: float = 10.0 ## 方框初始出现在目标周围的距离。
@export var far_final_spread: float = 3.0 ## 锁定后方框相对目标的最大偏移（四框不完全重合）。

@export_group("德克萨斯小剑雨")
@export var rain_cooldown: float = 0.0 ## 0=不使用；最后一批施放后开始计算，大剑雨起手/生效期间不施放。
@export var rain_first_delay: float = 4.0 ## 战斗开始后首次可用的等待。
@export var rain_range: float = 200.0 ## 只锁定此距离内的玩家小队成员。
@export var rain_max_targets: int = 3
@export var rain_radius: float = 24.0 ## 每片小剑雨的落剑范围。
@export var rain_swords: int = 4 ## 每片落剑数；第一把落在锁定点正中。
@export var rain_volleys: int = 2 ## 批数；每批对各人当前位置重新锁定。
@export var rain_volley_gap: float = 1.0 ## 相邻两批间隔。

@export_group("艾雅法拉大火球")
@export var big_fireball_every: int = 0 ## 每第N次普通攻击替换为大火球；0=不使用。技能弹幕不计数。
@export var big_fireball_damage: float = 2.5 ## 爆炸伤害，类型沿用普通攻击（法术）。
@export var big_fireball_speed: float = 80.0
@export var big_fireball_radius: float = 7.0 ## 球体显示半径。
@export var big_fireball_fuse: float = 12.0 ## 我方单位进入此距离即引爆。
@export var big_fireball_blast: float = 28.0 ## 爆炸半径（墙体遮挡）。
@export var burn_seconds: float = 3.0 ## 爆炸处燃烧领域（与爆炸范围等大）的持续时间。
@export var burn_damage: float = 0.5 ## 燃烧领域每秒一跳的法术伤害，经目标法抗结算。
@export var resist_down: float = 0.5 ## 爆炸命中附加的法抗降低值；负法抗仍按0结算。
@export var resist_down_seconds: float = 3.0

@export_group("安洁莉娜俯冲")
@export var dive_cooldown: float = 0.0 ## 0=不使用；俯冲结束后开始计算。不与普通攻击、领域同时使用。
@export var dive_first_delay: float = 5.0 ## 战斗开始后首次可用的等待。
@export var dive_length: float = 160.0 ## 最长俯冲距离，撞墙即停（同黑蓑突刺）。
@export var dive_width: float = 64.0 ## 扫掠宽度（同黑蓑突刺）。
@export var dive_windup: float = 0.8 ## 起手预警时间，方向在起手时锁定为上下左右之一。
@export var dive_speed_scale: float = 1.3 ## 俯冲速度 = 当前移速 × 此倍率（略快于移动）。
@export var dive_damage: float = 1.5
@export var dive_kind: StringName = &"direct" ## 物理伤害。
@export var dive_airborne: float = 2.0 ## 命中后浮空秒数：不能移动、翻滚与上下台，可照常攻击。
