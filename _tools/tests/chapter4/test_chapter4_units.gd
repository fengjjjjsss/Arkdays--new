## ===== Chapter-four catalog, faction combat and platform regression =====
extends SceneTree

var _failures: int = 0 ## Accumulated assertions.
var _defeats: int = 0 ## Lifecycle event counter.
var _lifetime_checks_executed: bool = false ## Detect aborted regression coroutines.

## Start after root initialization so autoload damage services are available.
func _initialize() -> void:
	_run.call_deferred()

## Report failures with precise test context.
func _expect(condition: bool, label: String) -> void:
	if not condition:
		push_error("[chapter4_units] " + label)
		_failures += 1

## Validate composition, actual Enemy damage, support factions and mount compatibility.
func _run() -> void:
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var unit_script: Script = load("res://scene/chapter4/chapter4_unit.gd") as Script
	var actor_script: Script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	_test_hair_choices(catalog, unit_script)
	var expected: Array[int] = [3,4,5,5,6,7,2,6,6,9,9,8,16,7,11,2,5,11,5,12,10,5,10,12,12,11]
	var ids: Array[String] = catalog.template_ids()
	_expect(ids.size() == 26, "explicit catalog has twenty-six formations (four P4 interlude overrides)")
	for index: int in range(ids.size()):
		var roster: Array[String] = catalog.roster(ids[index], 73)
		_expect(roster.size() == expected[index], ids[index] + " count")
		_expect(roster == catalog.roster(ids[index],73), "seed reproducibility")
		var unit: Variant = unit_script.new()
		unit.setup(ids[index], "enemy", 73)
		var slots: Array[Vector2] = unit.formation_offsets()
		_expect(slots.size() == roster.size(), "one stable slot per member")
		for slot: Vector2 in slots:
			_expect(slot.is_finite(), "finite slot")
		unit.free()
	var fixed_cases: Dictionary = {
		"strong_squad_arts_master1_yaoguai4": {"arts_master": 1, "yaoguai": 4},
		"strong_phalanx_arts_master4_yaoguai8": {"arts_master": 4, "yaoguai": 8},
		"strong_phalanx_arts_master2_yaoguai8": {"arts_master": 2, "yaoguai": 8},
		"strong_group_heli1_weilong2_arts_master2": {"helicopter": 1, "weilong": 2, "arts_master": 2},
		"strong_group_heli1_yaoguai10": {"helicopter": 1, "yaoguai": 10}
	}
	for formation_id: String in fixed_cases:
		var actual: Dictionary = {}
		for actor_id: String in catalog.roster(formation_id, 73):
			actual[actor_id] = int(actual.get(actor_id, 0)) + 1
		_expect(actual == fixed_cases[formation_id], formation_id + " exact authored composition")
	_expect(catalog.actor_config("arts_master").resource_path == EnemyPaths.config_path("enemy_drone_arts_master"), "A2 resolves through the shared drone config registry")
	for seed_value: int in range(128):
		var roster: Array[String] = catalog.roster("strong_squad_rhodes5",seed_value)
		_expect(roster.has("rhodes_sniper") or roster.has("rhodes_caster"), "strong Rhodes guarantees ranged")
	for id: String in ids:
		if not catalog.template(id).has("mix"):
			continue
		for seed_value: int in range(128):
			var mixed: Array[String] = catalog.roster(id,seed_value)
			var unique: Dictionary = {}
			for actor_id: String in mixed:
				if actor_id.begins_with("police_") or actor_id.begins_with("rhodes_"):
					unique[actor_id] = true
			_expect(unique.size() >= 2, "mixed roster has distinct roles for every seed")
	var ring: Variant = unit_script.new()
	ring.setup("strong_phalanx_drone16","enemy",4)
	var ring_slots: Array[Vector2] = ring.formation_offsets()
	for index: int in range(4):
		_expect(ring_slots[index].length() < 20.0, "four Weilong center")
	for index: int in range(4,16):
		_expect(ring_slots[index].length() > 45.0, "twelve Yaoguai surround center")
	ring.free()
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var support: Variant = unit_script.new()
	support.position = Vector2(80,80)
	support.setup("support_placeholder","support",5)
	support.goal_position = Vector2(160,80)
	support.unit_defeated.connect(_on_defeat)
	room.add_child(support)
	var friendly: Variant = support.members[0]
	friendly.set_physics_process(false)
	_expect(not friendly.is_in_group(&"enemy") and not friendly.is_in_group(&"player"), "support isolated from party/enemy groups")
	_expect(friendly.is_in_group(&"chapter4_support"), "support is separately targetable")
	var hostile: Variant = actor_script.new()
	hostile.configure(catalog.actor_config("rhodes_melee"),"enemy",null,Vector2.ZERO)
	hostile.position = friendly.position + support.position + Vector2(-18,0)
	room.add_child(hostile)
	hostile.set_physics_process(false)
	await physics_frame
	await physics_frame
	_expect(hostile.choose_target() == friendly, "hostile targets nearby support")
	var hp: float = friendly.current_hp
	hostile.perform_attack(friendly)
	_expect(friendly.current_hp == hp, "hostile windup does not damage support immediately")
	await _wait_weapon(hostile)
	_expect(friendly.current_hp < hp, "hostile actual combat damages support after windup")
	hp = hostile.current_hp
	friendly.perform_attack(hostile)
	_expect(hostile.current_hp == hp, "support windup does not damage hostile immediately")
	await _wait_weapon(friendly)
	_expect(hostile.current_hp < hp, "support actual combat damages hostile after windup")
	hp = friendly.current_hp
	friendly.take_unit_damage(3.0,&"direct","support")
	_expect(friendly.current_hp == hp, "same-team attacks rejected")
	hp = hostile.current_hp
	hostile._take_damage(1.0)
	_expect(hostile.current_hp < hp, "existing Enemy damage interface remains valid")
	var source: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	hp = friendly.current_hp
	friendly._take_damage(3.0, source)
	_expect(friendly.current_hp == hp, "support rejects party-origin damage")
	source.free()
	var bullet: Variant = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	room.add_child(bullet)
	bullet.set_physics_process(false)
	hp = hostile.current_hp
	bullet.hit_enemy(hostile)
	_expect(hostile.current_hp < hp, "actual W bullet hits new Enemy-compatible actor")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = (friendly.global_position + hostile.global_position) * 0.5
	var wall_shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4,24)
	wall_shape.shape = rectangle
	wall.add_child(wall_shape)
	room.add_child(wall)
	await physics_frame
	await physics_frame
	hp = hostile.current_hp
	friendly.perform_attack(hostile)
	_expect(hostile.current_hp == hp, "walls block prototype weapon damage")
	wall.queue_free()
	var yaoguai: Variant = actor_script.new()
	yaoguai.configure(catalog.actor_config("yaoguai"),"enemy",null,Vector2.ZERO)
	yaoguai.position = friendly.global_position
	room.add_child(yaoguai)
	yaoguai.set_physics_process(false)
	hp = friendly.current_hp
	yaoguai.perform_attack(friendly)
	_expect(friendly.current_hp == hp and yaoguai.is_air, "Yaoguai flies without attacks")
	var platform: Variant = load("res://scene/world/tactical_platform.gd").new()
	platform.position = Vector2(300,100)
	room.add_child(platform)
	var sniper: Variant = actor_script.new()
	sniper.configure(catalog.actor_config("rhodes_sniper"),"enemy",null,Vector2.ZERO)
	sniper.position = Vector2(270,100)
	room.add_child(sniper)
	sniper.set_physics_process(false)
	_expect(platform.try_mount_enemy(sniper), "reserve sniper dynamically occupies existing platform")
	_expect(sniper.on_platform and platform.occupant.get_ref() == sniper, "mounted sniper state")
	var other_platform: Variant = load("res://scene/world/tactical_platform.gd").new()
	other_platform.position = Vector2(380,100)
	room.add_child(other_platform)
	for cycle: int in range(20):
		var exit_callback: Callable = platform.release_enemy.bind(sniper)
		_expect(sniper.tree_exiting.is_connected(exit_callback), "mounted enemy has one exit callback")
		_expect(platform.force_dismount(sniper), "repeated real dismount succeeds")
		_expect(not sniper.tree_exiting.is_connected(exit_callback), "dismount disconnects old platform exit callback")
		_expect(not sniper.on_platform and sniper.collision_mask == (1 | 16 | 128), "dismount restores collision and elevation")
		sniper.global_position = other_platform.global_position + Vector2(-30,0)
		_expect(other_platform.try_mount_enemy(sniper), "enemy may mount another platform")
		platform.release_enemy(sniper)
		_expect(sniper.on_platform and other_platform.occupant.get_ref() == sniper and sniper.collision_mask == 0, "old platform release cannot clear current platform state")
		_expect(other_platform.force_dismount(sniper), "second platform dismount succeeds")
		sniper.global_position = platform.global_position + Vector2(-30,0)
		_expect(platform.try_mount_enemy(sniper), "same enemy remounts original platform without duplicate signal")
	var departing: Variant = actor_script.new()
	departing.configure(catalog.actor_config("rhodes_caster"),"enemy",null,Vector2.ZERO)
	departing.position = other_platform.global_position + Vector2(-30,0)
	room.add_child(departing)
	departing.set_physics_process(false)
	_expect(other_platform.try_mount_enemy(departing), "exit fixture mounts")
	departing.queue_free()
	await process_frame
	await process_frame
	_expect(other_platform.occupant == null, "actual tree exit releases occupied platform")
	sniper._take_damage(999.0)
	_expect(platform.occupant == null, "death releases platform")
	_expect(catalog.roster("weak_group_rhodes11",2).count("rhodes_elite") == 1, "one enhanced Rhodes soldier")
	_expect(catalog.actor_config("rhodes_elite_placeholder").enemy_frames.resource_path.contains("rhodes_reserve_melee"), "elite uses Rhodes melee reference")
	for member: Node2D in support.alive_members():
		support.consume_member(member)
	_expect(support.alive_members().is_empty(), "gate consumption empties support")
	_expect(_defeats == 1, "one unit completion event")
	_expect(get_nodes_in_group(&"pickup").is_empty(), "support consumption creates no pickups")
	await _test_target_lifetime(catalog, unit_script, actor_script)
	_expect(_lifetime_checks_executed, "all freed-target regression scenarios completed")
	await _test_live_formations(room, catalog, unit_script, actor_script)
	await _test_drops(catalog, actor_script)
	await _test_actor_churn(catalog, actor_script)
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	OS.delay_msec(200) ## Fixed-fps game time runs faster than the audio mixer thread.
	await create_timer(0.1).timeout
	print("[chapter4_units] failures=%d" % _failures)
	quit(0 if _failures == 0 else 1)

## Exercise cached targets removed between scans by death, gate entry and platform combat.
func _test_target_lifetime(catalog: Script, unit_script: Script, actor_script: Script) -> void:
	var fixture: Node2D = Node2D.new()
	fixture.position = Vector2(5000,5000)
	root.add_child(fixture)
	var support: Variant = actor_script.new()
	support.configure(catalog.actor_config("support_placeholder"), "support", null, Vector2.ZERO)
	fixture.add_child(support)
	support.set_physics_process(false)
	var victim: Variant = actor_script.new()
	victim.configure(catalog.actor_config("rhodes_melee"), "enemy", null, Vector2.ZERO)
	fixture.add_child(victim)
	victim.set_physics_process(false)
	support.combat_target = victim
	support._scan_left = 0.19
	victim._take_damage(999.0)
	victim.queue_free()
	await process_frame
	await process_frame
	support._physics_process(0.016)
	_expect(typeof(support.combat_target) == TYPE_NIL, "freed hostile target cleared before next scheduled scan")
	support._scan_left = 0.19
	support._physics_process(0.016)
	_expect(support._scan_left > 0.17 and support._scan_left < 0.19, "empty targets preserve bounded scan interval")
	var hostile: Variant = actor_script.new()
	hostile.configure(catalog.actor_config("rhodes_melee"), "enemy", null, Vector2.ZERO)
	fixture.add_child(hostile)
	hostile.set_physics_process(false)
	var entrants: Variant = unit_script.new()
	entrants.setup("support_placeholder", "support", 81)
	fixture.add_child(entrants)
	entrants.set_physics_process(false)
	for member: Node2D in entrants.alive_members():
		member.set_physics_process(false)
	hostile.combat_target = entrants.members[0]
	hostile._scan_left = 0.19
	for member: Node2D in entrants.alive_members():
		entrants.consume_member(member)
	support.remove_from_group(&"chapter4_support")
	await process_frame
	await process_frame
	hostile._physics_process(0.016)
	_expect(typeof(hostile.combat_target) == TYPE_NIL, "consumed support target cleared between scans")
	var sniper: Variant = actor_script.new()
	sniper.configure(catalog.actor_config("rhodes_sniper"), "enemy", null, Vector2.ZERO)
	sniper.position = Vector2(300,100)
	fixture.add_child(sniper)
	sniper.set_physics_process(false)
	var platform: Variant = load("res://scene/world/tactical_platform.gd").new()
	platform.position = Vector2(300,100)
	fixture.add_child(platform)
	_expect(platform.try_mount_enemy(sniper), "lifetime fixture mounted")
	var target: Variant = actor_script.new()
	target.configure(catalog.actor_config("support_placeholder"), "support", null, Vector2.ZERO)
	target.position = Vector2(340,100)
	fixture.add_child(target)
	target.set_physics_process(false)
	sniper.combat_target = target
	sniper._scan_left = 0.19
	target.queue_free()
	await process_frame
	await process_frame
	sniper._physics_process(0.016)
	_expect(typeof(sniper.combat_target) == TYPE_NIL and not sniper.on_platform, "mounted sniper safely dismounts after target freed")
	_expect(platform.occupant == null, "lost target releases platform occupancy")
	_expect(not sniper.target_is_alive(target), "lifetime predicate accepts previously freed object")
	fixture.queue_free()
	await process_frame
	_lifetime_checks_executed = true
	print("[chapter4_target_lifetime] death, consumption and mounted target checks executed")

## Count completed unit batches.
func _on_defeat(_unit: Node2D) -> void:
	_defeats += 1

## Exercise every template with real physics for two seconds, plus platform cover cohesion.
func _test_live_formations(room: Node2D, catalog: Script, unit_script: Script, actor_script: Script) -> void:
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = load("res://resources/floor4_tileset.tres") as TileSet
	for x: int in range(80):
		for y: int in range(50):
			ground.set_cell(Vector2i(x,y),0,Vector2i(0,0))
	room.add_child(ground)
	var live_units: Array[Node2D] = []
	for index: int in range(catalog.template_ids().size()):
		var unit: Variant = unit_script.new()
		unit.position = Vector2(120 + (index % 7) * 160,200 + floorf(float(index)/7.0) * 170)
		unit.setup(catalog.template_ids()[index],"enemy",73)
		unit.goal_position = unit.position + Vector2(64,0)
		room.add_child(unit)
		live_units.append(unit)
	var initial: Array[Vector2] = []
	for unit: Node2D in live_units:
		initial.append(unit.call("center"))
	for frame: int in range(150):
		await physics_frame
	for index: int in range(live_units.size()):
		var unit: Variant = live_units[index]
		_expect(unit.alive_members().size() > 0, "live formation retains bodies")
		_expect(unit.center().x > initial[index].x + 8.0, "all formation types actually march: " + str(catalog.template_ids()[index]))
		for member: Node2D in unit.alive_members():
			_expect(member.global_position.distance_to(unit.center()) < 115.0, "live marching cohesion")
	var cover: Variant = unit_script.new()
	cover.position = Vector2(220,100)
	cover.setup("strong_squad_rhodes5","enemy",73)
	cover.goal_position = Vector2(450,100)
	room.add_child(cover)
	var platform: Variant = load("res://scene/world/tactical_platform.gd").new()
	platform.position = Vector2(250,100)
	room.add_child(platform)
	var sniper: Variant = null
	for member: Node2D in cover.members:
		if member.get("actor_data").can_mount:
			sniper = member
			break
	_expect(sniper != null and platform.try_mount_enemy(sniper), "live formation mounts ranged member")
	var target: Variant = actor_script.new()
	target.configure(catalog.actor_config("support_placeholder"),"support",null,Vector2.ZERO)
	target.position = Vector2(335,100)
	room.add_child(target)
	target.set_physics_process(false)
	target.current_hp = 999.0
	for frame: int in range(150):
		await physics_frame
	_expect(sniper.on_platform, "ranged holds occupied high ground in combat")
	for member: Node2D in cover.alive_members():
		if member != sniper:
			_expect(not member.get("on_platform") and member.global_position.distance_to(platform.global_position) < 95.0, "teammates cover ground below")
	for unit: Node2D in live_units:
		unit.queue_free()
	cover.queue_free()
	target.queue_free()
	platform.queue_free()
	await process_frame
## Exercise the real shared Buff pool at authored probability, then actual friendly death.
func _test_drops(catalog: Script, actor_script: Script) -> void:
	var fixture: Node2D = Node2D.new()
	root.add_child(fixture)
	var previous: Node = current_scene
	current_scene = fixture
	var actor: Variant = actor_script.new()
	actor.configure(catalog.actor_config("rhodes_melee"),"enemy",null,Vector2.ZERO)
	fixture.add_child(actor)
	actor.set_physics_process(false)
	_expect(is_equal_approx(actor.config.pickup_drop_chance,0.10), "authored Rhodes melee chance is ten percent")
	seed(734281)
	for roll: int in range(400):
		actor._try_drop_pickup()
	var pickups: Array[Node] = get_nodes_in_group(&"pickup")
	_expect(pickups.size() > 15 and pickups.size() < 75, "random drops occur without guaranteed drops")
	var kinds: Dictionary = {}
	for pickup: Node in pickups:
		kinds[pickup.get("config").resource_path] = true
	_expect(kinds.size() == actor.config.pickup_drop_configs.size(), "authored per-role Buff pool remains random")
	var friendly: Variant = actor_script.new()
	var data: Chapter4ActorConfig = catalog.actor_config("support_placeholder").duplicate() as Chapter4ActorConfig
	data.pickup_drop_chance = 1.0
	friendly.configure(data,"support",null,Vector2.ZERO)
	fixture.add_child(friendly)
	friendly.set_physics_process(false)
	friendly._take_damage(999.0)
	await create_timer(0.8).timeout
	_expect(get_nodes_in_group(&"pickup").size() == pickups.size(), "support death bypasses guaranteed drop config")
	print("[chapter4_drops] rolls=400 drops=",pickups.size()," kinds=",kinds.size()," support_death_no_drop=true")
	current_scene = previous
	fixture.queue_free()
	await process_frame

## Run 240 seconds of natural faction combat with repeated release and target reacquisition.
func _test_actor_churn(catalog: Script, actor_script: Script) -> void:
	var fixture: Node2D = Node2D.new()
	fixture.position = Vector2(10000,10000)
	root.add_child(fixture)
	var defeated: int = 0
	for tick: int in range(14400):
		if tick % 240 == 0:
			for member: Node in fixture.get_children():
				if member.get("team") == "support" and tick % 720 == 0:
					member.queue_free()
			for index: int in range(4):
				var enemy: Variant = actor_script.new()
				enemy.configure(catalog.actor_config("rhodes_sniper" if index % 2 == 0 else "rhodes_melee"),"enemy",null,Vector2.ZERO)
				enemy.position = Vector2(index*32,0)
				fixture.add_child(enemy)
				var friendly: Variant = actor_script.new()
				friendly.configure(catalog.actor_config("support_placeholder"),"support",null,Vector2.ZERO)
				friendly.position = Vector2(index*32,20)
				fixture.add_child(friendly)
		await physics_frame
		for member: Node in fixture.get_children():
			if member.get("is_dead") == true and not member.has_meta(&"counted"):
				member.set_meta(&"counted",true)
				defeated += 1
	_expect(defeated > 40, "natural combat causes many target deaths")
	print("[chapter4_actor_churn] game_seconds=240 spawned=480 natural_deaths=",defeated)
	fixture.queue_free()
	await process_frame

## Hair is seeded once per actor, covers five choices and never mutates the shared config.
func _test_hair_choices(catalog: Script, unit_script: Script) -> void:
	var room: Node2D = Node2D.new()
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	var seen: Dictionary = {}
	for seed_value: int in range(32):
		var previous: Array[int] = []
		for repetition: int in range(2):
			var unit: Variant = unit_script.new()
			unit.setup("weak_squad_rhodes3", "enemy", seed_value)
			var roster: Array[String] = ["rhodes_sniper", "rhodes_caster"]
			unit._roster = roster
			room.add_child(unit)
			var choices: Array[int] = []
			for index: int in range(2):
				var actor: Variant = unit.members[index]
				var data: Variant = catalog.actor_config(roster[index])
				var choice: int = int(actor.get_meta(&"hair_variant_index"))
				choices.append(choice)
				_expect(data.hair_variants.size() == 5 and choice >= 0 and choice < 5, "five hair-only variants available")
				var expected_frames: SpriteFrames = data.hair_variants[choice]
				for animation: StringName in expected_frames.get_animation_names():
					for frame: int in range(expected_frames.get_frame_count(animation)):
						_expect(actor.animated_sprite.sprite_frames.get_frame_texture(animation, frame) == expected_frames.get_frame_texture(animation, frame), "actual actor uses chosen hair in every animation")
				_expect(data.enemy_frames != actor.animated_sprite.sprite_frames, "shared default frames remain unmodified")
				seen[choice] = true
			if repetition == 0:
				previous = choices
			else:
				_expect(choices == previous, "retry reproduces per-member hair colors")
			unit.free()
	_expect(seen.size() == 5, "spawn seeds produce all requested hair colors")
	room.free()

## Observe actual animation-gated completion with a bounded physics-frame wait.
func _wait_weapon(actor: Node) -> void:
	var weapon: Node = actor.get("weapon") as Node
	var completed: Array[bool] = [false]
	var observer: Callable = func() -> void: completed[0] = true
	weapon.connect("cycle_finished",observer,CONNECT_ONE_SHOT)
	for frame: int in range(120):
		if completed[0]:
			break
		await physics_frame
	_expect(completed[0], "weapon completes within120 physics frames")
	if is_instance_valid(weapon) and weapon.is_connected("cycle_finished",observer):
		weapon.disconnect("cycle_finished",observer)
