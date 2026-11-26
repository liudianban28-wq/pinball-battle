# 弹球对战 · Pinball Battle

**v1.0.1** · Godot **4.7.2** · Windows

23 颗球（精英球 20 + 特种球 3）自动对战的弹球游戏，纯 GDScript 手绘渲染，没用什么美术管线——球、场地、特效全是代码一笔笔画出来的。

> v1.0.1 修了两个 bug：太阳舞打不到三叉戟的戟；打戟不冒伤害数字。细节见 [VERSION.md](VERSION.md)。

---

## 直接玩（不用装任何东西）

去 **[Releases](../../releases)** 下 **`PinballBattle_v1.0.1.exe`**，双击就玩。游戏内容全部封在这一个 exe 里。

> 这个 exe 是用本仓库源码重新导出的正式构建（Godot 4.7.2 官方模板），已经包含「首次启动套用作者数值」的逻辑——下下来就是作者的手感，不用再拷任何存档。
> 文件名是英文，因为 GitHub 不接受中文附件名。

> 如果 Releases 里暂时没有附件，用下面的「从源码跑」，双击 `play.bat` 一样能玩，只是第一次会顺手把引擎下下来。

**校验下载完整性**（PowerShell）：

```powershell
Get-FileHash .\PinballBattle_v1.0.1.exe -Algorithm SHA256
```

应该得到：

```
28ae6285dc006765c9a80a4ea133a5c63acb8fa7a71644f3c0b9748c601a5ec0
```

文件大小 `295,788,736` 字节（282 MB）。对不上就是没下完，重下。

> **为什么 exe 不在仓库里？** 它 282 MB，超过 GitHub 单文件 100 MB 的硬上限，push 会被直接拒收。所以 exe 只挂 Release 附件。

---

## 从源码跑

1. **双击 `play.bat`** —— 就这一步
   - 它会自己找 Godot 4.7.2：先看环境变量 `GODOT`，再扫常见安装位置（含 Steam 版），最后翻 PATH
   - **一个都没找到，它会直接问你要不要自动下载**（约 82 MB，只下一次，存到 `%LOCALAPPDATA%\GodotPortable`）
   - 下完自动启动，以后双击就能玩
2. 也可以手动用 Godot 项目管理器「导入」→ 选本目录的 `project.godot`

> ⚠ **第一次打开要等两三分钟**。仓库里没带 `.godot` 缓存（本地重建有 398 MB，而且每台机器都会自己生成），Godot 要把贴图和音频重新导入一遍。这不是卡死，也不是缺文件。

### 操作

| 输入 | 作用 |
|---|---|
| 鼠标点击 | 选球、开打 |
| 滚轮 | 翻右侧数据栏 |
| `F11` | 切换全屏 |
| `Esc` | 全屏时退出全屏；对战中回名单 |

---

## 数值：开箱就是作者调好的那一套

**不用手动拷任何文件。** 首次启动时，游戏会自动把作者调的 24 套参数灌进默认名单——别人下载下来直接玩，玩到的就是作者的手感，不是代码里写死的初始值。

实现方式是 `默认数值.gd`（由作者存档 `数值存档/roster.json` 自动生成，是 `.gd` 常量而不是外部 json，所以打包成 exe 也不会丢）。`main.gd` 里 `_apply_author_defaults()` 只在**读不到存档**时才会跑，玩家自己有存档时一行都不碰。

想恢复成代码默认值：把下面这个文件删掉再启动即可。

```
C:\Users\<用户名>\AppData\Roaming\Godot\app_userdata\弹球对战\roster.json
```

对照用：
- [`数值存档/roster.json`](数值存档/roster.json)：作者的一份存档快照（导出 `默认数值.gd` 用的就是它，24 套模板与默认值完全一致）
- [`数值存档/我的数值.md`](数值存档/我的数值.md)：24 颗球每一格参数的中文对照表（打包时导出，个别数值之后又调过，以 `默认数值.gd` 为准）

---

## 目录结构

```
├─ play.bat               ★ 双击这个启动（自动找引擎 / 找不到就问你要不要下）
├─ launcher.ps1           play.bat 的实际逻辑
├─ project.godot          工程配置（config/version = "1.0.1"）
├─ main.gd / main.tscn    主场景与主循环（258 KB 那个就是它）
├─ ball_base.gd           球的基类
├─ codex.gd               图鉴
├─ 默认数值.gd            ★ 作者调好的 24 套参数（首次启动自动套用）
├─ balls/                 23 颗球，一球一脚本；art/ 是贴图
├─ entities/              实体
├─ fx/ textures/          绘制与贴图
├─ audio/                 音效
├─ fonts/                 字体
├─ 特效/                  pixelfx 序列帧 + 水系素材（见 CREDITS.md）
├─ _工具/                 素材处理、裁图、量尺寸的一次性脚本
├─ _版本存档/             历史版本留档
├─ 数值存档/              作者打包时的存档原件 + 中文对照表
├─ docs/                  原始打包说明、文件清单（含逐文件 SHA256）
├─ CREDITS.md             ★ 第三方素材署名，必须保留
└─ VERSION.md             版本账本
```

---

## 素材与署名

**本仓库含第三方素材，使用时必须保留署名。全文见 [CREDITS.md](CREDITS.md)。**

- **水系特效贴图** — KanaWorks_AI（[@KanaWorks_AI](https://github.com/kanaworksai-hue/kanaworks-sakuga-vfx)），KanaWorks Sakuga VFX license。个人 / 年收入低于 100 万美元的团队可免费商用，**必须署名**，禁止把素材本身当素材包再分发或出售。
- **pixelfx 序列帧** — Patch & Hugo Duprez，**MIT**（`特效/pixelfx/LICENSE`）。232 个像素特效，`特效/sheets/` 下是导出的图集。
- **Godot Engine 4.7.2** — MIT。

如果你要基于这个项目做自己的东西：上面这两套素材的许可是**分别**的，别当成整个仓库的许可。

---

## 备注

- 这个是 Windows 版。`config/features` 里带 `Mobile`，但没做移动端适配。
- 仓库没有附 LICENSE 文件——代码授权由作者决定，素材授权以上面 CREDITS 为准。
