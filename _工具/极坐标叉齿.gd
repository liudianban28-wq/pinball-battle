extends SceneTree
# 以握把为极点做径向扫描：
#   ① 每个角度 θ 的最远不透明半径 r_tip(θ) —— 三个峰=三根齿的角向中心，谷=齿间分界
#   ② 对指定 θ 做「半径→横向宽度」剖面 —— 宽度突变处=板的起点(= 刃根)
#   godot --headless --path . --script res://_工具/极坐标叉齿.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const PIV := Vector2(525.3, 216.2)
const SCAN := false      # true = 跑①  false = 跑②


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)

	if SCAN:
		print("θ(度)   r_tip   该角度最外点(x,y)")
		var deg := -80.0
		while deg <= 30.0:
			var a: float = deg_to_rad(deg)
			var r := 460.0
			var hit := -1.0
			while r >= 80.0:
				var q: Vector2 = PIV + Vector2(cos(a), sin(a)) * r
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
					if img.get_pixel(int(q.x), int(q.y)).a > 0.5:
						hit = r
						break
				r -= 1.0
			if hit > 0.0:
				var pq: Vector2 = PIV + Vector2(cos(a), sin(a)) * hit
				print("%6.1f  %6.1f   (%d,%d)" % [deg, hit, int(pq.x), int(pq.y)])
			else:
				print("%6.1f    ---" % deg)
			deg += 2.0
	else:
		# 沿给定角度的半径剖面：每 4 半径量一次横向宽度
		for deg in [-46.0, -22.0, 2.0]:
			var a: float = deg_to_rad(deg)
			var dir := Vector2(cos(a), sin(a))
			var nrm := Vector2(-dir.y, dir.x)
			print("\n==== θ=%.1f°  dir=(%.4f,%.4f) ====" % [deg, dir.x, dir.y])
			var r := 60.0
			while r <= 470.0:
				var base: Vector2 = PIV + dir * r
				var cmin := INF
				var cmax := -INF
				var c := -60.0
				while c <= 60.0:
					var q: Vector2 = base + nrm * c
					if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
						if img.get_pixel(int(q.x), int(q.y)).a > 0.5:
							cmin = minf(cmin, c)
							cmax = maxf(cmax, c)
					c += 1.0
				if cmin == INF:
					print("r=%5.1f  (空)" % r)
				else:
					print("r=%5.1f  c[%6.1f,%6.1f]  宽%5.1f  中%6.1f" % [
						r, cmin, cmax, cmax - cmin, (cmin + cmax) * 0.5])
				r += 4.0
	quit()
