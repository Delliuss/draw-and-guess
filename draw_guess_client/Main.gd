extends Control

# Экраны
@onready var auth_screen = $AuthScreen
@onready var menu_screen = $MenuScreen
@onready var lobby_screen = $LobbyScreen
@onready var game_screen = $GameScreen

# Элементы авторизации
@onready var username_input = $AuthScreen/VBox/UsernameInput
@onready var password_input = $AuthScreen/VBox/PasswordInput
@onready var avatar_select = $AuthScreen/VBox/AvatarSelect
@onready var status_label = $AuthScreen/VBox/StatusLabel

# Элементы меню
@onready var welcome_label = $MenuScreen/VBox/WelcomeLabel
@onready var room_code_input = $MenuScreen/VBox/JoinBox/RoomCodeInput

# Элементы лобби
@onready var room_code_label = $LobbyScreen/LobbyCanvas/HBox/LeftColumn/RoomCodeLabel
@onready var players_list = $LobbyScreen/LobbyCanvas/HBox/LeftColumn/PlayersList
@onready var rounds_opt = $LobbyScreen/LobbyCanvas/HBox/RightColumn/RoundsOption
@onready var draw_time_opt = $LobbyScreen/LobbyCanvas/HBox/RightColumn/DrawTimeOption
@onready var guess_time_opt = $LobbyScreen/LobbyCanvas/HBox/RightColumn/GuessTimeOption
@onready var inv_ink_chk = $LobbyScreen/LobbyCanvas/HBox/RightColumn/InvisibleInkCheck
@onready var lim_ink_chk = $LobbyScreen/LobbyCanvas/HBox/RightColumn/LimitedInkCheck
@onready var no_eraser_chk = $LobbyScreen/LobbyCanvas/HBox/RightColumn/NoEraserCheck
@onready var blind_mode_chk = $LobbyScreen/LobbyCanvas/HBox/RightColumn/BlindModeCheck
@onready var start_game_btn = $LobbyScreen/LobbyCanvas/HBox/RightColumn/StartGameBtn

var is_host: bool = false
var round_counts = [1, 2, 3]
var draw_times = [30, 60, 90, 120]
var guess_times = [10, 15, 20]

func _ready():
	var custom_font = load("res://Assets/Caveat-VariableFont_wght.ttf")
	if custom_font:
		var app_theme = Theme.new()
		app_theme.default_font = custom_font
		app_theme.default_font_size = 30
		self.theme = app_theme

	await get_tree().process_frame

	var root = self
	if root.has_node("Background"):
		root.get_node("Background").color = COL_BG

	_style_tree(root)

	_setup_options()
	avatar_select.get_popup().add_theme_constant_override("icon_max_width", 48)

	_connect_signals()
	_show_screen(auth_screen)

func _process(_delta):
	if OS.get_name() == "Android":
		var kb_height = DisplayServer.virtual_keyboard_get_height()
		var target_y = -kb_height * 0.45 if kb_height > 0 else 0.0
		auth_screen.position.y = target_y
		game_screen.position.y = target_y


func _setup_options():
	for r in round_counts:
		rounds_opt.add_item("Раундов: %d" % r)
	rounds_opt.select(0) # По умолчанию 1 раунд

	for t in draw_times:
		draw_time_opt.add_item("Рисование: %d сек" % t)
	draw_time_opt.select(1) # По умолчанию 60 сек

	for t in guess_times:
		guess_time_opt.add_item("Угадывание: %d сек" % t)
	guess_time_opt.select(1) # По умолчанию 15 сек

func _connect_signals():
	# Кнопки экрана входа
	$AuthScreen/VBox/Buttons/LoginBtn.pressed.connect(_on_login_pressed)
	$AuthScreen/VBox/Buttons/RegisterBtn.pressed.connect(_on_register_pressed)

	# Кнопки главного меню
	$MenuScreen/VBox/CreateRoomBtn.pressed.connect(_on_create_room_pressed)
	$MenuScreen/VBox/JoinBox/JoinRoomBtn.pressed.connect(_on_join_room_pressed)

	$LobbyScreen/LobbyCanvas/HBox/LeftColumn/LeaveLobbyBtn.pressed.connect(func():
		Network.leave_room()
		_show_screen(menu_screen)
	)

	# Изменение настроек хостом
	rounds_opt.item_selected.connect(func(_idx): _send_settings())
	draw_time_opt.item_selected.connect(func(_idx): _send_settings())
	guess_time_opt.item_selected.connect(func(_idx): _send_settings())
	inv_ink_chk.toggled.connect(func(_val): _send_settings())
	lim_ink_chk.toggled.connect(func(_val): _send_settings())
	no_eraser_chk.toggled.connect(func(_val): _send_settings())
	blind_mode_chk.toggled.connect(func(_val): _send_settings())
	start_game_btn.pressed.connect(func(): Network.start_game())

	# Сетевые сигналы от Network.gd
	Network.auth_success.connect(_on_auth_success)
	Network.auth_failed.connect(_on_auth_failed)
	Network.room_created.connect(_on_room_entered)
	Network.lobby_updated.connect(_on_lobby_updated)
	Network.phase_changed.connect(_on_phase_changed)

func _show_screen(target: Control):
	for scr in [auth_screen, menu_screen, lobby_screen, game_screen]:
		if scr == target:
			scr.visible = true
			scr.modulate.a = 0.0
			var tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(scr, "modulate:a", 1.0, 0.25)
		else:
			scr.visible = false


# --- АВТОРИЗАЦИЯ ---

func _on_login_pressed():
	status_label.text = "Входим..."
	Network.login(username_input.text.strip_edges(), password_input.text)

func _on_register_pressed():
	status_label.text = "Регистрируем аккаунт..."
	Network.register(username_input.text.strip_edges(), password_input.text, avatar_select.selected)

func _on_auth_success(user_data: Dictionary):
	status_label.text = ""
	welcome_label.text = "Привет, %s!" % user_data["username"]
	_show_screen(menu_screen)

func _on_auth_failed(err: String):
	status_label.text = "Ошибка: " + err

# --- ЛОББИ И НАСТРОЙКИ ---

func _on_create_room_pressed():
	Network.create_room()

func _on_join_room_pressed():
	var code = room_code_input.text.strip_edges().to_upper()
	if code.length() == 4:
		_on_room_entered(code)

func _on_room_entered(code: String):
	room_code_label.text = "КОД КОМНАТЫ: " + code
	if Network.current_room != code:
		Network.connect_to_room(code)
	if $LobbyScreen.has_node("LobbyCanvas"):
		$LobbyScreen/LobbyCanvas.clear_all()

	_show_screen(lobby_screen)

func _on_lobby_updated(players: Array, settings: Dictionary):
	if game_screen.visible:
		_show_screen(lobby_screen)
	# Очищаем и заново рисуем список игроков
	for child in players_list.get_children():
		child.queue_free()

	is_host = false
	for p in players:
		var row = HBoxContainer.new()
		var ava = TextureRect.new()
		ava.custom_minimum_size = Vector2(36, 36)
		ava.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ava.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ava.texture = Network.get_avatar_texture(int(p.get("avatar", 0)))
		row.add_child(ava)

		var lbl = Label.new()
		var crown = "! " if p["is_host"] else ""
		var pts = int(p.get("score", 0))
		var score_str = " (%d очк.)" % pts if pts > 0 else ""
		lbl.text = crown + p["name"] + score_str
		lbl.add_theme_color_override("font_color", COL_TEXT)
		row.add_child(lbl)
		players_list.add_child(row)

		if int(p["id"]) == Network.user_id and p["is_host"]:
			is_host = true

	# Блокируем элементы настроек для обычных игроков (менять может только хост)
	rounds_opt.disabled = not is_host
	draw_time_opt.disabled = not is_host
	guess_time_opt.disabled = not is_host
	inv_ink_chk.disabled = not is_host
	lim_ink_chk.disabled = not is_host
	no_eraser_chk.disabled = not is_host
	blind_mode_chk.disabled = not is_host
	start_game_btn.visible = is_host

	# Синхронизируем отображение настроек у всех участников
	var r_idx = round_counts.find(int(settings.get("rounds", 1)))
	rounds_opt.select(r_idx if r_idx != -1 else 0)
	draw_time_opt.select(draw_times.find(int(settings.get("draw_time", 60))))
	guess_time_opt.select(guess_times.find(int(settings.get("guess_time", 15))))
	inv_ink_chk.set_pressed_no_signal(settings.get("invisible_ink", false))
	lim_ink_chk.set_pressed_no_signal(settings.get("limited_ink", false))
	no_eraser_chk.set_pressed_no_signal(settings.get("no_eraser", false))
	blind_mode_chk.set_pressed_no_signal(settings.get("blind_mode", false))

func _send_settings():
	if not is_host:
		return
	Network.update_room_settings({
		"rounds": round_counts[rounds_opt.selected],
		"draw_time": draw_times[draw_time_opt.selected],
		"guess_time": guess_times[guess_time_opt.selected],
		"invisible_ink": inv_ink_chk.button_pressed,
		"limited_ink": lim_ink_chk.button_pressed,
		"no_eraser": no_eraser_chk.button_pressed,
		"blind_mode": blind_mode_chk.button_pressed
	})

func _on_phase_changed(phase: String, prompt: Dictionary, settings: Dictionary):
	_show_screen(game_screen)
	if game_screen.has_method("start_phase"):
		game_screen.start_phase(phase, prompt, settings)


# Палитра в духе оригинального Draw & Guess (деревянный стол и бумажные карточки)
const COL_BG = Color("#D9A066")         # Тёплый деревянный стол
const COL_CARD = Color("#FFFFFF")       # Белый лист альбома
const COL_BORDER = Color("#4A3525")     # Тёмно-коричневая обводка
const COL_TEXT = Color("#2D3142")       # Читаемый тёмный текст
const COL_PRIMARY = Color("#FF6B6B")    # Коралловый акцент (главные кнопки)
const COL_SECONDARY = Color("#4ECDC4")  # Бирюзовый акцент (второстепенные кнопки)
const COL_INPUT = Color("#F8F9FA")      # Фон полей ввода

func _style_tree(node: Node):
	# 1. Текст (Label) — делаем контрастным тёмным
	if node is Label:
		node.add_theme_color_override("font_color", COL_TEXT)

	# 2. Карточки (PanelContainer) — белые с толстой рамкой и тенью
	elif node is PanelContainer:
		var card_style = StyleBoxFlat.new()
		# Отдельные цвета для стикеров в альбоме (розовый и мятный)
		if node.name == "PromptSticker":
			card_style.bg_color = Color("#F28482")
			card_style.set_content_margin_all(10)
		elif node.name == "GuessSticker":
			card_style.bg_color = Color("#84A59D")
			card_style.set_content_margin_all(10)
		else:
			card_style.bg_color = COL_CARD
			card_style.set_content_margin_all(28)

		card_style.set_corner_radius_all(20)
		card_style.set_border_width_all(3)
		card_style.border_color = COL_BORDER
		card_style.shadow_color = Color(0, 0, 0, 0.15)
		card_style.shadow_size = 8
		card_style.shadow_offset = Vector2(0, 5)
		node.add_theme_stylebox_override("panel", card_style)

	# 3. Поля ввода (LineEdit)
	elif node is LineEdit:
		var inp_style = StyleBoxFlat.new()
		inp_style.bg_color = COL_INPUT
		inp_style.set_corner_radius_all(12)
		inp_style.set_border_width_all(2)
		inp_style.border_color = COL_BORDER
		inp_style.set_content_margin_all(10)
		node.add_theme_stylebox_override("normal", inp_style)
		node.add_theme_stylebox_override("focus", inp_style)
		node.add_theme_color_override("font_color", COL_TEXT)
		node.add_theme_color_override("caret_color", COL_TEXT) # Тёмный видимый курсор
		node.add_theme_constant_override("caret_width", 3)
		node.add_theme_color_override("font_placeholder_color", Color("#8D99AE"))
		node.caret_blink = true

		# Если в поле вписан обычный текст, очищаем при нажатии
		var saved_placeholder: String = node.placeholder_text
		var clear_hint = func():
			node.placeholder_text = ""
			if node.text in ["Никнейм", "Пароль", "Введите текст...", "Опиши рисунок..."]:
				node.text = ""

		node.focus_entered.connect(clear_hint)
		node.gui_input.connect(func(event: InputEvent):
			if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
				clear_hint.call()
		)
		node.focus_exited.connect(func():
			if node.text == "":
				node.placeholder_text = saved_placeholder
		)

	# 4. Чекбоксы (CheckButton)
	elif node is CheckButton:
		node.add_theme_color_override("font_color", COL_TEXT)
		node.add_theme_color_override("font_hover_color", COL_PRIMARY)
		node.add_theme_color_override("font_pressed_color", COL_TEXT)

	# 5. Кнопки и выпадающие списки (Button, OptionButton)
	elif node is Button:
		# Пропускаем кнопки палитры
		if node.get_parent().name != "LeftPalette":
			var base_col = COL_SECONDARY
			if node.name in ["LoginBtn", "CreateRoomBtn", "StartGameBtn", "SubmitWordBtn", "SubmitDrawBtn", "HostNextBtn", "VoteNoBtn"]:
				base_col = COL_PRIMARY
			elif node.name == "VoteYesBtn":
				base_col = Color("#52B788")
			_apply_button_style(node, base_col)
			_attach_button_animation(node)

	# 6. Полоска таймера (ProgressBar)
	elif node is ProgressBar:
		var bg = StyleBoxFlat.new()
		bg.bg_color = Color("#E0D8C8")
		bg.set_corner_radius_all(10)
		var fill = StyleBoxFlat.new()
		fill.bg_color = COL_PRIMARY
		fill.set_corner_radius_all(10)
		node.add_theme_stylebox_override("background", bg)
		node.add_theme_stylebox_override("fill", fill)

	for child in node.get_children():
		_style_tree(child)

func _apply_button_style(btn: Button, color: Color):
	btn.custom_minimum_size.y = 48
	var normal = StyleBoxFlat.new()
	normal.bg_color = color
	normal.set_corner_radius_all(14)
	normal.set_border_width_all(3)
	normal.border_color = COL_BORDER
	normal.shadow_color = Color(0, 0, 0, 0.15)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0, 3)
	normal.set_content_margin_all(16)
	normal.content_margin_left = 22
	normal.content_margin_right = 22

	var hover = normal.duplicate()
	hover.bg_color = color.lightened(0.12)

	var pressed = normal.duplicate()
	pressed.bg_color = color.darkened(0.12)
	pressed.shadow_offset = Vector2(0, 1)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)

# Плавная пружинистая анимация при наведении и клике
func _attach_button_animation(btn: Button):
	btn.pivot_offset = btn.size / 2.0
	btn.resized.connect(func(): btn.pivot_offset = btn.size / 2.0)

	btn.mouse_entered.connect(func():
		var tw = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.05, 1.05), 0.15)
	)
	btn.mouse_exited.connect(func():
		var tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.15)
	)
	btn.button_down.connect(func():
		var tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(0.95, 0.95), 0.08)
	)
	btn.button_up.connect(func():
		var tw = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.05, 1.05), 0.12)
	)
