# 验证与待验收事项

本页维护可复现验证入口、证据边界及尚未完成的验收。运行目录为 `D:/myproject/arkdays-new`，输出统一写 `D:/myproject/_artifacts/<topic>/`；实际代码、配置和本次命令输出优先于历史报告。旧通过数量、旧窗口截图和旧平衡样本不表示当前工作区已经重新通过。

首层敌人美术：`python _tools/assets/pack_floor1_enemies.py` 从保留源图重建，深浅底预览和三帧循环输出到项目外 `_artifacts/floor1_enemies/`。`godot --headless --path . --script res://_tools/tests/combat/test_floor1_visual_density.gd` 验证新图帧尺寸、精英轮廓、庞贝攻击后恢复、自爆显示范围及二／五层旧图隔离；它不替代自然游玩和平衡验收。

战斗特效重建用 `python _tools/assets/pack_strike_art.py --check`。导入后分别用 `godot --headless --path . --script res://_tools/tests/combat/test_pixel_fx.gd`、同目录 `test_strike_fields.gd`、`test_combat_feedback.gd` 检查首拍、延迟烟、三档画质、同屏预算、场地重叠与暂停。窗口模式下运行 `test_pixel_fx.gd` 还会读取实际渲染像素，分别在普通房间与按脚点排序的房间检查地面、烟尘、火芯、命中和预警的遮挡顺序，对比单次与八次叠爆的前景亮度。可在短反馈脚本末尾附加 `-- D:/myproject/_artifacts/strike_art/hits`（预先建好输出目录），保留同一目标的跳弹、轻重切口、挡盾、碎盾和恢复分镜。刀光另跑 `_tools/tests/actors/` 中的 `test_kingslayer_animation.gd`、`test_skull_feedback.gd` 及突刺对齐、第二层战斗回归。数字时钟不能替代原速画面和真实目标的遮挡复查。

## 基础检查

纯文档改动运行：

```powershell
python _tools/maintenance/check_doc_links.py
python _tools/maintenance/verify_docs.py
git diff --check
git status --short
```

代码或资源改动运行 `_tools\check.cmd`，再按范围补专项。该入口使用本机 `D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe`，依次导入、全量脚本编译、180帧主场景冒烟、注释钩子自测、文档链接、结构与退役路径检查、Git状态。导入会更新Godot缓存；冒烟只是启动检查，不证明战役流程。改注释检查器前后均跑 `python _tools/git-hooks/test_check_gd.py`。改GDScript后在Godot重开相应脚本标签页。

本机Godot不在PATH时，用以下PowerShell变量替代后文 `godot`：

```powershell
$godotExe = 'D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
& $godotExe --headless --path . --script res://_tools/maintenance/verify_scripts.gd
```

必须同时检查退出码、真实结果行、失败数、`ERROR`／`SCRIPT ERROR`及资源残留；不能只看PASS字样或进程退出0。解析错误可在未触发预期测试时仍退出0。记录命令、当前版本/差异、种子、场景、实际执行/跳过项、日志路径和限制。

## 专项入口

下表脚本均在 `_tools/`。统一运行入口是 `python _tools/testing/validation_runner.py <测试组> [名字过滤]`，用 `--list` 查看已登记组和用例；没有匹配、缺少脚本、超时、缺少完成证据或出现运行错误都会失败。每例独立启动Godot，保留进程隔离；日志默认写项目外 `_artifacts/validation/`，可用 `--output-dir` 指定外部目录。单项也可用 `godot --headless --path . --script res://_tools/<文件>.gd`；GPU专项需窗口渲染。表内仅列文件名的用例需补齐实际子目录：已登记用例用 `python _tools/testing/validation_runner.py <测试组> --list` 查路径，其余用 `rg --files _tools/tests -g <文件名>` 定位。单项命令中的 `<文件>` 必须包含 `tests/<系统>/` 等相对路径，不能直接拼成 `_tools/test_*.gd`。

| 范围 | 入口与验证目标 |
|---|---|
| 效果整套 | `python _tools/data/build_effects_json.py --check`；`python _tools/testing/validation_runner.py effects`。可附名字过滤，例如 `skull`；核对选中了预期项目 |
| 救援、盒子与迷彩 | `test_rescue_collectibles.gd`、`test_w_box.gd`、`test_skull_camouflage.gd`：救援时长/保护、盒子命中阈值与遮挡、诱饵、台上闪避和III代价 |
| 即时道具与撤收 | `test_p2_collectibles.gd`、`test_skull_withdrawal.gd`、`test_pickup_collectibles.gd`、`test_reinforcements.gd`：敌我弹体与减速、我方非激光远程直接判定（75%命中、无弹体）、医疗余量去重、双援军冻结、撤收真实扣血/合法下台、C055–57 |
| 截击、裂伤与转进 | `test_kingslayer_chains.gd`、`test_skull_redeployment.gd`、`test_box_relay.gd`：真实准备取消、流血结算、换台令牌、盒子近战与一次终结；截击与裂伤共用夹具但分别重建房间 |
| 米莎 | `test_misha.gd`（`chapter5` 组）：骨肉资格与逐级成长、不可选中、跟随、半速救援与优先级、拾取交付、榴弹归因、夺取计划、接触掳走、减速示警、击杀放下、搜刮成长、带回蓝门与路线跳转重放。不代表自然游玩平衡 |
| 战斗插曲 | `test_battle_interludes.gd`：前三层/第四层冻结计划、审核槽替换、实际出生/攻击/取消、奖励去重和既有随机源隔离；第五层另见统一套件；战斗模式第三层由 `test_battle_layer3.gd` 逐行核对原槽与名册，并在真实房间强制三种主题实际出兵、登记目标 |
| 普通池与五选一 | `test_standard_effect_pool.gd`、`test_standard_pool_claims.gd`、`test_special5_effect_pool.gd`、`test_effect_pool_engine.gd`：普通3/4同档随机、基础角色防饿死、系列防重、商店真实购买；特殊五选一验证同种子确定性、请求不变、角色/稀有度资格和耗尽，不锁历史候选清单或旧结果SHA |
| 角色扩展机制 | `test_character_effect_expansion.gd`：揭瓦、交接、佣兵、看破、超会心、挑战者、奇兵、瞬爆、重炮、重刃、优势枪位、感召；`test_new_character_effects.gd`：替身分伤与致命损坏、换形冷却／墙体／高台占位、破片、荫蔽只共享队友同款负面、疾走、荆棘施害者归因与星熊互反终止；`test_new_effect_catalog.gd`核对新效果资格与换形／回收互斥，`test_w_random_projectiles.gd`逐类检查现有随机弹体、W归因及友方安全。`test_kingslayer_charge_unscathed.gd`核对无伤独立满值计时、双满倍率、蓄力分层／消耗／真实刀伤及房间快照。均在 `effects` 组 |
| 藏品 | `python _tools/testing/validation_runner.py collectibles`：目录/图标、来源隔离、唯一领取、耗尽兜底和效果联动；`test_survival_collectibles.gd` 覆盖C058–C065的全队复起、主控免死、救援生命、上限交换、晕眩伤害、倒地冲击与复制叠加；`test_operator_collectibles.gd` 覆盖C067–C070的主控攻速、光剑晕眩、火山灰计数与大火球、信封浮空及干员Boss掉落。候选数来自现行配置，不复写旧版本总数 |
| 危机等级 | `test_crisis_levels.gd`：0—5级生命／攻击取整、出生槽与编队减员、源石锭与掉率、稀有度表、额外藏品、全占领／隐藏／第四层Boss搜刮、解锁档案与旧中断局作废、C066弱点伤害、C073真实子弹碰撞反弹及C074–C081普通藏品回归（空白收据在商店专项验证） |
| 本局/档案/银行 | `test_save_system.gd`、`test_permanent_unlocks.gd`、`test_state_pickup_lifecycle.gd`、`test_mainline_squad.gd`：入场检查点、保存/继续/新局、槽位隔离、银行与钱包崩溃窗口、全员倒地终局 |
| 选路/章首 | `test_early_floor_routes.gd`、`test_early_route_guarantees.gd`、`test_chapter4_route.gd`、`test_floor_start.gd`、`test_route_presentation.gd`：配额、不重图、商店/奖励保证、旧快照、标题/出口身份 |
| 四层经济/剧情 | `test_chapter4_rewards.gd`、`test_chapter4_shop.gd`、`test_event_transactions.gd`、`test_event_live_confirmation.gd`、`test_event_flow_repair.gd`、`test_campaign_dialogue.gd`、`test_story_sequence.gd`；`test_event_scout_drink.gd`：饮料机三选一、先行一步后段投放、离队换主控、跨房暂离、本层Boss战前归队搜刮、奖励关闭后开战，以及战斗模式第二层随机Boss与第三层两种Boss归队、旧账目跨层初始房兜底；第四层先行房不出碎骨、账本同样拒绝。`test_effect_cleansing.gd`验证移除副作用后正面与等级保留、后续升级、存读档与新局重置，商店／整备所回归同时核对过滤、扣费和重复拒绝，奇袭的隐匿攻速代价在被动的开火间隔执行点生效并被同一净化取消 |
| 第二/三层真实资源与战斗 | `validation_runner.py floor2-combat`、`validation_runner.py floor2-flow`、`validation_runner.py chapter3`；自然流程仍用 `run_chapter3_flow.py`。单项 `test_early_hp_resources.gd`、`test_chapter3_enemies.gd`、`test_chapter3_attacks_v2.gd`、`test_chapter3_drop_profiles.gd`、`test_spell_damage.gd`。不要将旧配置文字统计当实际ResourceLoader值 |
| Boss | `validation_runner.py centurion`（含 `test_sentinel_boss.gd`：第二层Boss抽签与身份还原、不灭旗帜兵种与原第5、6波并行、四名持旗者轮替与交接、强化叠层上限与回血、波次门槛、跪地后强化与停疗、扶旗衰减与恢复、清场判定、专属掉落与C037断旗的立旗、吸引、主控触发与冷却，持旗者／战旗图集与交接时的旗帜显隐，开场与战后对白及战斗模式百夫长战后台词，第五层萨卡兹旗帜事件的交还／留下与博士战开场战旗）、`test_piercer_boss.gd`（Boss池三选一、马拉松大赛方形地图与八道缝隙气流、四波与第三波Boss、顺风加速／逆风减速与层数上下限、撞墙／撞人／撞高台的晕眩与伤害、卡肉火星、4层撞毁高台并关闭相邻气流、气流定时换向、我方控制折算减速、队员与小兵的气流加速、优先锁定主控、追击惯性撞墙与蓄势、图集与Boss房音乐、开场与战后对白）、`test_heisuo_boss.gd`、`test_chapter4_heisuo_room.gd`、`test_chapter4_boss_actors.gd`、`test_chapter4_boss_battle.gd`、`test_chapter4_finale.gd`、`test_operator_boss_combat.gd`；百夫长自然观察单独选 `centurion-observe-fresh` 或 `centurion-observe-grown` |
| 第四层门战 | `test_chapter4_units.gd`、`test_chapter4_weapon_patterns.gd`、`test_chapter4_battle.gd`、`test_chapter4_scene_pool.gd`、`test_chapter4_drops.gd`、`test_chapter4_revision.gd`：真实攻击、出生/占领、坠毁等待、固定场景和小池 |
| 战斗模式第二至五层Boss | `python _tools/testing/validation_runner.py battle-boss-skills` 运行二层三位首领、四名干员、黑蓑和龙门双人战、六集团及三组合击、博士调度专项。脚本包含定时推进与实景自动调度，不等同自然通关。 |
| 战斗模式第一层 | `test_battle_mode_flow.gd`：关底抽签冻结与身份还原、见利忘义标题与三人队、实图四波和第三波实际出生、扑食位移与伤害、撕咬接后跳、倒地与专属搜刮、狂犬疫苗的条件防御与全队法抗。该用例以直接伤害清波，自然游玩平衡待验证 |
| 战斗模式第三层小车 | `test_battle_layer3.gd` 校验替换与增援的蓝门槽位、名册、种子与人数，实际生成小车，并用物理帧覆盖碰撞伤害、治疗与拦截、蓄力引爆及中途被击杀。 |
| 战斗模式第四层 | `godot --headless --path . --script res://_tools/tests/world/test_battle_layer4.gd`（未登记在统一套件）：开场对白按模式切分（第四层三句、第三层六句）、入口进初始房（三人组、第四层标签与规则层、跳过操作指引）、加量编制逐波逐槽核对原编制、插曲槽与峰值、真实房间按模式换编制并整波出兵、第四层先行在本层Boss战前归队。不代表自然游玩平衡 |
| 第四层视觉与高台 | `python _tools/testing/validation_runner.py chapter4-focused`；`test_chapter4_visual_lifecycle.gd`统一门标记、刀线、斩光和雨的来源/取消/寿命；`test_chapter4_platforms.gd`统一驻留处决与真实自动上台/下台 |
| 第五层 | `python _tools/testing/validation_runner.py chapter5`，可附过滤。包含层级平衡、Boss集团、兵种、堡垒残骸、调度、出生保护、清障、地图池、插曲与十一房路线；缺项不跳过，核对planned与failed。`test_chapter5_route.gd` 随机走1500条路线核对保底、2—3候选、不重复与重放，并真实走初始房出口、商店/奖励/事件房开门和博士关底开战剧情、开场等待、攻陷七门到中央蓝门；`test_chapter5_finale.gd` 核对深度剧情选择、终局房站位、全程演出的各段、耳鸣音量、白屏胜利结算与长按跳过；`test_chapter5_battle.gd` 的开场用例核对首帧敌我不出现、敌方2秒与我方5秒后入场（其余调度用例在工具战场把开场等待置0）；地图任务书用 `python _tools/data/chapter5_map_designs.py` 校验（含Boss场地） |
| 博士关底 | 同属 `chapter5` 套件：`test_chapter5_doctor_ledger.gd`（纯账本：名册与站位标签、费用、预留、击溃、执旗手/德克萨斯/夺回回费、门伤害与情报）、`test_chapter5_doctor_battle.gd`（真实Boss场景：17种编制完整空降与队长、落点拒绝、红门保护区边界逐人落位、回滚与超时、失败落点退避／在途占地互斥、撤回半价与歼灭冷却／损失／回费停止、门伤害胜负与失败优先、七波不判胜、百夫长一次、中央红门两轮）、`test_chapter5_doctor_tactics.gd`（构造初态核对选中计划与实际落点，含接管去掉Boss角色后中央救援仍稳定胜出、贴脸／后排落点与火力支援保持距离）、`test_chapter5_doctor_takeover.gd`（接管保底/顺延/随机/互斥与真实普通房生命周期）、`test_chapter5_doctor_profile.gd`（构筑画像：效果与藏品先验、强度上下限、生命80%才混合后验、猎杀扑空；真实博士房道路图距离与沿路插点、阵亡归因与后验宣告）。真实场景用例须以 `Node`/`call`/`get` 动态访问角色链 |
| 第五层特种兵 | `test_chapter5_units.gd` 校验十处自然波名册、地面推拉、实际高台占位释放、侧面被墙封死、护甲减伤、近邻范围伤害和位移、掩体遮挡及白烟与收绳的生命周期。 |
| 关底地形与友军行军 | `test_chapter5_covered_collision.gd`：两处沙地装饰覆盖区的九格无实体墙、可导航，周边可见墙保留碰撞；`test_chapter5_support_march.gd`：中央红门实际走到西段再分兵，三段上下目标、主路保留、在途人数与门权重选、两侧边路和百夫长大道推进；`test_chapter5_route_network.gd`：路线网络覆盖全部出生门且两两只经走廊连通、援军与警员／炮兵／爆破／重装／装甲车编队接入而猎犬与含空中单位的编队不接入、走廊外检查点投影、门两两之间的路网图路线全程在走廊内，并让援军与装甲车集团以真实物理帧跨图行军、逐帧检查不出走廊，对比旧的逐人网格寻路次数（输出 `ROUTE_NETWORK_COST`，要求不超过四分之一），以及路上遇敌时停步交战、行军锚不前进；`test_floor_route_networks.gd`：第四、五层其余25间门战房与战斗模式第三层10间门战房逐房核对走廊覆盖全部出生门、门两两之间路网图路线全程在走廊内、检查点贴路，冻结房间（移除堡垒与开场单位）后让双装甲车队与援军小队以真实物理帧跨图行军，要求抵达、不出走廊、不掉队（每次行军输出 `ROUTE_ROOM` 行与网格寻路次数，`ROUTE_ROOM_FILTER` 可逗号指定房间），并确认黑蓑房不建路网；`test_centurion_avenue.gd` 以固定60Hz物理步长让完整9人在两侧蓝门全未占领时实际走完西／中／东大道，逐帧检查全员未进入小巷、中途不停顿，到东段站定后切换插剑姿势；`test_unit_overlap.gd` 覆盖固定同点双方射击、墙边远程Boss命中、敌我身体排离、迫击炮零距退开与守点不被缓存追敌路径带走 |
| 第五层支援回归 | `test_chapter5_support_balance.gd`：实际友军生命／输出、共享资源与敌军隔离、友方炮弹伤害且无爆炸画面、8个爆炸画面上限及音量减半；已纳入第五层组 |
| 第五层光环/性能 | `test_chapter5_boss_auras.gd`、`test_chapter5_aura_schedule.gd`、`test_chapter5_aura_rates.gd`；`report_chapter5_frame_cost.gd`用于密集场景成本观察，记录平均/P95/最慢帧和单位数，旧机器样本不代替本次测量；`report_route_contest_stress.gd`（须 `--headless --fixed-fps 60`）在同一房先后以旧导航与路线网络让双方按固定出兵表持续争夺离红门最近的蓝门，输出每帧逻辑耗时（平均/P95/P99/最慢、超16.6ms帧数）、全图与走廊 A* 次数及累计耗时、堵塞比例与长时间堵塞人数、门前兵力（`CONTEST_ROOMS`、`CONTEST_FRAMES`、`CONTEST_CAPS=敌,我`、`CONTEST_DEBUG` 列出卡顿帧与堵塞成员，`CONTEST_COLD` 跳过换房预载）。2026-10 样本：约50—75名单位时两种导航帧耗时持平，旧导航整场 A* 合计仅数十至三百毫秒；百毫秒级卡顿来自编制首次出场的资源加载，与导航无关，换房黑屏按层预载（`room_warmup.gd`，每层约0.2—0.3秒）后最慢帧降到约15—30ms。`tests/world/test_room_polish.gd` 核对预载名单、第四层换房黑屏显示斜片预载进度 与同层再换房不再等待。当前预载还覆盖战斗模式第三层。`scene/systems/ai_counters.gd` 的诊断钩子默认关闭，探针可用 `enable(true)`、`reset()` 与 `state()` 读取已接入位置的射线次数、A*次数与累计微秒；它不统计全部物理查询，也不直接输出完整帧耗 |
| 导航/队友AI | `python _tools/testing/validation_runner.py squad` 包含共享危险模型（反射友方弹退出威胁名单、炮弹落点风险）、W屋顶无有效输出撤台与重登冷却、八向枪线和反伤体遮挡。碎骨另用 `godot --headless --path . --script res://_tools/tests/actors/test_skull_ai.gd` 核对真实物理帧发弹、八向吸附后三散弹的反伤挡线与误挡负对照、天降储能及安全撤台；此用例未登记在 `squad` 组。其余入口：`test_squad_builds.gd`、`test_caster_laser_ai.gd`、`test_chapter3_ground_routes.gd`、`test_chapter3_platform.gd`、`test_skull_ai.gd`、`test_level_gate_physics.gd`、`test_elevated_target_priority.gd`、`test_pickup_priority.gd`（主控道具预留）。弑君者走位与生存用 `python _tools/diagnostics/run_ai_combat_lab.py --modes kingslayer,duet --label <名>` 前后对照同一组案例与seed，比较受伤、倒地与超时。保留真实物理与身体偏移，不以瞬移/移除碰撞修测试 |
| 隐匿 | `test_stealth_visibility.gd`：敌方完全隐形、可受伤且受伤现身，我方半透明 |
| 开发入口 | `test_dev_room_picker.gd`、`test_chapter4_dev_flow.gd`：实际按钮绑定、跳波和隐藏尾段；断言须读取当前注册表，不沿用旧固定房间数 |

普通进程包装已合并；`run_chapter3_flow.py`、组合压测及AI观测保留专用参数和结果后处理，部分Godot观察脚本仍写 `.godot/` 中间JSON，外部日志不表示脚本内部没有缓存输出。纯预览、截图、素材展台和旧像素对比工具已清退；混合测试仅保留机制、状态和必要的内存图像测量，不保存截图。

普通断言共用 `test_harness.gd` 的计数和带文件路径的失败输出；不重复维护每份测试的同一段 `_check`。新用例按机制命名；重复输入用数据循环，保留存档、物理、确定性与失败不覆盖等行为检查。历史地图坐标/总数属于设计快照，不能冒充通用规则；复杂夹具保留独立入口，不为减少文件数堆成巨型测试。

战役数据报告统一使用 `python _tools/reports/campaign_report.py waves|rooms|difficulty`，支持 `--filter`；`hotspots --pacing <观察JSON>` 必须提供实际记录。解析以现行场景引用及资源数组为准；互斥分支汇总不等于一局总数，静态规模不等于难度平衡。旧种子供应估算已退役，不据历史地图JSON推断当前掉落。

整局资源获取用 `godot --headless --path . --script res://_tools/diagnostics/report_run_economy.gd -- --seeds=30`：隔离档案与银行，按真实路线脚本走完五层并领取全部搜刮，对比新档0级与全收集0—5级、全占领与零占领，本局随机盐按路线种子固定以便复现，输出到 `_artifacts/economy/`。计入搜刮源石锭／效果池／藏品、危机额外藏品、插曲源石锭（按成功计）、老手开局（按固定选项惊喜I与8枚源石锭）与入店藏品币；商店按贪心买效果与藏品，余钱够递增刷新价再加一件效果时刷新，报告花费与通关剩余。不含关内掉落、Boss专属掉落与事件交易，结果是规则账面收支，不代替自然试玩。该报告也不计C014精英击杀：第四层战图每间按波次名册0—3只精英，第五层6—38只。2026-11-08按收益上限模拟（危机0，开局持有C004/C013/C014/C015/C020与复写纸，贪心选路、全占领、插曲每房成功、只进不花）打到博士前商店：C014原为每只必得3枚时，120个种子平均约1090—1330枚、最高约1550枚，第五层单层可达650—1000枚，与玩家反馈的第五层末1200余枚相符；同日调整为C004难图+10%／高难+20%、C014击杀精英75%概率得1枚、C020清房25%概率得5枚后，平均约880—990枚、最高约1100枚，C014全局约贡献60—125枚。经济异常先看局终流水 `slot_N_last_run_ingots.txt` 的来源汇总。

全流程单轮可复现：

```powershell
godot --headless --path . --script res://_tools/tests/world/test_campaign_flow.gd -- --seed=731 --branch=1 --fade
```

可加 `--no-occupation` 对照。此夹具使用真实场景、招募、出口、搜刮和终局控制器，但含开发跳波、加速对白、出口定位及模拟占领，属于流程接通。`seed`控制全局随机源，生产路线仍可能使用时间种子，回放需保留日志中的实际路线快照。使用隔离测试用户目录，检查专项是否会保存档案，避免对玩家真实槽位做破坏性实验。

## 视觉、音频与重建风险

素材重建入口见[素材维护](assets.md)。所有pack/build/rebuild脚本可能写运行PNG、tres、配置或场景；`--qa`是否纯读须查具体实现，尤其 `pack_floor5_assets.py --qa`仍执行打包。`build_effects_json.py --check`只查生成一致性，去掉 `--check`会写配置。`python _tools/data/rebuild_items.py`默认只预演，带 `--apply` 才写道具与掉落资源；不能为了验证重跑全项目生成器覆盖用户地图。

- Python资源一致性：`python _tools/assets/test_squad_asset_consistency.py`；`node _tools/assets/verify_operator_bosses.cjs`。后者需原生源及Node依赖，审计结果写项目外。
- Godot资源/动画：`test_squad_presentation.gd`、`test_operator_boss_assets.gd`、`test_chapter4_animation_resources.gd`、`test_arts_master.gd`。
- 晶簇与编队排序：`python _tools/testing/validation_runner.py chapter5-visual` 使用真实窗口渲染，覆盖敌人、支援和Boss按脚点前后遮挡、移动及第五层房间重入；不能用headless替代。
- `_tools/tests/combat/test_combat_feedback.gd` 检查移动、实发分级、装甲命中、破盾与溢出、治疗、同帧合并、优先级、暂停与换房。可用 `--fixed-fps 30`、`60`、`120` 分别跑它和 `test_pixel_fx.gd`。窗口运行短反馈测试时，在命令结尾用 `--` 加项目外现有目录可保存出手前、释放和收尾三帧。对照阵列只比较图形，兵种释放时序另跑实时测试。
- `_tools/tests/ui/` 下的 `test_menu_motion.gd`、`test_campaign_ui.gd` 和 `test_offscreen_indicators.gd` 分别覆盖菜单快速重开、队伍界面和屏外威胁排序。`_tools/tests/items/test_pickup_notices_camera.gd` 检查拾取反馈，`_tools/tests/world/test_ground_finish.gd` 检查地面材质、连续墙的外露边、深井、两种高台尺寸与编辑器预览，窗口模式另测墙沿和投影像素。
- 真实窗口/合成：`test_chapter4_dragon_path.gd`、`test_pixel_fx.gd`、`test_enemy_projectile_feedback.gd`、`test_window_display.gd`。headless无法代替真实合成、窗口缩放和动态观感；仅在内存中测量，不保存取景图。
- 商店采样验收：`godot --path . --script res://_tools/tests/ui/test_shop_furniture_pixels.gd`；检查碰撞、交互点、Atlas采样防漏色和硬币着色。存钱罐用二倍视口逐半格对照CPU参考，商人、柜台和货架按整格对照。单独渲染商人、柜台及叠放结果，检查柜沿遮挡与上身可见性。headless版明确跳GPU，不能写成像素验收通过。`test_campaign_ui.gd` 核对商铺陈设和交互，`test_event_barks.gd` 核对事件图集分区、物件脚部碰撞、光源和闲话。
- 音乐：`test_campaign_music.gd`验证房型选曲、循环、清单哈希与同曲不重启；主观危险/安全氛围、鼓点残留与接缝仍需实际试听。
- 连锁处决观感：`godot --path . --rendering-method gl_compatibility --script res://_tools/diagnostics/preview_execution_chain.gd` 用真实弑君者与真实敌人逐跳演示狼牙处决与连跳（0.2秒/跳，预览内 0.45× 慢放），只用来确认刀光、瞬移与残影的观感，不代替自然游玩，也不作为机制断言。

## 尚未完成的自然与窗口验收

P1–P5资源池阶段及12条新系列均已有实现，不再按旧计划正文的“未实施”安排重复开发。以下是仍需实际验收的事项，完成一项再按本次证据更新状态：

1. P1救援/引信/诱饵/迷彩与P2藏品/撤收、P3截击/裂伤/转进/接力的自然试玩调参；检查低投入队员职责、高台生存、盒子触发反馈、医疗/救援节奏和负面代价。自动边界用例不证明投入收益合理。
2. P4四种编队的自然交战、含插曲整房流程、窗口视觉与运输/急射反馈。旧交接列“14个槽逐个真实出生”尚未结案；虽有后续大型插曲专项记录，需按当前脚本逐项确认覆盖关系后才能勾销，不能从旧通过总数推定全完成。
3. P5普通奖励的窗口领取/商店购买与自然路线分布：三角色是否仍会饿死、数值/机制实际占比、前置链可达性、前三层稀有度限制。特殊五选一保留原算法。
4. 12新系列的窗口操作和自然平衡：共用高台、交接失败/成功反馈、倒地/离台清理、近战/榴弹/子弹边界、援军范围与死亡结算；专项通过不代替手感确认。
5. 正式五层连续自然游玩（含第五层十一房与博士关底）：不同路线压力、补给/经济/效果链、三人构筑、AI救援/卡墙/残局、Boss难度与最终通关。编译通过、跳波接通、自然通关分别报告。
6. 第五层尚无自然AI托管观察或手动完整验收：剑雨连绵/杀戮天使的拉锯攻坚，各战斗类型的完整试玩，追猎/空战/拥堵/强构筑首波占门速度；记录通关时间、损血、夺回次数、同屏数、队列、最慢帧及实际掉落/源石锭路线。难图/高难开阔率偏高的旧设计风险需试玩判断，不能仅因缩图通过校验就关闭。
7. 第五层二番战！龙门近卫局！B1无开场驻军，可能被首批援军过早占领并压制其后波V槽；运输完全堵死后“清障再撤离”未构造完整验证；精英自爆虫15移速使X编队行军偏慢；弑君者对空尚未设计。玩家队友AI不主动清障，主要由双方人形编队处理或玩家手动清障。
8. 第五层动态装饰长期稳定性、晶簇上半淡化/遮挡在多站位的观感、Boss集团高密度自然战斗及光环同屏开销仍待观察。第五层十一房路线只做了流程与保底回归，安全房/事件房的手感、删波后各层节奏与Boss场地的实际走位尚未自然试玩；博士关底只完成机制与流程回归。
9. 博士关底尚无自然试玩：七波人数、价格／冷却／回费初值、空降时长、战术评分权重与情报解锁节奏都是工程初值；需记录通关时间、博士费用曲线、各计划触发次数、同屏人数与最慢帧，并核对百夫长与双Boss叠加时的平衡。HUD已完成五态静态截图、情报0—4显隐、气泡撤回、960／1152／1600宽视口布局及血条像素对照（人物不遮挡血条）；长战斗中的战场遮挡仍未验收；接管插曲90秒时长与保底位置未试玩。友军百夫长的地火、回旋斩与三道旋风（含裹挟）只做过无头探针确认施放与带走敌人，伤害、冷却与旋风观感未试玩；我方萨卡兹术士激光伤害按单跳0.4倍攻击力的工程初值。博士部署Boss集团落地时仍有单帧尖峰，尚未做跨帧创建预算；关闭友方炮击爆炸并限制同屏爆炸不表示CPU瓶颈已关闭。可用 `CHAPTER5_ONLY=boss`、`CHAPTER5_DOCTOR=rich`、`CHAPTER5_BENCH_FRAMES=2400`、`CHAPTER5_BENCH_WAVES=3` 配合 `--headless --fixed-fps 60` 重跑帧耗工具；本轮样本峰值81名演员、P95约21毫秒、最慢约378毫秒（同时有其他回归进程，不能作独占机器的前后提升对比）。更高密度与窗口GPU开销仍需实测；同胞III／余烬行军III／夺冕III／感召II无藏品构筑的自然通关平衡仍待复验。
10. 战斗模式第二层不灭旗帜尚无自然试玩：终局并波、精英比例、持旗者生命与强化强度（站立时10层、跪地后6层及2.5秒间隔、扶旗状态15秒衰减与恢复）都是工程初值，需记录通关时间、各持旗者存活时长、敌方平均叠层与队伍倒地次数，并与百夫长房对比难度。持旗者图集的显示大小、旗杆对位、跪地后旗面循环与交接显隐只经过无头检查，未在编辑器中目视验收；C037断旗的吸引范围与冲击手感、第五层萨卡兹旗帜事件与博士战开场战旗60秒的实际作用均未试玩。

## 当前实现缺口

- 效果停用开关：`scene/items/effect_pool_engine.gd` 的 `_offered_row()` 仅在未开放Lv4时过滤 `pool_enabled=false`，第四层起会绕过该开关。现有停用项仅米莎骨肉三级，正式奖励池还受角色资格过滤，尚不能据此认定玩家会抽到；后续停用现有角色效果或开放米莎候选前，应补独立过滤及跨层回归。效果表的启用列仍是维护入口，不以此缺口反改表值。
- 战斗模式第三层行军提示：`scene/squad/mainline_squad.gd` 的 `_shows_march_order()` 仅识别 `chapter4_`／`chapter5_`，`layer3_*` 门战虽有援军及行军指令逻辑，队伍HUD尚未显示该行提示；需补第三层识别与实际界面回归。

## 保留待核实的旧风险

- 四层旧自然AI样本中，弑君者 `floor1_0/skull_platform`构筑反向频率超过阈值；旧测试最长卡墙较短也不能抹掉这一失败。需要用当前AI和相同场景重新观察，别直接放宽阈值。
- 绕过标题等待契约、让剧情跨标题结束可能触发旧冻结快照覆盖；正式路线未复现不等于API边界已验证安全。
- 旧事件流程退出曾报告两资源残留，第四层战场/固定场景也有类似退出告警；第五层已对音频播放器收尾做过修正，但不能据此认为旧四层问题全部消失。专项重跑后按当前日志结案。
- 旧 `test_dev_room_picker`、`test_chapter4_dev_flow`曾因房间数/标签断言过时失败，较新的章节文档又记录通过；当前断言和当前注册表需重新核对，不能无条件称仍失败或已无风险。
- 高台、缓存、同帧入组/释放、弱引用、共享Resource污染、延迟出兵和取消后掉落都是新增内容必查边界；性能优化必须保留规则等价性。无错误退出、流程胜利与自然平衡是不同证据。
- 旧整理记录曾出现已退役文件被外部流程重写，来源未明；若再现先看Git状态及 `check_retired_paths.py`，不要直接全量暂存。`rebuild_items.py`与Godot重存资源还曾因uid/字段顺序漂移，应用生成结果前须看差异，不能为测试抹掉uid。

博士关底HUD复测：碎骨持有扩容II时实际储能上限为5；无存档试玩中保持博士自主部署、队友托管并设置队员无敌，运行45秒，核对队伍面板、两行阵型、波次、博士血条/名册/费用/对白与右上货币边界。波次跟随队伍面板底边，博士区按队伍实际宽度及货币保留区缩放；情报4另做完整显示验收。此项只证明战斗中的布局，不代表自然通关或平衡验收。

新增效果定向回归：`python _tools/testing/validation_runner.py effects test_armor_effects test_w_soul`，覆盖尖锋的归零阈值、实际防御转移与换房清零，行刑与血刃／连锁处决（处决后存活目标破防清零，当刀击杀保留给击杀回调；连锁每跳按首跳伤害逐跳75%衰减并叠加本跳目标破防层数，逐跳间隔与“倒地即中断”由 `test_kingslayer_overhaul` 覆盖），主控卡肉（暴击轻停、处决重停、非主控与未受理伤害不停帧、结束时原样还原时间倍率）由 `test_hit_stop` 覆盖，穿心的破防条件及爆炸魂灵附伤。

效果负面定向回归：`python _tools/testing/validation_runner.py effects test_effect_downsides test_bounty_lifetime`，核对套娃引爆延后、震荡盒子减伤、暗杀与裂伤条件减伤、重炮充能、优势枪位射速，以及赏金增量掉落寿命与III取消负面。

新增构筑回归：`python _tools/testing/validation_runner.py effects test_w_energy_ricochet test_kingslayer_backstab_night test_skull_dodge_share test_party_damage_quantization test_w_soul`，覆盖满储计时与普攻、房间击杀叠层、弹射条件与弹道、背刺与隐匿夺取、技能闪避相加（迷彩＋身法＋战斗头脑，封顶100%）与奉还、连心双向分担（W／弑君者分别与存活碎骨分担，碎骨与存活队友共同分担）及我方受伤半点取整。敌方精英原始伤害与我方受击取整分别核对。
