## ===== 效果净化：副作用资格、中性数值与完整说明 =====
extends RefCounted
class_name EffectDrawbacks

## 只列明确的自身代价，不改变触发条件、正常冷却和正面效果上限。
const NEUTRAL_STATS: Dictionary = {
	"w_surprise": {"box_recharge_penalty":0.0, "blast_center_stealth_seconds":0.0, "box_blocks_gun":0.0},
	"w_shock": {"box_damage_penalty":0.0},
	"w_support_alpha": {"support_center_stun_seconds":0.0},
	"w_support_beta": {"support_center_stun_seconds":0.0},
	"w_expert": {"explosive_target_bias":0.0},
	"w_sneak_shot": {"stealth_fire_rate_scale":1.0},
	"w_bounty": {"bounty_lifetime_scale":1.0},
	"w_jackpot": {"jackpot_elite_chance":0.0},
	"w_decoy": {"decoy_damageable":0.0, "decoy_hit_interval":0.75},
	"w_arts_infusion": {"detonation_delay":0.0},
	"w_fixation": {"fixation_other_damage_scale":1.0},
	"w_nested_box": {"nested_fuse_penalty":0.0},
	"w_wacky_gun": {"box_limit":0.0},
	"w_ricochet": {"ricochet_damage_penalty":0.0},
	"ks_wolf_fang": {"self_break_up":0.0, "execution_crit_penalty":0.0, "execution_crit_penalty_seconds":0.0, "execution_chain_scale":1.0},
	"ks_exploit_alpha": {"stun_end_chance":0.0},
	"ks_assassin": {"nonstealth_attack_penalty":0.0},
	"ks_hunt": {"prey_enrage":0.0},
	"ks_last_stand": {"rescue_duration_scale":1.0},
	"ks_blood_blade": {"buff_roll_recharge_penalty":0.0},
	"ks_laceration": {"unbled_melee_penalty":0.0},
	"ks_sharp_edge": {"crit_defense_gate":0.0},
	"sk_bone_slash": {"grenade_recharge_penalty":0.0},
	"sk_camouflage": {"elevated_defense_penalty":0.0, "elevated_magic_resistance_penalty":0.0},
	"sk_high_ground": {"suppression_blocks_gun":0.0},
	"sk_burning_blade": {"melee_attack_penalty":0.0},
	"sk_molten_grenade": {"grenade_radius_penalty":0.0},
	"sk_mount_gun": {"elevated_recharge_penalty":0.0},
	"sk_heavy_shell": {"grenade_recharge_penalty":0.0},
	"sk_vantage": {"elevated_fire_penalty":0.0},
	"sk_long_blade": {"blade_attack_penalty":0.0},
	"sk_repay": {"repay_recharge_penalty":0.0},
	"sk_hunting_ground": {"enemy_move_bonus":0.0},
}

## 这些代价与正面机制共用字段或直接按等级触发，需在执行点独立跳过。
const BEHAVIOR_MIN_LEVEL: Dictionary = {
	"w_shelter":1, "w_substitute":2, "w_magnetic_bomb":1, "w_thermobaric":1,
	"ks_counter":3, "ks_last_stand":2, "sk_bayonet":2, "sk_supply":1,
}

## 移除代价描述时保留核心机制；取消条件或限制不等于删除正面收益。
const REMOVED_TEXT: Dictionary = {
	"w_surprise":["充能时间+1秒", "中心敌人获得2秒隐匿", "盒子存在时W无法发射子弹"],
	"w_shock":["小丑盒子伤害-0.5"],
	"w_support_alpha":["但中心队友晕眩0.5秒"],
	"w_support_beta":["但中心队友晕眩0.5秒"],
	"w_expert":["但敌方爆炸更易锁定W", "但敌人的爆炸攻击更容易锁定W"],
	"w_sneak_shot":["隐匿时攻速降低", "隐匿期间攻击速度降低"],
	"w_bounty":["赏金额外掉落物存在时间减半"],
	"w_decoy":["可能被敌人拆除", "但敌人能更快地拆除盒子"],
	"w_arts_infusion":["但引爆时间+1秒", "但引爆时间增加1秒"],
	"w_shelter":["包括负面效果"],
	"w_substitute":["并损坏"],
	"w_magnetic_bomb":["该敌人在爆炸前死亡时，盒子消失", "吸附中的盒子无法用于换形"],
	"w_fixation":["普攻对其他敌人伤害减半", "普通攻击对其他敌人伤害减半"],
	"w_nested_box":["套娃生成的盒子引爆时间额外+1秒"],
	"w_wacky_gun":["小丑盒子存在上限为1"],
	"w_ricochet":["基础伤害-1"],
	"ks_wolf_fang":["之后普通暴击率短暂降低", "伤害逐次×75%"],
	"ks_counter":["若周围不存在敌人，则向弑君者发射"],
	"ks_assassin":["非隐匿时攻击-0.5"],
	"ks_hunt":["但猎物会狂暴"],
	"ks_last_stand":["期间无法获得护盾和治疗，倒地后救援时长翻倍"],
	"ks_blood_blade":["翻滚充能时间增加0.5秒"],
	"ks_laceration":["对未流血敌人直接近战伤害-0.5", "对未流血敌人的直接近战伤害-0.5"],
	"ks_sharp_edge":["伤害低于目标防御力时不造成伤害"],
	"sk_bone_slash":["技能充能时间+1秒"],
	"sk_camouflage":["但在高台上时防御-1、法抗-1"],
	"sk_high_ground":["压制期间无法普通射击"],
	"sk_bayonet":["但刺刀攻击时无法同时普通射击"],
	"sk_burning_blade":["但攻速降低15%", "但攻击速度降低15%", "灼烧区存在时碎骨无法登上高台"],
	"sk_molten_grenade":["但爆炸范围缩小15%"],
	"sk_mount_gun":["榴弹充能速度降低15%"],
	"sk_supply":["、对队友造成0.5法伤", "对队友造成0.5法伤"],
	"sk_heavy_shell":["榴弹充能时间+0.5秒"],
	"sk_vantage":["高台普通射击攻速-15%"],
	"sk_long_blade":["但攻击速度略微降低", "攻击速度略微降低"],
	"sk_repay":["但每格充能时间+0.5秒"],
	"sk_hunting_ground":["其中敌人移动速度提高15%"],
}

## 只有当前等级确有代价才能净化，未来等级的代价随本系列净化状态一并取消。
static func has_drawback(series_id: String, level: int) -> bool:
	if level <= 0:
		return false
	if BEHAVIOR_MIN_LEVEL.has(series_id) and level >= int(BEHAVIOR_MIN_LEVEL[series_id]):
		return true
	var catalog: Script = load("res://scene/items/effect_catalog.gd") as Script
	var stats: Dictionary = catalog.call("stats_of", series_id, level)
	var neutral: Dictionary = NEUTRAL_STATS.get(series_id, {}) as Dictionary
	for key: Variant in neutral:
		if stats.has(key) and not is_equal_approx(float(stats[key]), float(neutral[key])):
			return true
	return false

## 此函数只由已净化系列调用，未列入代价表的数值保持原值。
static func neutral_stat(series_id: String, stat_key: String, value: float) -> float:
	var neutral: Dictionary = NEUTRAL_STATS.get(series_id, {}) as Dictionary
	return float(neutral.get(stat_key, value))

## 当前与上一级说明都先去掉代价，再交给共享UI比较升级片段。
static func description_without_drawbacks(series_id: String, level: int, text: String) -> String:
	var result: String = text
	if series_id == "ks_wolf_fang":
		result = result.replace("使自己和目标", "使目标")
	if series_id == "ks_exploit_alpha":
		result = result.replace("重置或立即结束附近其他敌人的晕眩", "重置附近其他敌人的晕眩")
	if series_id == "w_jackpot":
		result = result.replace("随机掉落一件道具或生成一名本层精英敌人", "随机掉落一件道具")
	if series_id == "sk_supply":
		result = result.replace("，推弹后不再伤害队友", "").replace("，被推动的未爆弹不再伤害队友", "")
	if series_id == "w_thermobaric":
		result = result.replace("和爆炸中心我方单位", "").replace("和爆炸中心的我方单位", "")
	for fragment: String in REMOVED_TEXT.get(series_id, []):
		result = result.replace(fragment, "")
	## 净化追猎后，压制狂暴的旧句子不再代表有效收益。
	if series_id == "ks_hunt" and level >= 2:
		result = result.replace("翻滚穿过猎物使狂暴失效2秒", "")
	var punctuation: RegEx = RegEx.new()
	punctuation.compile("[，；、：]{2,}")
	result = punctuation.sub(result, "；", true)
	result = result.replace("；。", "。").replace("，。", "。")
	result = result.strip_edges().trim_prefix("，").trim_prefix("；").trim_prefix("、").trim_suffix("，").trim_suffix("；").trim_suffix("、")
	return result
