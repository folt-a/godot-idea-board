@tool
extends RefCounted

# Snapshot the live canvas when entering search, never the last saved JSON.
# Navigation uses node references. Only the saved connections use board IDs.
var _cards: Array[Dictionary] = []
var _tag := RegEx.create_from_string(r"(?<![\p{L}\p{N}_#])#[\p{L}\p{M}\p{N}_-]+")


func rebuild(graph: GraphEdit) -> void:
	_cards.clear()
	var by_id := {}
	var edges := []
	for child in graph.get_children():
		if not child is GraphNode or not child.visible or child.is_queued_for_deletion():
			continue
		var data: Dictionary = child.get_data()
		if data.node == "LineHandle":
			if data.is_main_handle:
				edges.append([data.from_node_id, data.to_node_id])
			continue

		var title: String = data.get("header_text", data.get("name", ""))
		var body: String = data.get("text_edit_text", "")
		var path: String = data.get("path", "")
		var scenes := {}
		if data.node == "File":
			title = path.trim_suffix("/").get_file()
			body = child.scene_root_name + " " + child.script_path
			if path.get_extension() in ["tscn", "scn"]:
				scenes[path] = child
		elif data.node == "Link" and data.graph_path == graph.save_json_file_path:
			edges.append([data.id, data.target_id])

		var content := (title + "\n" + body).to_lower()
		var tags := []
		for tag in _tag.search_all(content):
			tags.append(tag.get_string())
		var card := {
			"node": child, "is_file": data.node == "File", "scene": scenes.has(path),
			"title": title, "detail": path if data.node == "File" else body,
			"content": content + "\n" + path.to_lower(), "tags": tags, "scenes": scenes,
		}
		_cards.append(card)
		# Legacy layouts can reuse an ID. Never infer a scene from such an edge.
		if data.id:
			var id := int(data.id)
			by_id[id] = {} if by_id.has(id) else card

	for edge in edges:
		if not edge[0] or not edge[1]:
			continue
		var a: Dictionary = by_id.get(int(edge[0]), {})
		var b: Dictionary = by_id.get(int(edge[1]), {})
		if a.is_empty() or b.is_empty():
			continue
		_connect_scene(a, b)
		_connect_scene(b, a)


func _connect_scene(card: Dictionary, other: Dictionary) -> void:
	# Only follow a single edge to an actual scene file, never a chain of notes.
	if other.scene and not card.scene:
		card.scenes[other.node.path] = other.node
		card.content += "\n" + other.node.path.to_lower()


func find_matches(query: String) -> Array[Dictionary]:
	var terms := query.to_lower().replace("\t", " ").split(" ", false)
	var results: Array[Dictionary] = []
	if terms.is_empty():
		return results
	var secondary: Array[Dictionary] = []
	for card in _cards:
		if not is_instance_valid(card.node) or card.node.is_queued_for_deletion() or not card.node.visible:
			continue
		var matches := true
		for term in terms:
			if not (term in card.tags if term.begins_with("#") else term in card.content):
				matches = false
				break
		if matches:
			if card.title.to_lower().contains(terms[0]):
				results.append(card)
			else:
				secondary.append(card)
	results.append_array(secondary)
	return results
