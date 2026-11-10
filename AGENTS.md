# AGENTS.md — 项目工作约定

## 开工先读

- 开发与验证目录：`D:\myproject\arkdays-new`；旧工作树仅供历史参考。
- 先读[开发指南](docs/development_guide.md)，再按[文档索引](docs/README.md)查本次相关专题，并核对当前代码与配置。
- [更新记录](CHANGELOG.md)只记录有意义的最终变化，自 v0.1.0 起按版本记录；临时交接和报告不进入现行规范。
- Godot 4.7，GDScript；正式五层肉鸽，第五层以博士关底收尾，第五层战斗图另可独立试玩。当前玩法以开发指南和专题为准。

## 修改边界

- 保留既有未提交改动；不擅自回滚、提交、推送或清理他人文件。
- UI文本、剧情与道具名称保持，除非用户明确要求修改。
- 本局构筑、永久档案与房间检查点分别维护；正式全员倒地结束本局。
- 不自动加载或套用以下禁用技能：godot、godot-pixel2d、pixel-art、context-handoff、token-efficient-multi-agent，以及 Memory Keeper 的 using／maintaining-project-memory／verifying-persistent-work；仅用户明确重新启用后使用。
- 事件美术优先复用现有角色、军用家具和藏品，沿用世界像素采样；受伤少女复用罗德岛术师受伤动作。
- 本机协作接口按 `D:\27079\Documents\scripts\CODEX-COLLAB.md`；不在项目重复维护模型路由与会话同步工具。

## 代码硬约束

- 文本统一 UTF-8 无 BOM；中文注释允许。
- 修改 `.gd` 必须经 base64 + Python（`_tools/maintenance/write_gd.py`），禁止 PowerShell 直接写入。
- 函数体变量显式标注类型，禁止普通 `var x := expr`；const 与明确的 `as` 转换沿用现行例外。
- 文件头用 `## =====` 分区，函数上方写 `##` 用途说明，关键变量补注释；注释与代码不得合并成一行。
- 敌人场景路径统一走 `EnemyPaths.scene_path()`；详见[开发指南](docs/development_guide.md#编码问题排查与防治)。

## 文件与资源

- 新文件先查[文件布局规范](docs/development_guide.md#文件布局与资源变更)，文件名仅含 `A-Za-z0-9._-`。
- 运行时资源放 `scene/` 或 `resources/`；源素材放 `art_source/`；文档放 `docs/`；离线工具放 `_tools/`。
- 根目录不新增文档；新文档登记到 `docs/README.md`，新文本文件小于60 KB。
- 截图、日志、草稿、构建产物放 `D:\myproject\_artifacts\<topic>\`，不留在项目树。
- 移动资源前跑 `python _tools/maintenance/audit_paths.py`；移动或改名场景再跑 `python _tools/maintenance/audit_derived_names.py`。
- 清退运行时资源前跑 `python _tools/maintenance/report_orphans.py`，人工复核动态路径；删除图片同时处理对应 `.import`。
- 移动带 `class_name` 的脚本后先刷新导入缓存，再跑脚本测试。
- 历史快照用 Git；`_tools/_waves_before_rebalance/` 是还原工具依赖，不删除。

## 验证与交付

- 纯文档：跑 `python _tools/maintenance/check_doc_links.py`、`python _tools/maintenance/verify_docs.py` 与 `git diff --check`。
- 改代码或资源：跑 `_tools\check.cmd`，再按改动补相关回归；结构检查读取开发指南中的目录树。
- 改注释检查器前后均跑 `python _tools/git-hooks/test_check_gd.py`，保留散文／反引号引用的放行规则。
- 编译通过、流程接通、自然游玩平衡分别报告，不以跳波测试代替真实通关。
- 检查 Git 状态并说明本次范围、结果及未完成项；修改脚本后提醒在 Godot 重开脚本标签页。
- 提交用 Conventional Commits；新克隆配置 `git config core.hooksPath _tools/git-hooks`。
- 分支名不使用 `codex/` 前缀；现行分支为 `main`；`chapter5-dev`、`condensed-demo` 已停用，只作历史参考，修复不再同步。

## 文档维护

- `README.md` 面向玩家；正式规则统一在docs十一份主文档，项目内Markdown／文本总量保持25份以内，新增前先检查是否可并入。
- 效果和藏品分别只改 `docs/effects.md`、`docs/collectibles.md`，再运行各自build生成器；运行时JSON不手改，停用优先保留稳定ID。
- `docs/development_guide.md` 维护架构、入口、阶段与排错；具体机制更新对应专题，避免复制多份规则。
- `CHANGELOG.md` 只写有意义的最终变化，按新增／调整／修复等分类合并到“未发布”。
- 同一功能反复调整时合并条目；纯润色、试错过程、重复测试和逐项通过数量不进入公开更新记录。
- 发布时将“未发布”整理为实际版本与日期，已发布条目保持稳定；无可靠发布边界时不补造版本号。
- 历史交给Git；临时计划、交接与报告结案后清退，可复现测试方法和重要结论写验证专题，输出留项目树外。

## 冻结备份

- `D:\git-backups\arkdays.git` 是旧冻结镜像，保持 `stable-5level-v1` 回溯锚点，不再更新；`_tools/backup.cmd` 指向尚未创建的 `D:\git-backups\arkdays-new.git`，仅用户确认后才创建并运行。
- 大改中的安全点用工作区 tag 或另建独立裸仓库，不覆盖冻结镜像。
