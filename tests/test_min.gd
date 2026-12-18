## 最小探针：验证 --script 模式能正常退出
extends SceneTree

func _init() -> void:
	print("probe-run-ok")
	quit(0)
