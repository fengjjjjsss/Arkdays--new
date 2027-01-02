# 素材、来源与重建

本页维护现行素材入口、用户视觉约束和重建边界。运行资源在 `scene/`、`resources/`；原画、参考、提示词与来源副本在带 `.gdignore` 的 `art_source/`，不进入运行包。玩法见[玩法维护](gameplay.md)，效果实现见[效果维护](effects.md)，验证口径见[验证](validation.md)。机器清单保存逐帧裁切、输入输出 SHA256、来源和采样参数，不用旧阶段报告推断当前资源。

## 通用约束与地图保护

- 保留用户指定最终源图；从高分辨率源重新切帧，不能放大旧低分辨率运行图冒充重建。最近邻采样、无损导入、无 mipmap、无导入尺寸上限；像素角色通常使用二值 alpha 和角色共享色板。画布大小不等于世界体型，改美术不能顺带改碰撞、射程和镜头。
- 原动作不存在时明确标记派生、镜像、保持帧或程序骨骼动作，不能宣称原生独立动作。深浅底逐帧与动态预览均需检查；颜色数、帧数通过不证明方向、步态或手感正确。
- 事件美术优先复用已有角色、军用家具和藏品，沿用世界像素采样；受伤少女复用罗德岛术师受伤动作。UI、剧情、道具名称保持。
- 用户编辑的场景是地图真源。第三层 `scene/chapter3/chapter3_heart.tscn` 现为六高台，`docs/chapter3_design.json` 是初版设计，heart 仍是旧四台，波次也与运行资源不符，只供 `test_chapter3_flow.gd` 读房间链、`test_chapter3_drop_profiles.gd` 读敌人名册；旧种子工具和整章场景重建入口已清退，仅保留 `_tools/data/chapter3_geometry.py`、`floor2_geometry.py` 的通用函数供挑战图校验使用。不得用历史种子覆盖现行地图。
- 第四层旧地图配方和烘焙链已退役；检查点、墙、门和高台以保存场景为准。第五层布局构建还会经过 `_tools/data/chapter5_map_scaling.py` 的缩放及 `FIXES`，不能把原任务坐标当现行场景直接重写。
- 所有 pack/build/rebuild 默认视为写资源操作，运行前检查脚本参数、Git差异及目标；本页列入口不表示每次维护都要执行。预览、GIF、PCM、日志写 `D:/myproject/_artifacts/<topic>/`。旧图标生成器仍写已迁移的目录，不能直接运行来重建现行图标；具体差异见下表。
- 移动前跑 `audit_paths.py`；场景改名另跑 `audit_derived_names.py`；清退前跑 `report_orphans.py` 并人工查动态路径。`art_source` 文件系统字符串不一定被 `res://` 路径审计覆盖。

## 角色与各层素材

| 范围 | 现行源与运行输出 | 重建入口／来源记录 |
|---|---|---|
| 第一层瓦片、敌人与庞贝 | 瓦片沿用 `resources/texture/tiles_basic.png`、`tiles_dynamic.png`；敌人源图在 `art_source/generated/floor1/`，输出 `resources/texture/floor1/` 与 `resources/animation/floor1/` | `_tools/assets/pack_floor1_enemies.py`；[提示词与来源](../art_source/generated/floor1/source.json)、[逐帧打包清单](../art_source/generated/floor1/pack_manifest.json)。庞贝特效仍由 PixelFx 与 Boss 脚本维护 |
| 战斗模式第一层卡普阿 | ImageGen [源图](../art_source/generated/floor1/rabid_hound_promax_imagegen.png)、[提示词](../art_source/generated/floor1/rabid_hound_promax_prompt.txt)与[逐帧打包清单](../art_source/generated/floor1/rabid_hound_promax_manifest.json)；运行资源为 [图集](../resources/texture/floor1/rabid_hound_promax.png)和 [SpriteFrames](../resources/animation/floor1/rabid_hound_promax_frames.tres) | `python _tools/assets/pack_rabid_hound_promax.py`；左向奔跑、扑食、撕咬、后跳与倒地各六帧。320×256格，脚锚(160,176)，显示倍率0.25；AnimatedSprite2D 居中时用 `offset = Vector2(0, -48)` 对齐地面。侧向动作由猎犬Boss脚本按朝向翻转 |
| 米莎 | 用户参考图 `art_source/references/floor5/misha/reference.jpg`；Q版像素源图在 `art_source/generated/floor5/misha/*_pixel.png`（提示词见 `pixel_animations.json`），同目录普通比例图只作设定参考。输出 `resources/texture/squad/misha.png`、`resources/animation/squad/misha_frames.tres` | `_tools/assets/pack_misha_assets.py`；[打包清单](../art_source/generated/floor5/misha/pack_manifest.json)。源图为白底放大图，脚本抠底并中值采样到58px身高（W为64px）。头与围巾按方向共用一帧；左右行走的腿是脚本重画的派生动作，远腿压暗，源图迈步看不出两腿交叉；举炮、救援裁短躯干以对齐头身比，救援必须矮于站姿；三个侧向动作只有朝右，运行时翻转。榴弹炮由米莎举炮帧手部定位，复用碎骨的独立炮图 |
| W／弑君者 | `art_source/sources/w_move_source.png`、`kingslayer_move_source.png`、用户新版 `kingslayer_attack_source.png`、旧翻滚 `kingslayer_source.png`；修复行走/站姿在 `art_source/generated/squad/`。输出 `resources/texture/squad/`、`resources/animation/squad/` | `_tools/assets/pack_squad_assets.py`，可 `--only kingslayer`；[队伍源清单](../art_source/sources/squad_assets.json)、[运行清单](squad_asset_manifest.json) |
| 碎骨 | `art_source/generated/squad/skull_side.png` 与 `skull_five.png` 是确认的右侧身和五点钟待机稿。ImageGen 补齐 `skull_poses.png`（空手与背面）、`skull_steps.png`（侧向）、`skull_depth.png`（纵向和倒地）。原参考图保留在 `art_source/references/squad/` | `python _tools/assets/pack_skull_walk.py` 调用 `pack_skull_atlas.cjs`，需要 Node.js 与 sharp（和干员 Boss 共用 NODE_PATH），同步图集、头像、动作和源清单。左右镜像，向下用五点钟，背面单独绘制。平持用带炮帧，瞄准、抬炮和挥刀切到相同步相的空手帧，炮身由脚本旋转，背向时可被披风遮挡。终局抱弹只用空手帧。倒地四帧，队员用时 0.5 秒，Boss 用时 0.25 秒。复核用 `python _tools/assets/test_squad_asset_consistency.py`。 |
| 第二层整合敌人／切尔诺伯格地形 | `art_source/sources/reunion_source_v2.png`、`chernobog_source.png`；`art_source/references/floor2/`。输出 `resources/texture/floor2/`、`resources/animation/reunion/` | `_tools/assets/floor2_assets.py`（先读调用方式；会写资源/下载参考），[资产清单](floor2_asset_manifest.json)、[参考来源](../art_source/references/floor2/sources.json)。碎骨通过现行队伍打包器从独立源图重建 |
| 战斗模式第三层小车 | `art_source/generated/battle_layer3/` 中的三张 ImageGen 源图，依据用户提供的近卫、治疗、自爆参考图生成；运行贴图在 `resources/texture/floor3/` | 用 `python _tools/assets/pack_layer3_carts.py` 直接裁切源图并以最近邻打包成96px帧，统一脚线84，运行倍率1/3；每种小车附三帧倒塌与火花 |
| 第三层九敌、荒原瓦片与装饰 | `art_source/generated/floor3/*_imagegen.png` 与 `art_source/references/floor3/`；输出 `resources/texture/floor3/`、sarkaz/drone 动画。敌人128px透明格、最多96色，显示倍率0.25维持世界体型；萨卡兹四帧行走按头肩配准、共用一个脚锚，不再逐帧按下半身定位（盾、炮架、长兵器会拉偏） | `_tools/assets/pack_chapter3_assets.py`；`floor3_assets.py --qa-reference`、`--qa` 是审计，`--tiles`写瓦片（R1崖壁八槽每格自带深描边、亮顶沿和4px立面）；`pack_floor3_decor.py`重建16px四帧邻接装饰；[章三清单](chapter3_asset_manifest.json)、像素指标由工具生成至项目外 _artifacts/floor3_assets/sprite_metrics.json |
| 百夫长 | `art_source/generated/floor3/centurion_imagegen.png`；输出 `resources/texture/floor3/centurion.png`、`centurion_phase3.png`及sarkaz动画 | `_tools/assets/pack_centurion_assets.py`、`build_centurion_phase3.py`；[来源清单](centurion_asset_manifest.json)、[原始提示词](../art_source/generated/floor3/centurion_prompt.txt)。参照真实 `enemy_1501_demonk` 重绘；三阶段红剑直接换图集，不能重新叠剑火；四向两帧行走的第二帧按头肩配准到第一帧。图集第0行保持原16帧；第1行由 `refine_enemy_sprites.py --only centurion` 生成四向各8帧行走（两接触帧之间补下沉与交叉步）和8帧插剑呼吸待机（只动头肩，脚与剑不动），静止即播 `idle`。重打包顺序：`pack_centurion_assets.py` → 删除 `art_source/sources/enemy_hd/floor3/centurion.png` → `refine --only centurion` → `build_centurion_phase3.py` |
| “冠军”穿刺手／气流与火星 | 用户绘制 `art_source/generated/floor3/sarkaz_piercer_actions.png`（4×4，96×88格，只有侧面行走）与 `sarkaz_piercer_fx.png`（4×2，64×64格：气流朝上、火星朝右）；输出 `resources/texture/floor3/sarkaz_piercer*.png` 与对应sarkaz动画 | `_tools/assets/pack_piercer_assets.py`：只校验格子尺寸、硬边透明与非空格后原样复制，并生成SpriteFrames，不重绘、不缩放；穿刺手以0.8倍显示，朝左时水平翻转 |
| 萨卡兹哨兵／最后的哨兵／战旗 | 用户绘制 `art_source/generated/floor3/sarkaz_sentinel_actions.png`、`sarkaz_last_sentinel_actions.png`（4×4，96×88格）与 `sarkaz_sentinel_banner.png`（4×1）；输出 `resources/texture/floor3/sarkaz_*sentinel*.png` 与对应sarkaz动画 | `_tools/assets/pack_sentinel_assets.py`：只校验格子尺寸、硬边透明与非空格后原样复制，并生成SpriteFrames，不重绘、不缩放；游戏内以0.8倍显示（持旗者脚本与战旗节点各自设定；C037断旗的战旗另按0.465倍缩回原大小） |
| 第四层龙门瓦片 | `art_source/references/floor4/tiles/` 图9/10与 `palette.json`；输出 `resources/texture/floor4/` 与 `resources/floor4_tileset.tres` | `_tools/assets/pack_floor4_tiles.py`。16px网格、33色冷灰蓝绿，少量暖色灯。动态4格动画只选每行首格；战场红蓝门实际复用前三层16×32红门，蓝门换色 |
| 第四层军警／载具／预备干员／黑蓑 | 用户照片 `art_source/references/floor4/enemies/reference_01.jpg`–`08.jpg`；透明派生在 `art_source/generated/floor4/enemies/`。输出 `resources/texture/floor4/enemies/`、`resources/animation/floor4/` | `_tools/assets/pack_floor4_enemies.py`，`--validate-generated`只预检，`--only <角色>`定向打包；[逐帧清单](../art_source/references/floor4/enemies/manifest.json)。默认缺透明源报错，`--legacy-jpeg`仅显式旧诊断 |
| 法术大师A2 | `art_source/references/floor4/enemies/arts_master/reference.jpg`、同目录 `source.json`，生成源 `art_source/generated/floor4/enemies/arts_master.png`；运行256px帧（4倍密度，显示倍率0.25），源格缩为30世界px、机体约25px，脚线不变 | `_tools/assets/pack_arts_master.py`；据PRTS/敌人情报外观参考重绘的像素版本，非原作战斗帧提取 |
| 陈／星熊 | 用户最终图 `art_source/references/floor4/bosses/boss_chen.png`、`boss_hoshiguma.png`；上下攻与步态派生在 `art_source/generated/floor4/bosses/`。输出 `resources/texture/floor4/bosses/`、floor4 SpriteFrames | `_tools/assets/pack_floor4_bosses.py`；[清单](../art_source/references/floor4/bosses/manifest.json)。默认必须有四张上下攻击补图；`--source-only`会生成不完整基础资源，不能用于正式重建 |
| 第五层荒地、堡垒、迫击炮与精英载具 | `art_source/generated/floor5/tiles/`、`enemies/`；输出floor5纹理、动画、瓦片与11张固定地图使用资源 | `_tools/assets/pack_floor5_assets.py --qa`；[完整提示词和来源](../art_source/generated/floor5/source.json)、[打包清单](../art_source/generated/floor5/pack_manifest.json)。源图实际格线不规整，必须按对象裁切，不能机械等分。墙行（砂岩/钢/甲板立面与厚墙顶）在调色板锁定后加块面描边并吸回同一调色板，地面色不变；瓦片集第3源为门叶预览（替代0红、1蓝），只放在 DynamicMapDetails，运行时由门组擦除换成真门；`platform_preview.png`由 `godot --headless --path . --script res://_tools/assets/bake_platform_preview.gd` 从实机台体生成，更新后再运行第五层打包脚本记录摘要。它是32×32的空台贴图，挂在各 HighPlatform 的 EditorPreview 子节点，运行时隐藏。精英车机残骸由 `_tools/assets/pack_elite_wrecks.py` 从精英待机帧烘焙到 `resources/texture/floor5/props/wreck_elite_*.png`，192x128画布按0.25缩放后与48x32碰撞足迹等大，火焰与浓烟由 `destructible_wreck.gd` 运行时绘制 |
| 能天使／艾雅法拉／德克萨斯／安洁莉娜 | `art_source/sources/operator_bosses/<角色>/` 的原生skel/atlas/png/source.json；输出 `resources/texture/operator_bosses/<角色>/`、`resources/animation/operator_bosses/` | `node _tools/assets/pack_operator_bosses.cjs`；首次采集才用 `--ingest`，仅移动用 `--only-move`；[源清单](../art_source/sources/operator_bosses/manifest.json)。依赖Playwright、sharp、Chrome |
| 博士五态HUD半身像 | 猎杀态由用户确认姿势、镜像、下裁切与色块简化；其余四态按同风格和用户草图重绘，源图 `art_source/generated/floor5/doctor/<态势>.png`，运行 `resources/texture/floor5/doctor_<态势>.png` | `godot --headless --path . --script res://_tools/assets/pack_doctor_portrait.gd`；[来源与提示词](../art_source/generated/floor5/doctor/source.json)。先按0.5阈值裁透明边，再最近邻适配180×104px与二值透明；宽姿势按宽度收放并底部对齐。五态全部使用独立纹理，人物上移4px，生命条始终绘于衣服前方 |
| 结局后开始界面 | `python _tools/assets/pack_title_dusk.py` 把W现行待机帧切成部件重摆侧坐（派生动作，非原生），腿部按用户标注截图在源像素上重绘并保留黑色边界；米莎身旁的小兵直接使用现有death倒地帧定格，输出 `resources/texture/title/` 立绘与风力遮罩；弑君者用原待机帧不改；残骸、结晶与地面复用第五层素材，风动由 `scene/ui/title_wind.gdshader` 驱动 |
| 终局耳鸣 | `python _tools/assets/build_finale_tinnitus.py` 合成的循环高频音 `resources/audio/finale_tinnitus.wav`，无第三方素材 |
| 博士站姿 | 终局房使用，用户按提示词生成的Q版立绘，源图 `art_source/generated/floor5/doctor/standing.webp`，提示词见同目录 `source.json`，`python _tools/assets/pack_doctor_standing.py` 生成 `resources/texture/floor5/doctor_standing.png` |

W与弑君者本体约64px，128px画布、脚锚(64,96)、每人最多96色，世界基准高23.4px。碎骨按64px逻辑高度采样，横向沿用样稿的1.16倍，整套图集共用最多96色，保留384px格、288纹素基准高和脚锚(192,320)。W与弑君者的四向独立站姿来自 `standing.png`；W衣发摆动及呼吸锁脚，移动不叠待机。弑君者的移动和翻滚各有动作，攻击8帧按行顺序完成一次挥刀。角色图集只含身体与武器，刀光由独立动作层播放。W无独立开火动作。头像由 `scene/ui/squad_portraits.gd` 统一裁取上半身：W与弑君者读取现行 `idle_down` 首帧；碎骨读取 `resources/texture/squad/skull_standing.png`，由碎骨打包器从五点钟待机底图生成，重建时须同步。

弑君者早期露脸派生源保留 `art_source/sources/kingslayer_front_edit_source.png`。原提示词的长期视觉约束为：保持黑兜帽、红橙头发、深色口罩及原轮廓，仅挪额发/口罩上沿，正面露出小幅肤色眼窗，两枚分离深色豆眼四周有肤色，不能把眼点画在刘海或口罩上；不画写实大眼、白眼球或新头型。旧32px阶段的局部补丁不是现行64px角色整套重建入口。

罗德岛狙击／术师行走用 `reference_08_walk.png`：上身八帧保持一致、下肢补短腿黑靴后按腿周期重排；攻击/倒地仍取原图。两者376px画布（原256px布局×1.4625，显示0.25、脚锚下移47纹素）、96色；五发色只改头发遮罩，审定的头发/脸部窗口按256px坐标书写、随画布换算。黑蓑上下突刺只取照片5，侧刺第4/5帧明确复用保持姿态；不得用照片7横向示意替代上下动作。装甲车裁切须排除邻车车头；直升机384px画布、200px源机身，运行缩放0.25维持约50px。

清晰度基准：敌人图集以每世界像素4纹素（显示倍率0.25）为现行最高密度，新增或重做的敌人按此密度出图，不再降采样。`pack_floor4_enemies.py` 的 `HD_ASSETS` 给军警（232px格）、黑蓑（416px格，Boss脚本以 `TEXTURE_DENSITY` 除回）与罗德岛狙击／术师按此密度打包，第五层军警炮兵同为232px格；四名干员Boss由 `pack_operator_bosses.cjs`（`NODE_PATH` 指向项目外安装的Playwright与sharp，调用本机Chrome）渲染为352px格，`verify_operator_bosses.cjs` 读取清单中的格宽审计。`python _tools/assets/refine_enemy_sprites.py [--only rhodes heli car centurion]` 在此密度下重建几组动作：罗德岛近战／重装的侧向行走依据 reference_08.png 各自的攻击首帧重绘，源图为 art_source/generated/floor4/enemies/rhodes_shield_walk.png（上近战、下重装，每行四姿势），打包时下段纵向压至0.88、保持上身原倍率，按头盔中心与脚线配准；攻击与受伤仍从原图裁切，盾按中性灰盾面识别：近战缩为0.6倍小盾（原盾遮住的躯干窄条用相邻装甲色补齐），重装放宽1.3倍、加高1.15倍，并整体大约一成，二者一眼可分；320px格、脚锚下移56纹素。直升机待机、移动、攻击共用一架侧视机身，主旋翼为半透明转盘加四片频闪桨叶（每帧33.75°，8帧3/4圈无缝循环，16fps），尾桨同步转动，攻击叠原图枪口焰，坠毁沿用原图；装甲车（含第五层精英）全部帧由同一车身生成，384px格，轮毂三辐条每帧转45°，悬挂起伏0.5–1世界px，原图尘土按车尾、炮口焰与烟按炮管口贴回，开火前两帧炮塔后坐。直升机与百夫长首次运行把原图快照到 `art_source/sources/enemy_hd/`，之后从快照重建；重跑其旧打包器后先删对应快照。

陈/星熊468px画布（原256px布局×1.83，审定的陈正面修补坐标经 `k()` 换算）、本体117纹素、脚锚(234,292)、统一96色；运行缩放0.25，世界体型29.25px。陈只保留单马尾，星熊上攻保留用户确认的单角；陈右走是镜像，星熊左右走分别提取。没有独立斜向攻击，不得复制改名冒充。上下补攻为生成派生动作。四名干员Boss为352px画布、根锚(176,263)、待机本体117纹素（运行时 `SOURCE_BODY_HEIGHT` 换算回世界体型），左右五动作各8帧；原生无Move的三人用骨骼重编行走，安洁莉娜骑杖飞行。非倒地动作腿段最近邻压缩到0.8、脚锚不动；四人头部骨骼及其发饰子树统一放大1.25倍，保留原身体倍率，世界待机体型接近陈，输出作sigma 0.35轻度锐化并维持二值透明。打包和像素审计可用 `OPERATOR_BOSS_PREVIEW` 指向项目外预览目录；外观参数改变须全动作重建。能天使技能为明确自编持枪动作，非原版过载模式还原。

罗德岛特种I与II以罗德岛预备近战的头盔、白面罩和护甲为参考，由 ImageGen 重画持械角色。两套源图在 `art_source/generated/floor5/rhodes_specialist_*_imagegen.png`。每套含4帧行走、2帧攻击、2帧倒地，按160px格、脚线136、四倍密度和最多96色打包到 `resources/texture/floor5/enemies/`，按各自发射帧校准枪口。橙色炮口是冲击炮，青色卷索器是钩索枪。 独立钩头按枪口爪形重画为黑铁贴图，源图为 `art_source/generated/floor5/rhodes_grapple_head_imagegen.png`，运行图为 `resources/texture/floor5/projectiles/rhodes_grapple_head.png`。运行图32×22纹素、二值透明、32色，四倍密度显示；绳索的短细纹沿直线绘制。

第五层以第一层低噪像素地面为主要参考，低饱和大色块、规整矩形工事、少碎屑，不用满地颗粒与破边；晶簇允许不规则高耸。敌方军警炮兵保持白灰头盔、黑甲蓝肩灯；我方整合运动炮兵由 `_tools/assets/build_reunion_mortar.py` 复用32px小兵身体并替换持炮动作，输出 `resources/texture/floor2/reunion_mortar.png` 与整合运动动画，两个友方炮兵配置共用；余烬行军的三名暴徒复用第二层 `reunion_rioter_frames.tres`，配置为 `support_rioter.tres`，原生32px缩放1.0；重装位复用第三层黑甲大盾兵 `enemy_sarkaz_shieldman_frames.tres`，援军配置 `support_defender.tres` 使用0.25缩放，保持原生128px画布的世界像素尺度；精英载具沿用原型动作加暗红识别条。源图保留，运行二值透明、统一脚锚与尺度；动态稳定性和晶簇遮挡仍待长时间实机查看。

首层敌人采用用户指定的中等细节像素风格，保留分层甲壳与晶体，减少碎纹和密集尖刺；庞贝背负带岩石突起的焦黑巨壳，橙黄熔岩沿螺旋壳纹和分岔沟槽蔓延。源图由 ImageGen 重绘三帧移动及死亡表现，并非提取原生动作。普通128px格、脚线88，庞贝256px格、脚线176，基础显示比例为0.25。庞贝本体额外乘1.5，第一层普通与精英自爆虫本体额外乘1.4，精英继续叠加精英比例。奖励虫与精英复用对应新图。每张图集最多96色，最近邻采样、二值透明。自爆特效只将既有爆炸图按4倍密度打包，保持原显示范围。旧 `animation/enemy/` 与旧纹理继续供二、五层既有配置使用；不要覆盖旧图或给二层继承的普通场景直接设置0.25缩放。庞贝射击下缩使用初始化后的稳定倍率，暖色呼吸减弱染色以保留熔岩层次。

## 道具、藏品、家具与特效

战斗短反馈由 `scene/effects/combat_feedback.gd` 在房间像素层合批绘制。枪火和炮焰分别从枪口分叉和翻卷，米莎支援另有一股后上方的烟。术士出手时短晶向掌心收拢，命中时主晶逆来弹方向崩开。普通近战、猎狗咬击和身体碰撞分别使用短刃、错齿和挤开的尘脚。轻重切口、装甲跳弹、盾面回弹与破裂、治疗上升分别选帧。同源同方向的密集火花合并，最多同时显示32组，其中8组留给高优先级反馈。暂停和换房仍由房间管理。

`scene/effects/strike_art.gd` 以最近邻采样逐帧图集。弑君者普通月牙为暖橙与米白，强化与处决为红色。处决两刀在目标世界位置交会，第二刀延迟0.07秒。普通刃命中时在首个受理伤害的目标处留一枚短屑。旋转刀圈的三道刃交替露出亮面。突刺前移量、长度和半宽与判定共用 `SquadActor.thrust_dimensions()`，向上时将远尾放在身体后方。碎骨用黑芯和细紫边，队员和首领沿用各自挥扫时钟和武器挂点。近战起手到收势只旋转炮身与刺刀，身体保持原画比例和朝向。队员移动时仍逐帧换步，首领冲刺保留蓄力下蹲和前倾。第四层共用斩击仍由 `chapter4_slash_fx.gd` 锁定方向与出手位置。已有独立刀光的挥击不再叠加通用短刃。

道具震荡弹的青白压力浪由 `shockwave_fx.gd` 播放。起手连续推进至45%半径，再扩至实际范围并收尾，伤害仍在拾取时一次结算。滞缓的内拖蓝楔与静默的双层断面共用 `strike_fields.gd`，两种持续场的细边均烘在图集内，按真实半径缩放。起手、维持与消散分别取帧，禁攻归属和范围检测仍由领域维护。通用灰白尘浪是另一套独立预设。

碎骨的榴弹用 `resources/animation/fx/skull_grenade_frames.tres`。新增的起爆裂口、上冲火芯和余烬来自 `strike_grenade.png`，中间三格直接引用 `explosion_fx.png` 上的原卷火，总长0.625秒。W 妙妙枪借用的榴弹及其余旧动画调用方仍读 `explosion_frames.tres`。

`scene/world/ground_finish.gd` 按格生成地面遮罩，硬地和沙面分别叠加刮痕与风纹。砌块按相邻格露出的边绘制受光棱和立面，已有立绘的护栏和工事只加强棱边。定向图案、深井、第五层独立墙脚投影和碰撞导航保持原样。高台按尺寸共享带黄黑警戒线的钢板和支架底图，四角灯随占用切换，落影随台体销毁。

`scene/ui/menu_motion.gd` 统一菜单的滑入、换页和退出。面板默认用0.15秒滑入18像素，受容器布局约束时轻微展开，全屏遮罩只淡入。切页用0.11秒，退出用0.085秒淡出并立即释放输入。

| 类别 | 入口与保护规则 |
|---|---|
| 即时道具图标 | 现行独立图标在 `resources/pickups/icons/`，原图集切片在 `resources/pickups/atlas/`，由 `_tools/data/rebuild_items.py` 写入道具引用（默认只预演，`--apply` 才写资源）。`_tools/assets/pickup_icons.py` 与 `floor3_icons.py` 的 `OUT_DIR` 仍为已迁移的 `resources/texture/icons/`，不会自动同步现行引用；使用前须先修正生成目标，不能直接运行当作正式重建。16px、安全边距、硬边alpha、闭合深色描边，轮廓先于换色；不要手改生成PNG/掉落tres。`rebuild_items.py`的 `DROP_PROFILES`只管理对应旧章配置，不覆盖第四层独立小池。紧急增援信标、战术电池与藏品C044、C045的专属图标由 `_tools/assets/pack_split_icons.py` 绘制；每件道具与启用藏品的图标不得重复 |
| 藏品 | 运行 `resources/texture/collectibles/`，定义 `resources/config/collectibles.json`；参考/生成在 `art_source/references/collectibles/`、`art_source/generated/collectibles/`。打包入口 `pack_collectible_expansion.py`、`pack_rescue_collectibles.py`（C046/47）、`pack_p2_collectibles.py`（C048–54）、`pack_pickup_collectibles.py`（C055–57）、`pack_crisis_collectibles.py`（赤霄·鞘）、`pack_ordinary_collectibles.py`（般若之角及C074–81）；各生成JSON保留提示词/源哈希。只更新对应图集，不覆盖既有C001等资源 |
| W小丑盒 | `art_source/generated/floor3/w_clown_box_imagegen.png` → `_tools/assets/pack_w_clown_box.py`。四状态外观与白烟双层冲击波保持，不能换成普通橙色爆炸 |
| 商人/家具 | `art_source/generated/shop/`；运行 `resources/texture/shop/` 的 `big_bob.png`、`shop_counter.tres`、`shop_shelf.tres`、`piggy_bank.tres`；`scene/ui/big_bob_merchant.gd`绑定 `scene/effects/shaders/shop_furniture.gdshader`，不生成替代位图。大鲍勃与柜台、货架每格1世界单位，盔甲混入65%覆盖色。存钱罐和交换商兜帽每格0.5世界单位，罐身混入38%覆盖色，罐顶硬币用暖金色。保留28色、硬边alpha和Atlas region半纹素夹边；大鲍勃按44×47世界单位绘制，画面下移8单位，由柜台后沿遮住下半身。存钱罐按28×26世界单位绘制。保留碰撞和交互点，不建议把像素格调粗到2 |
| 行军摊位与事件陈设 | 内置 ImageGen 生成两张透明图集 `resources/texture/shop/field_stalls.png`、`resources/texture/shop/field_displays.png`，每张源图直接作运行页。`scene/events/field_stall_art.gd` 按独立区域取景，新增图集使用 `field_ink` 混合格心与覆盖色，保留世界像素网格和硬边透明。商店挂在货架，事件地布与电缆挂在地面层，均不增加碰撞。新增事件陈设时保留物件脚锚、分支身份及原有角色和藏品图标 |
| 旋盾／剑气 | 用户六帧原图在 `art_source/references/floor4/fx/`，派生在 `art_source/generated/floor4/`；`pack_chapter4_boss_effects.py`生成floor4/fx图集及动画。旋盾64px/32色、剑气160×64/47色；未采用被拒绝龙形稿。剑气按单帧region映射、整组透明合成，避免网格重叠加深 |
| 敌弹 | `_tools/assets/pack_chapter4_projectiles.py`从现行动作图提取；运行 `scene/chapter4/chapter4_weapon.gd`按真实枪口及演员变换发射，不能用整页Atlas UV代替帧region |
| 战斗逐帧图集 | [分镜源图与提示词](../art_source/generated/strike_art/source.json)和 `_tools/assets/strike_*_poses.py` 维护关键帧、像素簇与挂点。`python _tools/assets/pack_strike_art.py` 生成 `resources/fx/strike_*.png` 七张图集，加 `--check` 可核对尺寸及像素。斩击每格64×128，突刺96×32，短反馈与榴弹48×48，爆炸、尘浪和碎晶80×80，道具震荡及领域160×160。领域的地面材质保留分级透明。 |
| 特效遮挡 | `pixel_fx_layer.gd` 按房间和材质复用画布。地砖之上依次是干员领域底色、地面特效和烟火，再绘制地面单位。滞缓、静默、震荡弹、猎场和灼刃火区共用 `surface`，整层不透明度上限76%。通用爆炸和碎骨榴弹在 `blast` 合成一次，烟尘留在身后，身前的火光只取暖色与白芯，重叠时最高52%。共用刀光、碎晶和短促命中走 `strike`，位于高台单位上方、榴弹和预警下方。角色独立刀光跟随同一高度，黑雾、远侧突刺、首领保护罩与危险预警保留各自层级。 |
| 像素特效预设 | `scene/effects/pixel_fx.gd` 沿用低分辨率合成层与 `resources/fx/pixel/*.tres`。`pixel_fx_effect.gd` 按预设和形状层选择贴图，仅通用爆炸、尘浪、源石、剑气读取 `pixel_fx_sheet.gdshader`。小爆炸五格，大爆炸七格且120毫秒后另起暗烟，源石命中五格。亮部已画入首格，无额外径向闪光。更改帧率时同步核对 `StrikeArt.CEL_STARTS`。专属预设和激光保留原着色器。同屏一次性爆炸画面最多8个，超额仅保留声音，伤害与预警独立。友方炮兵不生成落地爆炸画面，爆炸声统一线性振幅减半。 |

## 音乐与许可记录

`resources/config/campaign_music.json`保存原曲/运行文件、作者、许可、SHA256、处理参数与测量值；原曲和来源快照在 `art_source/audio/campaign/`。现用的五首CC0战斗曲为Alexander Ehlers（tricksntraps）的 T & T Free Cyberpunk Pack 2，商店曲为SkyleTheFrench的 Furniture Shop，来源记录标明CC0。第四层旧Boss原曲继续保留供溯源，当前已替换为下述用户录音。相应原始声明见[战斗曲](../art_source/audio/campaign/source_notice.txt)、[商店曲](../art_source/audio/campaign/shop_relaxed_source_notice.txt)、[旧安全曲](../art_source/audio/campaign/safe_relaxed_source_notice.txt)、[CC0正文](../art_source/audio/campaign/cc0_legalcode.txt)、[CC0摘要](../art_source/audio/campaign/cc0_deed.txt)。旧安全成品虽有来源记录，当前安全房唯一绑定仍是用户指定 `resources/audio/bgm_prairie_king_overworld.mp3`（`uid://c8sqxurpo52d5`），不变调或替换。

重建现用CC0音乐：`python _tools/assets/pack_campaign_music.py --local-only --ffmpeg <ffmpeg-exe> --work D:/myproject/_artifacts/campaign_music`。需要numpy、scipy及带rubberband/libvorbis的ffmpeg；`--tracks`可定向。CC0战斗曲先HPSS抑制打击乐，再减速、降半音、柔化高频；商店原速原调。约-24LUFS、固定增益和循环交叠，不能把频谱指标当独立鼓轨或人耳音色验收。房间切换随RoomFade淡出、全黑静音，新房进树即按身份播；同曲请求不重启，危险事件保持本层战斗曲。

第五层常规战、博士关底、第四层终局Boss与结局后开始界面使用用户提供的四段录音。原始PCM16、48 kHz、立体声WAV均完整原样保留在 `art_source/audio/campaign/`，来源与哈希见[录音清单](../art_source/audio/campaign/chapter5_recordings.json)；运行版本去除首尾静音及尾部孤立声，再制作循环。

| 录音标识 | 完整源文件 | 原长（秒） | 选用源范围（秒） | 运行长度（秒）／文件 |
|---|---|---|---|---|
| `173225_977120` | `chapter5_battle.wav` | 237.48 | 6.54–210.28 | 203.74／`resources/audio/campaign/chapter5_normal.ogg` |
| `173632_710701` | `chapter5_doctor_boss.wav` | 212.98 | 4.54–211.08 | 206.54／`resources/audio/campaign/chapter5_boss.ogg` |
| `154627_801883` | `title_ending.wav` | 65.07 | 1.49–62.08 | 60.59／`resources/audio/campaign/title_ending.ogg` |
| `172848_236896` | `chapter5_provisional.wav` | 203.54 | 9.74–197.88 | 188.14／`resources/audio/campaign/floor4_boss.ogg` |

重建录音配乐：`python _tools/assets/pack_chapter5_recordings.py --ffmpeg <ffmpeg-exe> --work D:/myproject/_artifacts/chapter5_music/trimmed_loops`，工作目录必须在工程树外，需要带libvorbis的ffmpeg。四曲均从原始WAV生成，仅编码一次为Vorbis q10；清单现用键为 `floor5_normal`、`floor5_boss`、`floor4_boss`、`title_ending`，原暂定录音现用于第四层终局Boss，源文件不改名。

博士关底与第四层终局Boss将裁切后片段第8–10秒与末尾2秒作等功率交叠，Godot循环起点为10秒：初次播放保留前奏，此后从交叠后的正文续播。第五层常规曲录音无重复段，循环按节拍对齐（约139.5 BPM）：起点是前奏结束后的正文首拍（裁切后17.841秒），终点是和声与节奏最接近的两小节强拍，其后的尾声舍去，两点之前的两拍作等功率交叠；战斗房直接从循环起点开播，只有结局演出（`chapter5_finale`）从头播放保留前奏。开始界面结局曲去掉开头静音与录音咔哒声，并切掉结尾62.08秒起被截断的音符；整曲循环，只用20毫秒交叠消除爆音。定向重建加 `--tracks <曲目键>`。仅施加固定线性增益，常规战目标-24 LUFS，两首Boss曲目标-23.5 LUFS，真峰值上限-4 dBTP；实际增益和测量值记录在音乐清单。保持原音高与速度，不做均衡、降噪或动态压缩。

博士关底（`scene/chapter5/chapter5_boss.tscn` 或房间ID `c5_boss`）整房使用博士配乐；第五层其他战斗房即使出现干员Boss，仍使用常规战配乐。同曲请求不重启播放。这批录音的曲名、作者与对外使用许可尚未明确，不标为CC0或CC BY，也不沿用其他音乐的署名。

项目内明日方舟角色、敌人与原生Spine素材的权利仍归原权利人；用户提供或指定素材不等于已取得对外再授权。第二/三层参考链指向fexli/ArknightsResource；干员源包保留上游source.json和[Spine运行时许可证](../art_source/sources/operator_bosses/spine-runtime-LICENSE)。ImageGen提示词记录说明制作方式，不替代原角色授权。未找到明确授权的既有素材不补造CC0结论；发布前逐项核对。原画目录说明见[art_source说明](../art_source/README.md)。
