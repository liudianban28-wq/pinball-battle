# 钢铁侠球 · 美术与特效（2026-12-26 更新 · 参考图风格）

机制在 `balls/ironman.gd`。**本体与浮游炮舱按用户给的参考图（扁平卡通风格）用代码矢量绘制**；射击光效走开源图集；球面两条蓄力环为代码绘制的刻度环（纯 UI）。

## 已用素材

| 用途 | 文件 | 规格 | 来源 / 许可 |
|---|---|---|---|
| 球体本体 | 代码绘制（`main` 红圆 `#bb3a30` + `draw_extra` 泊位 + `_draw_chest_light`） | 球缘 6 个深蓝小方钮中间一颗青蓝点；球前面（沿行进方向 0.52r）白边深蓝圆灯 + 青蓝圆芯/高光（呼吸；位置跟平滑朝向 `_vis_front`） | 本项目绘制（参考图风格） |
| 左右手炮 | 代码绘制（`_draw_hands`，挂 `_vis_muzzle(±1)`） | 细长版炮舱（`_draw_pod(..., slim=true)`：长 1.62R × 宽 0.58R，缩放 0.80）；挂点走外观朝向 `_vis_front`（8 rad/s 平滑跟随 `_front`，掉头不瞬移）；`_steer_hands` 指数缓动转向（`drone_turn_rate`） | 本项目绘制（参考图风格） |
| 浮游炮舱 | 代码绘制（`_draw_pod`，切角八边形近似圆角矩形） | 红底 `#b5372d` + 薄金边（厚 R×0.10，`#e9c98e`）+ 前端亮蓝窗（`#5fd2ff`，深蓝框）+ 尾端暗红；朝向 = aim；轻微上下浮动 | 本项目绘制（参考图风格） |
| 激光子弹 | `特效/sheets/projectiles/133_laser-bolt.png` | 128×32 · 15 帧 · 循环 · 30fps | pixelfx（MIT） |
| 枪口闪光 | `特效/kenney_particle/muzzle_01.png` | 512×512 单图 | Kenney Particle Pack（CC0） |
| 浮游光束 | `特效/sheets/arcane/001_arcane-beam.png` | 264×100 · 36 帧 · 循环 · 30fps | pixelfx（MIT）；`modulate` 暖金 `Color(1.0, 0.82, 0.48)`，身体段按自然宽度平铺，头端打到场地边界（贯穿整行） |
| 命中 / 释放火花 | `特效/sheets/impacts/075_hit-spark.png` | 136×80 · 16 帧 · 一次性 · 30fps | pixelfx（MIT） |
| 导弹爆炸 | `特效/sheets/explosions/035_small-explosion.png` | 300×240 · 163 帧图集 · 只播前 44 帧（1.45s，30fps/帧），末 0.22s 淡出；按 `blast_radius/68` 缩放 | pixelfx（MIT）；`_booms` 列表 + `_draw_booms`，`_explode_missile` 里压入 |
| 追踪导弹 | `特效/sheets/projectiles/139_rocket.png` + `特效/kenney_particle/muzzle_01.png`（喷焰/爆炸闪光） | 导弹：288×76 · 36 帧 · 循环 · 4 列 · pivot (252,42)；绘制放大 ×0.86 且纵向拉粗 1.35（`_draw_missiles` 的 stretch） | pixelfx（MIT）+ Kenney（CC0）；蓄力条① 到 100、蓄力条② 到 400 / 800 各触发一轮：`missile_count` 枚按 `missile_interval`（0.12s）错开逐枚从背后甩出（每枚带尾部双层喷焰 `_flashes` col/grow + 火花 + 轻震），蛇形追踪，碰墙反弹不爆炸，命中/超时范围爆炸（+爆炸闪光） |

已弃用：AI 生成的红金装甲球 `body.png`（用户改要参考图风格，源图备份在工作区 `_ironman_body_ai_backup.png`）；`scifi/144_hologram.png` 与 `scifi/145_jetpack.png` 浮游装置方案。

接入方式：`balls/ironman.gd` 顶部 `const FX_* := preload(...)`；
球体泊位走 `draw_extra()`；激光/炮舱/光束/火花/闪光走 `draw_overlay()` 的 `_draw_charge_rings / _draw_drones / _draw_pod / _draw_beam / _draw_bolts / _draw_sparks / _draw_flashes`。
球面双蓄力环：外圈青蓝（`#5cd4ff` 系）= 蓄力条② 0→1000（满了脉冲变亮白），内圈金 = 蓄力条① 0→150（过 100 渐变白热），内圈刻度 = 速射起点 100/150；浮游发射期间不画。
`draw_set_transform` 是替换不是相乘：每次绘制叠回 `world_off / world_zoom`，`draw_overlay` 末尾统一 `_fx_restore`。全部纯视觉、不参与判定。

许可要求：按项目约定只用 CC0 / MIT / Apache / OGA-BY 等可商用开源素材，并在此记录来源与许可。
