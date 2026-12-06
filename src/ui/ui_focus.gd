class_name UIFocus
extends RefCounted
## The keyboard-and-pad rules every menu shares, written once.
##
## Somebody holding only a pad has exactly one way of knowing where they are on a
## screen: the focus frame. So the rules are about never losing it —
##
## - a direction pressed while nothing holds the focus puts it somewhere sensible
##   instead of doing nothing (`recover`), which is how a stray mouse click on
##   empty space stops being a dead end;
## - a list that is rebuilt while the focus is inside it puts the focus back on
##   the same row, or the nearest one left (`remember` / `restore`), because the
##   server browser and the admin panel redraw themselves on a timer;
## - while a panel is open, the screen under it cannot be walked onto
##   (`confine`), and whatever opened it gets the focus back when it closes
##   (`hand_back`). MenuPanel does both for every panel that extends it.
##
## And one rule that is not here because it is a line in each screen: a screen
## that treats accept as a shortcut (START, CONNECT) only does so while nothing
## holds the focus. A Button reacts to accept without consuming it, so the same
## press reaches `_unhandled_input` as well.
##
## Static functions rather than a node: these are answers about a tree, and every
## screen already has one.

const NAV_ACTIONS: Array[StringName] = [
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev",
]


## Who holds the keyboard in `node`'s viewport, or null.
static func owner_of(node: Node) -> Control:
	var viewport := node.get_viewport() if node != null and node.is_inside_tree() else null
	return viewport.gui_get_focus_owner() if viewport != null else null


## Whether keyboard navigation can land on this control right now.
static func can_take(control: Control) -> bool:
	return control != null and is_instance_valid(control) and control.is_inside_tree() \
			and control.is_visible_in_tree() \
			and control.get_focus_mode_with_override() == Control.FOCUS_ALL \
			and not control.is_queued_for_deletion()


## The first control under `root`, in tree order, that navigation can land on.
static func first_in(root: Node) -> Control:
	if root == null or (root is Node and root.is_queued_for_deletion()):
		return null
	if root is Control and can_take(root as Control):
		return root as Control
	if root is CanvasItem and not (root as CanvasItem).visible:
		return null
	for child in root.get_children():
		var found := first_in(child)
		if found != null:
			return found
	return null


## Focus `control` if it can take it, otherwise the first thing under `root` that
## can. Returns what got the focus, or null when nothing could.
static func give(control: Control, root: Node = null) -> Control:
	var target := control if can_take(control) else first_in(root)
	if target != null:
		target.grab_focus()
	return target


static func is_nav(event: InputEvent) -> bool:
	if event == null or event.is_echo():
		return false
	for action in NAV_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false


## A direction pressed while nothing on screen holds the focus — a mouse click on
## empty space releases it — goes to `home` (or the first thing under `root`)
## rather than nowhere. Returns true, with the event consumed, when it did.
static func recover(event: InputEvent, root: Node, home: Control = null) -> bool:
	if not is_nav(event):
		return false
	var held := owner_of(root)
	if held != null and held.is_visible_in_tree():
		return false
	if give(home, root) == null:
		return false
	root.get_viewport().set_input_as_handled()
	return true


## Where in `list` the focus is: [row index, path from that row to the control],
## or [] when it is somewhere else. Call before tearing the rows down.
static func remember(list: Node) -> Array:
	var held := owner_of(list)
	if held == null or not list.is_ancestor_of(held):
		return []
	var index := 0
	for row in list.get_children():
		if row.is_queued_for_deletion():
			continue
		if row == held or row.is_ancestor_of(held):
			return [index, row.get_path_to(held)]
		index += 1
	return []


## Put the focus back where `remember` found it, on the rows `list` has NOW: the
## same control in the same row, or the nearest row still there, or `fallback`
## when the list came back empty. Does nothing if the focus was not in the list.
static func restore(list: Node, memo: Array, fallback: Control = null) -> void:
	if memo.is_empty():
		return
	var rows: Array[Node] = []
	for row in list.get_children():
		if not row.is_queued_for_deletion():
			rows.append(row)
	if rows.is_empty():
		give(fallback)
		return
	var row := rows[mini(int(memo[0]), rows.size() - 1)]
	var same := row.get_node_or_null(memo[1] as NodePath) as Control
	if give(same, row) == null:
		give(fallback)


## Keep keyboard navigation inside `root` while `on` — a panel drawn over a
## screen, whose buttons are still there under the dim. Navigation searches the
## whole viewport by geometry, so without this one press too many walks out of
## the settings and onto the main menu behind them, where the player cannot see
## the frame any more.
##
## Done with the engine's own switch, `focus_behavior_recursive`: every branch
## beside `root` and beside each of its ancestors is disabled for focus while it
## is up, and given back exactly as it was afterwards. A count rides along on
## each branch, so two panels that overlap — the admin panel over a character
## select — each give back only what they took. Call it with the same `on`
## twice and the second call does nothing.
static func confine(root: Control, on: bool) -> void:
	if not root.is_inside_tree() or bool(root.get_meta(&"ui_focus_confined", false)) == on:
		return
	root.set_meta(&"ui_focus_confined", on)
	# Up to the running scene and no further: past it are the autoloads, which
	# hold no menu a panel could be confused with.
	var top := root.get_tree().current_scene
	var at: Node = root
	while at != top and at.get_parent() != null and not (at.get_parent() is Window):
		for sibling in at.get_parent().get_children():
			if sibling != at:
				_mute(sibling, on)
		at = at.get_parent()


## Disable (or give back) focus for one branch: a Control and everything under
## it, or — for a CanvasLayer or a plain Node, which have no such switch — each
## branch under that. The rest of a World (bodies, sprites, a few thousand of
## them) holds no buttons, so it is not walked.
static func _mute(node: Node, on: bool) -> void:
	if not node is Control:
		if node is CanvasLayer or node.get_class() == "Node":
			for child in node.get_children():
				_mute(child, on)
		return
	var control := node as Control
	var count := int(control.get_meta(&"ui_focus_muted", 0))
	if on:
		if count == 0:
			control.set_meta(&"ui_focus_was", control.focus_behavior_recursive)
			control.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		control.set_meta(&"ui_focus_muted", count + 1)
	elif count > 0:
		if count == 1:
			control.focus_behavior_recursive = control.get_meta(&"ui_focus_was",
					Control.FOCUS_BEHAVIOR_INHERITED)
			control.remove_meta(&"ui_focus_was")
			control.remove_meta(&"ui_focus_muted")
		else:
			control.set_meta(&"ui_focus_muted", count - 1)


## A panel is closing: whoever opened it gets the keyboard back, unless something
## else has already taken it.
static func hand_back(opener: Control, node: Node) -> void:
	var held := owner_of(node)
	if held != null and held.is_visible_in_tree():
		return
	if can_take(opener):
		opener.grab_focus()
