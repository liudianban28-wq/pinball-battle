# 素材来源与署名（必须保留）

本项目用到两套**非自绘**素材，许可条款都要求署名。上线、发布、送测时
请把下面这几段放进游戏的致谢 / 授权页面，别删这个文件。

---

## 一、水系特效贴图：KanaWorks_AI（必须署名）

《弹球对战》里三叉戟球的全部水特效（旋转水膜、沿切线甩出的水珠、命中射流、
水环、水渍、接触爆点）都来自这个素材库。

```
水系特效素材：KanaWorks_AI（@KanaWorks_AI）
https://github.com/kanaworksai-hue/kanaworks-sakuga-vfx
Licensed for use under the KanaWorks Sakuga VFX license.
```

| 项目内文件 | 原始文件 | 用途 |
|---|---|---|
| `balls/art/fx/fx_water_slash.png` | `water_slash_01.png`（裁切 + 降采样） | 水刃拖尾 / 射流 / 爆点 |
| `balls/art/fx/fx_water_impact.png` | `water_impact_01.png`（裁切 + 降采样） | 命中水冠 / 水环 / 水渍 |

许可要点（以素材库原文为准）：

- 来源仓库 `kanaworksai-hue/kanaworks-sakuga-vfx`，版本 **v1.0.0**
- 年收入低于 100 万美元的个人 / 团队可**免费商用**
- **必须署名**（使用前提，不是可选项）
- 允许改色、缩放、裁切、合成、用于商业项目
- 禁止把特效素材本身当素材包再分发或出售

---

## 二、黄金三叉戟精灵：同一交付包

`balls/art/fx/fx_trident.png`（884×433，黄金三叉戟手持精灵）及其冷色残影版
`fx_trident_ghost.png`（本项目用 `_工具/做戟残影.gd` 染色生成）来自同一个
「水棍旋特效」交付包，随水系素材一并署名。

---

## 三、序列帧特效：pixelfx（MIT）

`特效/sheets/`、`特效/pixelfx/` 里的 232 个像素特效图集来自 pixelfx。

```
pixelfx — Copyright (c) 2026 Patch, Hugo Duprez
MIT License（全文见 特效/pixelfx/LICENSE）
https://github.com/patch-gg/pixelfx
```

MIT 允许商用、修改、再分发，条件是**保留版权声明与许可全文**。
`特效/pixelfx/LICENSE` 随仓库保留，删素材时别把它删了。

---

## 四、引擎与字体

- 引擎：**Godot Engine 4.7.2**（MIT）
- 字体：`fonts/NotoSansSC-Regular.otf` —— **Noto Sans SC Regular**，
  © 2014-2020 Adobe，**SIL Open Font License 1.1**（全文见 `fonts/NOTICE.txt`）。
  只用于 Web 导出的中文界面；桌面版仍走系统字体（微软雅黑），不加载此文件。
  OFL 允许随软件分发，要求保留本版权与许可声明、不单独售卖字体本身。
