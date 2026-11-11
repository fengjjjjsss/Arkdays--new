## ===== 战斗模式第四层加量编制：由第4章原编制派生 battle_chapter4_<房间>.tres =====
## 运行：godot --headless --path . --script res://_tools/data/bake_battle_chapter4_encounters.gd
## 原编制的波次、门与槽位一概不动（插曲按原槽替换），只在指定波次末尾追加小队：
## 普通图每波一队，难图前两波各一队；追加到该波人数最少的蓝门，名册按目录与固定种子展开。
## 已存在的输出默认不覆盖；改了原编制或加量表后设环境变量 BATTLE_CH4_FORCE=1 重新派生。
## 运行时由 chapter4_rooms.json 的 battle_encounter_path 指向输出，Chapter4Room 只在战斗模式改读。
extends SceneTree

const CATALOG: String = "res://resources/config/chapter4_unit_catalog.gd" ## 第四层编制目录。
const SOURCE: String = "res://resources/config/chapter4_%s.tres" ## 原编制（剧情模式与战斗模式共用的地图）。
const OUTPUT: String = "res://resources/config/battle_chapter4_%s.tres" ## 战斗模式加量编制。
## 各类型按波次追加的小队；波次超出列表的不追加。
const ADDITIONS: Dictionary = {
	"normal": ["weak_squad_police4", "strong_squad_rhodes5", "strong_squad_police4_yaoguai2", "weak_squad_rhodes3"],
	"hard": ["weak_squad_police4", "strong_squad_rhodes5"],
}
const ROOMS: Dictionary = {"normal": ["normal_1", "normal_2", "normal_3", "normal_4", "normal_5", "normal_6"], "hard": ["hard_1", "hard_2", "hard_3", "hard_4", "hard_5"]} ## 参与加量的房间。
## 计入 ranged_count 的远程与重火力角色，口径同原编制。
const RANGED_ROLES: Array[String] = ["police_ranged", "rhodes_sniper", "rhodes_caster", "armored_car", "helicopter", "weilong", "arts_master"]
const SEED_BASE: int = 900000 ## 追加小队的固定种子起点，避开原编制的种子段。

## 等待 autoload 后执行。
func _initialize() -> void:
	_run.call_deferred()

## 逐房派生；已存在且未要求覆盖的跳过。
func _run() -> void:
	var force: bool = OS.get_environment("BATTLE_CH4_FORCE") == "1"
	var baked: int = 0
	for tier: String in ROOMS:
		for room_id: Variant in ROOMS[tier]:
			var output: String = OUTPUT % str(room_id)
			if FileAccess.file_exists(output) and not force:
				print("BATTLE_CH4_SKIP ", room_id)
				continue
			var source: Chapter4EncounterConfig = load(SOURCE % str(room_id)) as Chapter4EncounterConfig
			var derived: Chapter4EncounterConfig = derive(source, ADDITIONS[tier] as Array)
			var error: Error = ResourceSaver.save(derived, output)
			if error != OK:
				push_error("BATTLE_CH4_FAIL %s (%d)" % [room_id, error])
				quit(1)
				return
			baked += 1
			var counts: Array[int] = []
			for wave: Dictionary in derived.waves:
				counts.append(int(wave["hostile_count"]))
			print("BATTLE_CH4_BAKED %s counts=%s" % [room_id, str(counts)])
	print("BATTLE_CH4_RESULT baked=%d" % baked)
	quit(0)

## 复制原编制，在各波末尾追加对应小队并重算人数、远程数与峰值预算。
func derive(source: Chapter4EncounterConfig, additions: Array) -> Chapter4EncounterConfig:
	var catalog: Script = load(CATALOG) as Script
	var result: Chapter4EncounterConfig = source.duplicate(true) as Chapter4EncounterConfig
	var waves: Array[Dictionary] = []
	var peak: int = 0
	for wave_index: int in range(result.waves.size()):
		var wave: Dictionary = (result.waves[wave_index] as Dictionary).duplicate(true)
		if wave_index < additions.size():
			var template: String = str(additions[wave_index])
			var gate: String = _lightest_gate(wave)
			var seed_value: int = _free_seed(wave, SEED_BASE + wave_index * 10)
			## 名册存为无类型数组，与原编制的写法一致。
			var roster: Array = []
			for role: Variant in catalog.call("roster", template, seed_value) as Array:
				roster.append(str(role))
			((wave["gates"] as Dictionary)[gate] as Array).append(template)
			((wave["rosters"] as Dictionary)[gate] as Array).append(roster)
			((wave["seeds"] as Dictionary)[gate] as Array).append(float(seed_value))
		var total: int = 0
		var ranged: int = 0
		for gate_rosters: Variant in (wave["rosters"] as Dictionary).values():
			for roster: Variant in gate_rosters as Array:
				for role: Variant in roster as Array:
					total += 1
					if str(role) in RANGED_ROLES:
						ranged += 1
		wave["hostile_count"] = float(total)
		wave["ranged_count"] = float(ranged)
		peak = maxi(peak, total)
		waves.append(wave)
	result.waves = waves
	result.peak_budget = peak
	result.theme = source.theme + "（战斗模式加量）"
	return result

## 本波人数最少的蓝门（同数取门名靠前者）。
func _lightest_gate(wave: Dictionary) -> String:
	var gates: Array = (wave["gates"] as Dictionary).keys()
	gates.sort()
	var best: String = str(gates[0])
	var best_count: int = 1 << 30
	for gate: Variant in gates:
		var count: int = 0
		for roster: Variant in ((wave["rosters"] as Dictionary).get(gate, []) as Array):
			count += (roster as Array).size()
		if count < best_count:
			best = str(gate)
			best_count = count
	return best

## 从 start 起找本波未用过的种子，保证同波各门种子唯一。
func _free_seed(wave: Dictionary, start: int) -> int:
	var used: Array[float] = []
	for seeds: Variant in (wave["seeds"] as Dictionary).values():
		for value: Variant in seeds as Array:
			used.append(float(value))
	var candidate: int = start
	while float(candidate) in used:
		candidate += 1
	return candidate
