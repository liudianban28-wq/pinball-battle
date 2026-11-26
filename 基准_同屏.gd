extends SceneTree

# 一次性性能基准：火球 + 龙卷球强普，同屏绘制一个「逻辑帧」要多久。
# 用法：
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://基准_同屏.gd"
# 注意必须 --windowed：headless 下绘制命令会被 dummy 渲染器吞掉，测不出东西。
#
# 测三组，各自算平均：
#   A 只有火球（3 个，每个拉满 57 段火路）
#   B 只有龙卷球（3 个，全在强普状态）
#   C 两种一起（3 + 3）
# 每组前 40 帧预热不进统计。

const FIRE := preload("res://balls/fire.gd")
const TOR := preload("res://balls/tornado.gd")

const WARM := 40
const MEASURE := 100
const MODES := ["A 只有火球 x3", "B 只有龙卷强普 x3", "C 火 x3 + 龙卷 x3", "D 只算不画（对照用）"]

var _d = null
var _f := 0
var _phase := 0
var _acc := 0
var _n := 0
var _out: Array = []


class Bench extends Node2D:
	var fires: Array = []
	var tors: Array = []
	var mode := 0
	var last_us := 0

	func _draw() -> void:
		var t0: int = Time.get_ticks_usec()
		match mode:
			0:
				for f in fires:
					f.draw_under(self, null)
					f.draw_extra(self, null)
			1:
				for t in tors:
					t.draw_under(self, null)
					t.draw_extra(self, null)
			2:
				for f in fires:
					f.draw_under(self, null)
					f.draw_extra(self, null)
				for t in tors:
					t.draw_under(self, null)
					t.draw_extra(self, null)
		last_us = Time.get_ticks_usec() - t0


func _initialize() -> void:
	_d = Bench.new()
	root.add_child(_d)

	for i in 3:
		_d.fires.append(_mk_fire(Vector2(300.0 + i * 90.0, 700.0)))
	for i in 3:
		_d.tors.append(_mk_tor(Vector2(300.0 + i * 120.0, 1400.0)))

	process_frame.connect(_tick)


func _mk_fire(p: Vector2):
	var f = FIRE.new()
	f.alive = true
	f.pos = p
	f.on_spawn()
	# 造一条拉满的火路：长度按真实速度 200px/s × fire_life 4s ≈ 800px，
	# 段数跟着 SEG_STEP 走——段数是会变的，写死一个数测出来的东西不作数
	var seg_len: float = float(FIRE.SEG_STEP)
	var nseg: int = int(800.0 / seg_len)
	for i in nseg:
		var a: Vector2 = p - Vector2(seg_len * float(i), 0.0)
		var b: Vector2 = p - Vector2(seg_len * float(i + 1), 0.0)
		f.trail.append({"a": a, "b": b, "t": float(i) * 0.05})
	print("火路：%d 段（SEG_STEP=%.0f）" % [nseg, seg_len])
	return f


func _mk_tor(p: Vector2):
	var t = TOR.new()
	t.alive = true
	t.pos = p
	t.on_spawn()
	t.phase = 1                 # Phase.VORTEX
	t.vortex_radius = 420.0
	t.spin_ang = 1.3
	return t


func _tick() -> void:
	_d.mode = _phase
	_d.queue_redraw()
	_f += 1
	if _f <= WARM:
		return
	_acc += _d.last_us
	_n += 1
	if _n >= MEASURE:
		_out.append("%s：平均 %.2f ms/帧（%d 次采样）" % [
			MODES[_phase], float(_acc) / float(_n) / 1000.0, _n])
		_phase += 1
		_acc = 0
		_n = 0
		_f = 0
		if _phase >= MODES.size():
			print("\n════ 基准结果 ════")
			for s in _out:
				print("  ", s)
			print("═════════════════\n")
			quit()
