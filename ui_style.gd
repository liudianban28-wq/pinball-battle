extends RefCounted

# ═══════════════════════════════════════════════════════════════
#  UI 视觉基础设施（2026-12-05 视觉规范 v1.0 的落地件）
#
#  规范全本：_工具/设计规范_视觉.md
#  一句话方向：沉黑战术台 —— 界面不是盖在仪器上的纸，是仪器本身被点亮的一块深钢面板。
#
#  ⚠⚠ 全站颜色只许从这里取。就地写 Color("#xxxxxx") 的地方一律有罪。
#  ⚠ 荧光绿 #d8f04a 降级为「光」：只许出现在 ≤2px 的线、文字、≤8px 的点上，
#    禁止 >96×32px 的实心填充（这是旧版廉价感的第一来源）。
# ═══════════════════════════════════════════════════════════════

# ── 背景层（中性色统一向青蓝偏，H≈205°，和战场同源）
const BG_VOID := Color("#07090c")
const BG_BASE := Color("#0b1014")
const BG_RAISE := Color("#111820")
const BG_CARD := Color("#172028")
const BG_CARD_HI := Color("#1e2831")
const BG_INSET := Color("#070c10")
const OVERLAY := Color("#05070a", 0.72)

# ── 线：⚠ 两个角色，混用必翻车（2026-12-05 用户拍板拆两条）
#   L_EDGE = 控件边界：按钮 / 输入框 / 卡片外轮廓。实算 3.51:1，看得见
#   L_HAIR = 行内分隔：名单行 / 图鉴行 / 敌人行。实算 1.48:1，只作暗示
#   ⚠ 25 行如果全画 3:1，整页立刻变金属线框 —— 这正是这一轮要消灭的东西。
#     所以：行内分隔永远只用 L_HAIR，永远 1px，且选中行上下不画、首末行外侧不画。
const L_EDGE := Color("#64737c")            # 控件边界 3.51:1
const L_RIM := Color("#ffffff", 0.14)       # 顶边受光（签名核心）
const L_HAIR := Color("#2f3a42")            # 行内分隔 1.48:1
const L_DEEP := Color("#000000", 0.45)      # 底边/内阴影
const L_STRONG := Color("#334550")          # 模态硬界限

# ── 文字四级
const T1 := Color("#f4f8f7")
const T2 := Color("#c2cdd0")
const T3 := Color("#8b99a0")
const T4 := Color("#5a666d")

# ── 强调（荧光只做光）
const ACC := Color("#d8f04a")
const ACC_SOFT := Color("#d8f04a", 0.45)
const ACC_GLOW := Color("#d8f04a", 0.12)
const ACC_DIM := Color("#93a52f")
const ACC_TINT := Color("#233010")          # 选中态底色
const ACC_TEXT := Color("#e9fa9c")
const ACC_LINE := Color("#d8f04a", 0.85)
const ACC_PLATE := Color("#1d260e")         # 主按钮板体

# ── 数据色（只用于图形，不用于数字）
const D_HP := Color("#ff5a4d")
const D_SPD := Color("#4fd0e6")
const D_MASS := Color("#f0b45a")
const OK := Color("#5ce6a8")
const WARN := Color("#ffb545")

# ── 圆角 / 间距（硬上限 16）
const R_XL := 16
const R_L := 12
const R_M := 8
const R_S := 6
const R_XS := 3

const S1 := 4
const S2 := 8
const S3 := 12
const S4 := 16
const S5 := 24
const S6 := 32

# 主按钮宽度上限（见 panel_width）
const BTN_MAX_W := 640.0

# ── 字号阶（竖屏基准；宽屏过 k()）
const FS_HERO := 48
const FS_TITLE := 34
const FS_KEY := 26
const FS_BODY := 22
const FS_LABEL := 18
const FS_UNIT := 15


# 宽屏缩放：竖屏 1.0，宽屏 1.15
static func k(v: float, kk: float = 1.0) -> float:
	return roundf(v * kk)


# ═══════════════════════════════════════════════════════════════
#  板体：底色 + 描边 + 投影，一次到位
#  ⚠ anti_aliasing 必开，否则圆角投影一圈锯齿
# ═══════════════════════════════════════════════════════════════

static func plate(bg: Color, radius: int = R_L, border: Color = L_EDGE,
		shadow_size: float = 16.0, shadow_off: Vector2 = Vector2(0, 6)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(1 if border.a > 0.0 else 0)
	sb.shadow_color = Color(0, 0, 0, 0.50)
	sb.shadow_size = int(maxf(shadow_size, 0.0))
	sb.shadow_offset = shadow_off
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


# 凹槽（输入框、进度条槽）：比背景更暗 = 「凹进去了」
static func inset(bg: Color = BG_INSET, radius: int = R_M) -> StyleBoxFlat:
	var sb := plate(bg, radius, Color("#ffffff", 0.05), 0.0, Vector2.ZERO)
	return sb


# 选中 chip：暗橄榄底 + 1px 荧光边 + 2px 荧光底线（四件事，每件都小）
static func chip_selected(bg: Color = ACC_TINT) -> StyleBoxFlat:
	var sb := plate(bg, R_M, Color("#d8f04a", 0.70), 8.0, Vector2(0, 2))
	sb.border_width_bottom = 2
	return sb


static func chip_plain() -> StyleBoxFlat:
	var sb := plate(BG_CARD, R_M, L_HAIR, 0.0, Vector2.ZERO)
	return sb


# 主按钮：暗橄榄 + 1px 荧光边 + 3px 荧光底线 + 底光
static func btn_primary() -> StyleBoxFlat:
	var sb := plate(ACC_PLATE, R_M, Color("#d8f04a", 0.55), 16.0, Vector2(0, 6))
	sb.border_width_bottom = 3
	sb.border_color = Color("#d8f04a", 0.80)
	return sb


static func btn_primary_hover() -> StyleBoxFlat:
	var sb := btn_primary()
	sb.bg_color = Color("#3b4a16")
	sb.border_width_bottom = 3
	sb.border_color = Color("#d8f04a", 0.95)
	sb.shadow_color = Color("#d8f04a", 0.20)
	sb.shadow_size = 16
	return sb


static func btn_primary_down() -> StyleBoxFlat:
	var sb := btn_primary()
	sb.bg_color = Color("#151c0a")
	sb.border_color = Color("#b8cd3e")
	return sb


# 次按钮：卡片底 + 外描边
static func btn_ghost() -> StyleBoxFlat:
	return plate(BG_CARD, R_M, L_EDGE, 8.0, Vector2(0, 2))


static func btn_ghost_hover() -> StyleBoxFlat:
	return plate(BG_CARD_HI, R_M, Color("#ffffff", 0.16), 8.0, Vector2(0, 2))


# 行内卡片（名单行 / 图鉴行 / 敌人行）：只许用 L_HAIR
#   ⚠ 这些是「一行数据」，不是「一个控件」。用 L_EDGE 会把列表画成一排抽屉
static func row_plate(bg: Color, radius: int = R_M, shadow: float = 16.0) -> StyleBoxFlat:
	return plate(bg, radius, L_HAIR, shadow, Vector2(0, 6))


# 主按钮宽度上限（2026-12-05 用户拍板）
#   「开战」「进入战斗」是页面的终点动作 → 保持整宽，压力感更强
#   其它的（对话框、编辑器、空态）→ 收到 P = min(0.62w, 640) 居中
static func panel_width(view_w: float) -> float:
	return maxf(minf(view_w * 0.62, BTN_MAX_W), 320.0)


# ═══════════════════════════════════════════════════════════════
#  角标装甲板：视觉签名本体。四角 L 形 + 顶边受光
#  挂在任意 Control 上，不吃鼠标；尺寸跟父控件走
# ═══════════════════════════════════════════════════════════════

class Brackets extends Control:
	var col := Color("#ffffff", 0.16)
	var arm := 12.0
	var lw := 2.0
	var inset := 2.0
	var rim_top := true

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func set_look(c: Color, a: float) -> void:
		col = c
		arm = a
		queue_redraw()

	func _draw() -> void:
		var r := float(inset)
		var x0 := r
		var y0 := r
		var x1 := size.x - r
		var y1 := size.y - r
		if x1 <= x0 + arm * 2.0 or y1 <= y0 + arm * 2.0:
			return
		# 四角 L
		draw_line(Vector2(x0, y0), Vector2(x0 + arm, y0), col, lw)
		draw_line(Vector2(x0, y0), Vector2(x0, y0 + arm), col, lw)
		draw_line(Vector2(x1, y0), Vector2(x1 - arm, y0), col, lw)
		draw_line(Vector2(x1, y0), Vector2(x1, y0 + arm), col, lw)
		draw_line(Vector2(x0, y1), Vector2(x0 + arm, y1), col, lw)
		draw_line(Vector2(x0, y1), Vector2(x0, y1 - arm), col, lw)
		draw_line(Vector2(x1, y1), Vector2(x1 - arm, y1), col, lw)
		draw_line(Vector2(x1, y1), Vector2(x1, y1 - arm), col, lw)
		# 顶边受光：从左上圆角后 12px 拉到右上圆角前 12px
		if rim_top and x1 - x0 > 40.0:
			draw_line(Vector2(x0 + 12.0, y0), Vector2(x1 - 12.0, y0),
					Color("#ffffff", 0.14), 1.0)


# 给任意 Panel / Button 装装甲板（一行调用）
#   ⚠ 会覆盖它自己的 stylebox；调用方若还需要别的内容，先装板再补 override
static func armour(host: Control, bg: Color = BG_CARD, radius: int = R_L,
		border: Color = L_EDGE, brk: Color = Color("#ffffff", 0.16),
		arm: float = 12.0, shadow_size: float = 16.0) -> Brackets:
	host.add_theme_stylebox_override("panel",
			plate(bg, radius, border, shadow_size, Vector2(0, 6)))
	var c := Brackets.new()
	c.col = brk
	c.arm = arm
	host.add_child(c)
	return c


# 在容器里垫一层角标（Button 这种已经用 stylebox 被控件吃住的，走这个）
static func decorate(host: Control, brk: Color = Color("#ffffff", 0.16),
		arm: float = 12.0) -> Brackets:
	var c := Brackets.new()
	c.col = brk
	c.arm = arm
	host.add_child(c)
	return c


# ═══════════════════════════════════════════════════════════════
#  小件
# ═══════════════════════════════════════════════════════════════

# 球色圆点三层化：投影 / 本色 / 高光 / 外圈（一个色块立刻变成一颗球）
static func dot(ci: CanvasItem, c: Vector2, r: float, color: Color) -> void:
	ci.draw_circle(c + Vector2(0, maxf(1.0, r * 0.09)), r, Color(0, 0, 0, 0.45))
	ci.draw_circle(c, r, color)
	ci.draw_circle(c + Vector2(-r * 0.28, -r * 0.28), r * 0.55, Color(1, 1, 1, 0.30))
	ci.draw_circle(c + Vector2(-r * 0.20, -r * 0.22), r * 0.30, Color(1, 1, 1, 0.22))
	ci.draw_arc(c, maxf(r - 1.0, 1.0), 0.0, TAU, 32, Color(1, 1, 1, 0.22), 1.0)


# 刻痕分割线：1px 淡线 + 1px 暗线，成本两条 draw_rect，但深色界面靠它显厚度
static func groove(ci: CanvasItem, x: float, y: float, w: float) -> void:
	ci.draw_rect(Rect2(x, y, w, 1.0), L_HAIR)
	ci.draw_rect(Rect2(x, y + 1.0, w, 1.0), Color(0, 0, 0, 0.40))


# 三色标渐变插值（背景用）
static func grad3(t: float, a: Color, b: Color, c: Color) -> Color:
	if t < 0.55:
		return a.lerp(b, clampf(t / 0.55, 0.0, 1.0))
	return b.lerp(c, clampf((t - 0.55) / 0.45, 0.0, 1.0))


# 队伍色（半透明徽章用）
static func team_color(team: int) -> Color:
	match team:
		1: return Color("#4fd0e6")
		2: return Color("#f0b45a")
		3: return Color("#b98cf0")
	return Color("#8b99a0")


static func badge_style(sem: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(sem.r, sem.g, sem.b, 0.14)
	sb.border_color = Color(sem.r, sem.g, sem.b, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(R_S)
	sb.anti_aliasing = true
	return sb
