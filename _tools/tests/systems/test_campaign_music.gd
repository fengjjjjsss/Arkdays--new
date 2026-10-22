## ===== Campaign music mapping, import and uninterrupted playback regression =====
extends "res://_tools/tests/support/test_harness.gd"


## Defer until autoload players have initialized.
func _initialize() -> void:
	_run.call_deferred()

## Record failures while continuing to collect useful diagnostics.
## Verify all floor mappings, loop metadata and playback while operation windows pause combat.
func _run() -> void:
	var manager: Node = root.get_node("AudioManager")
	for path: String in ["res://scene/mainline_map.tscn", ""]:
		_check(manager.bgm_for_scene(path, "hidden", "main") == manager.BGM_MAIN, "Legacy main: " + path)
		_check(manager.bgm_for_scene(path, "boss", "alt") == manager.BGM_ALT, "Legacy alt: " + path)
		_check(manager.bgm_for_scene(path, "hidden", "boss") == manager.BGM_BOSS, "Legacy boss: " + path)
	var floor_streams: Array[AudioStream] = [manager.BGM_FLOOR1_NORMAL, manager.BGM_FLOOR2_NORMAL, manager.BGM_FLOOR3_NORMAL, manager.BGM_FLOOR4_NORMAL]
	var floor_prefixes: Array[String] = ["floor1/floor1_", "floor2/floor2_", "chapter3/chapter3_", "chapter4/chapter4_"]
	for index: int in range(4):
		var prefix: String = "res://scene/" + floor_prefixes[index]
		for request: String in ["main", "alt", "boss"]:
			for kind: String in ["normal_1", "hard_1", "extreme_1"]:
				_check(manager.bgm_for_scene(prefix + kind + ".tscn", "", request) == floor_streams[index], "Combat retains ambient layer " + prefix + kind + request)
			for kind: String in ["start", "reward1", "reward_2"]:
				_check(manager.bgm_for_scene(prefix + kind + ".tscn", "", request) == manager.BGM_SAFE_RELAXED, "Start and reward are peaceful " + prefix + kind)
			for kind: String in ["workshop", "wish", "exchange", "lottery"]:
				_check(manager.bgm_for_scene(prefix + "event_" + kind + ".tscn", "", request) == manager.BGM_SAFE_RELAXED, "Safe event " + prefix + kind)
			for kind: String in ["infighting", "ambush", "duel", "dispute"]:
				_check(manager.bgm_for_scene(prefix + "event_" + kind + ".tscn", "", request) == floor_streams[index], "Dangerous event retains suspense " + prefix + kind)
		var identity: String = "shop_floor%d" % (index + 1)
		_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_" + identity + ".tscn") == manager.BGM_SHOP_RELAXED, "Shared shop by path " + identity)
		_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_room.tscn", identity) == manager.BGM_SHOP_RELAXED, "Shared shop by explicit identity " + identity)
	_check(manager.bgm_for_scene("res://scene/tutorial.tscn") == manager.BGM_SAFE_RELAXED, "Tutorial is initial safe room")
	_check(manager.BGM_SHOP_RELAXED != manager.BGM_SAFE_RELAXED, "Shop and safe rooms have separate finished compositions")
	_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_hidden.tscn") == manager.BGM_FLOOR4_HIDDEN, "Hidden path fallback")
	_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_boss.tscn") == manager.BGM_FLOOR4_BOSS, "Boss path fallback")
	_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_room.tscn", "hidden") == manager.BGM_FLOOR4_HIDDEN, "Explicit hidden identity")
	_check(manager.bgm_for_scene("res://scene/chapter4/chapter4_room.tscn", "boss") == manager.BGM_FLOOR4_BOSS, "Explicit boss identity")
	_check(manager.BGM_FLOOR4_HIDDEN != manager.BGM_FLOOR4_BOSS, "Hidden and final boss have distinct streams")
	# Instantiate saved initial/shop scenes without entering gameplay. This proves
	# the public room API sees PackedScene identity before current_scene changes.
	for scene_path: String in ["res://scene/tutorial.tscn", "res://scene/floor2/floor2_start.tscn", "res://scene/chapter3/chapter3_reward0.tscn", "res://scene/chapter4/chapter4_start.tscn", "res://scene/chapter4/chapter4_shop_floor2.tscn"]:
		var packed: PackedScene = load(scene_path) as PackedScene
		var saved_room: Node = packed.instantiate()
		manager.play_campaign_bgm(saved_room)
		var expected_room_stream: AudioStream = manager.BGM_SHOP_RELAXED if "_shop_" in scene_path else manager.BGM_SAFE_RELAXED
		_check(manager.get_node("BGM").get("stream") == expected_room_stream, "Saved room identity before tree assignment " + scene_path)
		saved_room.free()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/campaign_music.json"))
	_check(bool(manifest["early_floors_active"]), "Earlier floors use prepared campaign music")
	var processing: Dictionary = manifest["processing"]
	_check(float(processing["target_lufs"]) == -24.0, "Quiet ambient mix target")
	_check(str(processing["percussion_separation"]["method"]) == "stereo-linked median HPSS", "Actual percussion separation is recorded")
	var active: int = 0
	var candidate: int = 0
	for key: String in manifest["tracks"]:
		var track: Dictionary = manifest["tracks"][key]
		_check(track["license"] == "CC0-1.0", "Permissive license " + key)
		_check(FileAccess.file_exists("res://" + str(track["original"])), "Original retained " + key)
		if not bool(track["active"]):
			candidate += 1
			_check(not track.has("runtime"), "Candidates not packaged " + key)
			continue
		active += 1
		var stream: AudioStreamOggVorbis = load(str(track["runtime"])) as AudioStreamOggVorbis
		_check(stream != null, "Imported Vorbis " + key)
		_check(FileAccess.get_sha256(str(track["runtime"])) == str(track["runtime_sha256"]), "Runtime checksum " + key)
		_check(FileAccess.get_sha256("res://" + str(track["original"])) == str(track["source_sha256"]), "Retained original checksum " + key)
		_check(stream.loop, "Loop import flag " + key)
		_check(absf(stream.get_length() - float(track["duration_seconds"])) < 0.06, "Decoded duration " + key)
		if key in ["shop_relaxed", "safe_relaxed"]:
			_check(float(track["semitones"]) == 0.0 and float(track["tempo_ratio"]) == 1.0, "Finished relaxed composition retains tempo/pitch " + key)
		else:
			_check(float(track["tempo_ratio"]) < 0.85 and float(track["percussive_bin_reduction_db"]) < -10.0, "Percussion truly suppressed before gain " + key)
		_check(float(track["peak_linear"]) < 0.98 and float(track["true_peak_dbtp"]) < 0.0, "No decoded clipping " + key)
		_check(float(track["seam_delta"]) < 0.06, "Circular seam " + key)
		_check(float(track["integrated_lufs"]) <= -23.0 and float(track["integrated_lufs"]) >= -26.0, "Encoded mix meets softer loudness range " + key)
	_check(active == 7 and candidate == 1, "Seven prepared tracks remain active; old safe track retained")
	var safe_path: String = ResourceUID.get_id_path(ResourceUID.text_to_id("uid://c8sqxurpo52d5"))
	_check(safe_path == "res://resources/audio/bgm_prairie_king_overworld.mp3","Requested safety UID resolves to existing music")
	_check(manager.BGM_SAFE_RELAXED == load("uid://c8sqxurpo52d5"),"Safety music is exact requested UID")
	_check((manager.BGM_SAFE_RELAXED as AudioStreamMP3).loop,"Requested safe track loops")
	var room: Node = Node.new()
	room.scene_file_path = "res://scene/chapter4/chapter4_hidden.tscn"
	root.add_child(room)
	manager.play_campaign_bgm(room)
	var player: AudioStreamPlayer = manager.get_node("BGM") as AudioStreamPlayer
	_check(player.stream == manager.BGM_FLOOR4_HIDDEN, "Public API works before current_scene assignment")
	await create_timer(0.15).timeout
	var before: float = player.get_playback_position()
	manager.play_campaign_bgm(room, "boss")
	_check(player.get_playback_position() >= before - 0.01, "Same stream is not restarted by wave request")
	paused = true
	_check(player.can_process(), "BGM processes while an operation window pauses combat")
	_check(not manager.get_node("SFX0").can_process(), "Combat sound pool follows scene pause")
	await create_timer(0.15).timeout
	_check(player.playing and not player.stream_paused, "BGM remains audible while paused")
	_check(player.get_playback_position() > before, "Music advances during paused operation window")
	paused = false
	room.scene_file_path = "res://scene/chapter4/chapter4_boss.tscn"
	manager.play_campaign_bgm(room)
	_check(player.stream == manager.BGM_FLOOR4_BOSS, "Boss room switches music")
	room.scene_file_path = "res://scene/chapter4/chapter4_shop_floor2.tscn"
	manager.play_campaign_bgm(room)
	_check(player.stream == manager.BGM_SHOP_RELAXED, "Public API switches to relaxed shop music")
	room.scene_file_path = "res://scene/chapter3/chapter3_reward0.tscn"
	manager.play_campaign_bgm(room)
	_check(player.stream == manager.BGM_SAFE_RELAXED, "Public API switches to relaxed safety music")
	manager.stop_bgm()
	room.free()
	manager.play_bgm("alt")
	_check(player.stream == manager.BGM_ALT, "Legacy request still works without current_scene")
	manager.stop_bgm()
	player.stream = null
	# Allow the audio mixing thread to release stopped playback handles.
	await create_timer(0.2).timeout
	print("campaign_music: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)