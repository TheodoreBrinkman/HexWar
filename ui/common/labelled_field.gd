class_name LabelledField
extends VBoxContainer
## A small caption above a control. In a scene, instance labelled_field.tscn, set `caption`, and add the control as
## the instance's child (it lands under the caption).

@export var caption := "":
	set(value):
		caption = value
		if is_node_ready():
			caption_label.text = value

@onready var caption_label: Label = %Caption


func _ready() -> void:
	caption_label.text = caption
