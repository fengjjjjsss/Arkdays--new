## ===== 波次调度与同场敌人登记 =====
extends Node
class_name WaveSpawner

## Signals emitted for the UI
signal wave_started(wave_index: int)
signal all_waves_cleared()
signal scheduled_waves_cleared() ## Ordinary schedule finished; resident bosses may defer final victory.

## =============================================================================
## WaveSpawner - 波次调度器
## =============================================================================
## Drives the entire level's wave progression from LevelConfig.
##
## State machine: IDLE -> DELAYING -> SPAWNING -> WAITING_CLEAR -> (next wave / IDLE)
##   IDLE          - No active wave (level done / not configured)
##   DELAYING      - Pre-wave countdown (WaveConfig.delay_before_start)
##   SPAWNING      - Parallel enemy spawning across spawn groups
##   WAITING_CLEAR - Wait until all enemies dead (wait_until_cleared=true)
##
## Data hierarchy:
##   LevelConfig -> WaveConfig[] -> SpawnGroup[] -> SpawnEntry[]
##
## Key mechanics:
##   - Multi-spawn-point parallel: each SpawnGroup has independent timer
##   - Patrol system: SpawnGroup can specify checkpoint list + loop count
##   - 战斗模式第二层另外限制场上人数，并错开不同出生点。
## =============================================================================

# ---------- Constants ----------
const SPAWN_INTERVAL: float = 1.0
const LAYER2_MAX_LIVING: int = 12
const LAYER2_GROUP_INTERVAL: float = 1.5
const LAYER2_SPAWN_GAP: float = 0.65
const SENTINEL_MAX_ESCORTS: int = 7
const SENTINEL_GROUP_INTERVAL: float = 2.0
const SENTINEL_SPAWN_GAP: float = 1.0
const INTER_WAVE_SECONDS: float = 1.0 ## 大波次之间统一等待1秒；首波保留配置开场等待。

# ---------- Exports ----------
@export var level_config: LevelConfig
@export var deferred_final_clear: bool = false ## Resident Boss room owns the final completion gate.
@export var enabled: bool = true ## Reward rooms keep the shared controller idle.
@export var combat_music: String = "main" ## Chapter-specific existing BGM selection.
var interlude: Node = null ## P4房内冻结插曲（BattleInterludeTask）；空=原出怪逐帧不变，不改共享Resource。
var wave_gate: Callable = Callable() ## 房间提供的波次门槛 (波次下标) -> bool；无效时所有波次照常推进。

# ---------- State Machine ----------
enum State { IDLE, DELAYING, SPAWNING, WAITING_CLEAR }
var _state: int = State.IDLE
var _current_wave_index: int = -1
var _delay_timer: float = 0.0

# ---------- Alive Enemy Tracking ----------
var _alive_enemies: Array[Enemy] = []

# ---------- Per-Spawn-Group Runtime State ----------
class GroupState:
	var group: SpawnGroup
	var group_index: int = 0 ## 本波内的出生组序号，插曲按（波, 组, 条目, 序号）定位。
	var entry_index: int = 0
	var count_in_entry: int = 0
	var timer: float = 0.0
	var spawn_pos: Vector2 = Vector2.ZERO
	var door_positions: Array[Vector2] = [] ## Clustered red doors distribute actual spawns.
	var patrol_names: Array[String] = []
	var patrol_positions: Array[Vector2] = []
	var done: bool = false

var _group_states: Array[GroupState] = []
var _max_living: int = 0 ## 0 保留各出生点并行出怪。
var _group_interval: float = SPAWN_INTERVAL
var _spawn_gap: float = 0.0 ## 同一房内不同出生点之间的最短间隔。
var _spawn_gap_left: float = 0.0
var _wave_spawned: int = 0 ## 本波已实际出生的敌人数；危机减员不省略每波首只。
var _crisis_owed: float = 0.0 ## 危机等级累计应减的普通敌人数，满1省略一个出生槽。


# =============================================================================
# Lifecycle
# =============================================================================

## 在首波启动前按实际地图启用第二层出怪节奏，含无存档直达。
func _ready() -> void:
	var room_path: String = get_parent().scene_file_path
	if room_path.begins_with(RunMode.BATTLE_ROOT + "layer2/"):
		_max_living = LAYER2_MAX_LIVING
		_group_interval = LAYER2_GROUP_INTERVAL
		_spawn_gap = LAYER2_SPAWN_GAP
	if RunMode.content_scene(room_path) == RunMode.LAYER2_BOSS_ROOM and _max_living > 0:
		_max_living -= 1 ## 第一阶段驻场的百夫长独占一个位置。
	if room_path == RunMode.LAYER2_SENTINEL_ROOM:
		_max_living = SENTINEL_MAX_ESCORTS
		_group_interval = SENTINEL_GROUP_INTERVAL
		_spawn_gap = SENTINEL_SPAWN_GAP
	if not enabled:
		return
	if level_config == null or level_config.waves.is_empty():
		push_warning("WaveSpawner: no level_config or waves configured")
		return
	_start_next_wave()


func _process(delta: float) -> void:
	_cleanup_dead_enemies()

	match _state:
		State.DELAYING:
			_delay_timer -= delta
			if _delay_timer <= 0.0:
				_begin_spawning()

		State.SPAWNING:
			_process_spawning(delta)

		State.WAITING_CLEAR:
			if _alive_enemies.is_empty() and _gate_open(_current_wave_index + 1):
				_start_next_wave()


# =============================================================================
# Wave Scheduling
# =============================================================================

func _start_next_wave() -> void:
	_current_wave_index += 1
	if interlude != null and is_instance_valid(interlude):
		interlude.call("on_wave_started", _current_wave_index)
	if _current_wave_index >= level_config.waves.size():
		_state = State.IDLE
		print("WaveSpawner: all waves done")
		scheduled_waves_cleared.emit()
		if not deferred_final_clear:
			all_waves_cleared.emit()
		return

	var wave: WaveConfig = level_config.waves[_current_wave_index]
	if wave == null:
		_start_next_wave()
		return
	print("WaveSpawner: entering ", wave.wave_name)
	wave_started.emit(_current_wave_index)

	# 切换 BGM：Boss 波用 Final Boss 曲，其余用主旋律
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_campaign_bgm"):
		var is_boss_wave: bool = wave.wave_name.to_lower().contains("boss") or wave.wave_name.contains("源石巨兽")
		audio.call("play_campaign_bgm", get_parent(), "boss" if is_boss_wave else combat_music)

	var delay_seconds: float = wave.delay_before_start if _current_wave_index == 0 else INTER_WAVE_SECONDS
	if delay_seconds > 0.0:
		_state = State.DELAYING
		_delay_timer = delay_seconds
	else:
		_begin_spawning()


func _begin_spawning() -> void:
	var wave: WaveConfig = level_config.waves[_current_wave_index]
	_group_states.clear()
	_wave_spawned = 0

	for group_index: int in range(wave.spawn_groups.size()):
		var sg: SpawnGroup = wave.spawn_groups[group_index]
		if sg == null or sg.spawn_entries.is_empty():
			continue

		var gs: GroupState = GroupState.new()
		gs.group = sg
		gs.group_index = group_index
		gs.spawn_pos = _find_marker_position(sg.spawn_point_name)
		gs.door_positions = _resolve_door_positions(sg.spawn_point_name)
		gs.patrol_names = sg.patrol_points.duplicate()
		gs.patrol_positions = _resolve_patrol_positions(gs.patrol_names)
		## 出生点小队的开始等待：0 = 与旧行为一致（同波各队同时开始），>0 用于错开小队出现。
		gs.timer = maxf(sg.start_delay, 0.0)
		_group_states.append(gs)

	if _group_states.is_empty():
		_on_wave_spawning_done()
		return

	_state = State.SPAWNING


## 并行调度保留既有节奏；第二层为所有门共用一个出生间隔。
func _process_spawning(delta: float) -> void:
	if _max_living > 0:
		_process_paced_spawning(delta)
		return
	var all_done: bool = true
	for gs in _group_states:
		if gs.done or gs.group == null:
			continue
		all_done = false
		gs.timer -= delta
		if gs.timer <= 0.0:
			_spawn_one(gs)
			gs.timer += SPAWN_INTERVAL

	if all_done:
		_on_wave_spawning_done()


## 优先发放等待最久的出生组，满员时只等待，腾位后也按间隔逐个出场。
func _process_paced_spawning(delta: float) -> void:
	var next: GroupState = null
	_spawn_gap_left -= delta
	for gs: GroupState in _group_states:
		if gs.done or gs.group == null or gs.entry_index >= gs.group.spawn_entries.size():
			continue
		gs.timer -= delta
		if next == null or gs.timer < next.timer:
			next = gs
	if next == null:
		_on_wave_spawning_done()
		return
	if next.timer > 0.0 or _spawn_gap_left > 0.0:
		return
	var living: int = 0
	for enemy: Enemy in _alive_enemies:
		if not enemy.is_dead and not enemy.is_queued_for_deletion():
			living += 1
	if living >= _max_living:
		return
	_spawn_one(next)
	next.timer = _group_interval
	_spawn_gap_left = _spawn_gap


## 房间根节点 metadata/enemy_substitutions 把某种敌人（场景文件名）换成另一种（EnemyPaths id）；
## 战斗模式副本借此移除个别敌人而不改共享波次资源。
func _substituted(packed: PackedScene) -> PackedScene:
	var room: Node = get_parent()
	if packed == null or room == null or not room.has_meta(&"enemy_substitutions"):
		return packed
	var table: Dictionary = room.get_meta(&"enemy_substitutions") as Dictionary
	var key: String = packed.resource_path.get_file().get_basename()
	if not table.has(key):
		return packed
	var replacement: PackedScene = load(EnemyPaths.scene_path(str(table[key]))) as PackedScene
	return replacement if replacement != null else packed


func _spawn_one(gs: GroupState) -> void:
	if gs.group == null or gs.entry_index >= gs.group.spawn_entries.size():
		gs.done = true
		return

	var entry: SpawnEntry = gs.group.spawn_entries[gs.entry_index]
	if entry == null or entry.enemy_scene == null:
		gs.count_in_entry = 0
		gs.entry_index += 1
		_spawn_one(gs)
		return

	var packed: PackedScene = _substituted(entry.enemy_scene)
	if interlude != null and is_instance_valid(interlude):
		packed = interlude.call("scene_for_spawn", _current_wave_index, gs.group_index, gs.entry_index, gs.count_in_entry, packed) as PackedScene
	var enemy: Enemy = packed.instantiate() as Enemy if packed != null else null
	if enemy == null:
		gs.count_in_entry = 0
		gs.entry_index += 1
		_spawn_one(gs)
		return

	# 场景根可能为空（换图瞬间 / 无 current_scene 的测试环境）：此时若继续就会在
	# register_existing_enemy 之前中断，留下"已出生但未登记"的敌人，清波计数直接失真。
	var scene_root: Node = get_tree().current_scene if get_tree() != null else null
	if scene_root == null:
		push_warning("WaveSpawner: no current_scene, cannot spawn")
		gs.done = true
		enemy.free()
		return
	if _crisis_skips(enemy, gs):
		enemy.free()
		gs.count_in_entry += 1
		if gs.count_in_entry >= entry.count:
			gs.count_in_entry = 0
			gs.entry_index += 1
		return
	scene_root.add_child(enemy)
	_wave_spawned += 1
	enemy.global_position = gs.spawn_pos
	if not gs.door_positions.is_empty():
		enemy.global_position = gs.door_positions[(gs.count_in_entry + gs.entry_index) % gs.door_positions.size()]

	if not gs.patrol_names.is_empty():
		# 大型敌人（SHELLED）跳过窄路检查点（N*）；路线本身由格心网格保证身体通过
		var is_large: bool = enemy.config != null and enemy.config.enemy_type == EnemyConfig.EnemyType.SHELLED
		var pts: Array[Vector2] = []
		for i in gs.patrol_names.size():
			if is_large and gs.patrol_names[i].begins_with("N"):
				continue
			pts.append(gs.patrol_positions[i])
		if not pts.is_empty():
			enemy.set_patrol_points(pts, gs.group.patrol_loops, gs.group.chase_after_patrol)
			# 错峰：同组敌人从不同检查点开始巡逻，避免检查点拥堵
			enemy.set_patrol_phase(gs.count_in_entry + gs.entry_index)

	register_existing_enemy(enemy)
	if interlude != null and is_instance_valid(interlude):
		interlude.call("on_spawned", enemy, _current_wave_index, gs.group_index, gs.entry_index, gs.count_in_entry)

	gs.count_in_entry += 1
	if gs.count_in_entry >= entry.count:
		gs.count_in_entry = 0
		gs.entry_index += 1


## 危机等级减员：按房间累计比例省略普通敌人的出生槽；精英、Boss、插曲指定槽与每波首只照常出生。
func _crisis_skips(enemy: Enemy, gs: GroupState) -> bool:
	var keep: float = CrisisLevel.enemy_count_scale()
	if keep >= 1.0 or _wave_spawned == 0 or enemy.config == null:
		return false
	if enemy.config.is_elite or enemy.config.enemy_type == EnemyConfig.EnemyType.BOSS:
		return false
	if interlude != null and is_instance_valid(interlude) and bool(interlude.call("claims_slot", _current_wave_index, gs.group_index, gs.entry_index, gs.count_in_entry)):
		return false
	_crisis_owed += 1.0 - keep
	if _crisis_owed < 1.0 - 0.0001:
		return false
	_crisis_owed -= 1.0
	return true


func _on_wave_spawning_done() -> void:
	var wave: WaveConfig = level_config.waves[_current_wave_index]
	if (wave.wait_until_cleared and not _alive_enemies.is_empty()) or not _gate_open(_current_wave_index + 1):
		_state = State.WAITING_CLEAR
	else:
		_start_next_wave()


## 房间门槛未放行时停在等待清场，清场后继续轮询；开发跳波不经过门槛。
func _gate_open(wave_index: int) -> bool:
	return not wave_gate.is_valid() or bool(wave_gate.call(wave_index))


# =============================================================================
# Enemy Lifecycle Tracking
# =============================================================================

## Track checkpoint garrisons and wave spawns with the same clear/force-clear lifecycle.
func register_existing_enemy(enemy: Enemy) -> void:
	if not is_instance_valid(enemy) or enemy in _alive_enemies:
		return
	enemy.tree_exited.connect(_on_enemy_removed.bind(enemy))
	_alive_enemies.append(enemy)


func _on_enemy_removed(enemy: Enemy) -> void:
	_alive_enemies.erase(enemy)


func _cleanup_dead_enemies() -> void:
	var i: int = _alive_enemies.size() - 1
	while i >= 0:
		if not is_instance_valid(_alive_enemies[i]):
			_alive_enemies.remove_at(i)
		i -= 1


# =============================================================================
# Helpers: Scene Node Lookup
# =============================================================================

func _find_marker_position(marker_name: String) -> Vector2:
	if marker_name.is_empty():
		return Vector2.ZERO
	var node: Marker2D = get_tree().current_scene.get_node_or_null(marker_name) as Marker2D
	if node == null:
		push_warning("WaveSpawner: spawn point not found: ", marker_name)
		return Vector2.ZERO
	return node.global_position


## Read authored door clusters; first-chapter markers without metadata keep one spawn point.
func _resolve_door_positions(marker_name: String) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var room: Node2D = get_tree().current_scene as Node2D
	if room == null:
		return result
	var marker: Marker2D = room.get_node_or_null(marker_name) as Marker2D
	if marker == null:
		return result
	var positions: Array = marker.get_meta(&"door_positions", []) as Array
	for point: Variant in positions:
		if point is Vector2:
			result.append(room.to_global(point as Vector2))
	return result


func _resolve_patrol_positions(names: Array[String]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var i: int = 0
	while i < names.size():
		var node: Marker2D = get_tree().current_scene.get_node_or_null(names[i]) as Marker2D
		if node != null:
			result.append(node.global_position)
			i = i + 1
		else:
			push_warning("WaveSpawner: checkpoint not found: ", names[i])
			names.remove_at(i)  # 名称与位置同步移除，保证下标一一对应
	return result


## Returns the current wave index (-1 when no wave has started).
func get_current_wave_index() -> int:
	return _current_wave_index


## 开发者辅助：跳过当前波次，直接进入下一波（DevMenu 面板使用）
func force_complete_current_wave() -> void:
	_state = State.IDLE
	for e in _alive_enemies:
		if is_instance_valid(e):
			e.queue_free()
	_alive_enemies.clear()
	_start_next_wave()

## 驻场Boss房间清空Boss、召唤物和全部余波后才调用最终结算。
func complete_deferred_clear() -> void:
	if not deferred_final_clear or _current_wave_index < level_config.waves.size() or not _alive_enemies.is_empty():
		return
	deferred_final_clear = false
	all_waves_cleared.emit()
