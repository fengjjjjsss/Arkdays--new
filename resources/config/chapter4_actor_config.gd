## ===== Editable chapter-four actor defaults; balance remains provisional =====
extends EnemyConfig
class_name Chapter4ActorConfig

@export var actor_id: String = "rhodes_melee" ## Stable roster key.
@export var attack_damage: float = 1.0 ## Damage before mitigation.
@export var attack_interval: float = 1.6 ## Seconds between attacks.
@export var attack_range: float = 22.0 ## Weapon reach.
@export var acquisition_range: float = 180.0 ## Combat interruption radius.
@export var ranged: bool = false ## Animation-gated projectiles require line of sight.
@export var flying: bool = false ## Ignores ground bodies.
@export var can_mount: bool = false ## Reserve ranged high-ground access.
@export var attacks_enabled: bool = true ## Yaoguai never attacks.
@export var visual_scale: float = 0.9 ## 小型人形约23.4px，独立于源图分辨率。
@export var visual_offset: Vector2 = Vector2.ZERO ## 按素材脚锚点对齐逻辑位置，不移动碰撞体。
@export var idle_animation: StringName = &"" ## 站定后循环的待机动画（如百夫长插剑呼吸）；留空则停在行走帧。
@export var formation_spacing: float = 20.0 ## Slot spacing.

@export var hair_variants: Array[SpriteFrames] = [] ## Hair-only variants, chosen once per actor.

@export var projectile_speed: float = 140.0 ## Readable travel speed; artwork retains native pixels.
@export var shell_damage: float = 2.0 ## Independent explosive damage, not bullet damage.
@export var projectile_anchor: Vector2 = Vector2(-1, -1) ## Native attack-frame pixel; negative selects reviewed muzzle.
@export var attack_faces_left: bool = false ## Aircraft/truck source facing differs from infantry.
@export var burst_count: int = 1 ## Point-fire clusters per ordinary cycle.
@export var burst_size: int = 1 ## Bullets in each short cluster.
@export var burst_gap: float = 1.5 ## Release-to-release interval between clusters.
@export var bullet_gap: float = 0.04 ## Skull-style point-fire spacing.
@export var spread_degrees: float = 6.0 ## Random spread around the locked direction.
@export var correction_degrees: float = 10.0 ## Maximum aim change between clusters.
@export var shell_cooldown: float = 8.0 ## Starts after a skill's final launch.
@export var shell_count: int = 1 ## Shells in one barrage.
@export var shell_gap: float = 0.5 ## Release interval within a barrage.
@export var shell_passes: int = 1 ## Line bombardments per skill.
@export var shell_pass_gap: float = 1.0 ## Final launch to next pass's first launch.
@export var shell_flight_min: float = 1.5 ## Warned flight duration lower bound.
@export var shell_flight_max: float = 1.5 ## Warned flight duration upper bound.
@export var shell_radius: float = 16.0 ## Small visible blast warning.
@export var shell_deviation: float = 10.0 ## Car landing deviation in pixels.
@export var shell_line_spacing: float = 24.0 ## Helicopter line bomb spacing.

@export var visual_width: float = 1.0 ## Horizontal-only silhouette adjustment.
@export var attack_release_advance: float = 0.0 ## Seconds before the end of the final attack frame.
@export var support_health_multiplier: float = 0.5 ## Friendly health scaling; fractional HP is retained.

## ===== 门战特殊能力字段 =====
## 空值按兵种原判定。特殊武器模式用于曲射、激光、碰撞、治疗、自爆、冲击炮与钩索。
@export var weapon_mode: String = ""
@export var healing_amount: float = 0.0 ## 治疗弹命中本方敌兵时的恢复量。
@export var displacement_distance: float = 0.0 ## 冲击炮位移距离，或钩索收束到发射者身前的间距。
@export var min_attack_range: float = 0.0 ## 迫击炮最小射程；目标更近时转移而不起手。
@export var fuse_seconds: float = 0.0 ## 自爆预警时长，沉默与眩晕可打断。
@export var wreck_kind: String = "" ## 第五层持久残骸："car"/"helicopter"；空=沿用第四层短暂坠毁。
@export var wreck_hp: float = 0.0 ## 持久残骸耐久，0防0法抗。
@export var wreck_art: Texture2D = null ## 持久残骸贴图，画布与碰撞足迹等大。
