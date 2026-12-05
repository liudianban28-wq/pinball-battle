extends SceneTree

# 量名单页三栏的实际尺寸（怀疑被最小宽度挤扁）
#   godot --headless --path <项目> --script "res://_工具/_量布局.gd"

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_量布局_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _walk(n: Node, d: int) -> void:
	if d > 3:
		return
	if n is Control:
		print("%s%s  size=%s  min=%s" % [
			"    ".repeat(d), n.get_class(), str(n.size), str(n.get_combined_minimum_size())])
	for c in n.get_children():
		_walk(c, d + 1)


func _run() -> void:
	await process_frame
	root.size = Vector2i(1920, 1080)
	for _i in 6:
		await process_frame
	main.balls = main.build_match()
	var keep: Array = []
	for i in 4:
		keep.append(main.balls[i])
	main.balls = keep
	main.balls[0].team = 1
	main.balls[1].team = 1
	main.balls[2].team = 2
	main.balls[3].team = 2
	main._open_setup()
	for _i in 10:
		await process_frame
	print("=== view_size ", main.view_size, " wide=", main.wide)
	print("=== ui ", main.ui.size)
	_walk(main.ui, 0)
	quit()
