## ===== 黄沙之心：驻场Boss与死亡后仍出现的余波 =====
extends "res://scene/floor2/floor2_room.gd"

## 目录前缀：搬迁 resources/pickups/ 时只改这一行。
const PICKUP_DIR: String = "res://resources/pickups/"

const BOSS_SCENE: PackedScene = preload("res://resources/enemies/sarkaz/enemy_sarkaz_centurion.tscn")
const SUPPLY_SCENES: Array[PackedScene] = [preload("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn"), preload("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn"), preload("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn"), preload("res://resources/enemies/sarkaz/enemy_sarkaz_archer.tscn")] ## 每批三刀兵 + 一弩手（用户指定）。
@export var resident_boss_position: Vector2 = Vector2(328, 232) ## Authored by chapter-three scene builder.
var centurion: Enemy = null ## 第一波前驻场，不登记普通波的清场列表。
var _regular_cleared: bool = false
var _boss_defeated: bool = false
var _supply_started: bool = false
var _supply_elapsed: float = 0.0
var _supply_batch: int = 0
var _supply_due: Array[float] = [3.0, 18.0] ## 只出两波（用户指定），原三批。
var _completion_sent: bool = false

## 在子节点ready前阻断最终结算，由房间合并Boss与余波生命周期。
func _enter_tree() -> void:
	boss_hp_multiplier = 1.0
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner != null:
		spawner.deferred_final_clear = true
		spawner.scheduled_waves_cleared.connect(_on_regular_cleared)
	super._enter_tree()

## 入房生成常驻百夫长，原队伍标题流程仍控制第一波启动。
func _ready() -> void:
	centurion = BOSS_SCENE.instantiate() as Enemy
	centurion.name = "Centurion"
	centurion.position = resident_boss_position
	add_child(centurion)
	centurion.connect("platforms_destroyed", _start_supply)
	centurion.connect("defeated", _on_boss_defeated)
	centurion.tree_exiting.connect(_on_boss_removed)
	super._ready()

## 普通波结束只解锁Boss，不触发全局通关信号。
func _on_regular_cleared() -> void:
	if _regular_cleared:
		return
	_regular_cleared = true
	if is_instance_valid(centurion) and not centurion.is_dead:
		get_node("WaveSpawner").register_existing_enemy(centurion)
		centurion.call("begin_second_phase")
		_show_notice("百夫长解除无敌")
	else:
		_on_boss_defeated()

## 摧台完成后启动固定三批计时，与Boss节点生命周期无关。
func _start_supply() -> void:
	if _supply_started:
		return
	_supply_started = true
	_supply_elapsed = 0.0

## 正常战斗必经三阶段；开发者直接击杀也保留三批余波。
func _on_boss_defeated() -> void:
	_boss_defeated = true
	_start_supply()

## 即使Boss已死亡，剩余批次也继续出现，最后一批清完才通关。
func _process(delta: float) -> void:
	if _completion_sent:
		return
	if _supply_started:
		_supply_elapsed += delta
		while _supply_batch < _supply_due.size() and _supply_elapsed >= _supply_due[_supply_batch]:
			_spawn_supply(_supply_batch)
			_supply_batch += 1
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if not _regular_cleared or not _boss_defeated or _supply_batch < _supply_due.size() or spawner == null:
		return
	if not spawner._alive_enemies.is_empty():
		return
	_completion_sent = true
	spawner.complete_deferred_clear()

## 每批三刀一弩，从不同既有入口出场，维持真实追击与威胁。
func _spawn_supply(batch: int) -> void:
	var spawner: WaveSpawner = get_node("WaveSpawner") as WaveSpawner
	var marker: Marker2D = get_node_or_null("SpawnPoint%d" % (1 + batch % 4)) as Marker2D
	var origin: Vector2 = marker.position if marker != null else Vector2(328, 232)
	var doors: Array[Vector2] = spawner._resolve_door_positions("SpawnPoint%d" % (1 + batch % 4))
	_show_notice("萨卡兹增援 %d / %d" % [batch + 1, _supply_due.size()])
	for index: int in range(SUPPLY_SCENES.size()):
		var enemy: Enemy = SUPPLY_SCENES[index].instantiate() as Enemy
		enemy.position = doors[index % doors.size()] if not doors.is_empty() else origin
		enemy.add_to_group(&"centurion_supply")
		if index < 2:
			var pickup_id: String = (["pickup_medkit", "pickup_shield"][batch % 2] if index == 0 else ["pickup_rapid", "pickup_pierce", "pickup_spiral"][batch])
			var path: String = PICKUP_DIR + pickup_id + ".tres"
			if not ResourceLoader.exists(path):
				push_error("_spawn_supply: 补给配置不存在 %s（目录可能已搬迁，见 AGENTS.md「文件落盘规则」）" % path)
			enemy.config = enemy.config.duplicate() as EnemyConfig
			enemy.config.pickup_drop_chance = 1.0
			enemy.config.pickup_drop_configs = [load(path) as PickupConfig]
			enemy.config.pickup_drop_weights = [1.0]
		add_child(enemy)
		enemy.set_chase_player()
		spawner.register_existing_enemy(enemy)

## F1强制清波直接释放Boss也必须继续余波，而不会留下永久阻塞。
func _on_boss_removed() -> void:
	if _regular_cleared and not _boss_defeated:
		_on_boss_defeated()
