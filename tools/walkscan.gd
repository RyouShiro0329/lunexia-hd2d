extends SceneTree
# 檢查主角走得到哪裡：把能走的範圍每 0.1 公尺掃一格，用遊戲自己的碰撞判斷，印出地圖與走不到的死角。
# 改了場景的擺設、佔地或可走範圍之後跑。在 spike/ 底下執行（不用螢幕，幾秒）：
#   timeout 60 godot48 --headless --path . -s ../tools/walkscan.gd
# 印 SCAN ok 才算過。地圖：. 走得到，# 被擋住，o 是死角（空著但走不到），H 是出生點。上面是北邊。

const STEP := 0.1


func _initialize() -> void:
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	m.set_process(false)
	var a: Rect2 = m.walk_area
	var size := Vector2i(roundi(a.size.x / STEP), roundi(a.size.y / STEP))
	var free := {}
	for i in size.x + 1:
		for j in size.y + 1:
			var p := a.position + Vector2(i, j) * STEP
			if not m._blocked(p.x, p.y):
				free[Vector2i(i, j)] = true
	var spawn := Vector2i(((Vector2(m.hero.position.x, m.hero.position.z) - a.position) / STEP).round())
	var seen := {}
	var todo: Array[Vector2i] = []
	if free.has(spawn):
		seen[spawn] = true
		todo.append(spawn)
	while todo.size() > 0:
		var c: Vector2i = todo.pop_back()
		for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
			if free.has(c + d) and not seen.has(c + d):
				seen[c + d] = true
				todo.append(c + d)
	for j in range(0, size.y + 1, 2):
		var line := ""
		for i in range(0, size.x + 1, 2):
			var c := Vector2i(i, j)
			line += "H" if c / 2 == spawn / 2 else ("." if seen.has(c) else ("o" if free.has(c) else "#"))
		print("%5.1f %s" % [a.position.y + j * STEP, line])
	print("SCAN 範圍 x %.1f 到 %.1f、z %.1f 到 %.1f，空格 %d，走得到 %d" % [a.position.x, a.end.x, a.position.y, a.end.y, free.size(), seen.size()])
	for c: Vector2i in free:
		if not seen.has(c):
			print("SCAN 死角 ", a.position + Vector2(c) * STEP)
	if not free.has(spawn):
		print("SCAN 出生點被擋住")
	var ok := free.has(spawn) and seen.size() == free.size()
	print("SCAN ok" if ok else "SCAN failed")
	quit(0 if ok else 1)
