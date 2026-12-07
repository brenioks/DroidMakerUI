@tool
class_name Gutter
extends PanelContainer

signal fold_opened(foldline_start: int, foldline_end: int)
signal fold_closed(foldline_start: int, foldline_end: int)

@warning_ignore("unused_private_class_variable")
@export_tool_button("Sync Gutter Sizes") var __sync_gutter_sizes = func():
	_on_code_node_set(code_node)
@export var code_node: Node:
	set(new):
		code_node = new
@export var fold_list: PackedInt32Array

@onready var numbers_label = %Numbers
@onready var fold_button_list: VBoxContainer = %FoldButtonList

static var MIN_WIDTH: int = 0
static var _instance_list: Array[Gutter]

const FONT_HEIGHT: int = 17
const foldline_button := preload("res://CodeEditor/gutter/fold_button.tscn")

var line_count: int = 0


func _ready() -> void:
	_on_code_node_set(code_node)
	Gutter._instance_list.append(self)


func _on_code_node_set(new: Node):
	numbers_label.text = ""
	fold_list.clear()
	
	if not new:
		new = get_node_or_null("../Code")
		if not new:
			Gutter._update_gutters_width()
			return
		code_node = new
		print("(%s) Gutter: code_node reference is null. Found neighboring" % get_parent().name)
	
	var code_text: String = new.text
	line_count = code_text.count("\n")+1
	for line in range(line_count):
		numbers_label.text += str(line+1) + "\n"
	
	new.gutter = self
	_detect_fold_regions(code_text)
	
	if not fold_list.is_empty():
		_create_folds()
		_show_fold_list()
	else:
		_hide_fold_list()
	
	await get_tree().process_frame
	new.collaped_regions.resize(fold_list.size())
	
	Gutter.MIN_WIDTH = max(Gutter.MIN_WIDTH, size.x)
	print("(%s) GUTTER_WIDTH: %s" % [$"..".name, Gutter.MIN_WIDTH])
	Gutter._update_gutters_width()

static func _update_gutters_width():
	for gutter in Gutter._instance_list:
		gutter.custom_minimum_size.x = Gutter.MIN_WIDTH

func _detect_fold_regions(source: String):
	var splitted_source = source.split('\n')
	for i in range(splitted_source.size()):
		var opening_line = splitted_source[i]
		if not opening_line.contains("{"):
			print("didnt find a open bracket")
			continue
		
		var skip_closing_counter = 0
		for j in range(i, splitted_source.size()):
			var closing_line = splitted_source[j]
			if closing_line.contains("{"):
				skip_closing_counter += 1
			if not closing_line.contains("}"):
				print("didnt find a closing bracket for this opening one")
				continue
			
			if skip_closing_counter > 1:
				skip_closing_counter -= 1
				continue
			var openbracket_line = i
			var closebracket_line = j
			
			fold_list.append(openbracket_line + 1)
			fold_list.append(closebracket_line + 1)
			i += j
			break
	print(fold_list)
	#print("didnt find any complete brackets")

func _create_folds():
	for child in fold_button_list.get_children():
		queue_free()
	
	for fold in range(0, fold_list.size() - 1, 2):
		var foldline_start: int = fold_get_line_start(fold)
		
		if foldline_start > 1:
			var padding = Control.new()
			padding.name = "Padding%d" % fold
			if fold == 0:
				padding.custom_minimum_size.y = FONT_HEIGHT * (foldline_start - 1) + 2
			else:
				var last_foldline_start: int = fold_get_line_start(fold - 2)
				padding.custom_minimum_size.y = FONT_HEIGHT * (foldline_start - last_foldline_start - 1) - 1
			fold_button_list.add_child(padding)
		
		var fold_button_inst: Button = foldline_button.instantiate()
		fold_button_inst.name = "Fold%d" % [fold]
		fold_button_inst.toggled.connect(_on_some_fold_button_toggled.bind(fold))
		fold_button_list.add_child(fold_button_inst)

func _show_fold_list():
	fold_button_list.visible = true

func _hide_fold_list():
	fold_button_list.visible = false

func fold_set_visibility(fold: int, enabled: bool):
	var fold_padding = fold_button_list.get_child(fold)
	var fold_button = fold_button_list.get_child(fold + 1)
	fold_padding.visible = enabled
	fold_button.visible = enabled

func offset_folds(starting_fold: int, offset: int):
	if offset == 0 or starting_fold == 0 or starting_fold > line_count:
		return
	# Visual offset only affects the first padding
	var first_fold_padding = fold_button_list.get_child(starting_fold)
	first_fold_padding.custom_minimum_size.y += offset * FONT_HEIGHT
	
	for fold in range(0, fold_list.size(), 2):
		if fold < starting_fold:
			continue
		fold_list[fold] += offset
		fold_list[fold + 1] += offset


func _on_some_fold_button_toggled(closed: bool, fold: int):
	var is_inner_fold = func(parent_fold: int, inner_fold: int) -> int:
		return fold_get_line_start(inner_fold) > fold_get_line_start(inner_fold) and \
				fold_get_line_start(inner_fold) < fold_get_line_end(parent_fold)
	var has_inner_fold: bool
	
	if closed:
		for inner in range(0, fold_list.size(), 2):
			if !is_inner_fold.call(fold, inner):
				continue
			fold_set_visibility(inner, false)
			has_inner_fold = true
		
		fold_closed.emit(fold)
		print("fold %d closed" % fold)
	else:
		for inner in range(0, fold_list.size(), 2):
			if !is_inner_fold.call(fold, inner):
				continue
			fold_set_visibility(inner, true)
			has_inner_fold = true
		
		fold_opened.emit(fold)
		print("fold %d opened" % fold)
	
	if has_inner_fold:
		return
	
	# Offset next fold by this fold's length
	var fold_length = fold_get_length(fold)
	var next_fold = fold + 2
	if next_fold < fold_list.size():
		offset_folds(next_fold, fold_length * (-1 if closed else 1))

func fold_seek_start(fold: int) -> int:
	const FOLD_DATA_LENGTH = 2
	@warning_ignore("integer_division")
	return (fold / FOLD_DATA_LENGTH) * FOLD_DATA_LENGTH

func fold_get_line_start(fold: int) -> int:
	return fold_list[fold_seek_start(fold)]

func fold_get_line_end(fold: int) -> int:
	return fold_list[fold_seek_start(fold) + 1]

## Distance (in lines) from the Fold's start to it's end
func fold_get_length(fold: int) -> int:
	return fold_get_line_end(fold) - fold_get_line_start(fold)
