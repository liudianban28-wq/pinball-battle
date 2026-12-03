extends RefCounted

# 独立战斗道具，不进 balls：没有血条、不会被索敌，也通过独立扫掠与场上的球做实体碰撞。
const EPS := 0.00001
var mass := 1.0
var radius := 24.0
var pos := Vector2.ZERO
var vel := Vector2.ZERO
var hits_since_launch := 0
var _owner_ref: WeakRef
var _touching: Dictionary = {}
var _segments: Dictionary = {}


func _init(owner) -> void:
	_owner_ref = weakref(owner)


func get_owner_ball():
	return _owner_ref.get_ref()


# 两个都在动：转成相对运动后求线段首次进入圆的时刻。
func _entry(rel: Vector2, motion: Vector2, r: float) -> float:
	var c := rel.length_squared() - r * r
	if c <= EPS:
		return 0.0
	var a := motion.length_squared()
	var b := rel.dot(motion)
	var disc := b * b - a * c
	if a <= EPS or b >= 0.0 or disc < 0.0:
		return INF
	var t := (-b - sqrt(disc)) / a
	return t if t >= 0.0 and t <= 1.0 else INF


func _at(b, prev: Dictionary, t: float) -> Vector2:
	var end: Vector2 = b.pos
	if _segments.has(b):
		var segment: Array = _segments[b]
		return segment[1].lerp(end, clampf((t - float(segment[0])) / maxf(1.0 - float(segment[0]), EPS), 0.0, 1.0))
	var before: Vector2 = prev.get(b, end)
	return before.lerp(end, t)


func _hit_radius(b, owner) -> float:
	return radius + (float(owner.radius) if b == owner else float(b.collision_radius()))


func _can_touch(b, owner) -> bool:
	return not b.is_gone() and (b == owner or b.collision_radius() > 0.0)


func _refresh_contacts(world, owner, prev: Dictionary, ratio: float) -> void:
	for b in _touching.keys():
		if not world.balls.has(b) or not _can_touch(b, owner) or pos.distance_to(_at(b, prev, ratio)) > _hit_radius(b, owner) + 0.005:
			_touching.erase(b)


func _fixed_direction(candidate: Vector2, original: Vector2, away: Vector2) -> Vector2:
	if original.is_zero_approx():
		return Vector2.ZERO
	if candidate.is_zero_approx():
		return away * original.length()
	return candidate.normalized() * original.length()


func _owner_response(owner, n: Vector2) -> void:
	# 速率由交接规则控制，这里只修仍然相向的法向分量；满速也不能穿过去。
	if (vel - owner.vel).dot(n) >= -EPS:
		return
	vel -= 2.0 * minf(vel.dot(n), 0.0) * n
	if not owner.stays_still() and not owner.launched_now() and not owner.frozen_now() and (vel - owner.vel).dot(n) < -EPS and owner.vel.dot(n) > 0.0:
		owner.vel = owner.vel.bounce(n)


func _ordinary_response(world, b, owner, n: Vector2, center: Vector2, small_bounds: Rect2) -> void:
	var incoming: Vector2 = b.vel
	var small_incoming := vel
	var sep := (small_incoming - incoming).dot(n)
	if sep >= -EPS:
		return
	var restitution := clampf(float(owner.small_restitution), 0.0, 1.0)
	var inv_small := 1.0 / maxf(mass, 0.1)
	var inv_ball := 0.0 if world._is_anchor(b) or b.frozen_now() or b.launched_now() else 1.0 / maxf(float(b.mass), 0.1)
	# 贴墙被顶时由墙支撑，不给被挡的一方任何朝墙的位移。
	var bounds: Rect2 = world._body_bounds(b)
	if world._room_along(center, -n, bounds, 0.01) < 0.009:
		inv_ball = 0.0
	var impulse := -(1.0 + restitution) * sep / (inv_small + inv_ball)
	# 冲量只求转向，双方都保留碰撞前的速率；静止小壶也不会被普通球启动。
	vel = _fixed_direction(small_incoming + n * (impulse * inv_small), small_incoming, n)
	if inv_ball > 0.0:
		b.vel = _fixed_direction(incoming - n * (impulse * inv_ball), incoming, -n)
	# 固定速率归一化后有可能重新变成相向；此时只把还在施压的一侧转开。
	if world._room_along(pos, n, small_bounds, 0.01) < 0.009 and inv_ball > 0.0 and b.vel.dot(n) > EPS:
		b.vel = b.vel.bounce(n)
	if (vel - b.vel).dot(n) < -EPS:
		if inv_ball > 0.0 and b.vel.dot(n) <= 0.0:
			# 重小壶追上同向球时，用切向分量补足速率，而不是削掉追赶速度。
			var along: float = b.vel.dot(n)
			var tangent := n.orthogonal()
			if vel.dot(tangent) < 0.0:
				tangent = -tangent
			vel = n * along + tangent * sqrt(maxf(small_incoming.length_squared() - along * along, 0.0))
		elif vel.dot(n) < -EPS:
			vel = vel.bounce(n)
		if inv_ball > 0.0 and (vel - b.vel).dot(n) < -EPS and b.vel.dot(n) > EPS:
			b.vel = b.vel.bounce(n)


func step(world, delta: float, previous_positions: Dictionary) -> void:
	var owner = get_owner_ball()
	if owner == null or owner.is_gone() or delta <= 0.0:
		return
	var pad := Vector2.ONE * radius
	var low: Vector2 = world.ARENA.position + pad
	var high: Vector2 = world.ARENA.end - pad
	var small_bounds := Rect2(low, high - low)
	var wall_keep := clampf(float(owner.wall_speed_ratio), 0.0, 1.0)
	pos = pos.clamp(low, high)
	_segments.clear()
	var elapsed := 0.0
	for _leg in range(24):
		if elapsed >= delta - EPS:
			break
		if low.x >= high.x:
			vel.x = 0.0
		if low.y >= high.y:
			vel.y = 0.0
		_refresh_contacts(world, owner, previous_positions, elapsed / delta)
		var left := delta - elapsed
		var tx := INF
		var ty := INF
		if absf(vel.x) > EPS:
			tx = maxf(((high.x if vel.x > 0.0 else low.x) - pos.x) / vel.x, 0.0)
		if absf(vel.y) > EPS:
			ty = maxf(((high.y if vel.y > 0.0 else low.y) - pos.y) / vel.y, 0.0)
		var duration := minf(left, minf(tx, ty))
		var travel := vel * duration
		var hit = null
		var first := INF
		var normal := Vector2.ZERO
		for b in world.balls:
			if not _can_touch(b, owner):
				continue
			var before := _at(b, previous_positions, elapsed / delta)
			var after := _at(b, previous_positions, (elapsed + duration) / delta)
			var relative := travel - (after - before)
			var t := _entry(pos - before, relative, _hit_radius(b, owner))
			if t >= first:
				continue
			var outward := pos + travel * t - before.lerp(after, t)
			var n := outward.normalized()
			if n.is_zero_approx():
				n = -relative.normalized()
			# 持续接触只抑制重复伤害/回血，不关闭实体碰撞。
			if n.dot(relative) >= -EPS:
				continue
			hit = b
			first = t
			normal = n
		if hit != null:
			pos = (pos + travel * first).clamp(low, high)
			elapsed += duration * first
			var ratio := elapsed / delta
			var center := _at(hit, previous_positions, ratio)
			var before_velocity: Vector2 = hit.vel
			var new_contact := not _touching.has(hit)
			_touching[hit] = true
			if hit == owner:
				if new_contact:
					owner.transfer_to_stone(self, normal)
				_owner_response(owner, normal)
			else:
				var impact_speed := vel.length()
				_ordinary_response(world, hit, owner, normal, center, small_bounds)
				if new_contact and impact_speed > EPS and not owner.is_friendly(hit):
					hits_since_launch += 1
					world.damage(hit, owner.stone_damage(impact_speed), owner)
			# 移动的无限质量球不能被静止小壶钉住。把剩余推进量用来分离位置，
			# 不写进小壶的 vel，所以被顶开不等于获得速度，也不算额外一次撞击。
			if hit != owner and hit.infinite_mass and not hit.stays_still() and not hit.frozen_now() and not hit.launched_now() and hit.vel.dot(normal) > EPS and (vel - hit.vel).dot(normal) < -EPS:
				var end: Vector2 = hit.pos
				var next := (pos + vel * (delta - elapsed)).clamp(low, high)
				var gap := _hit_radius(hit, owner)
				var push := maxf(gap - (next - end).dot(normal), 0.0)
				if world._room_along(next, normal, small_bounds, push) >= push - 0.0001:
					pos = (next + normal * push).clamp(low, high)
					elapsed = delta
					break
				# 墙没有足够空间：由施压球改向，不把小壶沿墙跳到别处。
				hit.pos = center
				world._turn_from_wall_contact(hit, -normal)
			if not hit.vel.is_equal_approx(before_velocity):
				_segments[hit] = [ratio, center]
				hit.pos = world._clamp_body(center + hit.vel * (delta - elapsed), world._body_bounds(hit))
			# 无法沿各自方向继续分开时，整个接触推进到下一帧；不找远处落点。
			if (vel - hit.vel).dot(normal) < -EPS:
				hit.pos = center
				break
			continue
		pos = (pos + travel).clamp(low, high)
		elapsed += duration
		var hit_x := tx <= duration + EPS
		var hit_y := ty <= duration + EPS
		if hit_x:
			vel.x = -vel.x
		if hit_y:
			vel.y = -vel.y
		if hit_x or hit_y:
			vel *= wall_keep
	_refresh_contacts(world, owner, previous_positions, minf(elapsed / delta, 1.0))
	_segments.clear()

func draw(ci) -> void:
	draw_body(ci, pos, radius, Color("#e7b35e"))


# 俯视冰壶：深灰花岗岩、磨砂撞击带、有阴影的拱形把手。
static func draw_body(ci, center: Vector2, r: float, grip: Color, flash := 0.0) -> void:
	ci.draw_circle(center, r, Color("#263640"), true, -1.0, true)
	ci.draw_circle(center - Vector2(0.0, r * 0.055), r * 0.94, Color("#75848b"), true, -1.0, true)
	ci.draw_circle(center, r * 0.76, Color("#a5b5ba"), true, -1.0, true)
	ci.draw_arc(center, r * 0.85, PI, TAU, 36, Color("#dfeff0"), maxf(1.0, r * 0.047), true)
	ci.draw_arc(center, r * 0.85, 0.0, PI, 36, Color("#465760"), maxf(1.0, r * 0.058), true)
	ci.draw_circle(center, r * 0.52, grip.darkened(0.4), true, -1.0, true)
	ci.draw_circle(center - Vector2(0, r * 0.055), r * 0.47, grip, true, -1.0, true)
	var left := center + Vector2(-0.30, 0.06) * r
	var right := center + Vector2(0.30, 0.06) * r
	ci.draw_line(left, right, grip.darkened(0.68), r * 0.20, true)
	var raised := Vector2(0.0, r * 0.20)
	ci.draw_polyline(PackedVector2Array([left, left - raised, right - raised, right]), grip.lightened(0.35), r * 0.12, true)
	if flash > 0.02:
		ci.draw_circle(center, r, Color(1.0, 1.0, 1.0, flash * 0.3), true, -1.0, true)
