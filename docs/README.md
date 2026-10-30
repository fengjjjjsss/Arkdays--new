# 文档入口

日常维护只保留七份主文档（本索引与下表六份专题）；玩家入口是根目录[README](../README.md)，工作约定是本机根目录 `AGENTS.md`（不入库，克隆中可能缺失），阶段变化见[更新记录](../CHANGELOG.md)。

| 要改什么 | 唯一入口 | 如何生效 |
|---|---|---|
| 角色效果 | [效果表](effects.md) | 改表，再运行 `python _tools/data/build_effects_json.py` |
| 藏品与Boss藏品掉落 | [藏品表](collectibles.md) | 改表，再运行 `python _tools/data/build_collectibles_json.py` |
| 路线、队伍、商店、事件、门战、存档 | [玩法规则](gameplay.md) | 查规则与实际配置入口，不另建阶段计划 |
| 工程、布局、波次与编码排错 | [开发指南](development_guide.md) | 按职责修改源码或配置 |
| 素材、动画、特效、音频及来源 | [资产说明](assets.md) | 使用现有源图、清单与重建工具 |
| 测试、验收边界与剩余试玩 | [验证说明](validation.md) | 跑对应入口，输出写项目外 |

表格维护值是正式输入，运行时JSON是生成物。修改后用两个生成器的 `--check`核对，不能同时手改生成物。已有条目优先停用、保留稳定ID；新机制仍需代码实现。

`docs/` 中保留的素材清单与历史地图种子JSON是工具读取的机器输入，不是额外的阶段说明。旧计划、交接、重复规范和临时报告已清退；历史交给Git，后续报告默认写 `D:\myproject\_artifacts\<topic>\`。原画提示词与音乐许可保留在 `art_source/`；旧代码应用器及其阶段副本已一并退役。
