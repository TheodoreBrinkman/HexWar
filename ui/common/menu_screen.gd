class_name MenuScreen
extends Control
## Base for the full-screen menus (Credits, Campaigns, Settings): hex background, a centred panel with a heading,
## a `Body` column for the screen's own content and a Back button. Make a screen by creating an inherited scene of
## menu_screen.tscn, setting the Heading's text and the Panel's width, and adding nodes under Margin/Panel/Content/Body.
## Esc does the same as Back. Override `_on_back_pressed()` for a screen that leaves some other way.

@onready var heading: Label = %Heading
@onready var body: VBoxContainer = %Body
@onready var back_button: Button = %BackButton


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	back_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_back_pressed() -> void:
	SceneRouter.go_to(SceneRouter.MAIN_MENU)
