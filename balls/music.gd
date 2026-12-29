extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  音符球
#  · 每隔一段时间在自己脚下放一道音符波
#  · 波就是水波：从波源朝四面八方传，撞到墙就反弹、继续传，所以形状会被墙切、
#    越弹越不圆（用「沿方向走一段距离、遇墙翻向」的方式算波前，不是画圆环）
#  · 波前走过敌人扣 wave_damage；波在墙之间来回折返，扫过几遍就扣几遍，不封顶
#  · 同一道波里，敌人被原波扫过一次、又被反射波扫到的那一刻，额外禁锢 stun_time 秒
#    （只给这一次；之后继续折返不再重复定身，否则等于永久禁锢）
#  · 释放间隔一次比一次短，一直压到 wave_interval_min 为止
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var wave_interval := 6.0        # 第一次隔多久放一波
var wave_interval_step := 0.4   # 之后每放一波再缩短多少秒
var wave_interval_min := 3.0    # 最短缩到多少秒
var wave_life := 4.6            # 一波从发出到消失共几秒
var wave_reach := 660.0        # 这 3 秒里波前沿反射路径一共走多远
var wave_damage := 1.5          # 被波前扫到一次扣多少血
var wave_band := 26.0           # 波前厚度（判定宽度 + 画多粗）
var stun_time := 1.8            # 夹在两波之间的禁锢时长
var note_count := 10            # 波前挂几个音符（纯视觉）

# ── 运行时状态
var waves: Array = []           # 每波一个字典：o 波源 / t 已存活 / hit 命中次数 / glow 刚放出来的亮度
var cool_t := 0.0               # 距离下一波还有多久
var wave_count := 0             # 本局已经放过几波
var cast_flash := 0.0           # 刚放波时球本身闪一下

# ── 碰撞涟漪（纯视觉，不参与任何数值判定）
# 本体跟别的球撞上时，一圈光从自己球面冒出来往外荡，撞得越勤冒得越密
const BUMP_LIFE := 0.50         # 一圈涟漪从冒出到散尽用几秒
const BUMP_MAX := 6             # 同时最多留几圈，撞得再密也不会糊成一团
var bumps: Array = []           # 每圈一个字典：dir 撞击方向 / t 已存活
var body_t := 0.0               # 盘面反光转动的相位（纯视觉，跟机制无关）

# ── 节奏脉冲（纯动画，2026-12-11 用户：「自身一直释放节奏脉冲，但只是动画效果」）
#   每隔一小会儿从球面荡出一圈细环往外走，像心跳一样一直有。
#   ⚠ 只画，不参与任何判定；也不跟「有没有波」绑死 —— 一直有。
var pulse_gap := 0.55           # 每隔多久荡出一圈
const PULSE_LIFE := 0.85        # 一圈从冒出到散尽
const PULSE_MAX := 5            # 同时最多留几圈
var pulses: Array = []          # 每圈一个字典：t 已存活
var _pulse_t := 0.0


# ═══════════════════════════════════════════════════════════════
#  音乐（2026-12-11 用户改口径）
#   「只要音符波浪存在，就不停的释放音乐」
#   「碰撞有碰撞的独立没有曲调的音效」
#
#  曲子是《小星星》头两句，14 个音循环，由 update 里的节拍器一个个往外送 ——
#  只要场上还挂着一道波就一直唱，波全散了就停，下一波从第一个音重新起头。
#  ⚠ 全部现场合成，包里一个 wav 都没塞：一条 440Hz 的波形靠 pitch_scale 变调唱整首。
# ═══════════════════════════════════════════════════════════════
const SONG_FREQ := [
	523.25, 523.25, 783.99, 783.99, 880.00, 880.00, 783.99,   # 一闪一闪亮晶晶
	698.46, 698.46, 659.25, 659.25, 587.33, 587.33, 523.25,   # 满天都是小星星
]
# 每个音占几拍。原曲是「一 闪 一 闪 亮 晶 晶—|」，每句最后那个音是二分音符（拖长一倍），
#   这一段拖长本身就是句尾的换气。2026-12-11 用户：「你中间不间断一下吗，应该要有空拍啊」
#   → 光靠拖长还不够明显，句尾再补一个 rest_beat 的整拍空歇。
const SONG_LEN := [1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 2]
var music_beat := 0.45           # 一拍多长（秒）—— 越短歌跑得越快
var rest_beat := 0.75            # 一句唱完，空这么久（拍）再起下一句
var song_i := 0                  # 下一个该弹第几个音
var _beat_t := 0.0               # 距离下一个音还有多久

# ═══════════════════════════════════════════════════════════════
#  自定义曲目（2026-12-11 用户问「想加入更多音乐怎么自行导入」）
#
#  用法：把 .ogg / .mp3 / .wav 丢进  user://音乐/ ，然后在参数页
#  「音乐 · 自定义曲目」里填文件名（例：天空之城.mp3）。
#  填了就用你的曲子，留空（或找不到文件）就回落到内置《小星星》。
#
#  ⚠ 只认 user:// 和绝对路径，绝不往 res:// 里塞 —— 曲子不进仓库、不进发行包，
#    包体一个字节都不涨（用户那包已经为了体积删过一堆东西）。
# ═══════════════════════════════════════════════════════════════
const MUSIC_DIR := "user://音乐"
const TRACK_DB := -9.0
# 音乐盒总音量：0 = 静音，100 = 各轨按自己的基准响（原样），200 = +6dB
#   ⚠ 曲目 / 内置小星星 / 碰撞闷响 / 波前叮 全部跟着这一个走
var music_volume := 100.0
var _vol_last := 999.0            # 上次套用的 dB 偏移（哨兵：没套过）


# 0~200 → dB 偏移。0 直接压到听不见，别给 -inf（某些驱动会抽风）
func _vol_off() -> float:
	if music_volume <= 0.01:
		return -80.0
	return linear_to_db(clampf(music_volume / 100.0, 0.001, 2.0))


# 音量改了就把四类播放器全刷一遍（都是便宜操作，且只在真变的时候走）
func _apply_volume() -> void:
	var off := _vol_off()
	if is_equal_approx(off, _vol_last):
		return
	_vol_last = off
	for p in _note_players:
		if is_instance_valid(p):
			p.volume_db = float(p.get_meta("base_db", 0.0)) + off
	for p in _thud_players:
		if is_instance_valid(p):
			p.volume_db = float(p.get_meta("base_db", 0.0)) + off
	if _track_player != null and is_instance_valid(_track_player):
		_track_player.volume_db = float(_track_player.get_meta("base_db", TRACK_DB)) + off


# 曲库：user://音乐/ 里所有 ogg / mp3 / wav，按名字排好
#   ⚠ 只扫这个目录，不碰 res://（曲子不进仓库、不进发行包）
func _scan_tracks() -> Array:
	# 目录不在就建出来：玩家第一次点开音乐盒，总得有地方丢歌
	if DirAccess.open(MUSIC_DIR) == null:
		DirAccess.make_dir_recursive_absolute(MUSIC_DIR)
	var names: Array = []
	var dir := DirAccess.open(MUSIC_DIR)
	if dir == null:
		return names
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir():
			var low := fn.to_lower()
			if low.ends_with(".ogg") or low.ends_with(".mp3") or low.ends_with(".wav"):
				names.append(fn)
		fn = dir.get_next()
	dir.list_dir_end()
	names.sort()
	return names
# 两波之间空多久才算「真断了」。
#   ⚠ 2026-12-11 用户：「下一个波消失和下一个波出现中间有间隔，音乐在中间中断；
#     但如果消失前已经有新波出现，音乐就不停，反复循环」——
#     一个物理帧的空档（16ms）不该算断，不然一波接一波的时候曲子会被掐一下再从头起
const GAP_GRACE := 0.12
var music_file := ""             # 空 = 内置小星星
var _track_stream: AudioStream = null
var _track_name := "<never>"      # 上次加载的文件名（哨兵：从没加载过）
var _track_player: AudioStreamPlayer = null
var _gap_t := 0.0                # 场上没波的时间
var _note_stream: AudioStreamWAV = null
var _note_players: Array = []    # 4 个轮转：音很密时不会互相掐断
var _note_pi := 0

# 碰撞音（无曲调）：一记闷「咚」，跟旋律彻底分开
var _thud_stream: AudioStreamWAV = null
var _thud_players: Array = []
var _thud_pi := 0
var _thud_cd := 0.0              # 贴着磨的时候别变成机枪


func _mk_player(stream: AudioStreamWAV, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	# 基准电平记在 meta 上，总音量一动就按 base + 偏移 重算
	p.set_meta("base_db", db)
	p.volume_db = db + _vol_off()
	# ⚠⚠⚠ 只能挂 world（main）—— 球是 RefCounted，不是 Node，根本没有 add_child。
	#   代价：球没了播放器还活着，会一直响（用户 2026-12-14 报的问题）。
	#   收尾统一走 main.stop_all_audio()：它扫 main 底下所有 AudioStreamPlayer，
	#   回准备页 / 结算页各调一次。别指望球自己会停。
	world.add_child(p)
	return p


# 「叮」的音色：基音 + 三个泛音 + 快起快落。懒生成，一辈子只合成一次。
func _ensure_note_stream() -> AudioStreamWAV:
	if _note_stream != null:
		return _note_stream
	var rate: int = 22050
	var dur: float = 0.62
	var n: int = int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t: float = float(i) / float(rate)
		# 起音 8ms 淡入（防爆音）+ 指数衰减；尾巴再压一道，切在非零处会「啪」
		var env: float = minf(t / 0.008, 1.0) * exp(-t * 5.4)
		env *= clampf((dur - t) / 0.07, 0.0, 1.0)
		var s: float = sin(TAU * 440.0 * t) * 0.62 \
			+ sin(TAU * 880.0 * t) * 0.20 \
			+ sin(TAU * 1320.0 * t) * 0.085 \
			+ sin(TAU * 2200.0 * t) * 0.035
		data.encode_s16(i * 2, int(clampf(s * env, -1.0, 1.0) * 30000.0))
	_note_stream = AudioStreamWAV.new()
	_note_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_note_stream.mix_rate = rate
	_note_stream.stereo = false
	_note_stream.data = data
	return _note_stream


# 「咚」的音色：往下滑的低频肉 + 一小撮噪声瞬态。
#   ⚠ 没有音高走向，就是一下撞击 —— 用户要的是「独立、没有曲调」的碰撞音
func _ensure_thud_stream() -> AudioStreamWAV:
	if _thud_stream != null:
		return _thud_stream
	var rate: int = 22050
	var dur: float = 0.24
	var n: int = int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261211          # 写死：同一个包每次听起来一样
	for i in n:
		var t: float = float(i) / float(rate)
		var env: float = minf(t / 0.004, 1.0) * exp(-t * 24.0)
		env *= clampf((dur - t) / 0.05, 0.0, 1.0)
		# 95Hz 一路滑到 45Hz：一记闷响，不是音阶
		var body: float = sin(TAU * (95.0 - 50.0 * t) * t) * 0.78
		var noise: float = rng.randf_range(-1.0, 1.0) * exp(-t * 75.0) * 0.42
		data.encode_s16(i * 2, int(clampf((body + noise) * env, -1.0, 1.0) * 26000.0))
	_thud_stream = AudioStreamWAV.new()
	_thud_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_thud_stream.mix_rate = rate
	_thud_stream.stereo = false
	_thud_stream.data = data
	return _thud_stream


func _play_song_note() -> void:
	if world == null:
		return
	if world.get("embed_mode") == true:
		return
	if _note_players.is_empty():
		for _k in 4:
			_note_players.append(_mk_player(_ensure_note_stream(), -11.0))
	var idx: int = _note_pi % _note_players.size()
	_note_pi += 1
	var pl = _note_players[idx]
	if pl == null or not is_instance_valid(pl):
		return
	var f: float = float(SONG_FREQ[song_i % SONG_FREQ.size()])
	song_i += 1
	pl.pitch_scale = clampf(f / 440.0, 0.25, 4.0)
	pl.play()


func _play_thud() -> void:
	if world == null or _thud_cd > 0.0:
		return
	if world.get("embed_mode") == true:
		return
	_thud_cd = 0.06
	if _thud_players.is_empty():
		for _k in 3:
			_thud_players.append(_mk_player(_ensure_thud_stream(), -13.0))
	var idx: int = _thud_pi % _thud_players.size()
	_thud_pi += 1
	var pl = _thud_players[idx]
	if pl == null or not is_instance_valid(pl):
		return
	# 只抖一点点音高做变化，别抖出旋律感
	pl.pitch_scale = fx_randf_range(0.94, 1.06)
	pl.play()


# 节拍器：场上有波就一直唱，波散光了就掐
#   ⚠ 每个音按 SONG_LEN 占拍数走（句尾那个二分音符拖一倍），
#     一句唱完再空 rest_beat 拍 —— 中间要有停顿，不然就是一串没换气的音阶
func _seq_music(dt: float) -> void:
	# ── 优先用玩家自己丢进来的曲子 ──
	if _ensure_track() != null:
		_seq_track(dt)
		return

	# ── 内置《小星星》节拍器 ──
	if waves.is_empty():
		_gap_t += dt
		if _gap_t < GAP_GRACE:
			return
		# 真空档（下一波还没来）：掐掉，下次从第一个音重新起头
		if song_i != 0:
			song_i = 0
			_beat_t = 0.0
		return
	_gap_t = 0.0
	_beat_t -= dt
	if _beat_t > 0.0:
		return
	var i: int = song_i % SONG_FREQ.size()
	_play_song_note()                 # 播当前这个音，song_i 自己 +1
	var beats: float = float(SONG_LEN[i])
	var gap: float = beats * maxf(music_beat, 0.06)
	if (i + 1) % SONG_FREQ.size() == 0:
		gap += maxf(rest_beat, 0.0) * maxf(music_beat, 0.06)
	_beat_t += gap


# 自定义曲目的播放：波在就循环放，真空档就停
func _seq_track(dt: float) -> void:
	if waves.is_empty():
		_gap_t += dt
		if _gap_t < GAP_GRACE:
			return
		var old = _track_player
		if old != null and is_instance_valid(old) and old.playing:
			old.stop()
		return
	_gap_t = 0.0
	var pl = _track_get_player()
	if pl == null:
		return
	if pl.stream != _track_stream:
		pl.stream = _track_stream
	if not pl.playing:
		pl.play()


# 曲子放完自己会回头再来一遍（不依赖文件里有没有标 loop 点）
func _on_track_finished() -> void:
	if waves.is_empty() or not alive:
		return
	var pl = _track_player
	if pl != null and is_instance_valid(pl):
		pl.play()


func _track_get_player():
	if _track_player != null and is_instance_valid(_track_player):
		return _track_player
	if world == null:
		return null
	var pl := AudioStreamPlayer.new()
	pl.set_meta("base_db", TRACK_DB)
	pl.volume_db = TRACK_DB + _vol_off()
	pl.finished.connect(_on_track_finished)
	# ⚠⚠ 同上：球不是 Node，只能挂 main。曲目是循环放的，球没了不会自己停，
	#     收尾靠 main.stop_all_audio()
	world.add_child(pl)
	_track_player = pl
	return pl


# 按 music_file 名字加载曲子。名字没变就返回上次的，改了重新读。
#   支持 .ogg / .mp3 / .wav；先找 user://音乐/，找不到再当路径试一次
func _ensure_track() -> AudioStream:
	if world == null:
		return null
	var want: String = str(music_file).strip_edges()
	if want == _track_name:
		return _track_stream
	_track_name = want
	_track_stream = null
	# 换了曲子：先把旧的掐掉，不然旧曲会一直循环
	if _track_player != null and is_instance_valid(_track_player) and _track_player.playing:
		_track_player.stop()
	if want == "":
		return null
	var path: String = MUSIC_DIR + "/" + want
	if not FileAccess.file_exists(path):
		if FileAccess.file_exists(want):
			path = want
		else:
			push_warning("[音符球] 找不到曲子：%s（应该放在 %s 下）" % [want, MUSIC_DIR])
			return null
	match path.get_extension().to_lower():
		"ogg":
			_track_stream = AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			_track_stream = AudioStreamMP3.load_from_file(path)
		"wav":
			_track_stream = AudioStreamWAV.load_from_file(path)
		_:
			push_warning("[音符球] 不认识的音频格式：%s（只认 ogg / mp3 / wav）" % path.get_extension())
			return null
	if _track_stream == null:
		push_warning("[音符球] 曲子读不出来：%s" % path)
	return _track_stream


func _init() -> void:
	display_name = "音符球"
	color = Color("#9b6be0")
	radius = 62.0
	hp = 100.0
	max_hp = 100.0
	mass = 80.0
	travel_speed = 450.0
	contact_damage = 1.0


func on_spawn() -> void:
	waves.clear()
	bumps.clear()
	pulses.clear()
	wave_count = 0
	cast_flash = 0.0
	# 每局从头唱
	song_i = 0
	_beat_t = 0.0
	_note_pi = 0
	_pulse_t = 0.0
	_thud_cd = 0.0
	_gap_t = 0.0
	_track_name = "<never>"       # 强制下一帧重新读一遍曲子文件（玩家可能刚丢进来）
	for p in _note_players:
		if p != null and is_instance_valid(p):
			p.stop()
	for p in _thud_players:
		if p != null and is_instance_valid(p):
			p.stop()
	if _track_player != null and is_instance_valid(_track_player):
		_track_player.stop()
	# 开局先等一轮，别一出生就贴着人放波
	cool_t = wave_interval
	# ⚠⚠ 预热：音色合成 + 曲子文件读取都在这儿做掉。
	#   留到放波那一帧才做的话，第一次「叮」要等合成/磁盘 IO ——
	#   用户要的是「释放瞬间就响」，这几毫秒的卡顿也算延迟。
	_ensure_note_stream()
	_ensure_thud_stream()
	_ensure_track()


# 本体和别的球撞上时，记一圈涟漪（画在球面上，往外荡）
# 只画给自己看，不扣血、不影响走位；撞谁、被谁撞都算
func on_contact(other) -> void:
	super.on_contact(other)
	if other == null or other.is_gone():
		return
	# 碰撞音：一记闷响，跟旋律那条线彻底分开（2026-12-11 用户要求）
	_play_thud()
	var d: Vector2 = other.pos - pos
	if d.length() < 0.001:
		d = Vector2.RIGHT.rotated(randf() * TAU)
	d = d.normalized()
	# 环是绕着球心画的，起点就压在自己球面上，所以是「从表面荡出来」
	bumps.append({"dir": d, "t": 0.0})
	# 定身贴着磨的时候每 0.18 秒就撞一次，超出上限就把最老的一圈挤掉
	if bumps.size() > BUMP_MAX:
		bumps.remove_at(0)


# 曲目表：第一项是内置《小星星》，后面接 user://音乐/ 里扫到的文件。
#   ⚠ 存档里存的名字如果已经被删了，也要留一行「（文件没了）」占着位，
#     否则 pick 会显示第 1 项却还往存档里塞旧名字，两边对不上。
func _track_options() -> Array:
	var opts: Array = [{"label": "内置《小星星》", "value": ""}]
	var cur: String = str(music_file).strip_edges()
	var found := false
	for n in _scan_tracks():
		opts.append({"label": str(n), "value": str(n)})
		if str(n) == cur:
			found = true
	if cur != "" and not found:
		opts.append({"label": cur + "（文件不在了）", "value": cur})
	return opts


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "wave_interval", "label": "释放 · 首次间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1},
		{"key": "wave_interval_step", "label": "释放 · 每次缩短（秒）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.05},
		{"key": "wave_interval_min", "label": "释放 · 最短间隔（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "wave_life", "label": "波 · 从发出到消失（秒）", "type": "num", "min": 0.3, "max": 15.0, "step": 0.1},
		{"key": "wave_reach", "label": "波 · 这段时间走多远", "type": "num", "min": 100.0, "max": 6000.0, "step": 20.0},
		{"key": "wave_damage", "label": "波 · 每次扫到伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "wave_band", "label": "波 · 波前厚度", "type": "num", "min": 4.0, "max": 160.0, "step": 1.0},
		{"key": "stun_time", "label": "禁锢 · 时长（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},
		{"key": "note_count", "label": "视觉 · 波前音符数", "type": "num", "min": 0.0, "max": 40.0, "step": 1.0},
		# ── 音乐盒 ──
		#   曲目不再手打文件名：扫 user://音乐/ 列成一张表，左右翻页挑
		{"key": "music_volume", "label": "音乐盒 · 总音量（0 静音 / 100 原样）", "group": "音乐盒", "type": "num", "min": 0.0, "max": 200.0, "step": 5.0},
		{"key": "music_file", "label": "音乐盒 · 曲目", "group": "音乐盒", "type": "pick", "options": _track_options()},
		{"key": "music_beat", "label": "音乐盒 · 一拍时长（秒 / 仅小星星）", "group": "音乐盒", "type": "num", "min": 0.06, "max": 2.0, "step": 0.01},
		{"key": "rest_beat", "label": "音乐盒 · 句尾空拍（拍 / 仅小星星）", "group": "音乐盒", "type": "num", "min": 0.0, "max": 4.0, "step": 0.05},
		{"key": "pulse_gap", "label": "视觉 · 节奏脉冲间隔（秒）", "type": "num", "min": 0.1, "max": 4.0, "step": 0.05},
	])
	return d


# 这一次放完，下一次要等多久
func cur_interval() -> float:
	return maxf(wave_interval_min, wave_interval - wave_interval_step * float(wave_count))


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	_apply_volume()          # 参数页一拖音量，这里下一帧就跟上
	body_t += dt
	if not alive:
		waves.clear()
		bumps.clear()
		pulses.clear()
		if _track_player != null and is_instance_valid(_track_player) and _track_player.playing:
			_track_player.stop()
		return

	cast_flash = maxf(0.0, cast_flash - dt * 5.0)
	_thud_cd = maxf(0.0, _thud_cd - dt)

	# 碰撞涟漪推进：活过 BUMP_LIFE 就扔掉
	if not bumps.is_empty():
		var keep_b: Array = []
		for bp in bumps:
			bp["t"] = float(bp["t"]) + dt
			if float(bp["t"]) < BUMP_LIFE:
				keep_b.append(bp)
		bumps = keep_b

	# 节奏脉冲：一直往外荡，跟有没有波无关（纯动画）
	_pulse_t -= dt
	if _pulse_t <= 0.0:
		_pulse_t += maxf(pulse_gap, 0.1)
		pulses.append({"t": 0.0})
		if pulses.size() > PULSE_MAX:
			pulses.remove_at(0)
	if not pulses.is_empty():
		var keep_p: Array = []
		for pu in pulses:
			pu["t"] = float(pu["t"]) + dt
			if float(pu["t"]) < PULSE_LIFE:
				keep_p.append(pu)
		pulses = keep_p

	# 音乐放到这一帧的【最后】再判：_release_wave / _update_waves 都跑完了，
	#   「新波已经在、旧波刚散」这种交接才算得准，不然会提前一帧误判成空档
	# 被压制：节拍停住，不再放新的波（在途的已经被 interrupt_skill 收了）
	if skill_blocked():
		_seq_music(dt)          # 波已经清空 → 让它把曲子/节拍器收掉
		return

	if captured_by != null:
		# 被卷：已经放出去的音符波照常扩散结算；不再起新的一波
		_update_waves(dt)
		_seq_music(dt)
		return

	# 放音符的节奏会被冰霜拖慢：倒计时走得慢 = 隔更久才放一道
	cool_t -= dt * rate_mult()
	if cool_t <= 0.0:
		_release_wave()
		cool_t = cur_interval()

	_update_waves(dt)
	_seq_music(dt)


# 被压制时收招：在途的音波当场散掉（它以发射点为中心独立扩张，
# 人钉住了波还在扫全场，等于这条压制没生效），解封后重新等一个完整间隔
func interrupt_skill() -> void:
	# ⚠ 冷却冻住不重置（用户 2026-12-03：沉默只堵「不能放」，不清空读秒）
	waves.clear()


func _release_wave() -> void:
	wave_count += 1
	cast_flash = 1.0
	note_skill_cast()      # 放出一道音符波 = 一次技能发动
	# 每道波各自定一个「走多远」：不超过设定值，也不超过「到最远角 × 1.25」。
	# 走太远会在场地里来回弹成一团乱线，看不出是水波了
	var far: float = _far_corner(pos)
	waves.append({
		"o": pos,
		"t": 0.0,
		"hit": {},
		"glow": 1.0,
		"reach": minf(maxf(wave_reach, 100.0), far * 1.25),
	})
	# ⚠⚠⚠ 放波这一下【当场出声】，不许再等 update 末尾那台节拍器。
	#   2026-12-14 用户：「释放音符瞬间直接播放有声音的地方，不然有延迟太难受」。
	#   以前全靠 _seq_music 里 `_beat_t -= dt`，放波时 _beat_t 还剩多少就得等多少 ——
	#   最长一个二分音符（2 拍 ≈ 0.9s），波前都扩散到半个场地了才「叮」。
	_kick_music()


# 释放瞬间的起手音：此刻就响，并把下一拍重新排好（不是另开一条通道）
func _kick_music() -> void:
	if world == null or bool(world.get("embed_mode")):
		return
	# ── 自定义曲目：立刻开播。已经在放就别重头，否则每放一波都被打断重来
	if _ensure_track() != null:
		var pl = _track_get_player()
		if pl != null:
			if pl.stream != _track_stream:
				pl.stream = _track_stream
			if not pl.playing:
				pl.play()
		return
	# ── 内置《小星星》：弹当前这个音，节拍器从这一拍重新倒计时
	#   ⚠ 复用 _play_song_note 同一套取音逻辑，别自己算音高
	_play_song_note()
	var gi: int = (song_i - 1 + SONG_FREQ.size()) % SONG_FREQ.size()
	var gap: float = float(SONG_LEN[gi]) * maxf(music_beat, 0.06)
	if (gi + 1) % SONG_FREQ.size() == 0:
		gap += maxf(rest_beat, 0.0) * maxf(music_beat, 0.06)
	_beat_t = gap


# 波源到场地四个角里最远的那个
func _far_corner(p: Vector2) -> float:
	var r: Rect2 = world.ARENA if world != null else Rect2(0, 0, 820, 820)
	var best: float = p.distance_to(r.position)
	best = maxf(best, p.distance_to(Vector2(r.end.x, r.position.y)))
	best = maxf(best, p.distance_to(r.end))
	best = maxf(best, p.distance_to(Vector2(r.position.x, r.end.y)))
	return best


# 波前沿反射路径已经走了多远
func _traveled(w: Dictionary) -> float:
	var life: float = maxf(wave_life, 0.05)
	return float(w.get("reach", wave_reach)) * clampf(float(w["t"]) / life, 0.0, 1.0)


func _update_waves(dt: float) -> void:
	if waves.is_empty():
		return
	var keep: Array = []
	for w in waves:
		w["t"] = float(w["t"]) + dt
		w["glow"] = maxf(0.0, float(w["glow"]) - dt * 4.0)

		if float(w["t"]) >= maxf(wave_life, 0.05):
			continue          # 到点就散

		_scan(w)
		keep.append(w)
	waves = keep


# 波前这一刻已经扫过 p 几遍。
# 做法是把矩形沿 x、y 两个方向无限镜像铺开：p 的每一个镜像副本都对应一条真实存在的
# 「反射 n 次之后打到这里」的路，副本到波源的直线距离就是那条路的路程。
# 数一数有多少个副本落在波前已经走到的距离内，就是「这一波扫过它几次」。
# 以前只算「直达 + 撞最近一面墙回来」两条，于是第三遍往后一律不算——来回折返的波
# 明明把人扫了五六遍，只扣两次血。
func _swept(o: Vector2, p: Vector2, rect: Rect2, D: float, half: float) -> int:
	var w: float = rect.size.x
	var h: float = rect.size.y
	if w <= 0.001 or h <= 0.001:
		return 0

	var lim: float = D + half          # 波前前沿 + 厚度，够到这个距离的副本就算扫过
	var lim2: float = lim * lim
	var ux: float = p.x - rect.position.x
	var uy: float = p.y - rect.position.y
	# 超出 lim 的副本不可能被够到，按场地尺寸算出要枚举几格就够，别白算
	var nx: int = int(ceil(lim / w))
	var ny: int = int(ceil(lim / h))

	var n := 0
	for i in range(-nx, nx + 1):
		# 偶数格是原样平移过来的，奇数格是翻面过来的（镜像世界一格一格翻着排）
		var mx: float = rect.position.x + float(i) * w
		mx += ux if (i % 2 == 0) else (w - ux)
		for j in range(-ny, ny + 1):
			var my: float = rect.position.y + float(j) * h
			my += uy if (j % 2 == 0) else (h - uy)
			if o.distance_squared_to(Vector2(mx, my)) <= lim2:
				n += 1
	return n


func _scan(w: Dictionary) -> void:
	if world == null or wave_damage <= 0.0:
		return

	var o: Vector2 = w["o"]
	var D: float = _traveled(w)
	var hit: Dictionary = w["hit"]
	var rect: Rect2 = world.ARENA

	for b in foe_pool():
		if b == self or b.is_gone():
			continue

		var half: float = wave_band * 0.5 + b.hit_radius()
		var swept: int = _swept(o, b.pos, rect, D, half)
		var st: int = int(hit.get(b, 0))
		if swept <= st:
			continue
		hit[b] = swept

		# 这一帧多扫过几遍就补几次伤害：波在场地里来回折返，
		# 每回来一趟就再扫一遍，扫几次扣几次，不封顶
		for _k in range(swept - st):
			if world.damage(b, wave_damage, self):
				# 音乐不走命中触发（2026-12-11 用户改口径）：只要有波就一直唱，
				# 由 update 里的 _seq_music 按节拍推进，这里一声音都不发
				# 一道波扫到几个人都只记一次命中，不然折返几下命中率就爆表了
				if not bool(w.get("landed", false)):
					w["landed"] = true
					note_skill_hit()

		# 禁锢只在「原波刚过、反射波头一次回来」那一下给，只给一次。
		# 要是之后每折返一遍都定身，人就被钉死在原地出不来了
		if st < 2 and swept >= 2 and stun_time > 0.0 \
				and not is_ally(b) and b.has_method("apply_stun"):
			var push: Vector2 = b.pos - o
			if push.length() < 0.001:
				push = Vector2.RIGHT
			b.apply_stun(stun_time, push.normalized())


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

const WAVE_COL := Color("#b98cff")
const WAVE_CORE := Color("#efe2ff")
const FRONT_SEG := 80          # 波前采样多少段


func draw_under(ci, font) -> void:
	if not alive or world == null:
		return
	var rect: Rect2 = world.ARENA

	for w in waves:
		var life: float = maxf(wave_life, 0.05)
		var t: float = float(w["t"])
		var D: float = _traveled(w)
		if D < 2.0:
			continue

		# 快消失的最后一小段淡出，别硬切
		var fade: float = clampf((life - t) / (life * 0.22), 0.0, 1.0)
		var pts := _front(w["o"], D, rect)
		# 2026-12-11 用户：「多彩指的是音波而不是上面的小音符」
		#   → 颜色逐点铺，波前本身就是一道彩虹；小音符改成单色白。
		var cols := _rainbow(pts.size(), t, fade)

		# 三层描边的【宽度和透明度】跟原来一模一样，只把颜色换成彩虹：
		#   外柔光 0.10 / 主体 0.46 / 内芯 0.80（以前是哪个数现在还是哪个数，
		#   否则看上去会凭空胖一圈 —— 用户 2026-12-11 一眼睛就看出来了）
		ci.draw_polyline_colors(pts, _fade_cols(cols, 0.10), wave_band * 2.1)
		ci.draw_polyline_colors(pts, _fade_cols(cols, 0.46), wave_band)
		ci.draw_polyline_colors(pts, _core_cols(cols), wave_band * 0.34)

		_draw_notes(ci, font, pts, t, fade)


# 波前：按角度取一圈射线，每条沿反射路径走 D 那么远，落点连起来就是水波的形状。
# 撞过墙、弹回来之后自然就不再是圆了
func _front(o: Vector2, D: float, rect: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in FRONT_SEG + 1:
		var a: float = TAU * float(i) / float(FRONT_SEG)
		# clamp 兜底：反射算到极限情况（正好在墙角、贴墙出发）也绝不让波前跑到场外
		pts.append(_walk(o, Vector2(cos(a), sin(a)), D, rect).clamp(rect.position, rect.end))
	return pts


# 从 o 沿 dir 走 dist，路上撞墙就翻向，返回最终落点。
# 每次都先判「x 和 y 哪面墙先到」，只翻那一轴——比按坐标猜墙稳，角落里不会抖出毛刺
func _walk(o: Vector2, dir: Vector2, dist: float, rect: Rect2) -> Vector2:
	var p := o
	var d := dir
	var left := dist
	var guard := 0
	while left > 0.001 and guard < 12:
		guard += 1

		var tx := 100000.0
		var ty := 100000.0
		if d.x > 0.0001:
			tx = (rect.end.x - p.x) / d.x
		elif d.x < -0.0001:
			tx = (rect.position.x - p.x) / d.x
		if d.y > 0.0001:
			ty = (rect.end.y - p.y) / d.y
		elif d.y < -0.0001:
			ty = (rect.position.y - p.y) / d.y
		tx = maxf(tx, 0.0)
		ty = maxf(ty, 0.0)

		var t: float = minf(tx, ty)
		if t >= left:
			return p + d * left

		if tx <= ty:
			p.x = rect.end.x if d.x > 0.0 else rect.position.x
			p.y += d.y * tx
			d.x = -d.x
		else:
			p.y = rect.end.y if d.y > 0.0 else rect.position.y
			p.x += d.x * ty
			d.y = -d.y

		left -= t
		# 刚翻完向要往外挪一丝，不然还在墙面上会被算出 0 距离
		p += d * 0.5
	return p


# 从 p 沿 d 打到墙还有多远（判定用不到，留着方便调试）
func _exit_dist(p: Vector2, d: Vector2, rect: Rect2) -> float:
	var t := 100000.0
	if d.x > 0.0001:
		t = minf(t, (rect.end.x - p.x) / d.x)
	elif d.x < -0.0001:
		t = minf(t, (rect.position.x - p.x) / d.x)
	if d.y > 0.0001:
		t = minf(t, (rect.end.y - p.y) / d.y)
	elif d.y < -0.0001:
		t = minf(t, (rect.position.y - p.y) / d.y)
	return maxf(t, 0.0)


# 波前的彩虹：沿一圈铺【两整圈】色相。
#   ⚠ 为什么是整数圈：pts 首尾是同一个点（一圈 0..TAU），铺 1.0 圈会在接缝处
#     从紫红硬切回红，看得出一道疤。铺 2 圈首尾色相一致，接缝自己就藏住了。
func _rainbow(n: int, t: float, fade: float) -> PackedColorArray:
	var out := PackedColorArray()
	if n <= 0:
		return out
	var denom: float = float(maxi(n - 1, 1))
	for i in n:
		var h: float = fmod(float(i) / denom * 2.0 + t * 0.16, 1.0)
		out.append(Color.from_hsv(h, 0.74, 1.0, 1.0))
	return out


# 外圈柔光：同一批颜色整体压暗
func _fade_cols(src: PackedColorArray, a: float) -> PackedColorArray:
	var out := PackedColorArray()
	for c in src:
		out.append(Color(c.r, c.g, c.b, a))
	return out


# 内芯：颜色往白里提。
#   ⚠ 提得多一点（0.22 本色 + 0.78 白）是有意的：原来这道芯是 WAVE_CORE（近白淡紫），
#     现在只换色，观感得跟以前那道近白的亮线对得上，不能变成一条饱和的彩线。
func _core_cols(src: PackedColorArray) -> PackedColorArray:
	var out := PackedColorArray()
	for c in src:
		out.append(Color(c.r * 0.22 + 0.78, c.g * 0.22 + 0.78, c.b * 0.22 + 0.78, 0.80))
	return out


# 音符挂在波前上，跟着波一起在场地里跑。
# 2026-12-11 用户：「多彩指的是音波而不是上面的小音符」→ 音符统一成白色，
# 让彩虹留在波上，别两边都花。
const NOTE_COL := Color(1.0, 0.99, 1.0)


# 音符挂在波前上，跟着波一起在场地里跑
func _draw_notes(ci, font, pts: PackedVector2Array, t: float, fade: float) -> void:
	var n: int = maxi(0, int(note_count))
	if n <= 0 or pts.size() < 2:
		return

	for i in n:
		var pos_i: float = float(i) / float(n) * float(pts.size() - 1) + t * 16.0
		var idx: int = int(pos_i) % (pts.size() - 1)
		if idx < 0:
			idx += pts.size() - 1
		var p: Vector2 = pts[idx]
		# 上下轻轻起伏，不是死钉在线上
		p.y += sin(t * 5.2 + float(i) * 1.7) * 5.0
		var fs: int = 40 + int(6.0 * sin(t * 4.0 + float(i) * 2.3))
		var txt: String = "♪"   # ⚠ 只用 ♪：♫ 在内置字体里是缺字，画出来是一截方块
		var w2: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var base: Vector2 = p + Vector2(-w2 * 0.5, fs * 0.35)
		# 三层：深色外发光 → 白色内描边 → 白字面
		#   只描一层深色的话，白字在深场地里会糊成一团
		ci.draw_string_outline(font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7,
			Color(0.10, 0.06, 0.18, 0.55 * fade))
		ci.draw_string_outline(font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3,
			Color(WAVE_CORE, 0.45 * fade))
		ci.draw_string(font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			Color(NOTE_COL, 0.96 * fade))


# ═══════════════════════════════════════════════════════════════
#  本体（2026-12-11 用户：「优化一下音符球，精致外貌」）
#
#  长成一张黑胶唱片：深紫黑的盘面 + 一圈圈密纹 + 缓慢转动的反光，
#  中心压一张彩色标签写着音符，标签颜色跟着 color 走（玩家改球色它跟着变）。
#
#  ⚠ 纯画法。碰撞半径 / 掩码 / 判定一个数都没动，球还是那颗 62 半径的圆。
# ═══════════════════════════════════════════════════════════════
const VINYL_BASE := Color("#1d1529")
const VINYL_DEEP := Color("#0c0813")
const GROOVE_COL := Color(0.60, 0.47, 0.88)

func _draw_body(ci, font) -> void:
	var r := radius
	var t: float = body_t

	# ① 贴地的暗影：往下偏一丁点，球才像「立在场地上」而不是贴纸
	ci.draw_circle(pos + Vector2(0.0, r * 0.07), r * 1.01, Color(0, 0, 0, 0.26))
	# ② 盘面
	ci.draw_circle(pos, r, VINYL_BASE)
	# ③ 盘缘压暗：外两圈一层比一层深，做出厚度
	ci.draw_arc(pos, r - 1.0, 0.0, TAU, 72, Color(VINYL_DEEP, 0.92), 5.0)
	ci.draw_arc(pos, r - 5.0, 0.0, TAU, 72, Color(VINYL_DEEP, 0.45), 4.0)

	# ④ 密纹：0.46r → 0.97r 铺 30 圈，明暗交错 —— 真黑胶就是这质感
	var rings: int = 30
	for i in rings:
		var k: float = float(i) / float(rings - 1)
		var gr: float = r * (0.46 + 0.51 * k)
		var ga: float = 0.055 + 0.045 * (0.5 + 0.5 * sin(k * 42.0 + 1.2))
		ci.draw_arc(pos, gr, 0.0, TAU, 56, Color(GROOVE_COL, ga), 1.3)
	# 每隔一段来一道亮些的「音轨分隔」
	for i in 3:
		ci.draw_arc(pos, r * (0.58 + 0.16 * float(i)), 0.0, TAU, 64,
			Color(GROOVE_COL, 0.16), 1.8)

	# ⑤ 两道反光：绕盘慢慢转，唱片「在转」的感觉全靠它
	var spin: float = t * 0.85
	for i in 2:
		var ang: float = spin + PI * float(i)
		ci.draw_arc(pos, r * 0.80, ang - 0.42, ang + 0.42, 18,
			Color(1.0, 0.98, 1.0, 0.12), r * 0.16)
		ci.draw_arc(pos, r * 0.58, ang - 0.30, ang + 0.30, 14,
			Color(1.0, 0.98, 1.0, 0.07), r * 0.11)

	# ⑥ 中心标签：一道暗沟隔开 + 彩色圆标 + 白音符
	var lr: float = r * 0.40
	ci.draw_arc(pos, lr + 2.5, 0.0, TAU, 56, Color(VINYL_DEEP, 0.85), 3.0)
	ci.draw_circle(pos, lr, color)
	ci.draw_arc(pos, lr, 0.0, TAU, 48, Color(1, 1, 1, 0.30), 1.6)
	# 标签里一道左上打来的细高光，别让它变成一块死色
	ci.draw_arc(pos, lr * 0.78, PI * 1.08, PI * 1.62, 16, Color(1, 1, 1, 0.16), 2.2)

	var fs: int = int(clampf(r * 0.46, 18.0, 46.0))
	var mark := "♪"
	var mw: float = font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var mbase: Vector2 = pos + Vector2(-mw * 0.5, fs * 0.36)
	ci.draw_string_outline(font, mbase, mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3,
		Color(0.06, 0.03, 0.10, 0.55))
	ci.draw_string(font, mbase, mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(1.0, 0.98, 1.0, 0.95))
	# 中心轴孔
	ci.draw_circle(pos, maxf(r * 0.045, 1.6), Color(VINYL_DEEP, 0.90))

	# ⑦ 外缘高光（左上）+ 底色反光（右下），体积感
	ci.draw_arc(pos, r - 2.2, PI * 1.02, PI * 1.62, 22, Color(1, 1, 1, 0.30), 2.6)
	ci.draw_arc(pos, r - 2.2, PI * 0.06, PI * 0.52, 18, Color(GROOVE_COL, 0.22), 2.2)


# 本体全归自己画了，main 不许再画那个实心圆（球库/名单/图鉴也走这条路，
# 不返 true 的话球库里会是一颗纯色紫球，跟场上这张唱片对不上）
func has_custom_body() -> bool:
	return true

# 冷却进度环画在 r+16（线宽 7，外沿到 1.31r），图标不整体缩一档会被格子裁掉
func icon_margin() -> float:
	return 1.33


func draw_extra(ci, font) -> void:
	if not alive:
		return

	var r := radius
	# 本体先画，涟漪 / 冷却环再盖上去
	_draw_body(ci, font)

	# 节奏脉冲：一圈细环从球面一直荡到 2.1 倍半径
	#   2026-12-11 用户：「自身一直释放节奏脉冲，但只是动画效果」→ 只有画，不碰任何判定
	for pu in pulses:
		var pk: float = clampf(float(pu["t"]) / PULSE_LIFE, 0.0, 1.0)
		var pfd: float = (1.0 - pk) * (1.0 - pk)
		var pr: float = r * (1.02 + 1.05 * pk)
		ci.draw_arc(pos, pr, 0.0, TAU, 72, Color(WAVE_COL, 0.42 * pfd), 2.4 + 4.0 * pfd)
		ci.draw_arc(pos, pr, 0.0, TAU, 72, Color(WAVE_CORE, 0.22 * pfd), 1.4)

	# 撞上那一瞬间：一圈光从球体表面冒出来，往外荡开
	# 起始半径就贴着球面（0.96r），所以看着是「从表面出来」，不是从球心长出来的
	for bp in bumps:
		var k: float = clampf(float(bp["t"]) / BUMP_LIFE, 0.0, 1.0)   # 0 → 1
		var d: Vector2 = bp["dir"]
		var ang: float = d.angle()
		var fd: float = (1.0 - k) * (1.0 - k)                          # 二次衰减，扫得快
		var rad: float = r * (0.96 + 1.24 * k)                         # 最大荡到 2.2 倍半径

		# 外侧一圈柔光垫底，让环看起来是「光」而不是「线」
		ci.draw_arc(pos, rad, 0.0, TAU, 64, Color(WAVE_COL, 0.26 * fd), 16.0 * fd + 3.0)
		# 主环
		ci.draw_arc(pos, rad, 0.0, TAU, 64, Color(WAVE_COL, 0.55 * fd), 7.0 * fd + 1.6)
		# 内芯细亮环，紧贴在主环内侧
		ci.draw_arc(pos, rad * 0.965, 0.0, TAU, 64, Color(WAVE_CORE, 0.85 * fd), 2.6 * fd + 0.9)

		# 朝被撞的那一侧再压一段更白的弧，方向感就出来了
		ci.draw_arc(pos, rad, ang - 0.80, ang + 0.80, 20,
			Color(1.0, 1.0, 1.0, 0.72 * fd), 4.5 * fd + 1.2)

		# 接触点那小块亮斑，跟着环一起往外挪，像溅出来的一点水花
		var c: Vector2 = pos + d * (r * (0.95 + 0.85 * k))
		ci.draw_circle(c, r * 0.16 * (1.0 - k) + 1.5, Color(WAVE_CORE, 0.60 * fd))

	# 刚放波的那一下，往外荡一圈
	if cast_flash > 0.0:
		var k: float = cast_flash
		ci.draw_arc(pos, r + (1.0 - k) * r * 1.6 + r * 0.2, 0.0, TAU, 48,
			Color(WAVE_COL, 0.55 * k), 6.0 * k + 1.0)
		ci.draw_circle(pos, r * (1.0 + 0.12 * (1.0 - k)), Color(WAVE_COL, 0.18 * k))

	# 冷却进度环
	var tot: float = maxf(cur_interval(), 0.001)
	var t2: float = clampf(1.0 - cool_t / tot, 0.0, 1.0)
	ci.draw_arc(pos, r + 16.0, 0.0, TAU, 64, Color(1, 1, 1, 0.09), 7.0)
	ci.draw_arc(pos, r + 16.0, -PI * 0.5, -PI * 0.5 + TAU * t2, 64,
		Color(WAVE_COL, 0.95), 7.0)

	# 球面正中那个音符已经画进 _draw_body 的中心标签里了，这里不再重复画

	# 挨打白闪：本体自己画以后，main 那一层闪白不会再补，得自己来
	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1, 1, 1, flash * 0.26))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	return "下一波 %.1fs（第%d波）" % [maxf(0.0, cool_t), wave_count + 1]


func codex_intro() -> String:
	return "脚下不断放出一圈圈音符波。波像水波一样撞墙就反弹，被两道波前后夹住的球会被钉在原地动弹不得。"


func codex_points() -> Array:
	return [
		"原地放波，波前顺着反射路径铺满整个场地，形状会被墙切",
		"波在墙之间来回折返，扫过几次就扣几次血，折返得越多次数越多",
		"同一道波里被原波和反射波先后扫到的球，额外被禁锢一段时间",
		"禁锢每道波只给一次，之后再怎么折返也不会重复定身",
		"释放间隔一波比一波短，压到下限之后就一直那么快",
		"本体不撞人，全靠波打输出，本体被撞只会冒一圈涟漪（纯好看，不掉血）",
	]
