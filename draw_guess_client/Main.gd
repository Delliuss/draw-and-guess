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
@onready var room_code_label = $LobbyScreen/HBox/LeftColumn/RoomCodeLabel
@onready var players_list = $LobbyScreen/HBox/LeftColumn/PlayersList
@onready var draw_time_opt = $LobbyScreen/HBox/RightColumn/DrawTimeOption
@onready var guess_time_opt = $LobbyScreen/HBox/RightColumn/GuessTimeOption
@onready var inv_ink_chk = $LobbyScreen/HBox/RightColumn/InvisibleInkCheck
@onready var lim_ink_chk = $LobbyScreen/HBox/RightColumn/LimitedInkCheck
@onready var no_eraser_chk = $LobbyScreen/HBox/RightColumn/NoEraserCheck
@onready var blind_mode_chk = $LobbyScreen/HBox/RightColumn/BlindModeCheck
@onready var start_game_btn = $LobbyScreen/HBox/RightColumn/StartGameBtn

var is_host: bool = false
var draw_times = [30, 60, 90, 120]
var guess_times = [10, 15, 20]

func _ready():
	_setup_options()
	_connect_signals()
	_show_screen(auth_screen)

func _setup_options():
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

	# Изменение настроек хостом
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
	auth_screen.visible = (target == auth_screen)
	menu_screen.visible = (target == menu_screen)
	lobby_screen.visible = (target == lobby_screen)
	game_screen.visible = (target == game_screen)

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
	_show_screen(lobby_screen)

func _on_lobby_updated(players: Array, settings: Dictionary):
	# Очищаем и заново рисуем список игроков
	for child in players_list.get_children():
		child.queue_free()

	is_host = false
	for p in players:
		var lbl = Label.new()
		var crown = "👑 " if p["is_host"] else "🎨 "
		lbl.text = crown + p["name"]
		players_list.add_child(lbl)
		if int(p["id"]) == Network.user_id and p["is_host"]:
			is_host = true

	# Блокируем элементы настроек для обычных игроков (менять может только хост)
	draw_time_opt.disabled = not is_host
	guess_time_opt.disabled = not is_host
	inv_ink_chk.disabled = not is_host
	lim_ink_chk.disabled = not is_host
	no_eraser_chk.disabled = not is_host
	blind_mode_chk.disabled = not is_host
	start_game_btn.visible = is_host

	# Синхронизируем отображение настроек у всех участников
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
