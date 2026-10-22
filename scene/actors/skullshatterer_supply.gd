extends Node

## ===== 碎骨三阶段补给：前两阶段各两只弱怪，二/三阶段各一名术士 =====
const STAGE_COUNT: int = 3
const STAGE_SIZES: Array[int] = [2, 3, 1]
var _supply_scene: PackedScene = load(EnemyPaths.scene_path("enemy_floor2_supply")) as PackedScene ## 二层专用5HP资源，保留第一层奖励怪。
const CASTER_SCENE: PackedScene = preload("res://resources/enemies/reunion/enemy_reunion_caster.tscn")
const STAGE_MARKERS: Array[Vector2i] = [Vector2i(1, 4), Vector2i(2, 3), Vector2i(1, 4)]
var _boss: Enemy = null
var _room: Node2D = null
var _spawner: WaveSpawner = null
var _spawned: int = 0
var _stage_counts: Array[int] = [0, 0, 0] ## 各阶段独立记账，重复检查或回血不会重刷。

## 仅正式二层碎骨安装，所有额外敌人使用原波次清场登记。
func _ready() -> void:
	_boss = get_parent() as Enemy
	_room = _boss.get_parent() as Node2D if _boss != null else null
	if _room != null:
		_spawner = _room.get_node_or_null("WaveSpawner") as WaveSpawner

## 跟随真实阶段切换，一/二阶段各补给两只，二/三阶段各出一名术士。
func _physics_process(_delta: float) -> void:
	if _boss == null or _boss.is_dead or _boss.is_queued_for_deletion() or _spawner == null:
		return
	var phase: int = clampi(int(_boss.get("_boss_phase")), 0, STAGE_COUNT - 1)
	while _stage_counts[phase] < STAGE_SIZES[phase]:
		if not _spawn_stage_enemy(phase, _stage_counts[phase]):
			return
		_stage_counts[phase] += 1
		_spawned += 1

## 原红门的对侧落点分散出生；不存在合法落点时保留该次机会，不刷脸兜底。
func _spawn_stage_enemy(phase: int, slot: int) -> bool:
	var is_caster: bool = phase == 2 or (phase == 1 and slot == 2)
	var marker_number: int = STAGE_MARKERS[phase].x if slot == 0 else STAGE_MARKERS[phase].y
	if is_caster and phase == 1:
		marker_number = 4
	var marker: Marker2D = _room.get_node_or_null("SpawnPoint%d" % marker_number) as Marker2D
	if marker == null:
		return false
	var points: Array = marker.get_meta(&"door_positions", []) as Array
	var position: Vector2 = marker.global_position
	if not points.is_empty() and points[0] is Vector2:
		position = _room.to_global(points[0] as Vector2)
	var scene: PackedScene = CASTER_SCENE if is_caster else _supply_scene
	var enemy: Enemy = scene.instantiate() as Enemy
	if enemy == null:
		return false
	var cfg: EnemyConfig = enemy.config.duplicate() as EnemyConfig
	cfg.pickup_drop_chance = 1.0
	if is_caster and phase == 2:
		cfg.display_name = "状态强化术士"
		cfg.pickup_drop_configs = [preload("res://resources/pickups/pickup_spiral.tres")]
	else:
		cfg.pickup_drop_configs = [preload("res://resources/pickups/pickup_medkit.tres"), preload("res://resources/pickups/pickup_shield.tres"), preload("res://resources/pickups/pickup_speed.tres")]
		cfg.display_name = "补给术士" if is_caster else "补给小怪"
	if not is_caster:
		cfg.move_speed = 20.0
		cfg.collision_radius = 4.0
		enemy.set_meta(&"room_health_exempt", true)
	enemy.config = cfg
	enemy.name = "SkullCaster%d" % phase if is_caster else "SkullSupply%d" % (phase * 2 + slot + 1)
	enemy.set_meta(&"boss_supply", true)
	enemy.set_meta(&"boss_supply_phase", phase + 1)
	enemy.set_meta(&"boss_supply_kind", "caster" if is_caster else "weak")
	enemy.set_meta(&"boss_state_supply", is_caster and phase == 2)
	enemy.position = _room.to_local(position)
	_room.add_child(enemy)
	if not is_caster:
		enemy.animated_sprite.scale = Vector2.ONE * 0.8
	enemy.set_patrol_points([], 0, true)
	_spawner.register_existing_enemy(enemy)
	return true
