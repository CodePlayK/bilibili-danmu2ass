## UI 截图验证：实例化主界面 + 打开帮助/关于弹窗，保存截图到 .temp
## 运行：godot --path . --script res://tests/test_ui_snapshot.gd （非 headless）
extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var scene: Control = load("res://src/main.tscn").instantiate()
	root.add_child(scene)
	for i in 5:
		await process_frame
	var dlg: Window = scene.get_node("HelpAboutDialog")
	dlg.popup_centered()
	await create_timer(1.0).timeout
	await process_frame
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("D:/Creation/MyGame/bilibili-danmu2ass/.temp/ui_help_about.png")
	dlg.hide()
	await create_timer(0.5).timeout
	await process_frame
	var img2 := root.get_viewport().get_texture().get_image()
	img2.save_png("D:/Creation/MyGame/bilibili-danmu2ass/.temp/ui_main.png")
	print("SNAPSHOT-SAVED")
	quit(0)
