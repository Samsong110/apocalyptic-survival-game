# -*- coding: utf-8 -*-
"""基准：细网格（10cm 墙）到底让模拟慢了多少。

跑法：
    godot --headless --path godot_demo --script res://tools/bench.gd

跑两遍：
    A —— 开着细网格（10cm 墙、细碰撞、细视线）
    B —— 把细网格摘掉（退回 1 米粗网格那一套）
两遍步数一样，比的是「模拟每秒能走多少步」。
"""
extends SceneTree

const Sim = preload("res://sim.gd")

const STEPS := 1200


func _init() -> void:
	var cfg: Dictionary = {}
	var f := FileAccess.open("res://data/tune.json", FileAccess.READ)
	if f != null:
		cfg = JSON.parse_string(f.get_as_text())
		f.close()

	# ── A：开着细网格 ──
	var s := Sim.new()
	s.setup(cfg, 4242)
	# 摆满丧尸，模拟夜里的真实负载（用 sim 自带的生成函数，字段才齐）
	for i in 26:
		s._spawn_z(Vector2(36.0 + float(i % 8) * 1.7, 25.0 + float(i / 8) * 2.3), "walker")
	var ta := _run(s)
	print("A 开着细网格：%d 步 / %s 秒  →  %s 步/秒"
			% [STEPS, str(ta), str(int(float(STEPS) / ta))])

	# ── B：摘掉细网格 ──
	var s2 := Sim.new()
	s2.setup(cfg, 4242)
	for i in 26:
		s2._spawn_z(Vector2(36.0 + float(i % 8) * 1.7, 25.0 + float(i / 8) * 2.3), "walker")
	s2.custom_fine.clear()
	var tb := _run(s2)
	print("B 摘掉细网格：%d 步 / %s 秒  →  %s 步/秒"
			% [STEPS, str(tb), str(int(float(STEPS) / tb))])
	print("细网格的代价 = %.2f 倍" % (ta / tb))
	quit(0)


func _run(s) -> float:
	var t0 := Time.get_ticks_msec()
	for i in STEPS:
		s.step(1.0 / 30.0)
	return float(Time.get_ticks_msec() - t0) / 1000.0
