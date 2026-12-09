extends Control
## Win/lose pop-up. Shows the result, who the culprits really were,
## and a "New run" button (game.gd starts the new run).

signal new_run_requested

@onready var result_label: Label = %ResultLabel
@onready var reason_label: Label = %ReasonLabel
@onready var culprits_label: Label = %CulpritsLabel
@onready var new_run_button: Button = %NewRunButton


func _ready() -> void:
	new_run_button.pressed.connect(func(): new_run_requested.emit())


## Call after adding to the tree.
func show_result(won: bool, reason: String, culprit_names: PackedStringArray) -> void:
	result_label.text = "CASE SOLVED!" if won else "CASE LOST"
	result_label.add_theme_color_override("font_color", Color(0.4, 1, 0.4) if won else Color(1, 0.4, 0.4))
	reason_label.text = reason
	var label := "The culprit was: " if culprit_names.size() == 1 else "The culprits were: "
	culprits_label.text = label + " and ".join(culprit_names)
