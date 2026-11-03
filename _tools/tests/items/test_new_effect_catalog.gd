## ===== 新增角色效果的数据、盒子前置与R键互斥回归 =====
extends "res://_tools/tests/support/test_harness.gd"

## 首帧后运行，确保自动加载完成。
func _initialize() -> void:
	_run.call_deferred()

## 指定持有表的后期合法候选。
func _ids(owned: Dictionary, lv4: bool = false) -> Array[String]:
	var request: Dictionary = {"stage":"final", "chapter":4, "size":3, "unlocked":{"w":true,"kingslayer":true,"skull":true}, "role_effects":owned, "lv4_enabled":lv4}
	var result: Array[String] = []
	for row: Dictionary in EffectPoolEngine.candidate_weights(request):
		result.append(str(row["effect_id"]))
	return result

## 覆盖稳定ID、等级参数、资格与玩家文案边界。
func _run() -> void:
	await process_frame
	_check(EffectCatalog.ensure_loaded(), "效果注册表载入")
	for series_id: String in ["w_sprint", "ks_sprint", "sk_sprint"]:
		_check(EffectCatalog.levels_of(series_id) == [1,2,3], series_id + "完整三级")
		for level: int in [1,2,3]:
			var expected: float = [0.05,0.1,0.2][level-1]
			_check(is_equal_approx(EffectCatalog.stat(series_id,level,"move_speed_bonus"),expected), series_id + "覆盖式移速")
	_check(is_equal_approx(EffectCatalog.stat("w_substitute",1,"substitute_chance"),0.25), "替身I分担概率")
	_check(is_equal_approx(EffectCatalog.stat("w_substitute",1,"substitute_share"),0.5), "替身I分担比例")
	_check(is_equal_approx(EffectCatalog.stat("w_substitute",2,"substitute_chance"),0.25) and EffectCatalog.stat("w_substitute",2,"substitute_lethal") == 1.0, "替身II保留概率并新增致命转移")
	_check(EffectCatalog.stat("w_shapeshift",1,"swap_cooldown") == 5.0, "换形冷却5秒")
	_check(EffectCatalog.stat("w_shrapnel",1,"shrapnel_count") == 8.0 and EffectCatalog.stat("w_shrapnel",2,"shrapnel_count") == 16.0, "破片两级环射数量")
	_check(EffectCatalog.stat("w_shelter",1,"support_allies") == 1.0, "荫蔽共享支援")
	_check(EffectCatalog.stat("w_wacky_gun",1,"random_projectiles") == 1.0 and EffectCatalog.stat("w_wacky_gun",1,"box_limit") == 1.0, "妙妙枪随机弹与盒上限")
	_check(EffectCatalog.stat("ks_thorns",1,"thorns_damage") == 0.5 and EffectCatalog.stat("ks_thorns",1,"thorns_spell") == 0.0, "荆棘I物理与半点反伤")
	_check(EffectCatalog.stat("ks_thorns",2,"thorns_damage") == 1.0 and EffectCatalog.stat("ks_thorns",2,"thorns_spell") == 1.0, "荆棘II法伤与1点反伤")
	var empty: Array[String] = _ids({})
	var with_box: Array[String] = _ids({"w":{"w_surprise":1}})
	for id: String in ["w_substitute_1","w_shapeshift_1","w_shrapnel_1","w_shelter_1"]:
		_check(not empty.has(id) and with_box.has(id), id + "必须有盒子才候选")
	## 妙妙枪为稀有度4；第四层起所有候选都开放稀有度4。
	_check(empty.has("w_wacky_gun_1") and _ids({}, true).has("w_wacky_gun_1"), "妙妙枪无盒子仍可在第四层候选抽取")
	_check(not _ids({"w":{"w_surprise":1,"w_recycle":1}}).has("w_shapeshift_1"), "持有回收不出换形")
	_check(not _ids({"w":{"w_surprise":1,"w_shapeshift":1}}).has("w_recycle_1"), "持有换形不出回收")
	_check(_ids({"w":{"w_surprise":1,"w_substitute":1,"w_shrapnel":1}}).has("w_substitute_2"), "替身II升级资格")
	var description: String = EffectCatalog.description_of("w_shapeshift",1)
	_check(description.contains("按R") and not description.contains("冷却") and not description.contains("回收") and not description.contains("5秒"), "换形UI只显示交换操作")
	_check(EffectCatalog.description_of("w_shelter",1).contains("负面"), "荫蔽文案注明负面效果")
	print("NEW_EFFECT_CATALOG checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
