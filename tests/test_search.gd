@tool
extends EditorPlugin
# Loaded only in the disposable project created by run_search_test.py.

const LAYOUT := "res://boards/test.json"


func _ready():
	_run.call_deferred()


func _key(code, command := false):
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		key.command_or_control_autoremap = command
		get_tree().root.push_input(key)


func _search(bar, text: String):
	bar.query.text = text
	bar.query.text_changed.emit(text)


func _run():
	var editor = get_editor_interface()
	var board = editor.get_editor_main_screen().find_child("SekkeiMain", true, false)
	var before := FileAccess.get_file_as_string(LAYOUT)
	editor.set_main_screen_editor("Board")
	board.select_by_json_path(LAYOUT)
	var graph = board.sekkei_graph_1
	assert(graph.save_json_file_path == LAYOUT)
	var bar = graph.search_bar
	await get_tree().create_timer(1.3).timeout # Wait for the board's delayed initialization.
	graph.grab_focus()
	_key(KEY_F, true)
	assert(bar.query.has_focus())
	_search(bar, "  ")
	assert(bar.matches.disabled)
	_search(bar, "#doc")
	assert(bar.matches.disabled, "Tags must match a whole word")
	_search(bar, "#DOCK")
	assert(bar.choose.visible and bar.choose.get_popup().item_count == 2)
	_key(KEY_ENTER)
	assert(graph.get_node_from_id(3).selected, "Enter selects the next match")
	_key(KEY_ENTER)
	assert(graph.get_node_from_id(4).selected, "Enter wraps")
	_search(bar, "missing.tscn")
	assert(not bar.matches.disabled and bar.open.disabled)

	graph.zoom = 0.55
	var zoom = graph.zoom
	_search(bar, "RIVERbank")
	await get_tree().process_frame
	await get_tree().process_frame
	var scene = graph.get_node_from_id(1)
	assert(scene.selected and graph.zoom == zoom)
	assert(scene.get_rect().get_center().distance_to(graph.size / 2) < 2)
	assert(not graph.dirty)
	_search(bar, "渡船 #dock")
	assert(graph.get_node_from_id(3).selected and not bar.open.disabled)
	assert(FileAccess.get_file_as_string(LAYOUT) == before)
	_key(KEY_ENTER, true)
	for i in 60:
		if editor.get_edited_scene_root():
			break
		await get_tree().process_frame
	assert(editor.get_edited_scene_root().scene_file_path == "res://a.tscn")
	editor.set_main_screen_editor("Board")

	var note = graph.get_node_from_id(3)
	note.text_edit.grab_focus()
	note.text_edit.insert_text_at_caret("draft ")
	_key(KEY_F, true)
	_search(bar, "draft")
	assert(note.selected and not bar.matches.disabled)
	graph.get_node_from_id(5).queue_free()
	bar.open.pressed.emit()
	assert(bar.open.disabled, "A deleted connection cannot open its old scene")
	_key(KEY_ESCAPE)
	assert(not bar.visible)

	board.split_button.button_pressed = true
	await get_tree().process_frame
	var right = board.sekkei_graph_2
	right.grab_focus()
	_key(KEY_F, true)
	assert(right.search_bar.query.has_focus() and not bar.visible)
	_search(right.search_bar, "draft")
	assert(right.search_bar.matches.disabled, "Unsaved edits stay in their own pane")
	assert(FileAccess.get_file_as_string(LAYOUT) == before)
	print("Board search passed")
	get_tree().quit()
