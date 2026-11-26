class_name KeyCap
extends HBoxContainer
## One key, drawn as a key: the yellow cap from the kit with its name on it.
##
## The cap and the slash that can stand in front of it are authored in
## KeyCap.tscn. A row of these is built at runtime, one per binding, because how
## many keys an action has is the InputMap's business and not the scene's.

@onready var slash: Label = $Or
@onready var text_label: Label = $Cap/Text


## `alternative` puts a slash in front: this key is another way of doing what
## the keys before it do, rather than one more key of the same set.
func show_key(key_name: String, alternative: bool = false) -> void:
	text_label.text = key_name
	slash.visible = alternative


func key_name() -> String:
	return text_label.text
