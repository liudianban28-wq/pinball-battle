extends SceneTree

# 只干一件事：确认 5 个防空音效真的能被 load 成 AudioStream（不是「文件在但读不到」）
const KEYS := {
	"aa_raid_alarm": "res://audio/sfx/aa_raid_alarm.wav",
	"aa_raid_bomb": "res://audio/sfx/aa_raid_bomb.wav",
	"aa_shell": "res://audio/sfx/aa_shell.wav",
}


func _initialize() -> void:
	var bad := 0
	for k in KEYS:
		var st = load(KEYS[k])
		if st == null:
			print("  ❌ %-12s 读不到" % k)
			bad += 1
		else:
			var dur: float = 0.0
			if st is AudioStreamWAV:
				dur = float(st.get_length())
			elif st.has_method("get_length"):
				dur = float(st.get_length())
			print("  ✅ %-12s %s  %.2fs" % [k, st.get_class(), dur])
	print("音效检查：%d 个坏 / %d 个总数" % [bad, KEYS.size()])
	quit()
