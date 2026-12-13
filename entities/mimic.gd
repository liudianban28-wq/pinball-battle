extends RefCounted

const BASE := preload("res://ball_base.gd")
const STATE := ["pos", "vel", "hp", "max_hp", "team", "display_name", "alive",
	"flash", "hit_cd", "dmg_dealt", "dmg_taken", "hits_dealt", "hits_taken", "dmg_raw_dealt",
	"dmg_absorbed", "kills", "hp_max_gap", "dps_peak", "dps_log", "heal_total", "heal_done",
	"buff_dealt", "skill_cast", "skill_hit", "death_order", "pct_behind_max", "pct_lead_max",
	"stun_t", "stun_keep", "stun_dir", "silence_t", "launched_t", "slows", "freeze_t", "freeze_keep",
	"burn_stacks", "burn_dot_t", "burn_decay_t", "burn_power", "burn_keep", "burn_src",
	"brittle_mult", "brittle_t", "brittle_src", "pin_by", "pin_proxy", "contacts_prev", "contacts_now",
	"contact_chain", "rear_contact_rounds", "dmg_bonus", "buff_src"]
var requests: Array = []
var forms: Dictionary = {}
var _art: Node2D


func identity(ball):
	return forms[ball].owner if forms.has(ball) else ball


func request(owner) -> void:
	if not requests.has(owner):
		requests.append(owner)


func tick(world, dt: float) -> void:
	for form in forms.keys():
		forms[form].left -= dt
		var timeout: bool = forms[form].left <= 0.0
		if not form.alive and not _held(form):
			end_form(world, form)
		elif timeout and not _held(form) and not _form_busy(form):
			end_form(world, form)
		elif form.alive and not form.pending_death:
			forms[form].owner.tick_needles(form, dt)
	var pending := requests.duplicate()
	requests.clear()
	for owner in pending:
		if owner.is_gone() or owner.skill_blocked() or not world.balls.has(owner) or _held(owner):
			continue
		var options: Array = []
		for b in world.players():
			# ⚠ 这里只看 b.alive，【不能】用 is_gone()（用户 2026-12-03）：
			#   is_gone() 把 pending_death 也算「已经没了」，而大圣挨了致命伤之后
			#   正是 pending_death —— 本体 0 血躺在场上、放出一堆毛猴、等毛猴全灭
			#   才正式结算。旧写法在这一整段里把大圣从候选池踢掉，于是「毛猴满天飞
			#   的那十几秒，魔术球再也变不成大圣」。现在放宽成 alive，照样能复制本体技能。
			#   （魔术球自己 pending_death 时仍然不许发起变身，见上面的 owner.is_gone()）
			if b != owner and b.alive and not b.has_method("aim_thread") and not forms.has(b):
				options.append(b)
		if not options.is_empty():
			begin_form(world, owner, options[world.rng.randi_range(0, options.size() - 1)])


# 模仿体自己「脱手」的技能还没打完（防空球的空袭就是）：变身超时也不换回去。
# 换回去会走 end_form() → interrupt_skill()，把在跑的炮火当场掐死。
func _form_busy(b) -> bool:
	return b.has_method("holds_form") and b.holds_form()


# Some skills hold a direct target reference. Don't swap a target out of an active hold.
func _held(b) -> bool:
	return b.alive and (b.stun_t > 0.0 or b.launched_now() or b.pin_by != null)


func begin_form(world, owner, target) -> void:
	var form = target.get_script().new()
	var params := {}
	for def in target.param_defs():
		var key: String = def.key
		if key in ["hp", "team", "display_name"]:
			continue
		var value = target.radius_for_save() if key == "radius" else target.get(key)
		params[key] = value.to_html() if value is Color else value
	BASE.apply_saved_params(form, params)
	form.world = world
	form.pos = owner.pos
	form.vel = owner.vel
	form.team = owner.team
	form.hp = owner.hp
	form.max_hp = owner.max_hp
	form.on_spawn()
	_swap(world, owner, form)
	forms[form] = {"owner": owner, "left": owner.morph_duration}
	if form.has_method("make_contact_prop"):
		world.contact_props.append(form.make_contact_prop(world.ARENA))
	if world.is_inside_tree() and not is_instance_valid(_art):
		var group := CanvasGroup.new()
		var shader := Shader.new()
		shader.code = "shader_type canvas_item; render_mode unshaded; uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest; void fragment() { vec4 p = textureLod(screen_texture, SCREEN_UV, 0.0); vec3 rgb = p.a > 0.0001 ? p.rgb / p.a : vec3(0.0); float g = dot(rgb, vec3(0.299, 0.587, 0.114)); COLOR *= vec4(vec3(0.22 + 0.77*g), p.a); }"
		var mat := ShaderMaterial.new()
		mat.shader = shader
		group.material = mat
		_art = Node2D.new()
		group.add_child(_art)
		_art.draw.connect(_draw.bind(world, _art))
		world.add_child(group)


func draw_needles(world) -> void:
	for form in forms:
		if not form.is_gone():
			forms[form].owner.draw_needles(world, form)


func draw_impacts(world) -> void:
	for form in forms:
		forms[form].owner.draw_needle_impacts(world)


func redraw() -> void:
	if is_instance_valid(_art):
		_art.queue_redraw()


func _draw(world, art: Node2D) -> void:
	for form in forms:
		if form.is_gone() or world.dbg_mute & world.MUTE_BODY:
			continue
		art.draw_set_transform(world.world_off, 0.0, Vector2.ONE * world.world_zoom)
		if not form.has_custom_body():
			art.draw_circle(form.pos, form.radius, form.color)
			art.draw_arc(form.pos, form.radius - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.35), 3.0)
			art.draw_circle(form.pos + Vector2(-0.32, -0.34) * form.radius, form.radius * 0.30, Color(1, 1, 1, 0.14))
		if not world.dbg_mute & world.MUTE_EXTRA:
			form.draw_extra(art, world.font)
		if not world.dbg_mute & world.MUTE_TEXT and world.font != null:
			art.draw_set_transform(world.world_off, 0.0, Vector2.ONE * world.world_zoom)
			var hp: String = world._fmt_hp(form.hp)
			var size := int(clampf(form.radius * 0.72, 18.0, 52.0))
			var width: float = world.font.get_string_size(hp, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			var at: Vector2 = form.pos + Vector2(-width * 0.5, size * 0.36)
			art.draw_string_outline(world.font, at, hp, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color.BLACK)
			art.draw_string(world.font, at, hp, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)


func _swap(world, from, to) -> void:
	var idx: int = world.balls.find(from)
	if idx < 0:
		return
	for key in STATE:
		to.set(key, from.get(key))
	world.balls[idx] = to
	for b in world.balls:
		for key in ["minion_master", "burn_src", "brittle_src", "buff_src"]:
			if b.get(key) == from:
				b.set(key, to)
		for key in ["contacts_prev", "contacts_now"]:
			var links: Dictionary = b.get(key)
			if links.has(from):
				links[to] = links[from]
				links.erase(from)
		for key in ["contact_chain", "rear_contact_rounds"]:
			var links: Dictionary = b.get(key)
			if links.has(from.get_instance_id()):
				links[to.get_instance_id()] = links[from.get_instance_id()]
				links.erase(from.get_instance_id())
	if world._ghost.has(from):
		world._ghost[to] = world._ghost[from]
		world._ghost.erase(from)
	if world.rec_ids.has(from):
		world.rec_ids[to] = world.rec_ids[from]
		world.rec_ids.erase(from)
	if world.winner_side == from:
		world.winner_side = to
	from.alive = false


func end_form(world, form) -> void:
	var owner = forms[form].owner
	forms.erase(form)
	form.interrupt_skill()
	if form.pending_death:
		world._finish_death(form, null)
	form.on_battle_reset()
	for i in range(world.balls.size() - 1, -1, -1):
		var b = world.balls[i]
		if b.is_minion and b.minion_master == form:
			b.alive = false
			b.minion_master = null
			world.rec_ids.erase(b)
			world.balls.remove_at(i)
	for i in range(world.contact_props.size() - 1, -1, -1):
		if world.contact_props[i].get_owner_ball() == form:
			world.contact_props.remove_at(i)
	_swap(world, form, owner)
	form.world = null
	redraw()


func finish(world) -> void:
	requests.clear()
	for form in forms.keys():
		end_form(world, form)
