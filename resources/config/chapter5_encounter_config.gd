## ===== 第五层固定遭遇：波次真源 + 开场驻军 + 初始支援 + 插曲候选槽 =====
## 几何（门、堡垒、高台、检查点）在场景里；本资源只存配兵与时序。
extends Chapter4EncounterConfig
class_name Chapter5EncounterConfig

@export var tier: String = "normal" ## normal / hard / extreme，决定预算表与敌援档位。
@export var garrisons: Array[Dictionary] = [] ## {id, code, template, roster, seed, gate, hold:[x,y]}：开场一次、不属于第1波。
@export var initial_supports: Array[Dictionary] = [] ## {template, point:[x,y]}：开局我方编队，固定循环。
@export var interlude_candidates: Array[Dictionary] = [] ## {wave, gate, slot, replaces, interlude}：P4统一接入前的审核槽。
@export var tactics_notes: Dictionary = {} ## 每门/编队/堡垒/高台的战术字段（审计与测试读取，不参与运行时调度）。
