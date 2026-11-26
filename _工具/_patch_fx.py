import io, sys

p = 'D:/我的项目/弹球对战/balls/trident.gd'
s = io.open(p, encoding='utf-8').read()
new_block = io.open('D:/我的项目/弹球对战/_工具/_fx_draw.txt', encoding='utf-8').read()
# 修掉那段顶格缩进的注释
new_block = new_block.replace("\t# 冰蓝色的整戟残影", "\n# 冰蓝色的整戟残影")

def rep(a, b, cnt=1):
    global s
    if a not in s:
        print("MISS:", a[:60].replace("\n", "\\n"))
        return
    s = s.replace(a, b, cnt)

# ── 1. 常量
rep('const GOLD_SHADOW := Color("#4a3007")',
'''const GOLD_SHADOW := Color("#4a3007")

# ── 水特效素材（KanaWorks_AI，免费商用但必须署名，见 CREDITS.md）
#   裁过：slash 只留第 0-1 行（帧 0-15），impact 只留第 3-5 行（原第 24-47 帧），
#   格子 128²（原 256² 降一半），两张合计显存约 0.7MB
const TEX_SLASH := preload("res://balls/art/fx/fx_water_slash.png")
const TEX_IMPACT := preload("res://balls/art/fx/fx_water_impact.png")
const FX_CELL := 128
const FX_COLS := 8
const IMPACT_ROW0 := 24        # impact 图集里第 30 帧 = 索引 6''')

# ── 2. 状态
rep('''var fly_trails: Array = []     # {p: 握把位置, d: 方向, t: 剩余寿命} —— 飞行拖尾''',
'''var fly_trails: Array = []     # {p: 握把位置, d: 方向, t: 剩余寿命} —— 飞行拖尾

# ── 水特效运行时
var fx_drops: Array = []       # 水珠 {p, v, t, r}
var fx_hits: Array = []        # 命中 {c: 接触点, bp: 球心, d: 冲量方向, t, sc}
var fx_drop_t := 0.0           # 上一次甩水珠过去多久''')

# ── 3. 整段 draw_under 换成带水的版本
i = s.index('# 球底下：握着的戟（视频里画在球后面，杆子从球底下穿出来）')
j = s.index('# 单色四边形（残影用，省 draw call）')
s = s[:i] + new_block + s[j:]

# ── 4. on_spawn 清空
rep('''	_thrust_home()
	fly_trails.clear()''',
'''	_thrust_home()
	fly_trails.clear()
	fx_drops.clear()
	fx_hits.clear()
	fx_drop_t = 0.0''')

# ── 5. interrupt_skill 清空
rep('''	_thrust_home()
	fly_trails.clear()


func param_defs''',
'''	_thrust_home()
	fly_trails.clear()
	fx_drops.clear()
	fx_hits.clear()


func param_defs''')

# ── 6. _tick_fx 老化
rep('''	# 拖尾只留最近几段，别越攒越多
	while keep2.size() > 9:
		keep2.pop_front()
	fly_trails = keep2''',
'''	# 拖尾只留最近几段，别越攒越多
	while keep2.size() > 9:
		keep2.pop_front()
	fly_trails = keep2
	# 水珠：沿切线滑，带阻力减速，0.36 秒散掉
	var keep3: Array = []
	for d in fx_drops:
		d["t"] = float(d["t"]) + dt
		if float(d["t"]) < 0.36:
			d["p"] = (d["p"] as Vector2) + (d["v"] as Vector2) * dt
			d["v"] = (d["v"] as Vector2) * (1.0 - 2.6 * dt)
			keep3.append(d)
	fx_drops = keep3
	# 命中：0.55 秒后彻底删掉
	var keep4: Array = []
	for h in fx_hits:
		h["t"] = float(h["t"]) + dt
		if float(h["t"]) < 0.55:
			keep4.append(h)
	fx_hits = keep4''')

# ── 7. 旋转：甩水珠 + 命中水花
rep('''	var dir := Vector2.UP.rotated(spin_angle)
	spear_dir = dir''',
'''	# 水珠：每 33 毫秒从叉尖沿【切线】甩一颗（水一旦离刃，在台面惯性系里就是直线滑）
	fx_drop_t += dt
	var kk: float = _fx_k()
	while fx_drop_t >= 0.033:
		fx_drop_t -= 0.033
		var tan: Vector2 = Vector2.UP.rotated(spin_angle + PI * 0.5)
		if fx_drops.size() < 40:
			fx_drops.append({
				"p": pos + Vector2.UP.rotated(spin_angle) * _tip_len(),
				"v": tan * (330.0 * kk),
				"t": 0.0,
				"r": (2.4 + 2.2 * _hash1(fx_drops.size() + 5)) * kk,
			})

	var dir := Vector2.UP.rotated(spin_angle)
	spear_dir = dir''')

rep('''			spin_hits[b.get_instance_id()] = lap
			if world.damage(b, spin_damage, self):
				note_skill_hit()''',
'''			spin_hits[b.get_instance_id()] = lap
			if world.damage(b, spin_damage, self):
				note_skill_hit()
			# 命中水花：接触点在球缘朝支点那一侧（不是球心）
			var n: Vector2 = b.pos - pos
			if n.length() < 0.01:
				n = Vector2.RIGHT
			n = n.normalized()
			_fx_hit(b.pos - n * (b.radius * 0.86), b.pos, n,
				[0.62, 0.80, 1.15][mini(lap, 2)])''')

# ── 8. 掷中 / 插墙 的水花
rep('''			var tip_at: Vector2 = b.pos - spear_dir * (b.radius * 0.92)
			_lodge(tip_at, pin_time, true)''',
'''			var tip_at: Vector2 = b.pos - spear_dir * (b.radius * 0.92)
			_fx_hit(tip_at, b.pos, spear_dir, 1.15)
			_lodge(tip_at, pin_time, true)''')

rep('''		_lodge(tp, thrust_out, false)''',
'''		_fx_hit(tp, tp, spear_dir, 0.75)
		_lodge(tp, thrust_out, false)''')

# ── 9. 加 _fx_hit
rep('''# 确定性伪随机（同一帧重画结果一致，截图才可复现）''',
'''# 记一次命中（接触点、球心、冲量方向、规模）
func _fx_hit(contact: Vector2, ball_at: Vector2, dir: Vector2, sc: float) -> void:
	fx_hits.append({"c": contact, "bp": ball_at, "d": dir.normalized(), "t": 0.0, "sc": sc})
	while fx_hits.size() > 6:
		fx_hits.pop_front()


# 确定性伪随机（同一帧重画结果一致，截图才可复现）''')

io.open(p, 'w', encoding='utf-8').write(s)
print("patched, 长度", len(s))
