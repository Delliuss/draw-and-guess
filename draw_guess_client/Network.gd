extends Node

const API_URL = "https://draw-and-guess-czre.onrender.com"
const WS_URL = "wss://draw-and-guess-czre.onrender.com"

signal auth_success(user_data)
signal auth_failed(error_msg)
signal room_created(room_code)
signal lobby_updated(players, settings)
signal phase_changed(phase, prompt, settings)
signal submission_progress(submitted, total)
signal game_over(chains)
signal vote_result_received(matched, yes_count, total_count)
signal showcase_synced(chain_idx, step_idx, votes, scores, total_players)
signal lobby_stroke_received(points)

var user_id: int = -1
var username: String = ""
var avatar_id: int = 0
var current_room: String = ""

var ws := WebSocketPeer.new()
var is_ws_connected := false

const AVATARS = [
	preload("res://Assets/67.jpeg"),
	preload("res://Assets/Абоба.jpeg"),
	preload("res://Assets/Биба.jpeg"),
	preload("res://Assets/Боба.jpeg"),
	preload("res://Assets/ня.jpeg"),
	preload("res://Assets/Пупси.jpeg"),
	preload("res://Assets/АркадийПаровозов.jpg"),
	preload("res://Assets/>3.jpeg"),
	preload("res://Assets/саша.jpg"),
	preload("res://Assets/маша.jpg"),
	preload("res://Assets/лева.jpg")
]

func get_avatar_texture(id: int) -> Texture2D:
	if id >= 0 and id < AVATARS.size():
		return AVATARS[id]
	return AVATARS[0]

func _process(_delta):
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		if is_ws_connected:
			is_ws_connected = false
			print("WebSocket отключен")
		return

	ws.poll()
	var state = ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not is_ws_connected:
			is_ws_connected = true
			print("WebSocket подключен к комнате: ", current_room)
		while ws.get_available_packet_count() > 0:
			var pkt = ws.get_packet().get_string_from_utf8()
			var data = JSON.parse_string(pkt)
			if data:
				_handle_ws_message(data)

# --- HTTP ЗАПРОСЫ (Регистрация, Вход, Создание комнаты) ---

func register(p_username: String, p_password: String, p_avatar: int = 0):
	_send_post("/register", {"username": p_username, "password": p_password, "avatar_id": p_avatar}, _on_auth_response)

func login(p_username: String, p_password: String):
	_send_post("/login", {"username": p_username, "password": p_password}, _on_auth_response)

func create_room():
	var http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(result, code, headers, body):
		http.queue_free()
		if code == 200:
			var json = JSON.parse_string(body.get_string_from_utf8())
			current_room = json["room_code"]
			emit_signal("room_created", current_room)
			connect_to_room(current_room)
	)
	var url = API_URL + "/create_room?host_id=" + str(user_id)
	http.request(url, [], HTTPClient.METHOD_POST, "")

func _send_post(endpoint: String, payload: Dictionary, callback: Callable):
	var http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(result, code, headers, body):
		http.queue_free()
		callback.call(code, body.get_string_from_utf8())
	)
	var headers = ["Content-Type: application/json"]
	http.request(API_URL + endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))

func _on_auth_response(code: int, body_str: String):
	var json = JSON.parse_string(body_str)
	if code == 200 and json:
		user_id = json["user_id"]
		username = json["username"]
		avatar_id = json["avatar_id"]
		emit_signal("auth_success", json)
	else:
		var detail = json.get("detail", "Ошибка соединения с сервером") if json else "Сервер просыпается, повтори через 30 сек"
		emit_signal("auth_failed", detail)

# --- WEBSOCKET ЛОББИ И ИГРА ---

func connect_to_room(room_code: String):
	current_room = room_code.to_upper()
	ws.inbound_buffer_size = 16777216 # 16 МБ
	ws.outbound_buffer_size = 16777216 # 16 МБ
	var url = "%s/ws/%s/%d/%s/%d" % [WS_URL, current_room, user_id, username.uri_encode(), avatar_id]
	ws.connect_to_url(url)

func send_ws(data: Dictionary):
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(data))

func update_room_settings(settings: Dictionary):
	send_ws({"action": "update_settings", "settings": settings})

func leave_room():
	if ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		ws.close()
	current_room = ""

func start_game():
	send_ws({"action": "start_game"})

func submit_turn(content_type: String, content: String):
	send_ws({
		"action": "submit_turn",
		"content_type": content_type, # "text" или "image"
		"content": content
	})
	
func _handle_ws_message(data: Dictionary):
	match data.get("type"):
		"lobby_update":
			emit_signal("lobby_updated", data["players"], data["settings"])
		"phase_change":
			emit_signal("phase_changed", data["phase"], data.get("prompt", {}), data["settings"])
		"submission_progress":
			emit_signal("submission_progress", data["submitted"], data["total"])
		"game_over":
			emit_signal("game_over", data)
		"showcase_sync":
			emit_signal("showcase_synced", data["chain_idx"], data["step_idx"], data["votes"], data["scores"], data.get("total_players", 0))
		"vote_result":
			emit_signal("vote_result_received", data["matched"], data["yes"], data["total"])
		"lobby_draw":
			emit_signal("lobby_stroke_received", data.get("points", []))


func send_lobby_draw(points: Array):
	send_ws({
		"action": "lobby_draw",
		"points": points
	})

func showcase_next():
	send_ws({"action": "showcase_next"})

func showcase_vote(is_yes: bool):
	send_ws({"action": "showcase_vote", "vote": is_yes})
