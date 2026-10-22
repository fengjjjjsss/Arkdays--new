## ===== Actual Area2D exit callback regression for deferred collision toggles =====
extends SceneTree

class GateWaveSignals:
	extends Node
	signal all_waves_cleared()

var _failures: int = 0 ## Failing assertions cause a nonzero engine exit.
var _entries: int = 0 ## Real physics callbacks, never manually emitted.
var _primary: Area2D = null ## Active gate entered by the test body.
var _secondary: Area2D = null ## Another gate activated from inside the callback.

## Start after project autoload initialization.
func _initialize() -> void:
	_run.call_deferred()

## Check a physics invariant without aborting later independent observations.
func _check(value: bool, label: String) -> void:
	if not value:
		_failures += 1
		push_error("LEVEL_GATE_PHYSICS_FAIL: " + label)

## Toggle both gates while the engine is flushing the body-entered query.
func _on_actual_entry(_body: Node2D) -> void:
	_entries += 1
	_primary.deactivate()
	_secondary.activate()

## A body crosses the active area and changes collision state through its real callback.
func _run() -> void:
	var fixture: Node2D = Node2D.new()
	root.add_child(fixture)
	var wave_signals: Node = GateWaveSignals.new()
	wave_signals.name = "WaveSpawner"
	fixture.add_child(wave_signals)
	var gate_script: Script = load("res://scene/world/level_gate.gd")
	_primary = gate_script.new() as Area2D
	_secondary = gate_script.new() as Area2D
	_secondary.position = Vector2(160,0)
	fixture.add_child(_primary)
	fixture.add_child(_secondary)
	_primary.body_entered.connect(_on_actual_entry)
	var body: CharacterBody2D = CharacterBody2D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.position = Vector2(0,-80)
	var collision: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6
	collision.shape = circle
	body.add_child(collision)
	fixture.add_child(body)
	_primary.activate()
	for index: int in range(4):
		await physics_frame
		await process_frame
	_check(_entries == 0, "outside body never enters the gate")
	_check(not _primary.get("_collision_shape").disabled, "activation enables the area after deferred flush")
	body.position = Vector2.ZERO
	for index: int in range(6):
		await physics_frame
		await process_frame
	_check(_entries == 1, "the engine delivered exactly one real body-entered callback")
	_check(not _primary.get("gate_active") and _primary.get("_collision_shape").disabled, "primary gate logically and physically disabled")
	_check(_secondary.get("gate_active") and not _secondary.get("_collision_shape").disabled, "secondary enabled safely from physics callback")
	fixture.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	print("LEVEL_GATE_PHYSICS_RESULT entries=%d failures=%d" % [_entries,_failures])
	quit(0 if _failures == 0 else 1)
