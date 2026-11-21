# 开发指南

本页维护工程入口、数据归属、资源布局、验证流程和常见陷阱。玩法见[玩法规则](gameplay.md)，可编辑内容见[效果表](effects.md)、[藏品表](collectibles.md)，素材来源与重建见[资产说明](assets.md)，验收入口见[验证说明](validation.md)。

## 项目与入口

开发与运行位置是 `D:\myproject\arkdays-new`，Godot 4.7，GDScript，入口 `project.godot` → `scene/title_screen.tscn`。F5跑正式入口，F6独立场景，F1开发直达；无槽位测试不能写玩家档案。正式战役五层：第四层终局接第五层十一房路线与博士关底，博士战胜利后进入终局房，白屏接结算；第五层战斗图另可独立试玩。

修改前读根目录 `AGENTS.md`，按[文档索引](README.md)选择本次专题，再核对当前源码与配置。现行规则不从旧执行计划或历史测试数字推断。玩家首页只介绍游戏，不存工程流水。

## 新仓库与分支

本仓库在 `D:\myproject\arkdays-new` 独立初始化，以迁移时的有效工程作为初始快照；旧仓库与历史保留在原目录。远端为 GitHub `origin`（`fengjjjjsss/Arkdays--new`）。

- `main`：稳定发布主线，不另设 `release` 分支；版本标签包括 `v0.1.0`、`v0.2.0`、`v0.2.1`、`v0.3.0`、`v0.3.1`、`v0.3.2`。第五层正式路线与博士关底已从 `chapter5-dev` 合入；正式流程的自然游玩验收仍未完成，见[验证说明](validation.md)。
- `chapter5-dev`：已停用，落后 `main`，分支保留作历史参考，修复不再同步到该分支。
- `condensed-demo`：第二至第四层浓缩试玩，已以 `demo-v0.1.0`、`demo-v0.1.1` 标签发布，不再继续维护；分支与标签保留作历史参考，修复不再同步到该分支。

分支名不代表对应玩法已经改完。开发只在 `main` 进行，修复不同步到已停用分支。Godot Git插件随工程保存，启动自动连接本地仓库。

新副本的 `_tools/backup.cmd` 仅指向 `D:\git-backups\arkdays-new.git`；该目标尚未创建，不运行备份。旧冻结镜像 `D:\git-backups\arkdays.git` 保留不动。

## 项目结构速查

```text
scene/           — 按职责分组的运行脚本与章节地图
  actors/ squad/ combat/ items/ effects/ ui/
  systems/ world/ events/ economy/ dev/
  floor1/ floor2/ chapter3/ chapter4/ chapter5/ battle/
resources/
  enemies/       — 敌人场景、配置与行为
    common/ reunion/ sarkaz/ drone/
  config/        — 路线、战场、角色效果、藏品、解锁和经济配置
  pickups/       — 即时道具配置、图标及AtlasTexture
  dialogue/      — 剧情资源
  fx/ animation/ texture/ audio/ font/ ui/
art_source/      — 源素材、参考与许可，带 .gdignore
docs/            — 十一份主文档和必要机器输入，带 .gdignore
_tools/          — 根目录只保留两个CMD入口
  check.cmd backup.cmd
  tests/ testing/ assets/ data/ reports/ diagnostics/ maintenance/
  git-hooks/ _waves_before_rebalance/
```

`python _tools/maintenance/check_agents_structure.py` 校验这份结构。 `scene/` 根目录只保留入口和共享场景，运行脚本进入对应职责目录；章节专属脚本与该章地图同放，公共着色器在 `scene/effects/shaders/`。工具的GD用例在 `_tools/tests/<系统>/`，Python运行编排在 `testing/`；素材构建在 `assets/`，配置生成及几何函数在 `data/`，报告在 `reports/`，观察和诊断在 `diagnostics/`，路径/编码/文档检查在 `maintenance/`。新增文件不得再平铺回根目录。敌人场景路径统一由 `EnemyPaths.scene_path()` 获取，禁止在多处复制阵营目录知识。

## 维护数据：改哪里才生效

| 要改的内容 | 人维护的入口 | 生效方式 |
|---|---|---|
| 角色效果名称、说明、等级、稀有度、参数、前置与开关 | [效果表](effects.md) | `python _tools/data/build_effects_json.py` |
| 藏品名称、说明、参数、来源、启用与Boss掉落配置 | [藏品表](collectibles.md) | `python _tools/data/build_collectibles_json.py` |
| 地图候选、类别与选路事件 | `resources/config/early_floor_rooms.json`、`battle_layer3_rooms.json`、`chapter4_rooms.json`、`chapter5_rooms.json` | 运行时按注册表读取；战斗模式第三层使用独立注册表，其余路线由对应Route脚本控制 |
| 地图几何、门、出生点和检查点 | 实际 `.tscn` | 编辑器保存场景；不得用旧生成种子覆盖用户地图 |
| 剧情模式前三章／战斗模式前两层波次 | 地图实际引用的 `LevelConfig` 和 `WaveConfig` 资源 | 直接改生效资源；旧JSON只是生成工具输入，先核对是否仍与场景一致 |
| 第四／五层及战斗模式第三层遭遇与编队 | 对应房间 `.tres`、编队目录、战场规则 | 调整实际配置，检查派生精英、增援与峰值预算；战斗模式第四层使用独立的加量遭遇资源，见[第三、四层](battle_layers_3_4.md) |
| 即时道具、敌人掉落池 | `_tools/data/rebuild_items.py` 的配置与生成资源 | 默认预演，确认差异后以 `--apply` 写入；生成前确认不会覆盖用户改动或抹掉UID |
| 商店与搜刮经济 | `chapter4_shop.json`、`chapter4_rewards.json` | 配置读入；已冻结库存和搜刮按原本局账本继续 |
| 永久解锁条件 | `resources/config/unlocks.json` | 稳定ID匹配资格；不会直接发放条目 |
| 危机等级倍率与奖励加成 | `resources/config/crisis_levels.json` | 运行时经 `CrisisLevel` 读取；本局等级开局固定，存于中断局 |
| 剧情与音频 | `resources/dialogue/`、`campaign_music.json` | 按现有呈现接线；剧情原文与运行音乐保持，除非用户明确要求修改 |

效果与藏品表是真正的生成输入，运行时JSON是生成物，禁止反向手改两套。每次改表后先生成，再 `--check` 核对。已有条目优先停用并保留ID；硬删除需同步前置、Boss掉落、解锁及固定池引用。新机制不只是一段文字，仍需实现运行时行为和对应测试。

```powershell
python _tools/data/build_effects_json.py
python _tools/data/build_collectibles_json.py
python _tools/data/build_effects_json.py --check
python _tools/data/build_collectibles_json.py --check
```

## 房间与运行时职责

| 职责 | 主要脚本 |
|---|---|
| 二三层路线、保障与兼容快照 | `scene/world/early_floor_route.gd` |
| 第一层局部随机、早层商店／事件／搜刮出口 | `scene/world/early_floor_flow.gd`、`scene/world/floor_start_room.gd` |
| 第四层路线与门战 | `scene/chapter4/chapter4_route.gd`、`scene/chapter4/chapter4_room.gd`、`scene/chapter4/chapter4_battle.gd` |
| 第五层正式路线、独立试玩与驻军／堡垒／残骸 | `scene/chapter5/chapter5_route.gd`、`scene/chapter5/chapter5_preview_route.gd`、`scene/chapter5/chapter5_room.gd`、`scene/chapter5/chapter5_battle.gd`；地图任务书与烘焙 `_tools/data/chapter5_map_designs.py`、`bake_chapter5_maps.gd` |
| 博士关底与接管插曲 | `scene/chapter5/chapter5_doctor_battle.gd`（关底胜负、七波、中央红门两轮、百夫长）挂在Boss场景的WaveSpawner；路线网络由 `Chapter4Battle` 统一接入：`scene/world/route_network.gd` 读取各门战房实例化的 `<房间>_route_network.tscn`（RouteNetwork 下的 Line2D 折线）建立走廊与路网图，`centurion_avenue_routes.gd` 复用其走廊约束；折线由 `python _tools/data/build_route_networks.py <房间>`（可带手绘草图；战斗模式第三层房间名为 `layer3_<地图>`，网络放在 `scene/battle/layer3/`）按可走格离线生成，可走格与运行时共用 `ground_route_grid.gd`（地面层与动态细节层上带碰撞的瓦片都算实体），已有网络需 `--force` 才覆盖，`--extend 房间=截图` 只追加截图上手绘的紫线（如把外围断头连成环）；`doctor_controller.gd` 接线与时序，`doctor_ledger.gd` 纯账本，`doctor_placement.gd` 落点，`doctor_strategy.gd` 战略态势与战果评估，`doctor_tactics.gd` 战术评分配兵，`doctor_hud.gd`／`doctor_dialogue.gd` 表现，`doctor_takeover.gd` 接管计划；名册与参数 `resources/config/chapter5_doctor_roster.json`（加载时校验17种23槽） |
| 本局纯数据与检查点 | `scene/systems/game_state.gd` |
| 剧情／战斗模式与规则层 | `scene/systems/run_mode.gd`：本局模式（`GameState.run_mode`，正式开局由 `SaveManager.begin_run` 按危机等级设定，0为剧情、1起为战斗），章节与层级换算（`rule_floor`）及门槛（`min_floor_of`：剧情取 `min_chapter`，战斗取 `min_layer` 或由章节换算）；内容身份（场景、路线、搜刮键）仍按章节，奖励、商店与效果池按规则层。战斗专用地图按层放在 `scene/battle/layerN/`，文件名以 `layerN_` 开头。`RoomTransition.go` 经 `scene_for` 解析实际场景，路线用 `canonical` 查房间身份，标题和对白用 `content_scene` 保留具体房间标识；副本根节点可写 `metadata/enemy_substitutions`（WaveSpawner 换敌）与 `metadata/boss_hp_multiplier`；第二层Boss按局抽签，抽到萨卡兹哨兵或“冠军”穿刺手时 `scene_for` 把2-8换成战斗独有的 `layer2_sentinel.tscn` 或 `layer2_piercer.tscn`，`canonical` 再还原为2-8 |
| 波次门槛 | `WaveSpawner.wave_gate`：房间提供 (波次下标) -> bool，未放行时清场后停在等待状态并持续询问；开发跳波不经过门槛。现用于不灭旗帜（`scene/battle/layer2/layer2_sentinel_room.gd`） |
| 战斗模式第三层 | `scene/battle/layer3/layer3_room.gd`（继承第四层房间，战场用第五层 `Chapter5Battle`）、`layer3_route.gd`（继承第五层路线：注册表、初始房、Boss房与层号均为可覆盖方法）；房间与规则在 `resources/config/battle_layer3_rooms.json`，状态存 `GameState.battle_layer3_route_state`；地图由 `_tools/data/layer3_map_designs.py --export` 生成任务书，`bake_layer3_maps.gd` 烘焙（瓦片集 `resources/layer3_tileset.tres`；`USER_OWNED` 的手绘图只读回校验，不进烘焙）；编制为 `chapter5_unit_catalog.gd` 的 `l3_*` |
| 档案、银行与永久资格 | `scene/systems/save_manager.gd`、`scene/economy/shop_progress.gd`、`scene/systems/permanent_unlocks.gd` |
| 三人队伍、角色行为与AI | `scene/squad/mainline_squad.gd`、`scene/actors/player.gd`、`scene/actors/squad_actor.gd`、`scene/actors/skull_actor.gd`；托管在 `scene/squad/squad_ai.gd`、`kingslayer_ai.gd`、`skull_ai.gd`，公共导航与危险模型在 `squad_ai_base.gd` |
| 效果抽取／藏品目录与联动 | `scene/items/effect_pool_engine.gd`、`scene/items/effect_catalog.gd`、`scene/items/effect_drawbacks.gd`（系列负面登记、中性值与净化后说明）、`scene/items/collectible_catalog.gd`、`scene/items/collectible_combat.gd` |
| 交易、事件与奖励 | `scene/chapter4/chapter4_shop.gd`、`scene/chapter4/chapter4_event.gd`、`scene/chapter4/chapter4_rewards.gd` |
| 插曲计划、目标与账本 | `scene/systems/battle_interlude.gd`、`scene/systems/battle_interlude_task.gd`；米莎夺取独立于白名单替换，见 `scene/chapter5/misha_seize.gd` |
| 米莎随队单位与本局状态 | `scene/squad/misha_actor.gd`、`scene/squad/misha_state.gd`；由 `mainline_squad.gd` 在第五层正式路线安装 |
| 换房、标题、对白与终局 | `scene/world/room_transition.gd`、`scene/world/room_fade.gd`、`scene/world/room_warmup.gd`（第四／五层与战斗模式第三层换房黑屏按层预载演员资源并整局常驻）、`scene/world/room_presentation.gd`、`scene/systems/campaign_dialogue.gd`、`scene/chapter4/chapter4_finale.gd`（第五层博士关底复用其中央蓝门流程）、`scene/chapter5/chapter5_finale.gd`（终局房全程演出）、`scene/chapter5/chapter5_finale_runner.gd`（抱弹碎骨）；终局房由 `_tools/data/bake_chapter5_finale.gd` 初次烘焙，保存后的场景是几何与站位真源 |
| 设置、窗口与特效 | `scene/systems/game_settings.gd`、`scene/ui/menu_style.gd`、`scene/systems/audio_manager.gd`、`scene/effects/pixel_fx.gd` |

表内脚本按职责分布在 `scene/` 子目录。新增房间需登记身份、路径、难度、结算键和正确的章节适配；招募、路线推进、清场、永久统计分别维护，不靠一条线性场景数组代表完整战役。

### 房内波次

数据层次为 `LevelConfig → WaveConfig[] → SpawnGroup[] → SpawnEntry[]`。房间实际 `level_config` 指向哪份资源就读哪份，编号不代表顺序：例如二层竞技场使用 `floor2_level_3`，暗渠使用 `floor2_level_4`。波次数组才决定有效顺序，不把仅有ext_resource声明的旧波计入。

SpawnGroup设置出生点、巡逻路线、开始错峰与是否追击；SpawnEntry指定敌人场景和数量。检查点保存在实际场景，脚本按体型／地面与飞行通行规则选路。驻守、召唤、插曲与援军在基础配兵外单列。

各层整池波数与敌人数用 `python _tools/reports/campaign_report.py waves --filter <层>` 按实际资源统计，都不是一局必经总量；增加挑战图或调整波数后同步需要这些指标的测试。

第四／五层使用各自战场调度，不能把普通WaveSpawner的清波规则套给驻军、堡垒卫队、门权与Boss。暂停、延迟出生与短暂坠毁的生命周期也要纳入完成条件。

## 文件布局与资源变更

| 内容 | 路径与规则 |
|---|---|
| 运行时场景／脚本 | `scene/`；章节场景使用已有子目录，不另造平行版本；战斗专用地图按 `scene/battle/layerN/layerN_<地图>.tscn` 归档，同层的专用脚本和路线网络同放；两种模式共用地图留在原目录 |
| 敌人场景／配置／行为 | `resources/enemies/<阵营>/`，阵营common／reunion／sarkaz／drone |
| 运行资源 | `resources/`；源素材与开发文档不得被运行时依赖 |
| 原画、参考与生成源 | `art_source/`，按来源与用途保存；许可和素材清单不能按临时报告删除 |
| 文档 | `docs/`；十一份主文档的职责与入口以[文档索引](README.md)为准 |
| 机器输入／素材清单 | 保留现有JSON供工具读取；没有人维护的报告输出不留docs |
| 工具 | `_tools/`，pack/build/seed生成，audit/report只读分析，check/verify验证，test/probe回归 |
| 草稿、日志、截图、构建和工具输出 | 项目外 `D:\myproject\_artifacts\<topic>\` |

文件名只用 `A-Za-z0-9._-`；根目录只保留玩家README、AGENTS、CHANGELOG及工程配置；新文本小于60 KB。不用final/new/copy/backup/日期副本维护现行版本。历史交给Git，不把已结束阶段稿和旧报告继续堆入docs。旧阶段覆盖器、一次性路径迁移与第四层旧地图生产链已退役，直接维护保存场景与现行配置，不恢复旧配方覆盖地图。

移动资源前跑 `python _tools/maintenance/audit_paths.py`；移动或改名场景另跑 `python _tools/maintenance/audit_derived_names.py`。派生basename常影响剧情、小队和标题，静态res路径不报错不能证明安全。清退先跑 `python _tools/maintenance/report_orphans.py`，人工复核动态拼接和文件名主干，删除图片同步处理.import。移动带class_name脚本后先刷新导入缓存再跑专项。

`_tools/_waves_before_rebalance/` 是还原工具输入，保留。旧冻结备份 `D:\git-backups\arkdays.git` 保留不动，锚点为 `stable-5level-v1`。

## 编码问题排查与防治

### UI文案

除效果名称外，UI禁止使用“xx·xx”式表达。并列信息用自然语句、括号或分行呈现；阵型与行军指令分两行显示。此规则约束后续新增与修改，本次不批量改动其他既有界面文案。 道具、藏品与角色效果的玩家描述只保留核心效果、关键数值和必要触发条件、代价及次数；不展示结算顺序、筛选算法、像素距离、投放层数等实现细节。

### GDScript写入

所有文本UTF-8无BOM。禁止PowerShell直接写.gd；用base64+Python，例如 `_tools/maintenance/write_gd.py`。函数体普通变量写 `var x: Type = expr`，禁止普通 `:=` 推断；const和明确as转换按现行例外。文件头用 `## =====`，函数上方用途文档，注释与代码不同行。修改后用钩子检查并在Godot重开脚本标签页。

### 常见真实故障

| 现象 | 处理 |
|---|---|
| Cannot infer type／Unexpected Indent／乱码／BOM解析失败 | 显式类型；检查注释代码合并和编码，base64写入前归一化换行，避免CRCRLF |
| Godot 4.7缺少map_get | 直接将RID传给map_get_path，参考enemy重寻路实现 |
| 移动class_name脚本后仍报旧路径 | 先导入刷新global_script_class_cache，再判定源码问题 |
| 命令行工具提前编译autoload依赖导致整串角色“缺方法” | 测试在运行阶段动态load，使用Node与call/get入口，避免preload Enemy／Player链 |
| Lambda capture freed | 延迟回调保存实例ID或WeakRef，不能靠回调体内检查拦住捕获阶段的错误 |
| 传入已释放对象时在函数体前报错 | 生命周期边界先接Variant，验证有效性与类型，再调用强类型逻辑 |
| .tres参数写了却不生效 | resource块先绑定script，再写导出属性，用真实ResourceLoader核实 |
| 强类型数组set后静默不符 | assign到已声明数组；对Array[String]清空用原位clear，避免无类型[]替换 |
| 半心跨房消失 | 生命、伤害、信号与快照保留float，不int截断 |
| 物理回调中改碰撞／加Area2D报flushing queries | 逻辑锁即时，物理属性set_deferred，带物理节点的出生call_deferred |
| 出口有图无反应 | 确认CollisionShape2D实际add_child入树、层掩码正确，检查剧情锁与输入条件 |
| 特效被地面盖住 | 显式层级与节点顺序；角色与道具按脚底Y排序，不能整层抬高道具 |
| 高台换台后旧回调改坏新占位 | 下台／死亡解除旧tree_exiting绑定，检查重复连接和占位身份 |
| 敌人死后不释放、波次永久卡住 | 必须的死亡清理先于可选音效，保留幂等兜底；字段契约用audit_config_fields.py检查 |
| 队友上下方向避墙不一致 | 碰撞中心在节点下方，导航、射线、落点统一用真实身体偏移和半径 |
| shader导入没报错但运行不显示 | 用实际材质场景验证；shader注释用//，检查内置量作用域与参数名，防止静默无效 |
| release进入房间卡住 | 排查零时长Tween无限循环与无效属性；窗口版实际进入游戏验证，不能只跑headless |
| 飞行单位贴墙左右抽搐 | 净空判定不能依赖当前朝向，否则转身改变判定、判定又驱动转身，形成每帧循环 |
| 高粒子场景卡顿 | 先测CPU与物理查询，危险预测复用查询对象、缓存墙体和落点，固定帧率测完整玩法时间 |
| 退出报告资源残留 | 停BGM并清播放器stream，核查静态缓存持有依赖；区分测试收尾问题和战斗错误 |

新增本局字段必须同时加入 `RUN_SAVE_FIELDS`、捕获／恢复和 `reset_run()`。永久档案按槽位隔离，不能把玩家进度写到一个全局user文件。继续游戏重建入场检查点，不序列化节点、敌人和弹体；已发生交易与领取不能回退重发。

## 检查与文档职责

`_tools\check.cmd` 覆盖导入、全脚本编译、冒烟、钩子自测、文档链接、结构与退役路径；`python _tools/maintenance/verify_docs.py` 核对文档预算和唯一维护表。数据表另有隔离测试，具体命令见[验证说明](validation.md)。

合并或清退文档时，同时修复代码注释、生成器输入、输出目的地和索引；临时报告默认输出项目外。当前文档不重复记录每次测试通过数量，未完成的试玩与已知问题在验证说明维护。

检查Git状态，保留用户既有改动；提交用Conventional Commits。更新记录只写有意义的最终变化并合并到未发布；纯润色和试错不逐条追加。源码／资源／表格／UI原名都以用户本次授权范围为界。
