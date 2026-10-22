# art_source/ — 原画与参考素材（不参与打包）

本目录存放**做出游戏资源之前**的源图，**不是运行时资源**，运行时从不加载。

## 为什么单独放这里

之前它们散在 `resources/texture/*/references/`、`resources/texture/floor3/generated/`
和 `resources/texture/` 顶层。因为位于 `resources/` 下，Godot 会：

1. 为每一张生成 `.import` 与 `.ctex`（磁盘上多出 38 个无用文件）
2. **全部打进导出包** — 实测 5.93 MB，占整包 26.86 MB 的 22%
3. 混进编辑器 FileSystem，让真正在用的贴图难以查找

本目录带有 `.gdignore`，Godot 完全不扫描它 → 不导入、不打包，但仍受 git 跟踪、
仍可被人和 AI 阅读检索。

## 结构

```
art_source/
  .gdignore
  references/
    floor2/     第二层敌人的真人立绘参考 + chernobog_map.png + enemy_reference_board.png + sources.json
    floor3/     第三章敌人的真人立绘参考（centurion_original / sarkaz_* / drone_*）
    squad/      小队角色参考（kingslayer_* / w_*）
  generated/
    floor3/     ImageGen 生成的原始图（*_imagegen.png），pack 脚本的输入
  sources/      打包脚本产出的源副本（*_source.png），用于溯源
```

## 谁在用它

`_tools/` 下的**离线打包脚本**，全部通过 `Image.load_from_file()` 或 `FileAccess`
直接读盘，不经 Godot 导入系统，因此在 `.gdignore` 目录内照常工作：

| 脚本 | 用途 |
|---|---|
| `floor2_assets.py` | 下载第二层参考图，产出 `references/floor2/` |
| `pack_chapter3_assets.py` | 读 `generated/floor3/*_imagegen.png` → 打包成章三敌人帧 |
| `pack_centurion_assets.py` | 读 `generated/floor3/centurion_imagegen.png` |
| `pack_w_clown_box.py` | 读 `generated/floor3/w_clown_box_imagegen.png` |
| `pack_kingslayer_face.gd` | 写 `references/squad/kingslayer_front_edit_base.png` |
| `pack_squad_portrait.gd` | 读 `references/squad/kingslayer_portrait_hair_chin_source.png` |
| `build_floor2_scenes.py` | 读写 `sources/chernobog_source.png` |
| `pack_squad_assets.py` | 写 `sources/<name>_source.png` |

## 注意

- **移动本目录内的文件必须同步改上表的脚本路径**——它们不是 `res://` 声明式引用，
  是脚本里的字符串常量，`_tools/audit_paths.py` 扫不到（`art_source/` 是文件系统路径，
  不是 `res://`）。
- 因此本目录内的重组**不要在没跑过打包脚本的情况下随便改路径**。
- 溯源链（哪张原画经哪个脚本生成哪个资产）见 `references/floor2/sources.json` 与
  `docs/chapter3_asset_manifest.json`、`docs/centurion_asset_manifest.json`。
