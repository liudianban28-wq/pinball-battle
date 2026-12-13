extends RefCounted

# 囚笼阵地 —— 囚笼球砸下来的那一圈圈圆形铁笼，全在这个道具里管。
#
# ⚠ 为什么是一个道具管所有笼，而不是一笼一个道具：
#   main 只在开局调一次 make_contact_prop()，中途新冒出来的笼子没有入口塞进去；
#   笼子还会自己到期消失，而 contact_props 只有「球主死了」这一条移除规则。
#   所以对外只挂一条道具，里面自己数着十几个笼子，生灭全归自己管。
#
# ⚠ 为什么放在 contact_props 而不是在球 update() 里改别人位置：
#   主循环顺序是 球 update → 撞场地墙 → 球对球 → 【道具 step】→ 场地边界再夹一次。
#   在球 update 里改别人的位置会被那个球自己的 vel*dt 再叠一遍；
#   放在道具 step 里才是这一帧最后的物理动作（推出来了就是推出来了）。
#
# 笼子是一堵【圆形墙】，球心能待的区间只有两侧：
#   · 在笼外：球心距 ≥ R + 球半径         （外面撞不进）
#   · 在笼内：球心距 ≤ R - 球半径         （里面出不来）
# 砸下来的那一刻球心在 R 以内 → 它这辈子就在里面了，只能来回撞内壁。

const EPS := 0.0001
# 两只笼子之间至少留这么宽的缝。比这窄就算「叠在一起」，要随机消掉一个。
# ⚠ 不能太小：笼壁自己就 20px 粗，间隙小于 24 时两个环在画面上是【贴着】的，
#   玩家一眼就当成叠了（用户 2026-12-10 截图抓过一次）。
const GAP := 26.0

var _owner_ref: WeakRef

# 每个笼子：
#   c        圆心
#   r        半径（笼壁本身的中线）
#   age      已经活了多久（砸落动画用）
#   left     还剩多久消失
#   slam     砸落动画时长（这段里外侧还不挡人，但里面已经关住了）
#   flash    刚被撞一下的白光（画用）
#   prisoners 里面困着几颗球（画用，每帧重算）
#   hurt     这个笼子有没有伤到过人（一轮施法只记一次技能命中）
var cages: Array = []

var _last_hit: Dictionary = {}    # 球 -> 上次撞击的时刻
var _stone_last: Dictionary = {}  # 小冰壶 -> 上一帧位置（判高速穿壁用）
var _t := 0.0
var _clean_t := 0.0


func _init(owner) -> void:
	_owner_ref = weakref(owner)


func get_owner_ball():
	return _owner_ref.get_ref()


# ⚠⚠ main 的 contact_props 是【按加入顺序】跑 step 的。
#   curling_stone.step() 会把小壶从球堆里推开（_unjam / 球间反弹），
#   笼子要是排在它前面，夹回来的位置下一句就被它推回去了 ——
#   用户 2026-12-14 报的「小冰壶在笼里被挤出来」就是这个。
#   这个标记让 main 把我排到最后再跑：笼壁永远是本帧最后一道约束。
func cage_late() -> bool:
	return true


# 从球主身上读一个参数。参数页改了立刻生效，不用重建道具
func _p(key: String, def: float) -> float:
	var o = get_owner_ball()
	if o == null:
		return def
	if not (key in o):
		return def
	return float(o.get(key))


func add_cage(at: Vector2, r: float, slam: float, life: float, world = null) -> void:
	var cg := {
		"c": at,
		"r": maxf(r, 8.0),
		"age": 0.0,
		"left": maxf(life, 0.05),
		"slam": maxf(slam, 0.0),
		"flash": 0.0,
		"prisoners": 0,
		"hurt": false,
	}
	var rng = world.rng if world != null else null
	cages.append(cg)

	# ⚠⚠ 2026-12-10 用户：「多个笼子叠在一起的话随机消失一个确保不会重叠」。
	#   ⚠⚠⚠ 第二版栽过：只在自己这条阵地的 cages 里查重，**场上第二颗囚笼球摆下的笼子
	#   压根不认识** —— 4 颗囚笼球各砸各的，叠成一坨（用户截图抓到的）。
	#   所以查重必须【跨所有笼子阵地】，用 world.contact_props 扫一遍。
	#   谁活谁死交给战局 rng 抛硬币，不是固定删新的、也不是固定删旧的。
	#   ⚠ 两只环几乎重合时中间只有一条窄缝，球卡进去两边都撞不动，一次都不许发生。
	var new_i: int = cages.size() - 1

	# ① 先和自己这条比
	var i: int = 0
	while i < cages.size():
		if i == new_i:
			i += 1
			continue
		if not _overlap(cages[i], cg):
			i += 1
			continue
		var pick: float = _coin(rng)
		if pick < 0.5:
			cages.remove_at(new_i)      # 新的这只干脆不砸了
			return
		cages.remove_at(i)              # 旧的让位，新的留
		new_i -= 1
	# 删完之后 i 不增：删掉的位置上现在是原来的下一只

	# ② 再和别的囚笼球摆下的比
	if world == null:
		return
	for p in world.contact_props:
		if p == null or p == self:
			continue
		var other = p.get("cages")
		if not (other is Array):
			continue
		var j: int = other.size() - 1
		while j >= 0:
			if j >= other.size():
				j -= 1
				continue
			if not _overlap(other[j], cg):
				j -= 1
				continue
			if _coin(rng) < 0.5:
				_remove_self(cg)        # 新的不砸了
				return
			other.remove_at(j)          # 对方的让位
			j -= 1


# 把自己这只从 cages 里摘掉（new_i 在①里可能已经变过，按对象找最稳）
func _remove_self(cg: Dictionary) -> void:
	var k: int = cages.find(cg)
	if k >= 0:
		cages.remove_at(k)


func _coin(rng) -> float:
	if rng != null and rng is RandomNumberGenerator:
		return rng.randf()
	return randf()


func _overlap(a: Dictionary, b: Dictionary) -> bool:
	return Vector2(a["c"]).distance_to(b["c"]) < float(a["r"]) + float(b["r"]) + GAP


func count() -> int:
	return cages.size()


func total_prisoners() -> int:
	var n := 0
	for cg in cages:
		n += int(cg["prisoners"])
	return n


# ── 每帧 ────────────────────────────────────────────────────────
func step(world, delta: float, _previous_positions: Dictionary) -> void:
	if delta <= 0.0:
		return
	_t += delta

	var keep: Array = []
	for cg in cages:
		cg["age"] = float(cg["age"]) + delta
		cg["left"] = float(cg["left"]) - delta
		cg["flash"] = maxf(0.0, float(cg["flash"]) - delta * 3.2)
		cg["prisoners"] = 0
		if float(cg["left"]) > 0.0:
			keep.append(cg)
	cages = keep
	if cages.is_empty():
		return

	# 球的集合先拷一份：结算伤害可能弄死球、或者让某个球当场生出毛猴
	var pool: Array = world.balls.duplicate()
	for b in pool:
		if b == null or not is_instance_valid(b):
			continue
		if not b.alive or b.is_gone():
			continue
		var br: float = float(b.collision_radius())
		if br <= 0.0:
			continue
		# 本帧内一颗球可能同时贴着好几个笼子（重叠时），逐个解，
		# 每解完一个就把位置重新夹回场地 —— 否则会被推到墙外面去
		for cg in cages:
			_resolve(world, b, cg, br)

	# ── 小冰壶也要被关住（2026-12-14 用户：小冰壶穿笼子）──
	# ⚠ 小冰壶不是 world.balls 里的东西，它是冰壶球 make_contact_prop() 造出来、
	#   挂在 world.contact_props 里的独立实体（curling_stone.gd）。
	#   上面那个循环只走 balls，所以笼壁对它形同虚设。
	#   这里走 duck typing，认 is_curling_stone() —— 只有小冰壶有这个方法。
	for pr in world.contact_props:
		if pr == null or not is_instance_valid(pr):
			continue
		if not pr.has_method("is_curling_stone") or not pr.is_curling_stone():
			continue
		var sr: float = float(pr.radius)
		if sr <= 0.0:
			continue
		# 上一帧位置：高速壶一帧能跨 50+ 像素，直接跳过整圈笼壁，
		# 光看当前位置会「里外都不在」→ 谁都不管它。
		var last_pos: Vector2 = _stone_last.get(pr, pr.pos)
		_stone_last[pr] = pr.pos
		for cg in cages:
			_resolve_stone(world, pr, cg, sr, last_pos)

	# 字典里的 key 是球本身（引用计数会拖住已死的球），隔两秒扫一遍
	_clean_t += delta
	if _clean_t >= 2.0:
		_clean_t = 0.0
		for k in _last_hit.keys():
			if not is_instance_valid(k) or not k.alive:
				_last_hit.erase(k)
		# ⚠ 小冰壶是 RefCounted：字典键会强引用它，光靠 is_instance_valid 永远为真。
		#   只能按「还在不在 contact_props 里」重建，否则每局都漏一只壶。
		var live := {}
		for p2 in world.contact_props:
			if p2 != null and is_instance_valid(p2) and _stone_last.has(p2):
				live[p2] = _stone_last[p2]
		_stone_last = live


# ── 弹体撞笼壁（2026-12-11 用户：精灵的箭直接穿过笼子）──
# 跟「笼壁被视为墙壁」的口径对齐：球怎么被挡住，弹药就怎么被挡住。
#
# ⚠ 为什么以前弹药能穿：这条阵地只处理 world.balls，而弹药是【球自己数组里的字典】，
#   谁也没来问过它。这里开一个 duck-typing 协议 `block_projectile(b, pad)`，
#   弹药那边（`ball_base.bounce_off_props()`）遍历 world.contact_props 问一遍。
#
# b 是一个弹药字典，至少有 pos / vel 两个键；本函数直接就地改它们。
# 返回 true = 这一帧确实被某个笼壁弹开了。
func block_projectile(b, pad: float) -> bool:
	var p: Vector2 = b["pos"]
	var v: Vector2 = b["vel"]
	var padf: float = maxf(pad, 0.5)
	var hit := false
	for cg in cages:
		var c: Vector2 = cg["c"]
		var r: float = float(cg["r"])
		var d: Vector2 = p - c
		var dist: float = d.length()
		if dist < EPS:
			continue
		var n: Vector2 = d / dist
		var landed: bool = float(cg["age"]) >= float(cg["slam"])
		var inner_r: float = r - padf
		if dist < r:
			if v.dot(n) < 0.0:
				# ⚠⚠ 关键的一条：弹药是【跨帧步进】的（11px/帧），一帧之内完全可能
				#   从墙外跳到墙里、甚至直接跳到笼子内部。只看「现在在不在墙带里」
				#   会漏掉这种穿越 —— 用户看到的就是箭从笼壁上穿过去。
				#   判据：人在圈里、还朝圆心飞 → 认定这一帧是「从外面穿进来的」，弹回去。
				if landed:
					p = c + n * (r + padf)
					v -= 2.0 * v.dot(n) * n
					hit = true
				continue
			# 从里往外：撞到内壁才弹（跟球同一个口径）
			if inner_r > 1.0 and dist >= inner_r:
				p = c + n * inner_r
				v -= 2.0 * v.dot(n) * n
				hit = true
			continue
		# 从外面撞：砸落动画那段时间外壁还不挡球，弹药也不挡
		if not landed:
			continue
		var outer_r: float = r + padf
		if dist <= outer_r and v.dot(n) < 0.0:
			p = c + n * outer_r
			v -= 2.0 * v.dot(n) * n
			hit = true
	if hit:
		b["pos"] = p
		b["vel"] = v
	return hit


# ── 球的【强制位移】撞笼壁（2026-12-11 用户：曼巴把球肘到笼壁上会粘住）──
#
# ⚠ 跟上面 block_projectile 是两回事，别合并：
#   · block_projectile 管【弹体】，东西自己有 pos/vel，就地改就完事；
#   · 这个管【被技能硬推的球】：曼巴的击退是状态驱动 —— 它每帧自己算
#     want = tgt.pos + _hit_dir * step 然后直接 tgt.pos = want，方向存在
#     技能自己手里（_hit_dir），球身上的 vel 根本没人看。所以光反弹 vel 没用，
#     下一帧又被 _hit_dir 拱回墙里 → 用户看到的就是「粘在笼壁上」。
#     这里把位移和方向一起修好，把反射后的方向返回给调用方接手。
#
# from = 这一步之前的位置（判「人在笼里还是笼外」用它，别用 want —— want 可能已经穿墙了）
# want = 想去的位置
# dir  = 推的方向（长度会被保持）
# 返回 {pos, dir, hit}
func block_shove(from: Vector2, want: Vector2, pad: float, dir: Vector2) -> Dictionary:
	var res := {"pos": want, "dir": dir, "hit": false}
	var padf: float = maxf(pad, 0.5)
	for cg in cages:
		var c: Vector2 = cg["c"]
		var r: float = float(cg["r"])
		# 砸落动画期间笼壁还不挡球，也不挡被推的球（跟 _resolve 一个口径）
		if float(cg["age"]) < float(cg["slam"]):
			continue
		var dn: Vector2 = from - c
		var dw: Vector2 = res["pos"] - c
		var dist_n: float = dn.length()
		var dist_w: float = dw.length()
		if dist_w <= 0.001:
			continue
		var nw: Vector2 = dw / dist_w
		if dist_n < r:
			# ── 本来就被关在笼里：内壁挡它，别让它被推出去 ──
			var inner_r: float = r - padf
			if inner_r <= 1.0:
				continue
			if dist_w <= inner_r:
				continue
			res["pos"] = c + nw * inner_r
			# 从里往外撞 → 方向翻向笼心
			res["dir"] = _reflect(res["dir"], nw)
			res["hit"] = true
		else:
			# ── 在外面：外壁挡它 ──
			# ⚠ 只要「落点在墙带里、且还在往笼心推」就算撞上。跨帧穿进去也一并兜住
			var outer_r: float = r + padf
			if dist_w > outer_r:
				continue
			if res["dir"].dot(nw) >= 0.0:
				continue
			res["pos"] = c + nw * outer_r
			res["dir"] = _reflect(res["dir"], nw)
			res["hit"] = true
	return res


func _reflect(v: Vector2, n: Vector2) -> Vector2:
	return v - 2.0 * v.dot(n) * n


# ── 线段式阻挡（2026-12-11 用户：「囚笼壁被视为墙壁有那么难吗」）──
#
# 这是【全场通用】的那一条：main.barrier_block() 会挨个问 contact_props 里的道具
# 「这一段路穿墙了没」。班尼火球 / 强尼炮弹 / 霰弹 / 巨石 / 塔露拉火球 / 芙芙水弹 /
# 宇宙炸弹 / 女皇光矢 / 大圣棒子 / 火炮视线，全都已经走那条路去问法战的屏障了 ——
# 所以只要这里回答一声，它们【全部】当场认笼壁为墙，一个球都不用改。
#
# 返回：null = 没穿墙；否则返回撞到的那个点（跟法战 barrier_hit 的契约一模一样，
#       调用方只看「是不是 null」，所以不许改成别的形状）。
#
# ⚠ 判据是「线段有没有穿过那道环」，不是「现在这个点在不在环上」：
#   弹体一帧走十几像素，用点判会整段跳过去。
# ⚠ 起点和终点都在环内的线段【不算穿墙】（贴着笼子在笼里飞，不该被自己脚下的墙吃掉）。
func segment_block(from: Vector2, to: Vector2):
	for cg in cages:
		# 砸落动画期间笼壁还不算立起来（跟球、跟弹体的口径一致）
		if float(cg["age"]) < float(cg["slam"]):
			continue
		var c: Vector2 = cg["c"]
		var r: float = float(cg["r"])
		var t: float = _ring_hit_t(from, to, c, r)
		if t >= 0.0:
			return from + (to - from) * t
	return null


# 线段 from→to 穿过「以 c 为心、r 为半径的圆边」的参数 t（0~1）；不穿返回 -1。
func _ring_hit_t(from: Vector2, to: Vector2, c: Vector2, r: float) -> float:
	var d: Vector2 = to - from
	var a: float = d.length_squared()
	var f: Vector2 = from - c
	# 一步都没走：按「离环够不够近」判，别把它当成一次穿越
	if a < 0.0001:
		return 0.0 if absf(f.length() - r) <= 2.0 else -1.0
	var bq: float = f.dot(d)
	var cq: float = f.length_squared() - r * r
	var disc: float = bq * bq - a * cq
	if disc < 0.0:
		return -1.0                     # 这条线的延长线都碰不到环
	var sq: float = sqrt(disc)
	var t0: float = (-bq - sq) / a
	var t1: float = (-bq + sq) / a
	if t0 >= 0.0 and t0 <= 1.0:
		return t0
	if t1 >= 0.0 and t1 <= 1.0:
		return t1
	return -1.0


# 小冰壶版的 _resolve：几何完全一样，但没有 collision_radius()/heal()/damage()，
# 只能用 radius + pos + vel。撞笼只给笼子一个闪光反馈，不结算伤害（伤害归大壶管）。
func _resolve_stone(world, st, cg: Dictionary, sr: float, last_pos: Vector2) -> void:
	var c: Vector2 = cg["c"]
	var big_r: float = float(cg["r"])
	var d: Vector2 = st.pos - c
	var dist: float = d.length()
	var n: Vector2 = d / dist if dist > EPS else Vector2.RIGHT
	var inner: float = big_r - sr
	var outer: float = big_r + sr
	var landed: bool = float(cg["age"]) >= float(cg["slam"])

	# ⚠ 逃逸判定必须先做：上一帧还在笼里、这一帧已经跑到笼心距离之外，
	#   说明它是一帧跨过整圈壁的（壶速可以到几千 px/s），得当撞墙处理。
	if inner > 1.0 and last_pos.distance_to(c) < big_r and dist >= big_r:
		cg["prisoners"] = int(cg["prisoners"]) + 1
		st.pos = c + n * inner
		_clamp_stone(world, st, sr)
		var d2: Vector2 = st.pos - c
		var n2: Vector2 = d2.normalized() if d2.length() > EPS else n
		var vn2: float = st.vel.dot(n2)
		if vn2 > 0.0:
			st.vel -= 2.0 * vn2 * n2
		cg["flash"] = 1.0
		return

	if dist < big_r and inner > 1.0:
		# ── 壶在笼里：出不去（不等砸落动画，落地即关）──
		cg["prisoners"] = int(cg["prisoners"]) + 1
		if dist <= inner:
			return
		st.pos = c + n * inner
		var vn: float = st.vel.dot(n)
		if vn > 0.0:
			st.vel -= 2.0 * vn * n
			cg["flash"] = 1.0
		_clamp_stone(world, st, sr)
		return

	# ── 壶在笼外：进不来（砸落动画期间不挡）──
	if not landed:
		return
	if dist >= outer:
		return
	st.pos = c + n * outer
	var vno: float = st.vel.dot(n)
	if vno < 0.0:
		st.vel -= 2.0 * vno * n
		cg["flash"] = 1.0
	_clamp_stone(world, st, sr)


func _clamp_stone(world, st, sr: float) -> void:
	var a: Rect2 = world.ARENA
	if a.size.x <= 1.0 or a.size.y <= 1.0:
		return
	var lo: Vector2 = a.position + Vector2(sr, sr)
	var hi: Vector2 = a.end - Vector2(sr, sr)
	if lo.x > hi.x or lo.y > hi.y:
		return
	st.pos = st.pos.clamp(lo, hi)


func _resolve(world, b, cg: Dictionary, br: float) -> void:
	var c: Vector2 = cg["c"]
	var big_r: float = float(cg["r"])
	var d: Vector2 = b.pos - c
	var dist: float = d.length()
	var n: Vector2 = d / dist if dist > EPS else Vector2.RIGHT
	var inner: float = big_r - br          # 关在里面时，球心最远能到哪
	var outer: float = big_r + br          # 在外面时，球心最近能到哪
	var landed: bool = float(cg["age"]) >= float(cg["slam"])

	if dist < big_r and inner > 1.0:
		# ── 在笼子里：出不去 ──
		# ⚠ 这一段【不等砸落动画】：笼子落地的瞬间球就被关住了，
		#   要等 0.3 秒才开始挡的话，球那 0.3 秒能跑出笼子外面去
		cg["prisoners"] = int(cg["prisoners"]) + 1
		if dist <= inner:
			return
		b.pos = c + n * inner
		b.pos = world._clamp_body(b.pos, world._body_bounds(b))
		var vn: float = b.vel.dot(n)
		# vn > 0 = 正在往外撞内壁
		if vn > 0.0:
			b.vel -= 2.0 * vn * n
			_bump(world, b, cg, vn, true)
		return

	# ── 在笼子外：进不来 ──
	if not landed:
		return
	if dist >= outer:
		return
	b.pos = c + n * outer
	b.pos = world._clamp_body(b.pos, world._body_bounds(b))
	var vn_out: float = b.vel.dot(n)
	# vn < 0 = 正在往里撞笼壁
	if vn_out < 0.0:
		b.vel -= 2.0 * vn_out * n
		_bump(world, b, cg, -vn_out, false)


# 撞了一下笼壁：扣血 / 回血 / 记命中。
#   inside = 是从内侧撞的（这只可能是被关住的球）
func _bump(world, b, cg: Dictionary, impact: float, inside: bool) -> void:
	cg["flash"] = 1.0

	# 轻轻擦一下不算撞：不然贴壁滑行会每帧掉血，看着像被笼子吸血
	if impact < _p("min_impact", 20.0):
		return
	# 同一颗球短时间内只算一次，来回弹的时候按着节奏掉血而不是按帧掉血
	var cd: float = maxf(_p("hit_cooldown", 0.30), 0.02)
	var last = _last_hit.get(b)
	if last != null and _t - float(last) < cd:
		return
	_last_hit[b] = _t

	var owner = get_owner_ball()
	if owner == null:
		return

	if b == owner:
		# 自己的笼子不伤自己；只有自己被关在笼子里的时候，撞内壁才回血
		if inside:
			var hl: float = _p("wall_heal", 4.0)
			if hl > 0.0:
				var got: float = b.heal(hl)
				if got > 0.0:
					b.heal_done += got
					world.float_heal(b.pos, got)
		return

	var dmg: float = _p("wall_damage", 8.0)
	if dmg <= 0.0:
		return
	# 友伤由 main.damage() 自己拦（同队返回 false），这里不重复判断
	if world.damage(b, dmg, owner):
		cg["hurt"] = true
		if owner.has_method("note_cage_hit"):
			owner.note_cage_hit()


# ── 绘制 ────────────────────────────────────────────────────────
func draw(ci) -> void:
	for cg in cages:
		_draw_cage(ci, cg)


func _draw_cage(ci, cg: Dictionary) -> void:
	var c: Vector2 = cg["c"]
	var big_r: float = float(cg["r"])
	var age: float = float(cg["age"])
	var slam: float = float(cg["slam"])
	var left: float = float(cg["left"])
	var flash: float = float(cg["flash"])
	var caught: int = int(cg["prisoners"])

	# 掉落动画：从远处（视觉上大一圈）砸到实地，同时从淡到实
	var a := 1.0
	var k := 1.0
	if slam > 0.001 and age < slam:
		var t: float = clampf(age / slam, 0.0, 1.0)
		var e: float = 1.0 - pow(1.0 - t, 3.0)
		k = 1.85 - 0.85 * e
		a = 0.30 + 0.70 * e
	# 快消失：闪烁淡出，给对手一个「快解脱了」的预告
	if left < 0.7:
		a *= 0.30 + 0.70 * absf(sin(left * 10.0))
	if a <= 0.01:
		return

	var r: float = big_r * k
	var landed: bool = age >= slam

	# 落地冲击波（只在砸完后的 0.45 秒里）
	var shock: float = clampf((age - slam) / 0.45, 0.0, 1.0)
	if slam > 0.001 and age >= slam and shock < 1.0:
		var ring: float = big_r * (1.0 + 0.28 * shock)
		var sa: float = (1.0 - shock) * 0.55
		ci.draw_arc(c, ring, 0.0, TAU, 72, Color(0.86, 0.90, 0.95, sa), 10.0 * (1.0 - shock * 0.6))
		ci.draw_arc(c, ring * 0.94, 0.0, TAU, 72, Color(0.58, 0.64, 0.70, sa * 0.7), 4.0)

	if not landed:
		# 还在天上：落点阴影 + 一圈虚线感的下坠环 + 十字准心
		ci.draw_circle(c, r * 0.92, Color(0.06, 0.08, 0.10, 0.26 * a))
		ci.draw_arc(c, r, 0.0, TAU, 72, Color(0.88, 0.92, 0.97, 0.70 * a), 4.0)
		var arm: float = r * 0.34
		for j in 4:
			var ang: float = TAU * float(j) / 4.0
			var dv := Vector2(cos(ang), sin(ang))
			ci.draw_line(c + dv * (r + 6.0), c + dv * (r + 6.0 + arm),
				Color(0.88, 0.92, 0.97, 0.55 * a), 3.5)
		return

	# ── 底面：笼子投在地上的暗影 ──
	ci.draw_circle(c, r, Color(0.030, 0.042, 0.055, 0.38 * a))
	ci.draw_circle(c, r * 0.96, Color(0.075, 0.092, 0.112, 0.42 * a))

	# ── 顶盖铁丝网：两族互相垂直的斜线，裁在圆里 ──
	var wire := Color(0.76, 0.82, 0.88, 0.52 * a)
	_mesh(ci, c, r * 0.97, Vector2(0.7071, 0.7071), 24.0, wire, 2.0)
	_mesh(ci, c, r * 0.97, Vector2(0.7071, -0.7071), 24.0, wire, 2.0)

	# 盖上的两道同心箍
	ci.draw_arc(c, r * 0.70, 0.0, TAU, 64, Color(0.62, 0.68, 0.74, 0.55 * a), 3.5)
	ci.draw_arc(c, r * 0.38, 0.0, TAU, 48, Color(0.62, 0.68, 0.74, 0.42 * a), 3.0)

	# ── 笼壁：外暗内亮的粗铁环 ──
	ci.draw_arc(c, r + 5.0, 0.0, TAU, 80, Color(0.0, 0.0, 0.0, 0.38 * a), 3.0)
	ci.draw_arc(c, r, 0.0, TAU, 80, Color(0.10, 0.13, 0.16, 0.96 * a), 20.0)
	ci.draw_arc(c, r, 0.0, TAU, 80, Color(0.48, 0.54, 0.60, 0.98 * a), 12.0)
	# 内侧一圈亮边：光从上方压下来，铁环内侧反光
	ci.draw_arc(c, r - 7.0, 0.0, TAU, 80, Color(0.88, 0.92, 0.96, (0.46 + 0.30 * flash) * a), 2.4)
	# 左上高光弧，让环看起来是圆的不是片
	ci.draw_arc(c, r - 3.0, PI * 1.08, PI * 1.60, 24, Color(1.0, 1.0, 1.0, 0.30 * a), 4.0)

	# 关着人：只在【外侧】加一道红光，别把整只笼子染成粉的
	if caught > 0:
		var pulse: float = 0.5 + 0.5 * sin(_t * 6.5)
		ci.draw_arc(c, r + 10.0, 0.0, TAU, 80, Color(0.94, 0.26, 0.19, 0.30 + 0.40 * pulse), 5.0)
		ci.draw_arc(c, r + 10.0, 0.0, TAU, 80, Color(1.0, 0.55, 0.45, 0.18 * pulse), 9.0)

	# ── 铆钉：沿圆周均布的小铁钉 ──
	var posts: int = 20
	var pr: float = clampf(r * 0.042, 2.4, 8.0)
	for i in posts:
		var ang: float = TAU * float(i) / float(posts)
		var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * r
		ci.draw_circle(p, pr, Color(0.09, 0.11, 0.14, 0.95 * a))
		ci.draw_circle(p, pr * 0.60, Color(0.80, 0.85, 0.90, 0.92 * a))
		ci.draw_circle(p + Vector2(-pr * 0.24, -pr * 0.26), pr * 0.26, Color(1.0, 1.0, 1.0, 0.42 * a))

	if flash > 0.02:
		ci.draw_arc(c, r, 0.0, TAU, 80, Color(1.0, 1.0, 1.0, flash * 0.45), 6.0)


# 一族平行斜线，线段裁到圆里。nrm 是这族线的法线方向
func _mesh(ci, c: Vector2, r: float, nrm: Vector2, gap: float, col: Color, w: float) -> void:
	var tt := Vector2(-nrm.y, nrm.x)
	var k: float = -floor(r / gap) * gap
	while k <= r:
		var half: float = sqrt(maxf(r * r - k * k, 0.0))
		if half > 1.0:
			var mid: Vector2 = c + nrm * k
			ci.draw_line(mid - tt * half, mid + tt * half, col, w)
		k += gap
