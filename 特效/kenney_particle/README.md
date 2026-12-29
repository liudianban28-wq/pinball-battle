# Kenney Particle Pack（枪口焰贴图）

- **来源**：https://github.com/Calinou/kenney-particle-pack （Kenney 官方素材的 Godot 打包镜像）
  上游原包：https://kenney.nl/assets/particle-pack
- **作者**：Kenney（https://kenney.nl）
- **许可证**：CC0 1.0 Universal（公有领域，可商用、可修改、无需署名）
- **本目录只取了用到的两张**：

| 文件 | 用途 |
|---|---|
| `muzzle_01.png` | 枪口焰内圈锐芯（`shotgun.gd` 的 `MUZZLE_CORE`） |
| `muzzle_04.png` | 枪口焰外圈软焰（`shotgun.gd` 的 `MUZZLE_SOFT`） |

- **用法**：两张都是 512×512、透明底、**火头朝上**（尖端在 v=0）。绘制时由
  `shotgun.gd::_draw_flame()` 手算四边形 + UV 转到 `aim_dir`，**不用 `draw_set_transform`**
  （那个是替换变换，会把父级的世界偏移/缩放一起抹掉）。
- **想要更多**：同一个仓库还能直接取 `smoke_*` / `spark_*` / `star_*` / `circle_*` 等 80 张，
  路径 `addons/kenney_particle_pack/<名字>.png`。国内直连 `raw.githubusercontent.com` 不通，
  走 `https://ghproxy.net/https://raw.githubusercontent.com/...`。

## 雪球用的 circle_05

- `circle_05.png`（512×512 柔边白圆）已复制到 `textures/snow_puff.png`，给 `balls/snowball.gd` 的滚动雪尘用（2026-12-20）。
