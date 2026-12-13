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

## 三、引擎与字体

- 引擎：**Godot Engine 4.7.2**（MIT）
- 字体：使用 Godot 内置 fallback 字体，未额外引入第三方字体

