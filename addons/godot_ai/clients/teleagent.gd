@tool
extends McpClient

## TeleAgent (星辰超级智能体) is a desktop AI agent by China Telecom AI.
##
## TeleAgent stores MCP server config in its desktop UI ("工具设置" → MCP
## configuration area), not in a standard JSON file on disk. Therefore
## `automatic_config_edits` is false: Configure/Remove return manual
## instructions, and the dock surfaces the JSON snippet for the user to
## paste into the TeleAgent tools-settings interface.
##
## Transport: stdio attach via the `godot-ai attach` bridge, identical to
## Cursor / VS Code / Claude Desktop. The bridge handles v4 authentication
## internally, so the user never needs to copy a Bearer token.


func _init() -> void:
	id = "teleagent"
	display_name = "TeleAgent"
	config_type = "json"
	## TeleAgent has no file-based MCP config — the user pastes JSON into
	## the desktop app's tools-settings UI. This template is a placeholder
	## so `resolved_config_path()` and the manual-command builder have a
	## path to display; `automatic_config_edits = false` prevents the
	## strategy from actually writing to it.
	automatic_config_edits = false
	path_template = {
		"unix": "~/.config/TeleAgent/mcp.json",
		"windows": "$USERPROFILE/.config/TeleAgent/mcp.json",
	}
	server_key_path = PackedStringArray(["mcpServers"])
	## Attach migration (#838). TeleAgent stdio entries are flat
	## command/args/env, matching the mcpServers format documented by the
	## mcp-builder skill (no type discriminator required).
	command_shape = McpClient.CommandShape.FLAT
	command_legacy_keys = PackedStringArray(["url", "headers"])
	command_user_fields = PackedStringArray(["env"])
	## Output a complete JSON object (no prose) so the user can paste it
	## directly into TeleAgent's tools-settings MCP area.
	manual_raw_json = true
	## Detect TeleAgent by its config or data directory.
	detect_paths = PackedStringArray([
		"$USERPROFILE/.config/TeleAgent",
		"$USERPROFILE/.local/share/TeleAgent",
		"~/.config/TeleAgent",
		"~/.local/share/TeleAgent",
	])
