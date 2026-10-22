extends Resource
class_name DialogueScript

## =============================================================================
## DialogueScript - 一段剧情对白（外置资源，可直接在 Inspector 改文案）
## =============================================================================
## 原本这些台词写死在 scene/squad/mainline_squad.gd 顶部的 const 里，改一句话要动
## 代码、还要走「base64 + Python 管道」。外置成 .tres 之后，改文案只需在
## Godot 里双击本文件编辑，不碰任何 .gd。
##
## lines 的顺序即播放顺序。
##   单人序列：speaker 留空，代码会用默认说话人。
##   多人序列：每句填 speaker（W / 弑君者 / 碎骨 / 百夫长）。
##
## 使用方：scene/squad/mainline_squad.gd（_texts_of() 取单人文本，_table_of() 取
## 多说话人表）。播放器是 scene/squad/squad_dialogue.gd，它只负责打字机与头像，
## 不含文本。
## =============================================================================

@export var lines: Array[DialogueLine] = []

## 用途备注，不参与运行，仅供编辑时辨认。
@export var note: String = ""
