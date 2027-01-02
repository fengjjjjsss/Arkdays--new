## ===== 战斗模式集团技能：全套生产编制、弹道与指令释放 =====
extends "res://_tools/tests/chapter5/test_chapter5_boss_groups.gd"

## 队员保留真实受击和阵营，禁用玩家输入。
func _player() -> Node2D:
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate()
	player.set_script(load("res://scene/actors/squad_actor.gd"))
	player.position = Vector2(570,300)
	player.set("role_id","w")
	room.add_child(player)
	player.set_physics_process(false)
	player.set("dev_invincible",true)
	return player

## 开启图形后端时可选择导出预警帧。
func _capture(id: String) -> void:
	if OS.get_environment("ARK_GROUP_REVIEW").is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("ARK_GROUP_REVIEW").path_join("group_"+id+".png"))

## 单独推进每一支编队，验证其使用固定护卫而不增加人口。
func _case(id: String) -> void:
	await _new_room()
	var camera: Camera2D = Camera2D.new()
	room.add_child(camera)
	camera.position = Vector2(500,298)
	camera.zoom = Vector2(3,3)
	camera.make_current()
	var player: Node2D = _player()
	var unit: Variant = _spawn("c5_boss_"+id+"_group")
	var skill: Variant = unit.command
	skill.set_physics_process(false)
	if unit.boss.has_method("finish_arrival"):
		unit.boss.finish_arrival()
	unit.boss.set_physics_process(true)
	skill.ready_in = 0
	skill._physics_process(0.02)
	_check(skill.action == id, id + " can start automatically")
	if skill.action != id:
		return
	_check(unit.boss.get_meta(&"battle_formation",false),id+" reserves caster")
	unit.boss.set_physics_process(false)
	var count: int = unit.members.size()
	var paths: int = 0
	var fired: int = 0
	for index: int in range(68):
		skill._physics_process(0.1)
		paths = maxi(paths,skill.paths.size())
		fired = maxi(fired,skill.phase)
		if index == (23 if id in ["angelina","eyjafjalla"] else 6):
			_check(skill.get_meta(&"battle_mark_id",0) == player.get_instance_id(),id+" warning follows actor")
			if id != "hoshiguma":
				await _capture(id)
	_check(unit.members.size() == count,id+" no spawned troops")
	_check(skill.action == "" and not room.has_meta(&"group_cast"),id+" finite command")
	_check(not unit.boss.has_meta(&"battle_formation"),id+" returns boss")
	for actor: Node in unit.members:
		_check(not actor.has_meta(&"group_wall") and not actor.has_meta(&"group_slot") and not actor.has_meta(&"group_cease"),id+" returns guard")
	if id != "hoshiguma":
		_check(paths >= 2 and fired > 0,id+" telegraph then release")
	if id == "exusiai":
		_check(paths == 8 and fired == 3,"four sniper tracks, three releases")
		skill._begin(id,player)
		for actor: Variant in unit.members:
			if actor != unit.boss and "sniper" in actor.actor_data.actor_id:
				actor.is_dead = true
				break
		skill._step(0.1)
		_check(skill.paths.size() == 6,"one sniper down removes one track")
		skill._finish()
	if id == "texas":
		for actor: Variant in unit.members:
			if actor != unit.boss and "hound" in actor.actor_data.actor_id:
				actor.is_dead = true
		_check(not skill._has_team(),"no dogs means no pounce")
	if id == "eyjafjalla":
		skill._begin(id,player)
		skill._step(0.2)
		_check(skill.paths.size() == 16,"eight casters connect")
		var last: Vector2 = skill.paths[-1]
		unit.members[1].is_dead = true
		skill._step(0.1)
		_check(skill.paths.size() == 14 and skill.paths[-1] == last,"caster loss leaves a fixed gap")
		unit.boss.is_dead = true
		skill._physics_process(0.1)
		_check(not room.has_meta(&"group_cast"),"dead caster releases formation")

## 开放场实走两秒，确认盾面与阵位同步，死亡后两侧保留缺口。
func _moving_wall() -> void:
	await _new_room()
	var camera: Camera2D = Camera2D.new()
	room.add_child(camera)
	camera.position = Vector2(522,300)
	camera.zoom = Vector2(2.1,2.1)
	camera.make_current()
	var player: Node2D = _player()
	var unit: Variant = _spawn("c5_boss_hoshiguma_group")
	unit.boss.finish_arrival()
	var skill: Variant = unit.command
	var before: Vector2 = unit.boss.global_position
	skill._begin("hoshiguma", player)
	for member: Variant in unit.members:
		member.set_physics_process(true)
	for i: int in 125:
		await physics_frame
	_check(skill.action == "hoshiguma" and unit.boss.global_position.x > before.x+30,"wall actually advances")
	await _capture("hoshiguma")
	var guard: Variant = unit.members[3]
	var other: Variant = unit.members[4]
	var offset: Vector2 = other.get_meta(&"group_slot") - unit.boss.global_position
	guard.is_dead = true
	await physics_frame
	_check(skill._guards().size() == 5 and offset.distance_to(other.get_meta(&"group_slot") - unit.boss.global_position) < 2,"shield wall gap persists")
	var front: float = other.resolve_received_damage(10.0,&"direct",false,1.0,player)
	player.global_position = other.global_position - Vector2(90,0)
	_check(other.resolve_received_damage(10.0,&"direct",false,1.0,player) > front,"wall can be flanked")
	skill._finish()

## 配对限于固定空降，博士部署不联动。
func _partner_case(id: String, mate: String, kind: String) -> void:
	await _new_room()
	var player: Node2D = _player()
	var a: Variant = _spawn("c5_boss_"+id+"_group")
	var b: Variant = _spawn("c5_boss_"+mate+"_group")
	if id == "chen":
		a.boss.finish_arrival()
		b.boss.finish_arrival()
	a.boss.set_physics_process(true)
	b.boss.set_physics_process(true)
	b.boss.position += Vector2(0,54)
	var skill: Variant = a.command
	skill._physics_process(0.1)
	_check(skill.action.is_empty(),"non-airdrop has no duo")
	a.set_meta(&"chapter5_boss_drop",1)
	b.set_meta(&"chapter5_boss_drop",0)
	if kind == "orbit":
		b.boss.tactics.rings.append(player.global_position + Vector2(0,70))
		b.boss.tactics._spawn_vents()
	skill._physics_process(0.3)
	_check(skill.action == kind and room.has_meta(&"battle_pair_used"),kind+" fixed pair links")
	if kind != "pair" and skill.action == kind:
		for i: int in 65:
			skill._step(0.1)
			if skill.action.is_empty():
				break
		_check(not room.has_meta(&"group_cast") and not b.boss.has_meta(&"battle_formation"),kind+" pair released")

## 分别检查剧情隔离、战斗轮转与三组联合发动。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	UNIT = load("res://scene/chapter5/chapter5_boss_unit.gd") as Script
	CATALOG = load("res://resources/config/chapter5_boss_catalog.gd") as Script
	await _new_room()
	_check(_spawn("c5_boss_texas_group").command == null,"story mode unchanged")
	state.set("run_mode","battle")
	for id: String in TOTALS:
		await _case(id)
	await _moving_wall()
	await _partner_case("texas","exusiai","delivery")
	await _partner_case("angelina","eyjafjalla","orbit")
	await _partner_case("chen","hoshiguma","pair")
	room.queue_free()
	await process_frame
	await release_test_audio(self)
	print("GROUP_COMMANDS checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)
