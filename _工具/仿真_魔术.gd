extends SceneTree

const MAGIC := preload("res://balls/magician.gd")
const BALL := preload("res://ball_base.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	var magic := MAGIC.new()
	var ally := BALL.new()
	var foe := BALL.new()
	magic.world = main
	magic.team = 1
	ally.team = 1
	foe.team = 2
	magic.pos = Vector2(200, 400)
	ally.pos = Vector2(330, 400)
	foe.pos = Vector2(460, 400)
	foe.vel = Vector2(0, 250)
	main.balls = [magic, ally, foe]
	magic.thread_interval = 0.1
	magic.on_spawn()
	var spread := magic.aim_spread
	magic.aim_spread = 0.0  # 功能断言不用随机偏角，命中率单独测。
	var ok := true
	magic.update(0.1)
	ok = ok and magic.skill_cast == 1
	magic.update(0.5)
	ok = ok and foe.skill_blocked() and foe.stun_t == 0.0 and foe.vel == Vector2(0, 250)
	ok = ok and not ally.skill_blocked() and ally.hp == ally.max_hp
	ok = ok and foe.hp < foe.max_hp and magic.skill_hit == 1 and not magic.impact_frames.is_empty()
	magic.silence(1.0)
	ok = ok and magic._threads.is_empty()
	foe.update(2.0)
	ok = ok and not foe.skill_blocked()
	print("MAGIC_BODY ", "PASS" if ok else "FAIL")
	ok = _morph_cases(main, magic, foe) and ok
	magic.aim_spread = spread
	var hits := _aim_cases(main, magic, foe)
	print("MAGIC_AIM %d/100 (moving-target drill)" % hits)
	ok = (hits >= 60 and hits <= 79) and ok
	magic.world = null
	main.balls.clear()
	main.free()
	quit(0 if ok else 1)

func _morph_cases(main, magic, foe) -> bool:
	var elf = load("res://balls/elf.gd").new()
	var fufu = load("res://balls/fufu.gd").new()
	var cosmos = load("res://balls/cosmos.gd").new()
	magic.unsilence()
	magic.hp = 66.0
	magic.team = 3
	main.state = "battle"
	elf.team = magic.team
	elf.mass = 88.0
	elf.shot_cd = 0.4
	elf.seek_range = 700.0
	foe.team = 2
	foe.pos = Vector2(450, 400)
	magic.pos = Vector2(200, 400)
	main.balls = [magic, elf]
	magic.morph_left = 0.0
	magic.update(magic.morph_windup + 0.01)
	main.mimic.tick(main, 0.0)
	var form = main.balls[0]
	var ok: bool = form != magic and form.get_script() == elf.get_script()
	ok = ok and form.hp == 66.0 and form.max_hp == magic.max_hp and form.team == magic.team and form.mass == 88.0 and form.shot_cd == 0.4 and form.display_name == magic.display_name
	if not ok:
		print("MAGIC_MORPH FAIL identity")
		main.mimic.finish(main)
		return false
	main.balls.append(foe)
	magic._cd = 0.0
	main.mimic.tick(main, 0.01)
	ok = ok and not magic._threads.is_empty()
	main.mimic.tick(main, 0.5)
	ok = ok and foe.skill_blocked() and not magic._impacts.is_empty() and magic._impacts.back().target.get_ref() == foe
	foe.unsilence()
	var prev: int = form.skill_cast
	for i in range(90):
		form.update(1.0 / 60.0)
	ok = form.skill_cast > prev
	form.hp = 58.0
	main.mimic.tick(main, magic.morph_duration + 0.01)
	ok = ok and main.balls[0] == magic and magic.hp == 58.0 and magic.team == 3 and magic.skill_cast > prev
	main.mimic.begin_form(main, magic, cosmos)
	form = main.balls[0]
	for i in range(120):
		form.update(1.0 / 60.0)
	main.mimic.finish(main)
	ok = ok and main.balls[0] == magic and main.mimic.forms.is_empty()
	var count: int = main.balls.size()
	main.mimic.begin_form(main, magic, fufu)
	ok = ok and main.balls.size() > count
	main.mimic.finish(main)
	ok = ok and main.balls.size() == count and main.balls[0] == magic
	print("MAGIC_MORPH ", "PASS" if ok else "FAIL")
	return ok


func _aim_cases(main, magic, foe) -> int:
	main.balls = [magic, foe]
	main.rng.seed = 1213
	var hits := 0
	for i in range(100):
		magic.pos = Vector2(190, 410)
		magic._threads.clear()
		magic._impacts.clear()
		foe.hp = foe.max_hp
		foe.silence_t = 0.0
		foe.pos = Vector2(main.rng.randf_range(385.0, 735.0), main.rng.randf_range(115.0, 705.0))
		foe.vel = Vector2.from_angle(main.rng.randf_range(0.0, TAU)) * main.rng.randf_range(250.0, 600.0)
		var dir: Vector2 = magic.aim_thread(foe, main.rng.randf_range(-magic.aim_spread, magic.aim_spread))
		magic._threads.append({"pos": magic.pos + dir * magic.radius * 0.9, "dir": dir, "left": magic.thread_range})
		for frame in range(95):
			foe.pos += foe.vel / 60.0
			main._bounce_walls(foe)
			magic._tick_threads(1.0 / 60.0)
			if foe.skill_blocked():
				hits += 1
				break
			if magic._threads.is_empty():
				break
	return hits
