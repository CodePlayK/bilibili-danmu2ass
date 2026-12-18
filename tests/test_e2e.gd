## 端到端验证：真实 B 站弹幕拉取 → ASS 生成 → 与外部 SRT 合并 → 写盘检查
## 运行：godot --headless --path . --script res://tests/test_e2e.gd
extends SceneTree

var fails := 0
var checks := 0

func _init() -> void:
	call_deferred("_run")

func ck(cond: bool, name: String) -> void:
	checks += 1
	print(("  PASS " if cond else "  FAIL ") + name)
	if not cond:
		fails += 1

func _run() -> void:
	var BiliApiS := preload("res://src/bili_api.gd")
	var DG := preload("res://src/ass_gen.gd")
	var SM := preload("res://src/subtitle_merge.gd")

	var api: Node = BiliApiS.new()
	root.add_child(api)
	api.progress.connect(func(msg: String) -> void: pass)

	print("== 端到端：解析 BV1GJ411x7h7 ==")
	var parsed: Dictionary = preload("res://src/link_parser.gd").parse("https://www.bilibili.com/video/BV1GJ411x7h7")
	ck(bool(parsed.get("ok", false)), "链接解析 ok")
	var r: Dictionary = await api.resolve_video(str(parsed.get("bvid", "")), int(parsed.get("aid", 0)), 1)
	ck(bool(r.get("ok", false)) and int(r.get("cid", 0)) > 0, "视频信息解析（cid=%s）" % str(r.get("cid", 0)))
	if not r.get("ok", false):
		print("SKIP: 网络失败，中止端到端")
		quit(2)
		return

	print("== 拉取弹幕 ==")
	var dm: Dictionary = await api.fetch_danmaku(int(r.cid), float(r.duration))
	ck(bool(dm.get("ok", false)) and (dm.get("danmaku", []) as Array).size() > 500,
		"弹幕拉取（%d 条）" % (dm.get("danmaku", []) as Array).size())

	print("== 生成 + 合并 sample.srt ==")
	var gen: Dictionary = DG.generate(dm.danmaku, {"layer": 1, "q2": true})
	var sub: Dictionary = SM.parse_file("D:/Creation/MyGame/bilibili-danmu2ass/.temp/mk_sub_test/sample.srt")
	var merged: Dictionary = SM.merge(str(gen.ass), sub, {"mode": "original"})
	var out := "D:/Creation/MyGame/bilibili-danmu2ass/.temp/mk_sub_test/e2e.ass"
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(str(merged.ass))
	f.close()

	var txt := FileAccess.open(out, FileAccess.READ).get_as_text()
	ck(txt.contains("Style: Danmaku,"), "输出含弹幕样式")
	ck(txt.contains("Style: Subtitle,"), "输出含 SRT 默认字幕样式")
	ck(txt.contains("PlayResX: 1920"), "PlayRes 1920x1080")
	var dm_count := 0
	var sub_count := 0
	for ln in txt.split("\n"):
		if ln.begins_with("Dialogue:") and ln.contains("Danmaku,,"):
			dm_count += 1
		elif ln.begins_with("Dialogue:") and ln.contains("Subtitle,,"):
			sub_count += 1
	ck(dm_count == (gen.stats.used as int), "弹幕事件数 %d 与统计一致" % dm_count)
	ck(sub_count == 3, "字幕事件 3 条（实际 %d）" % sub_count)
	ck(txt.contains("{\\i1}斜体{\\i0}") or txt.contains("{\\i1}"), "SRT 内嵌斜体标签在输出中")
	print("RESULT: PASS %d / %d, FAIL %d" % [checks - fails, checks, fails])
	quit(1 if fails > 0 else 0)
