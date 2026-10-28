## ===== 第五层堡垒配置：只开场驻守的固定火力点与有限卫队 =====
extends EnemyConfig
class_name Chapter5FortressConfig

@export var fortress_kind: String = "steel" ## steel / sandstone，决定外观与残骸。
@export var footprint: Vector2 = Vector2(64, 48) ## 4x3 格实体占地。
@export var fire_range: float = 160.0 ## 射程（px）。
@export var burst_size: int = 4 ## 每轮短点射发数。
@export var bullet_gap: float = 0.16 ## 点射内发射间隔。
@export var round_interval: float = 3.2 ## 轮间间隔。
@export var bullet_damage: float = 1.0 ## 每发伤害。
@export var projectile_speed: float = 170.0 ## 实体弹速度。
@export var sortie_template: String = "weak_squad_police4" ## 有限卫队编制（每批）。
@export var sortie_roster: Array[String] = [] ## 卫队固定成员。
@export var sortie_times: Array[float] = [12.0] ## 开战后申请时刻；每个时刻一批。
@export var sortie_min_gap: float = 10.0 ## 多批时的最短释放间隔。
@export var wreck_hp: float = 50.0 ## 摧毁后残骸耐久。
@export var wreck_footprint: Vector2 = Vector2(48, 32) ## 残骸碰撞（3x2格），不沿烟尘外缘。
