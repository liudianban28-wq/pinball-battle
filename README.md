# 弹球对战 · Pinball Battle

**v1.0.1** · Godot **4.7.2** · Windows

23 颗球（精英球 20 + 特种球 3）自动对战的弹球游戏，纯 GDScript 手绘渲染，没用什么美术管线——球、场地、特效全是代码一笔笔画出来的。

> v1.0.1 修了两个 bug：太阳舞打不到三叉戟的戟；打戟不冒伤害数字。细节见 [VERSION.md](VERSION.md)。

---

## 直接玩（不用装任何东西）

去 **[Releases](../../releases)** 下 `弹球对战.exe`，双击就玩。游戏内容全部封在这一个 exe 里。

**校验下载完整性**（PowerShell）：

```powershell
Get-FileHash .\弹球对战.exe -Algorithm SHA256
```

应该得到：

```
055675376f30afdd7162642edef4e6dbf16d0520d883ebd4ebb884f9cb671219
```

文件大小 `313,854,504` 字节。对不上就是没下完，重下。

> **为什么 exe 不在仓库里？** 它 299 MB，超过 GitHub 单文件 100 MB 的硬上限，push 会被直接拒收。所以 exe 只挂 Release 附件。

---

## 从源码跑

1. 装 **Godot 4.7.2**（版本要一致）：<https://godotengine.org/download/windows/>
2. 双击 `play.bat`
   - 它会自动找 Godot：先看环境变量 `GODOT`，再找 `D:\SteamLibrary\...`、`C:\Program Files\Godot\...`、PATH 里的 `godot.exe`
   - 都找不到就手动指定：
     ```bat
     set GODOT=你的路径\godot.windows.opt.tools.64.exe
     ```
3. 或者用 Godot 项目管理器「导入」→ 选本目录的 `project.godot`

> ⚠ **第一次打开要等两三分钟**。仓库里没带 `.godot` 缓存（本地重建有 398 MB，而且每台机器都会自己生成），Godot 要把贴图和音频重新导入一遍。这不是缺文件。

### 操作

| 输入 | 作用 |
|---|---|
| 鼠标点击 | 选球、开打 |
| 滚轮 | 翻右侧数据栏 |
| `F11` | 切换全屏 |
| `Esc` | 全屏时退出全屏；对战中回名单 |

---

## 数值（想玩到作者那套手感就拷这个）

游戏启动时会去用户目录找 `roster.json`，找到就按里面的数值来，**找不到才用代码里写死的默认值**。

也就是说：你 clone 下来直接跑，玩的是**代码默认数值**，不是作者调过的那一套。

想要的作者手感：先随便运行一次游戏让目录生成，然后把 [`数值存档/roster.json`](数值存档/roster.json) 覆盖到

```
C:\Users\<用户名>\AppData\Roaming\Godot\app_userdata\弹球对战\roster.json
```

24 颗球每一格的中文标签见 [`数值存档/我的数值.md`](数值存档/我的数值.md)。

---

## 目录结构

```
├─ project.godot          工程配置（config/version = "1.0.1"）
├─ main.gd / main.tscn    主场景与主循环（258 KB 那个就是它）
├─ ball_base.gd           球的基类
├─ codex.gd               图鉴
├─ balls/                 23 颗球，一球一脚本；art/ 是贴图
├─ entities/              实体
├─ fx/ textures/          绘制与贴图
├─ audio/                 音效
├─ fonts/                 字体
├─ 特效/                  pixelfx 序列帧 + 水系素材（见 CREDITS.md）
├─ _工具/                 素材处理、裁图、量尺寸的一次性脚本
├─ _版本存档/             历史版本留档
├─ 数值存档/              作者调好的数值 + 说明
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
