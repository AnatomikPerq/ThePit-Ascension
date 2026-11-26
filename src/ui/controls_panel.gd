class_name ControlsPanel
extends MenuPanel
## The controls list. What each row is for is authored in ControlsPanel.tscn;
## which keys do it is read from the InputMap by the row itself (ControlRow), so
## this list cannot go stale the way the main menu's old legend did — it went on
## advertising "Z — strike" to two climbers who have no strike.

@onready var back_btn: Button = $Frame/Box/BackBtn
@onready var grid: GridContainer = $Frame/Box/Rows


func _ready() -> void:
	back_btn.pressed.connect(_on_back)


## Re-read the bindings every time it opens: nothing rebinds keys today, and
## the day something does this panel is already right.
func open() -> void:
	for row in grid.get_children():
		if row is ControlRow:
			(row as ControlRow).refresh()
	super.open()


func _on_back() -> void:
	Audio.play(&"ui_click")
	close()
