@tool
extends PanelContainer

const Search = preload("res://addons/godot-idea-board/board_search.gd")

@onready var graph: GraphEdit = get_parent()
@onready var query: LineEdit = $Content/Row/Query
@onready var matches: MenuButton = $Content/Row/Actions/Matches
@onready var previous: Button = $Content/Row/Actions/Previous
@onready var next: Button = $Content/Row/Actions/Next
@onready var open: Button = $Content/Row/Actions/Open
@onready var choose: MenuButton = $Content/Row/Actions/Choose
@onready var detail: Label = $Content/Detail
@onready var _S = graph._S

var _index := Search.new()
var _hits: Array[Dictionary] = []
var _current := -1
var _outline := ReferenceRect.new()
var _refresh_pending := false


func _ready() -> void:
	# Some editor themes give PanelContainer a transparent background. Keep
	# the current match legible when the canvas scrolls under the controls.
	var panel := StyleBoxFlat.new()
	var unit: float = graph.editor_interface.get_editor_scale()
	panel.bg_color = graph.editor_interface.get_editor_theme().get_color("base_color", "Editor")
	panel.bg_color.a = 1.0
	panel.set_corner_radius_all(roundi(4 * unit))
	panel.set_content_margin_all(6 * unit)
	panel.shadow_size = roundi(4 * unit)
	add_theme_stylebox_override("panel", panel)

	var modifier := "⌘" if OS.get_name() == "macOS" else "Ctrl"
	query.placeholder_text = _S.tr("search_placeholder")
	query.right_icon = graph.get_icon("Search")
	query.tooltip_text = _S.tr("search_hint") % modifier
	previous.icon = graph.get_icon("MoveUp")
	previous.tooltip_text = _S.tr("search_prev")
	next.icon = graph.get_icon("MoveDown")
	next.tooltip_text = _S.tr("search_next")
	matches.tooltip_text = _S.tr("search_results")
	matches.icon = graph.get_icon("GuiOptionArrow")
	open.text = _S.tr("search_open")
	choose.text = _S.tr("search_choose")
	$Content/Row/Actions/Close.icon = graph.get_icon("Close")
	$Content/Row/Actions/Close.tooltip_text = _S.tr("search_close") + "  Esc"
	$Content/Row/Actions/Close.pressed.connect(close)
	previous.pressed.connect(_cycle.bind(-1))
	next.pressed.connect(_cycle.bind(1))
	open.pressed.connect(_open_scene.bind(0))
	choose.get_popup().id_pressed.connect(_open_scene)
	matches.about_to_popup.connect(_list_matches)
	matches.get_popup().id_pressed.connect(_jump)
	query.text_changed.connect(_filter)
	query.focus_entered.connect(_refresh)
	graph.resized.connect(_resize_bar)
	_outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outline.border_color = Color("ffbf58")
	_outline.border_width = 3
	_outline.z_index = 5
	_outline.hide()
	graph.add_child(_outline)
	set_process(false)


func start() -> void:
	show()
	_resize_bar()
	move_to_front()
	if query.has_focus():
		_refresh()
	else:
		query.grab_focus()
	query.select_all()


func close() -> void:
	hide()
	_outline.hide()
	set_process(false)
	_hits.clear()
	_current = -1
	_index = Search.new()


func _resize_bar() -> void:
	if not visible:
		return
	var scale_factor: float = graph.editor_interface.get_editor_scale()
	query.custom_minimum_size.x = 150 * scale_factor
	previous.visible = graph.size.x > 325 * scale_factor
	next.visible = previous.visible
	var toolbar := graph.get_menu_hbox()
	position = Vector2(12 * scale_factor, toolbar.get_global_rect().end.y - graph.global_position.y + 6 * scale_factor)
	size = Vector2(minf(560 * scale_factor, graph.size.x - 2 * position.x), 0)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or not is_visible_in_tree():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if not focus or not is_ancestor_of(focus):
		return
	if focus == query and query.has_method("has_ime_text") and query.call("has_ime_text"):
		return # Let the input method accept or cancel the candidate.
	if event.keycode == KEY_ESCAPE:
		close()
		graph.grab_focus()
	elif focus == query and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_UP, KEY_DOWN]:
		if event.alt_pressed:
			return
		if event.is_command_or_control_pressed():
			if event.keycode not in [KEY_ENTER, KEY_KP_ENTER] or event.shift_pressed:
				return
			if choose.visible:
				choose.show_popup()
			elif not open.disabled:
				_open_scene(0)
		else:
			_cycle(-1 if event.shift_pressed or event.keycode == KEY_UP else 1)
	else:
		return
	get_viewport().set_input_as_handled()


func request_refresh() -> void:
	if visible and not _refresh_pending:
		_refresh_pending = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_pending = false
	if not visible:
		return
	var current = _hits[_current].node if _current >= 0 else null
	_index.rebuild(graph)
	_filter(query.text, current)


func _filter(text: String, preferred = null) -> void:
	_hits = _index.find_matches(text)
	_current = -1
	previous.disabled = _hits.size() < 2
	next.disabled = previous.disabled
	matches.disabled = _hits.is_empty()
	if _hits.is_empty():
		matches.text = "0 / 0"
		detail.text = query.tooltip_text if text.strip_edges().is_empty() else _S.tr("search_none")
		detail.tooltip_text = ""
		_outline.hide()
		set_process(false)
		_set_scenes({})
	else:
		if is_instance_valid(preferred):
			for i in _hits.size():
				if _hits[i].node == preferred:
					_jump(i)
					return
		_jump(0)


func _cycle(direction: int) -> void:
	# A user may edit the board and then click an arrow without returning
	# focus to the query. Keyboard navigation can reuse the current index.
	if not query.has_focus():
		_refresh()
	if not _hits.is_empty():
		_jump(posmod(_current + direction, _hits.size()))


func _describe(card: Dictionary) -> String:
	var title: String = card.title if not card.title.is_empty() else _S.tr("search_untitled")
	if card.is_file:
		return card.detail
	var snippet: String = card.detail.replace("\n", " ").replace("\t", " ").strip_edges()
	for term in query.text.split(" ", false):
		var offset := snippet.findn(term)
		if offset > 24:
			snippet = "…" + snippet.substr(offset - 16)
			break
	return title if snippet.is_empty() else title + "   ·   " + snippet.left(120)


func _list_matches() -> void:
	_refresh()
	var popup := matches.get_popup()
	popup.clear()
	for i in _hits.size():
		popup.add_radio_check_item(_describe(_hits[i]).left(80), i)
		popup.set_item_checked(i, i == _current)


func _jump(index: int) -> void:
	if index < 0 or index >= _hits.size():
		return
	var card := _hits[index]
	var node = card.node
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.visible:
		_refresh()
		return
	_current = index
	matches.text = "%d / %d" % [index + 1, _hits.size()]
	detail.text = _describe(card)
	detail.tooltip_text = detail.text
	_set_scenes(card.scenes)
	# position_offset and size use canvas units, scroll_offset uses viewport pixels.
	var offset: Vector2 = (node.position_offset + node.size / 2) * graph.zoom - graph.size / 2
	# Keep the title visible below the bar when the canvas is narrow or zoomed in.
	var top_left: Vector2 = node.position_offset * graph.zoom
	offset.y = minf(offset.y, top_left.y - get_rect().end.y - 8)
	offset.x = minf(offset.x, top_left.x - 8)
	graph.scroll_offset = offset
	graph.set_selected(node if node.selectable else null)
	_outline.show()
	set_process(true)


func _process(_delta: float) -> void:
	# A locked card cannot be selected, so draw a separate, non-interactive outline.
	var node = _hits[_current].node
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.visible:
		_refresh()
		return
	var rect: Rect2 = node.get_rect().grow(4)
	_outline.position = rect.position
	_outline.size = rect.size


func _set_scenes(scenes: Dictionary) -> void:
	var popup := choose.get_popup()
	popup.clear()
	choose.visible = scenes.size() > 1
	open.visible = not choose.visible
	open.disabled = true
	open.tooltip_text = ""
	for path in scenes:
		var file = scenes[path]
		var valid: bool = is_instance_valid(file) and not file.is_queued_for_deletion() and file.can_open_scene()
		var label: String = path if valid else _S.tr("search_missing") + "  " + path
		if choose.visible:
			var id := popup.item_count
			popup.add_item(label, id)
			popup.set_item_disabled(id, not valid)
		else:
			open.disabled = not valid
			open.tooltip_text = label


func _open_scene(index: int) -> void:
	if _current < 0:
		return
	var card := _hits[_current]
	if index < 0 or index >= card.scenes.size():
		return
	# A non-modal search can outlive an edit, a moved file or a deleted wire.
	# Revalidate the original card/path pair, never substitute a different hit.
	var path: String = card.scenes.keys()[index]
	_index.rebuild(graph)
	for hit in _index.find_matches(query.text):
		if hit.node == card.node and hit.scenes.has(path) and hit.scenes[path].can_open_scene():
			hit.scenes[path].open_scene()
			return
	_refresh()
