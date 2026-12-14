extends Control

const StackView = preload("res://src/stack_view.gd")
const GodotExport = preload("res://src/godot_export.gd")
const RenderCLI = preload("res://src/render_cli.gd")
const BACKGROUND = Color("#0b111c")
const PANEL = Color("#121e30")
const BORDER = Color("#293952")
const MINT = Color("#79efd2")
const TEXT = Color("#edf5ff")
const MUTED = Color("#9eafc6")
const START_SIZE = 320
const EMPTY_NOTICE = "Drop a PNG to load an action"
const PLAY_ICON = preload("res://icons/play.svg")
const PAUSE_ICON = preload("res://icons/pause.svg")
const MINUS_ICON = preload("res://icons/minus.svg")
const PLUS_ICON = preload("res://icons/plus.svg")

var zoom := 1
var is_mini := false

var preview
var preview_panel: PanelContainer
var side_panel: PanelContainer
var transport: HBoxContainer
var heading: HBoxContainer
var mini_tools: HBoxContainer
var mini_button: Button
var pin_button: Button
var mini_pin_button: Button
var slice_button: Button
var slice_dialog: ConfirmationDialog
var slice_filename: Label
var slice_sheet_size: Label
var slice_width: LineEdit
var slice_height: LineEdit
var slice_error: Label
var export_menu: PopupMenu
var export_folder_dialog: FileDialog
var export_replace_dialog: ConfirmationDialog
var pending_export: Dictionary = {}
var pending_paths: PackedStringArray
var pending_append := false
var retry_path := ""
var layout: MarginContainer
var action_list: ItemList
var action_menu: PopupMenu
var play_button: Button
var frame_label: Label
var timeline: HSlider
var fps: SpinBox
var mode: OptionButton
var auto_rotate: CheckButton
var export_button: Button
var spacing_label: Label
var camera_label: Label
var zoom_label: Label
var zoom_out: Button
var zoom_in: Button
var preview_notice: Label
var notice_time := 0.0


func _ready() -> void:
  var args := OS.get_cmdline_user_args()
  if args.has("--render"):
    set_process(false)
    set_process_input(false)
    get_tree().quit(RenderCLI.run(args))
    return
  TranslationServer.set_locale("en")
  _build()
  preview.sheets_reloaded.connect(_refresh_list)
  get_window().unresizable = true
  get_window().always_on_top = false
  get_window().files_dropped.connect(_files_dropped)
  _load_samples()
  _refresh_list()
  if not preview.actions.is_empty():
    _select(preview.actions.size() - 1)
    if _frame_count() > 1:
      _set_playing(true)
  _resize()


func _box(fill: Color, line: Color, radius: int, padding: int) -> StyleBoxFlat:
  var box := StyleBoxFlat.new()
  box.bg_color = fill
  box.border_color = line
  box.set_border_width_all(1)
  box.set_corner_radius_all(radius)
  for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
    box.set_content_margin(side, padding)
  return box


func _caption(value: String, size_px: int = 13, color: Color = MUTED) -> Label:
  var label := Label.new()
  label.text = value
  label.add_theme_font_size_override("font_size", size_px)
  label.add_theme_color_override("font_color", color)
  return label


func _button(parent: Container, title: String, action: Callable) -> Button:
  var button := Button.new()
  button.text = title
  if action.is_valid():
    button.pressed.connect(action)
  parent.add_child(button)
  return button


func _build() -> void:
  var ui_theme := Theme.new()
  var font := SystemFont.new()
  font.font_names = PackedStringArray(["Hiragino Sans", "Noto Sans CJK JP", "Yu Gothic"])
  ui_theme.default_font = font
  ui_theme.default_font_size = 14
  ui_theme.set_stylebox("normal", "Button", _box(Color("#293c58"), BORDER, 6, 7))
  ui_theme.set_stylebox("hover", "Button", _box(Color("#3c506d"), MINT, 6, 7))
  ui_theme.set_stylebox("pressed", "Button", _box(Color("#254e51"), MINT, 6, 7))
  ui_theme.set_stylebox("panel", "ItemList", _box(BACKGROUND, BORDER, 6, 8))
  ui_theme.set_stylebox("selected", "ItemList", _box(Color("#214447"), MINT, 5, 3))
  ui_theme.set_stylebox("selected_focus", "ItemList", _box(Color("#214447"), MINT, 5, 3))
  ui_theme.set_color("font_color", "Button", TEXT)
  ui_theme.set_color("font_selected_color", "ItemList", MINT)
  ui_theme.set_constant("v_separation", "ItemList", 4)
  theme = ui_theme

  layout = MarginContainer.new()
  layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(layout)

  var vertical := VBoxContainer.new()
  vertical.add_theme_constant_override("separation", 10)
  layout.add_child(vertical)
  heading = HBoxContainer.new()
  heading.add_theme_constant_override("separation", 8)
  vertical.add_child(heading)
  var icon := TextureRect.new()
  icon.texture = preload("res://icon.svg")
  icon.custom_minimum_size = Vector2(30, 30)
  icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  heading.add_child(icon)
  var title := _caption("Stacked Sprite Animation Viewer", 21, TEXT)
  title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  heading.add_child(title)
  slice_button = _button(heading, "– × –", _edit_slice_size)
  slice_button.tooltip_text = "Change the selected action’s slice width and height."
  pin_button = _pin_toggle(heading)
  _button(heading, "Mini", _toggle_mini)

  var body := HBoxContainer.new()
  body.add_theme_constant_override("separation", 12)
  vertical.add_child(body)
  preview_panel = PanelContainer.new()
  preview_panel.tooltip_text = "Left / Right: rotate 45° · Shift: rotate 1°\nUp / Down: zoom sprite · Drag: rotate\nDrop a PNG to replace the selected action"
  preview_panel.add_theme_stylebox_override("panel", _box(BACKGROUND, BORDER, 8, 0))
  body.add_child(preview_panel)
  preview = StackView.new()
  preview.custom_minimum_size = Vector2(START_SIZE, START_SIZE)
  preview.tooltip_text = preview_panel.tooltip_text
  preview.gui_input.connect(_preview_menu_input)
  preview_panel.add_child(preview)
  preview_notice = _caption(EMPTY_NOTICE, 14, TEXT)
  preview_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  preview_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  preview_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
  preview_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
  preview_panel.add_child(preview_notice)

  side_panel = PanelContainer.new()
  side_panel.custom_minimum_size.x = 260
  side_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  side_panel.add_theme_stylebox_override("panel", _box(PANEL, BORDER, 8, 12))
  body.add_child(side_panel)
  var side := VBoxContainer.new()
  side.add_theme_constant_override("separation", 6)
  side_panel.add_child(side)
  var list_heading := HBoxContainer.new()
  side.add_child(list_heading)
  var list_title := _caption("Actions", 15, TEXT)
  list_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  list_heading.add_child(list_title)
  _button(list_heading, "RESET", _reset)
  action_list = ItemList.new()
  action_list.custom_minimum_size.y = 85
  action_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
  action_list.item_selected.connect(_select)
  action_list.gui_input.connect(_action_menu_input)
  action_menu = PopupMenu.new()
  action_menu.id_pressed.connect(_delete_action)
  add_child(action_menu)
  side.add_child(action_list)
  side.add_child(_caption("Drop PNGs here to add actions", 12))

  var settings := GridContainer.new()
  settings.columns = 2
  settings.add_theme_constant_override("h_separation", 10)
  side.add_child(settings)
  settings.add_child(_caption("Speed"))
  fps = SpinBox.new()
  fps.min_value = 1
  fps.max_value = 60
  fps.value = 8
  fps.suffix = "FPS"
  settings.add_child(fps)
  settings.add_child(_caption("Playback"))
  mode = OptionButton.new()
  for label in ["Loop", "Ping-Pong"]:
    mode.add_item(label)
  settings.add_child(mode)
  settings.add_child(_caption("Spacing"))
  spacing_label = _stepper(settings, "Spacing", func(amount: int): preview.adjust_spacing(amount))
  settings.add_child(_caption("Camera"))
  camera_label = _stepper(settings, "Camera", func(amount: int): preview.adjust_camera(amount))

  timeline = HSlider.new()
  timeline.max_value = 1
  timeline.ticks_on_borders = true
  timeline.add_theme_stylebox_override("grabber_area", _box(MINT, MINT, 3, 2))
  timeline.add_theme_stylebox_override("grabber_area_highlight", _box(MINT, MINT, 3, 2))
  timeline.value_changed.connect(_seek)
  vertical.add_child(timeline)
  transport = HBoxContainer.new()
  transport.add_theme_constant_override("separation", 8)
  vertical.add_child(transport)
  _icon_button(transport, preload("res://icons/previous.svg"), "Previous frame", func(): _step(-1))
  play_button = _icon_button(transport, PLAY_ICON, "Play", func(): _set_playing(not preview.playing))
  play_button.add_theme_stylebox_override("normal", _box(MINT, MINT, 6, 7))
  play_button.add_theme_stylebox_override("hover", _box(Color("#a8f9e7"), MINT, 6, 7))
  play_button.add_theme_stylebox_override("pressed", _box(Color("#5bd5bb"), MINT, 6, 7))
  for state in ["icon_normal_color", "icon_hover_color", "icon_focus_color", "icon_pressed_color", "icon_hover_pressed_color"]:
    play_button.add_theme_color_override(state, BACKGROUND)
  _icon_button(transport, preload("res://icons/next.svg"), "Next frame", func(): _step(1))
  frame_label = _caption("0 / 0", 14, MINT)
  transport.add_child(frame_label)
  auto_rotate = CheckButton.new()
  auto_rotate.text = "Auto Rotate"
  transport.add_child(auto_rotate)
  export_button = _button(transport, "Export", _open_export_folder)
  export_button.tooltip_text = "Export the selected action for Godot"
  export_button.disabled = true
  var spacer := Control.new()
  spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  transport.add_child(spacer)
  zoom_label = _stepper(transport, "Window zoom", func(amount: int): _set_zoom(zoom - 1 + amount))
  zoom_out = zoom_label.get_parent().get_child(0)
  zoom_in = zoom_label.get_parent().get_child(2)

  mini_tools = HBoxContainer.new()
  mini_tools.position = Vector2(10, 10)
  add_child(mini_tools)
  mini_button = _button(mini_tools, "Expand", _toggle_mini)
  mini_pin_button = _pin_toggle(mini_tools)
  mini_tools.hide()
  _build_slice_dialog()
  _build_export_dialogs()


func _build_export_dialogs() -> void:
  export_menu = PopupMenu.new()
  export_menu.add_item("Export for Godot…")
  export_menu.id_pressed.connect(func(_id: int): _open_export_folder())
  add_child(export_menu)

  export_folder_dialog = FileDialog.new()
  export_folder_dialog.title = "Export for Godot"
  export_folder_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
  export_folder_dialog.access = FileDialog.ACCESS_FILESYSTEM
  export_folder_dialog.use_native_dialog = true
  export_folder_dialog.dir_selected.connect(_export_folder_selected, CONNECT_DEFERRED)
  export_folder_dialog.canceled.connect(_cancel_export)
  add_child(export_folder_dialog)

  export_replace_dialog = ConfirmationDialog.new()
  export_replace_dialog.title = "Replace Godot Export?"
  export_replace_dialog.ok_button_text = "Replace"
  export_replace_dialog.cancel_button_text = "Cancel"
  export_replace_dialog.confirmed.connect(_write_export)
  export_replace_dialog.canceled.connect(_cancel_export)
  add_child(export_replace_dialog)


func _preview_menu_input(event: InputEvent) -> void:
  if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed:
    return
  if slice_dialog.visible or not pending_export.is_empty():
    return
  export_menu.set_item_disabled(0, preview.current < 0)
  _popup_at_mouse(export_menu)
  preview.accept_event()


func _action_menu_input(event: InputEvent) -> void:
  if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed:
    return
  if slice_dialog.visible or not pending_export.is_empty():
    return
  var index := action_list.get_item_at_position(event.position, true)
  if index < 0:
    return
  # 選択を変えず、右クリックした行の番号をメニューに渡す。
  action_menu.clear()
  action_menu.add_item("Delete Action", index)
  _popup_at_mouse(action_menu)
  action_list.accept_event()


func _popup_at_mouse(menu: PopupMenu) -> void:
  menu.reset_size()
  var position := Vector2i(get_viewport().get_mouse_position())
  if not get_window().gui_embed_subwindows:
    position += get_window().position
  menu.popup(Rect2i(position, Vector2i.ZERO))


func _open_export_folder() -> void:
  if preview.current < 0 or slice_dialog.visible or not pending_export.is_empty():
    return
  var action: Dictionary = preview.actions[preview.current].duplicate(true)
  pending_export = {
    "action": action,
    "angle": preview.angle_deg,
    "fps": int(fps.value),
    "ping_pong": mode.selected == 1,
    "frame": preview.frame
  }
  var folder: String = action["path"].get_base_dir()
  if action.get("bundled_sample", false):
    folder = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
    if not DirAccess.dir_exists_absolute(folder):
      folder = OS.get_environment("HOME")
  export_folder_dialog.current_dir = ProjectSettings.globalize_path(folder)
  export_folder_dialog.popup_centered_clamped.call_deferred(Vector2i(520, 360))


func _export_folder_selected(folder: String) -> void:
  if pending_export.is_empty():
    return
  var action: Dictionary = pending_export["action"]
  var destination := ProjectSettings.globalize_path(folder).simplify_path()
  # 同梱サンプルの元フォルダとアプリ内への書き込みを防ぐ。
  if action.get("bundled_sample", false):
    var source_dir: String = action["path"].get_base_dir().simplify_path()
    var bundle_dir := OS.get_executable_path().get_base_dir().path_join("../..").simplify_path()
    if destination == source_dir or (bundle_dir.get_extension() == "app" and
        (destination == bundle_dir or destination.begins_with(bundle_dir + "/"))):
      _cancel_export()
      _show_preview_notice("Export failed: Choose a folder outside the bundled samples.")
      return
  pending_export["folder"] = destination
  var basename: String = action["path"].get_file().get_basename()
  var existing := PackedStringArray()
  for suffix in [".stack.json", ".tscn"]:
    var filename: String = basename + suffix
    if FileAccess.file_exists(destination.path_join(filename)):
      existing.append(filename)
  if existing.is_empty():
    _write_export()
    return
  export_replace_dialog.dialog_text = "Replace the existing files?\n\n" + "\n".join(existing)
  export_replace_dialog.reset_size()
  export_replace_dialog.popup_centered()


func _cancel_export() -> void:
  pending_export.clear()


func _write_export() -> void:
  if not pending_export.has("folder"):
    return
  var error: String = GodotExport.export_action(
    pending_export["action"], pending_export["folder"], pending_export["angle"],
    pending_export["fps"], pending_export["ping_pong"], pending_export["frame"]
  )
  _cancel_export()
  _show_preview_notice("Exported for Godot" if error.is_empty() else "Export failed: " + error)


func _pin_toggle(parent: Container) -> Button:
  var button := _icon_button(parent, preload("res://icons/pin.svg"), "Keep window on top", Callable())
  button.toggle_mode = true
  button.toggled.connect(_set_pinned)
  button.add_theme_stylebox_override("pressed", _box(MINT, MINT, 6, 7))
  for style in ["icon_pressed_color", "icon_hover_pressed_color"]:
    button.add_theme_color_override(style, BACKGROUND)
  return button


func _set_pinned(pinned: bool) -> void:
  get_window().always_on_top = pinned
  pin_button.set_pressed_no_signal(pinned)
  mini_pin_button.set_pressed_no_signal(pinned)


func _build_slice_dialog() -> void:
  slice_dialog = ConfirmationDialog.new()
  slice_dialog.title = "Slice Size"
  slice_dialog.ok_button_text = "Apply"
  slice_dialog.cancel_button_text = "Cancel"
  slice_dialog.dialog_hide_on_ok = false
  var dialog_theme := theme.duplicate() as Theme
  var window_border := _box(PANEL, BORDER, 8, 4)
  window_border.expand_margin_top = 28
  dialog_theme.set_stylebox("embedded_border", "Window", window_border)
  dialog_theme.set_stylebox("embedded_unfocused_border", "Window", window_border)
  dialog_theme.set_color("title_color", "Window", TEXT)
  dialog_theme.set_stylebox("panel", "AcceptDialog", _box(PANEL, BORDER, 8, 12))
  dialog_theme.set_stylebox("normal", "LineEdit", _box(BACKGROUND, BORDER, 6, 5))
  dialog_theme.set_stylebox("focus", "LineEdit", _box(BACKGROUND, MINT, 6, 5))
  dialog_theme.set_color("font_color", "LineEdit", TEXT)
  slice_dialog.theme = dialog_theme
  var apply := slice_dialog.get_ok_button()
  apply.add_theme_stylebox_override("normal", _box(MINT, MINT, 6, 7))
  apply.add_theme_stylebox_override("hover", _box(Color("#a8f9e7"), MINT, 6, 7))
  apply.add_theme_stylebox_override("pressed", _box(Color("#5bd5bb"), MINT, 6, 7))
  for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
    apply.add_theme_color_override(state, BACKGROUND)
  slice_dialog.confirmed.connect(_apply_slice_size)
  slice_dialog.canceled.connect(_cancel_slice_size)
  add_child(slice_dialog)

  var fields := VBoxContainer.new()
  fields.custom_minimum_size.x = 230
  slice_dialog.add_child(fields)
  slice_filename = _caption("", 13, TEXT)
  slice_filename.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  fields.add_child(slice_filename)
  slice_sheet_size = _caption("", 12)
  fields.add_child(slice_sheet_size)
  var grid := GridContainer.new()
  grid.columns = 2
  grid.add_theme_constant_override("h_separation", 10)
  fields.add_child(grid)
  grid.add_child(_caption("Width (px)"))
  slice_width = LineEdit.new()
  slice_width.custom_minimum_size.x = 90
  grid.add_child(slice_width)
  grid.add_child(_caption("Height (px)"))
  slice_height = LineEdit.new()
  slice_height.custom_minimum_size.x = 90
  grid.add_child(slice_height)
  slice_error = _caption("", 12, Color("#ffabb5"))
  slice_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  fields.add_child(slice_error)
  slice_dialog.register_text_enter(slice_width)
  slice_dialog.register_text_enter(slice_height)


func _edit_slice_size() -> void:
  if preview.current >= 0:
    var action: Dictionary = preview.actions[preview.current]
    var texture: Texture2D = action["texture"]
    _open_slice_dialog(action["tile"], "", action["path"], Vector2i(texture.get_size()))


func _open_slice_dialog(tile: Vector2i, message: String, path: String = "", sheet_size: Vector2i = Vector2i.ZERO) -> void:
  slice_filename.text = path.get_file()
  slice_filename.tooltip_text = slice_filename.text
  slice_sheet_size.text = "Sheet: %d × %d px" % [sheet_size.x, sheet_size.y] if sheet_size != Vector2i.ZERO else "Sheet size unavailable"
  slice_width.text = str(tile.x)
  slice_height.text = str(tile.y)
  slice_error.text = message
  slice_dialog.reset_size()
  slice_dialog.popup_centered(Vector2i(268, 180))
  slice_width.grab_focus()
  slice_width.select_all()


func _apply_slice_size() -> void:
  var width := slice_width.text.strip_edges()
  var height := slice_height.text.strip_edges()
  if not width.is_valid_int() or not height.is_valid_int():
    slice_error.text = "Enter a positive whole number for each dimension."
    return
  if int(width) < 1 or int(height) < 1 or int(width) > 2147483647 or int(height) > 2147483647:
    slice_error.text = "Enter a valid positive size for each dimension."
    return
  var tile := Vector2i(int(width), int(height))
  var error: String
  if retry_path.is_empty():
    error = preview.set_slice_size(tile)
  else:
    error = preview.load_png(retry_path, pending_append, tile)
  if not error.is_empty():
    slice_error.text = error
    return
  if not retry_path.is_empty():
    _apply_export_playback()
  retry_path = ""
  slice_dialog.hide()
  _refresh_list()
  _load_pending_drops.call_deferred()


func _cancel_slice_size() -> void:
  retry_path = ""
  _load_pending_drops.call_deferred()


func _icon_button(parent: Container, icon: Texture2D, hint: String, action: Callable) -> Button:
  var button := _button(parent, "", action)
  button.icon = icon
  button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
  button.add_theme_constant_override("icon_max_width", 18)
  button.custom_minimum_size = Vector2(34, 32)
  button.tooltip_text = hint
  return button


func _stepper(parent: Container, title: String, adjust: Callable) -> Label:
  var row := HBoxContainer.new()
  parent.add_child(row)
  _icon_button(row, MINUS_ICON, "Decrease " + title.to_lower(), func(): adjust.call(-1))
  var value := _caption("—", 14, TEXT)
  value.custom_minimum_size.x = 48
  value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
  row.add_child(value)
  _icon_button(row, PLUS_ICON, "Increase " + title.to_lower(), func(): adjust.call(1))
  return value


func _load_samples() -> void:
  if OS.has_feature("template"):
    var binary_folder := OS.get_executable_path().get_base_dir()
    if OS.has_feature("macos"):
      var samples := binary_folder.path_join("../Resources/samples").simplify_path()
      _load_default(samples.path_join("player_02_sheet.png"), "Idle")
      _load_default(samples.path_join("player_03_sheet.png"), "Run")
    elif OS.has_feature("windows"):
      _load_default(binary_folder.path_join("sample/player_sheet.png"), "Run")
    return

  var samples := ProjectSettings.globalize_path("res://local/reference/tanksplash")
  _load_default(samples.path_join("player_02_sheet.png"), "Idle")
  if not _load_default(samples.path_join("player_03_sheet.png"), "Run"):
    _load_default(ProjectSettings.globalize_path("res://sample/player_sheet.png"), "Run")


func _load_default(path: String, title: String) -> bool:
  if not FileAccess.file_exists(path) or not preview.load_png(path, true).is_empty():
    return false
  preview.actions[preview.current]["name"] = title
  preview.actions[preview.current]["bundled_sample"] = true
  return true


func _refresh_list() -> void:
  action_list.clear()
  for action in preview.actions:
    var count := _action_frames(action)
    action_list.add_item("%s  ·  %d %s" % [action["name"], count, "frame" if count == 1 else "frames"])
  if preview.current >= 0:
    action_list.select(preview.current)
    action_list.ensure_current_is_visible()


func _delete_action(index: int) -> void:
  var deleting_current: bool = index == preview.current
  preview.delete_action(index)
  if preview.current < 0:
    notice_time = 0.0
  elif deleting_current:
    _apply_export_playback()
  _refresh_list()


func _action_frames(action: Dictionary) -> int:
  var frames: Variant = action["frames"]
  if frames is int:
    return frames
  return frames.size()


func _frame_count() -> int:
  if preview.current < 0:
    return 0
  return _action_frames(preview.actions[preview.current])


func _select(index: int) -> void:
  preview.select_action(index)
  _apply_export_playback()
  action_list.select(index)


func _apply_export_playback() -> void:
  var action: Dictionary = preview.actions[preview.current]
  if action.has("export_fps"):
    fps.value = action["export_fps"]
    preview.fps = int(fps.value)
  if action.has("export_loop"):
    mode.selected = 1 if action["export_loop"] == "pingpong" else 0
    preview.ping_pong = mode.selected == 1
  if action.has("export_frame"):
    preview.frame = clampi(int(action["export_frame"]), 0, _action_frames(action) - 1)


func _set_playing(value: bool) -> void:
  preview.playing = value and _frame_count() > 1


func _step(offset: int) -> void:
  _set_playing(false)
  preview.step(offset)


func _seek(value: float) -> void:
  if _frame_count() > 0:
    preview.frame = int(value)
    preview.queue_redraw()


func _input(event: InputEvent) -> void:
  if not event is InputEventKey or not event.pressed:
    return
  if event.keycode not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
    return
  if event.alt_pressed or action_menu.visible:
    return
  if get_viewport().gui_get_focus_owner() is LineEdit:
    return
  if slice_dialog.visible or mode.get_popup().visible or export_menu.visible or not pending_export.is_empty():
    return
  if event.ctrl_pressed or event.meta_pressed:
    if event.shift_pressed or event.keycode not in [KEY_UP, KEY_DOWN]:
      return
    var index: int = preview.current + (-1 if event.keycode == KEY_UP else 1)
    if index >= 0 and index < preview.actions.size():
      _select(index)
      action_list.ensure_current_is_visible()
    get_viewport().set_input_as_handled()
    return
  if event.keycode in [KEY_UP, KEY_DOWN]:
    preview.adjust_sprite_zoom(1 if event.keycode == KEY_UP else -1)
    get_viewport().set_input_as_handled()
    return

  auto_rotate.set_pressed_no_signal(false)
  preview.auto_rotate = false
  var angle: float = preview.angle_deg
  if event.shift_pressed:
    preview.angle_deg = angle + (1.0 if event.keycode == KEY_LEFT else -1.0)
  elif event.keycode == KEY_LEFT:
    preview.angle_deg = (floorf(angle / 45.0) + 1.0) * 45.0
  else:
    preview.angle_deg = (ceilf(angle / 45.0) - 1.0) * 45.0
  get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
  preview.fps = int(fps.value)
  preview.ping_pong = mode.selected == 1
  preview.auto_rotate = auto_rotate.button_pressed
  var count := _frame_count()
  # 範囲の縮小で発生する値変更から、読み込み側が調整したコマ位置を守る。
  timeline.set_block_signals(true)
  timeline.max_value = maxi(1, count - 1)
  timeline.set_block_signals(false)
  timeline.tick_count = count if count > 1 else 0
  timeline.editable = count > 1
  timeline.modulate.a = 0.1 if count > 1 and preview.playing else 1.0
  timeline.set_value_no_signal(preview.frame if count > 1 else 0)
  frame_label.text = "%d / %d" % [preview.frame + 1 if count > 0 else 0, count]
  play_button.disabled = count < 2
  export_button.disabled = preview.current < 0
  var is_playing: bool = count > 1 and preview.playing
  play_button.icon = PAUSE_ICON if is_playing else PLAY_ICON
  play_button.tooltip_text = "Pause" if is_playing else "Play"
  if preview.current >= 0:
    var action: Dictionary = preview.actions[preview.current]
    spacing_label.text = "%.1f" % action["spacing"]
    camera_label.text = "%.2f" % action["squash"]
    var tile: Vector2i = action["tile"]
    slice_button.text = "%d × %d" % [tile.x, tile.y]
  else:
    spacing_label.text = "—"
    camera_label.text = "—"
    slice_button.text = "– × –"
  slice_button.disabled = preview.current < 0
  zoom_label.text = "%dx" % zoom
  zoom_out.disabled = zoom == 1
  zoom_in.disabled = zoom == 4
  notice_time = maxf(0.0, notice_time - delta)
  if notice_time == 0.0:
    preview_notice.text = EMPTY_NOTICE
  preview_notice.visible = notice_time > 0.0 or count == 0


func _reset() -> void:
  preview.reset_all()
  _refresh_list()
  notice_time = 0.0


func _files_dropped(paths: PackedStringArray) -> void:
  _drop_at(paths, get_global_mouse_position())


func _drop_at(paths: PackedStringArray, mouse: Vector2) -> void:
  if slice_dialog.visible or export_menu.visible or action_menu.visible or not pending_export.is_empty():
    return
  var append := not is_mini and action_list.get_global_rect().has_point(mouse)
  if not append and not preview_panel.get_global_rect().has_point(mouse):
    return
  if not append and paths.size() != 1:
    _show_preview_notice("Drop one PNG to replace the selected action.")
    return
  pending_paths = paths.duplicate()
  pending_append = append
  notice_time = 0.0
  _load_pending_drops()


func _load_pending_drops() -> void:
  # ファイルごとに寸法を確認し、ダイアログの完了後に残りを処理する。
  while not pending_paths.is_empty():
    var path := pending_paths[0]
    pending_paths.remove_at(0)
    var error: String = preview.load_png(path, pending_append)
    if error == StackView.SIZE_ERROR:
      retry_path = path
      var image := Image.load_from_file(path)
      var sheet_size := image.get_size() if image != null else Vector2i.ZERO
      _open_slice_dialog(Vector2i(32, 32), error, path, sheet_size)
      break
    if not error.is_empty():
      _show_preview_notice(error)
    else:
      _apply_export_playback()
  _refresh_list()


func _show_preview_notice(message: String) -> void:
  preview_notice.text = message
  notice_time = 3.0


func _toggle_mini() -> void:
  is_mini = not is_mini
  for control in [heading, side_panel, timeline, transport]:
    control.visible = not is_mini
  mini_tools.visible = is_mini
  _resize()


func _set_zoom(index: int) -> void:
  zoom = clampi(index + 1, 1, 4)
  _resize()


func _resize() -> void:
  var window := get_window()
  var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
  var chrome := Vector2i(0, 0) if is_mini else Vector2i(304, 140)
  var fitting := mini(usable.size.x - chrome.x - 12, usable.size.y - chrome.y - 44)
  var side := zoom * START_SIZE
  if usable.has_area():
    side = maxi(160, mini(side, fitting))
  preview.custom_minimum_size = Vector2(side, side)
  for edge in ["left", "top", "right", "bottom"]:
    layout.add_theme_constant_override("margin_" + edge, 0 if is_mini else 14)
  window.size = Vector2i(side, side) + chrome
  if usable.has_area():
    window.position = window.position.clamp(usable.position, usable.end - window.size)
