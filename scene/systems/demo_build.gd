## ===== 浓缩试玩：第二层开局、第四层终局的专属配置 =====
## 只在 condensed-demo 分支使用；路线、战斗、搜刮与存档仍走正式系统。
## 新局 W 与弑君者双人进入第二层初始房，W 自带惊喜I；碎骨仍在二层Boss战后正式招募。
extends RefCounted

const FIRST_ROOM: String = "res://scene/floor2/floor2_start.tscn" ## 试玩新局的入口房间。
const FIRST_ROOM_TITLE: String = "废城前哨 · 初始房" ## 中断局列表显示的房名，与房间标题一致。
const FIRST_LEVEL_INDEX: int = 7 ## 第二层初始房在完整战役中的房间序号。
const CREDIT: String = "@东阳马神君" ## 标题页署名。
const STARTING_EFFECT: String = "w_surprise_1" ## 开局自带惊喜I（解锁 W 的小丑盒子）。
const OPENING_LOOT_KEY: String = "demo:opening" ## 开局搜刮的整局结算身份，重进房间不重发。
const OPENING_CHAPTER: int = 2 ## 开局搜刮沿用第二层的稀有度上限与藏品池。
const OPENING_COLLECTIBLES: int = 2 ## 开局藏品数量，互不重复。
const OPENING_EFFECT_SIZES: Array[int] = [3, 3, 4] ## 两次三选一、一次四选一，依次领取。
const OPENING_INGOTS: int = 10 ## 开局源石锭。


## 新局标记为试玩局：W 与弑君者入队，W 自带惊喜I。
static func prepare_run(state: Node) -> void:
	state.set("demo_run", true)
	state.set("kingslayer_unlocked", true)
	state.set("current_level_index", FIRST_LEVEL_INDEX)
	state.call("grant_effect", STARTING_EFFECT)


## 开局搜刮只在首次进入时生成；继续游戏沿用冻结清单与领取记录。
static func ensure_opening_loot() -> Dictionary:
	var seed_value: int = int(Time.get_unix_time_from_system() * 1000.0)
	return Chapter4Rewards.ensure_preset_loot(OPENING_LOOT_KEY, OPENING_CHAPTER, seed_value,
		OPENING_COLLECTIBLES, OPENING_EFFECT_SIZES, OPENING_INGOTS)


## 开局清单中是否还有未领取的项目（决定进房时是否自动展开）。
static func opening_loot_pending() -> bool:
	for item: Dictionary in Chapter4Rewards.items(OPENING_LOOT_KEY):
		if not bool(item["claimed"]) and not bool(item["abandoned"]):
			return true
	return false
