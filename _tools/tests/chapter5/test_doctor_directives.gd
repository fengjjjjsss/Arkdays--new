## ===== 正式博士场的战斗指令：预留、临时设施、残队、实伤与终局时钟 =====
extends "res://_tools/tests/chapter5/test_chapter5_doctor_battle.gd"

## 等待原关底测试夹具重置本局后选战斗模式，保持独立测试不接触槽位。
func _battle_mode() -> void:
	gs.set("run_mode","battle")

## 真实房间生成控制器，后续只手动推进指令和账本。
func _run() -> void:
	gs = root.get_node("GameState")
	_battle_mode.call_deferred()
	await enter()
	quiet()
	var skill: Variant = doctor.get("directives")
	check(skill != null,"combat boss owns directives")
	if skill == null:
		quit(1)
		return
	ledger().cost = 99
	ledger().time = 45
	var snapshot: Dictionary = doctor.call("_snapshot")
	skill.assess(snapshot)
	check(skill.held > 0 and ledger().reserved_cost > 0 and ledger().reserved_quota > 0,"prepaid ready squad")
	check(ledger().cost == 99,"reserve does not spend")
	ledger().time += 15.1
	skill.advance(0.1)
	check(skill.held == 0 and ledger().reserved_cost == 0 and ledger().reserved_quota == 0,"timeout returns full budget")
	skill._reserve()
	var first: int = skill.held
	skill.gate_lost(skill.held_gate)
	check(skill.held == 0 and ledger().reservations.has(first) and ledger().reservations[first]["state"] == "descending","same reservation enters deployment")
	clear_jobs()
	check(ledger().reserved_quota == 0,"cancelled airlift returns quota")
	var actor: Variant = room.get_node("MainlineSquad").get("members")[0]
	skill.record_hit(24.0,actor,&"explosion",false)
	skill.record_hit(3.0,null,&"direct",true)
	skill._update_weights()
	check(doctor.get("profile").counter_weights.get("P",0.0) > 0.4,"burst raises small formation score")
	ledger().time += 31
	skill._update_weights()
	check(doctor.get("profile").counter_weights.get("P",0.0) == 0.0,"old hit loses influence")
	var support: Variant = battle.call("_spawn_unit","support_placeholder","support",Vector2(312,350),"","",["support_placeholder"],93)
	if is_instance_valid(support) and not support.members.is_empty():
		var member: Variant = support.members[0]
		var base: float = member._get_speed()
		var device: Variant = load("res://scene/chapter5/doctor_jammer.gd").new()
		room.add_child(device)
		device.global_position = member.global_position + Vector2.RIGHT * 30
		device._physics_process(0.1)
		check(device.current_hp == 20 and device.has_meta(&"battle_priority"),"jammer fixed durability and targetable")
		check(is_equal_approx(member._get_speed(),base*0.65) and not actor.has_meta(&"signal_jammed"),"only support affected")
		check(device.is_in_group(&"enemy") and device.touch_damage_area.collision_layer == 8 and device.get_node_or_null("AnimatedSprite2D") != null,"damage volume and sprite ready")
		support.set_meta(&"centurion_ally",true)
		device._physics_process(0.1)
		check(not member.has_meta(&"signal_jammed"),"centurion formation immune")
		support.remove_meta(&"centurion_ally")
		device._physics_process(0.1)
		device._take_damage(25.0,actor,&"direct",true)
		check(device.is_dead and not member.has_meta(&"signal_jammed"),"damage disables jammer immediately")
	else:
		check(false,"jammer fixture spawned")
	Engine.time_scale = 4
	var unit: Variant = await deploy("P")
	if unit != null:
		var survivor: Variant = unit.alive_members()[0]
		survivor.current_hp = 1.5
		var old: Vector2 = survivor.global_position
		var quota: int = ledger().quota_used
		ledger().hp = 70
		skill.gate_lost("mock")
		check(skill.requests == 1,"first alert")
		for gate: Dictionary in snapshot["gates"]:
			skill.focus = gate
			skill._start_move()
			if not skill.relocation.is_empty():
				skill._update_move(2.5)
			if skill.requests == 0:
				break
		check(skill.requests == 0 and survivor.global_position.distance_to(old)>45,"existing group shifted")
		check(survivor.current_hp == 1.5 and quota == ledger().quota_used,"same health and quota")
	var slot: Dictionary = ledger().slot(slot_of("R"))
	slot["state"] = "cooldown"
	slot["cooldown_left"] = 16.0
	ledger().hp = 40
	skill.gate_lost("mock")
	check(slot["cooldown_left"] == 12.0,"single cooldown reduction")
	var end: float = skill.orders_end
	ledger().cost = 0.0
	ledger().advance(2)
	skill.advance(2)
	check(is_equal_approx(ledger().cost,3.0),"temporary income")
	skill._counterattack()
	check(not skill.final_sent and doctor.get("jobs").is_empty(),"no free boss at low funds")
	ledger().cost = 99
	for gate: Dictionary in snapshot["gates"]:
		skill.focus = gate
		skill._counterattack()
		if skill.final_sent:
			break
	var jobs: Array = doctor.get("jobs")
	check(skill.final_sent and jobs.size() == 1 and jobs[0]["boss"] and ledger().reserved_quota == 7 and ledger().reserved_cost == ledger().price_of(jobs[0]["slot_id"]), "counterattack reserves full price for one legal group")
	clear_jobs()
	check(ledger().reserved_quota == 0 and ledger().reserved_cost == 0,"failed final landing refunds normally")
	ledger().hp = 30
	skill.gate_lost("mock2")
	check(end == skill.orders_end,"cannot restart")
	ledger().time = end + 1
	check(skill.advance(0.1),"ten seconds quiet")
	ledger().time = end + 10.1
	check(not skill.advance(0.1),"decision resumes")
	doctor.call("stop","finished")
	check(get_first_node_in_group(&"doctor_damage_watch") == null,"watch removed")
	room.queue_free()
	await process_frame
	await _autonomous()
	await release_test_audio(self)
	print("DIRECTIVES checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)

## 真实调度器走过两个定时节点，核验解除时刻和队员、发射塔的场景归属。
func _autonomous() -> void:
	Engine.time_scale = 1
	_battle_mode.call_deferred()
	await enter()
	quiet()
	await process_frame
	var skill: Variant = doctor.get("directives")
	var point: Vector2 = east_point(1,false,false)
	for candidate: Dictionary in placement().candidates:
		var pos: Vector2 = candidate["point"]
		if pos.distance_to(Vector2(570,378)) < 180 and skill._clear_of_gates(pos) and placement().final_check(pos,1,false,false).is_empty():
			point = pos
			break
	var support: Variant = battle.call("_spawn_unit","support_placeholder","support",point,"","",["support_placeholder"],93)
	support.set_physics_process(false)
	var ally: Variant = support.members[0]
	ally.global_position = point
	ally.set_physics_process(false)
	ledger().time = 44.9
	ledger().cost = 50
	doctor.set("autonomous",true)
	await advance(1.3)
	check(skill.held != 0,"scheduled automatic reserve")
	ledger().time = 54.9
	await advance(1.4)
	check(is_instance_valid(skill.jammer),"scheduled automatic jammer")
	if is_instance_valid(skill.jammer):
		check(ally.has_meta(&"signal_jammed"),"actual relay affects support")
		check(skill._clear_of_gates(skill.jammer.global_position),"device outside capture overlay")
		if not OS.get_environment("ARK_GROUP_REVIEW").is_empty():
			var camera: Camera2D = Camera2D.new()
			room.add_child(camera)
			camera.position = skill.jammer.global_position
			camera.zoom = Vector2(2.4,2.4)
			camera.make_current()
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_environment("ARK_GROUP_REVIEW").path_join("doctor_jammer.png"))
		Engine.time_scale = 4
		await advance(8.6)
		check(not is_instance_valid(skill.jammer) and not ally.has_meta(&"signal_jammed"),"expiry cleans support")
	check(doctor.get("jobs").size() <= 2 and ledger().available_cost() >= 0,"scheduler stays within budget")
	doctor.call("stop","finished")
	room.queue_free()
	await process_frame
	Engine.time_scale = 1
