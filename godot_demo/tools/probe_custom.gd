# -*- coding: utf-8 -*-
"""探针：看看自定义房子有没有被正确地盖进村子里。

跑法：
    godot --headless --path godot_demo --script res://tools/probe_custom.gd
"""
extends SceneTree

const Sim = preload("res://sim.gd")


func _init() -> void:
	print("=== 路径排查 ===")
	print("  globalize(res://) = ", ProjectSettings.globalize_path("res://"))
	print("  user:// = ", ProjectSettings.globalize_path("user://"))
	var pdir := ProjectSettings.globalize_path("res://").path_join("custom_houses.json")
	print("  目标文件 = ", pdir)
	print("  存在？ = ", FileAccess.file_exists(pdir))
	print("  res:// 版本存在？ = ", FileAccess.file_exists("res://custom_houses.json"))
	if FileAccess.file_exists(pdir):
		var f2 := FileAccess.open(pdir, FileAccess.READ)
		if f2 != null:
			print("  读到前 120 字: ", f2.get_as_text().substr(0, 120))
			f2.close()

	var cfg: Dictionary = {}
	var f := FileAccess.open("res://data/tune.json", FileAccess.READ)
	if f != null:
		cfg = JSON.parse_string(f.get_as_text())
		f.close()
	var s := Sim.new()
	s.setup(cfg, 4242)

	print("=== 房子 ===")
	for i in range(s.houses.size()):
		var r: Rect2i = s.houses[i]
		var tag := "主屋" if r == s.main_house else "普通"
		var rooms := 0
		for rr in s.house_rooms:
			if int(rr["house"]) == i:
				rooms += 1
		if rooms > 0:
			tag = "自定义(%d 房间)" % rooms
		print("  #%d %s  %d×%d  位置(%d,%d)" % [i, tag, r.size.x, r.size.y, r.position.x, r.position.y])

	print("=== 自定义房子数 ===", s.custom_houses.size())
	print("=== 门框数 ===", s.door_frames.size())
	print("=== 房间数 ===", s.house_rooms.size())

	# 找出自定义的那栋，把它周围的格子画出来
	for rr in s.house_rooms:
		var rd: Dictionary = rr
		var hi := int(rd["house"])
		var r2: Rect2i = s.houses[hi]
		print("=== 自定义房子 #%d 位置(%d,%d) %d×%d ==="
			% [hi, r2.position.x, r2.position.y, r2.size.x, r2.size.y])
		for gy in range(r2.position.y - 1, r2.position.y + r2.size.y + 1):
			var line := ""
			for gx in range(r2.position.x - 1, r2.position.x + r2.size.x + 1):
				var idx := gy * s.map_w + gx
				if s.grid[idx] == 1:
					line += "#"
				elif s.is_door(gx, gy):
					line += "+"
				elif s.indoor[idx] == 1:
					line += "."
				else:
					line += " "
			print("  " + line)
		print("  房间:", s.room_at(r2.position.x + 1, r2.position.y + 1))
		break

	print("=== 相机建议 --cam=%d,%d ===" % [
		int(s.houses[s.house_rooms[0]["house"]].position.x) if s.house_rooms.size() > 0 else 0,
		int(s.houses[s.house_rooms[0]["house"]].position.y) if s.house_rooms.size() > 0 else 0])
	quit()
