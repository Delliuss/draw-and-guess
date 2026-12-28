import random
import string
from typing import Dict, List
from fastapi import FastAPI, Depends, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.future import select
from passlib.context import CryptContext

from database import engine, Base, get_db
from models import User

app = FastAPI(title="Draw & Guess Whisper Clone API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

@app.on_event("startup")
async def startup():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

# --- Pydantic схемы для регистрации и входа ---
class AuthRequest(BaseModel):
    username: str
    password: str
    avatar_id: int = 0

class AuthResponse(BaseModel):
    user_id: int
    username: str
    avatar_id: int

@app.post("/register", response_model=AuthResponse)
async def register(data: AuthRequest, db: AsyncSession = Depends(get_db)):
    result = await db.execute(select(User).where(User.username == data.username))
    if result.scalar_one_or_none():
        raise HTTPException(status_code=400, detail="Имя пользователя уже занято")
    
    new_user = User(
        username=data.username,
        password_hash=pwd_context.hash(data.password),
        avatar_id=data.avatar_id
    )
    db.add(new_user)
    await db.commit()
    await db.refresh(new_user)
    return AuthResponse(user_id=new_user.id, username=new_user.username, avatar_id=new_user.avatar_id)

@app.post("/login", response_model=AuthResponse)
async def login(data: AuthRequest, db: AsyncSession = Depends(get_db)):
    result = await db.execute(select(User).where(User.username == data.username))
    user = result.scalar_one_or_none()
    if not user or not pwd_context.verify(data.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Неверный логин или пароль")
    
    return AuthResponse(user_id=user.id, username=user.username, avatar_id=user.avatar_id)

# --- Игровая логика комнат (Режим Телефон) ---
class Room:
    def __init__(self, code: str, host_id: str):
        self.code = code
        self.host_id = host_id
        self.players: Dict[str, dict] = {} # player_id -> {"ws": WebSocket, "name": str, "avatar": int}
        self.state = "LOBBY" # LOBBY, WRITE_WORD, DRAW, GUESS, SHOWCASE
        self.settings = {
            "draw_time": 60,
            "guess_time": 30,
            "start_mode": "custom", 
            "invisible_ink": False,
            "limited_ink": False,
            "no_eraser": False,
            "blind_mode": False
        }
        self.chains: Dict[str, List[dict]] = {} # owner_id -> список шагов
        self.turn_submissions: Dict[str, dict] = {}
        self.current_round = 0

    async def broadcast(self, message: dict):
        for p in self.players.values():
            await p["ws"].send_json(message)

    def get_player_list(self):
        return [
            {"id": pid, "name": p["name"], "avatar": p["avatar"], "is_host": pid == self.host_id}
            for pid, p in self.players.items()
        ]

rooms: Dict[str, Room] = {}

def generate_room_code() -> str:
    while True:
        code = ''.join(random.choices(string.ascii_uppercase, k=4))
        if code not in rooms:
            return code

@app.post("/create_room")
async def create_room(host_id: str):
    code = generate_room_code()
    rooms[code] = Room(code=code, host_id=host_id)
    return {"room_code": code}

@app.websocket("/ws/{room_code}/{player_id}/{username}/{avatar_id}")
async def websocket_endpoint(websocket: WebSocket, room_code: str, player_id: str, username: str, avatar_id: int):
    room_code = room_code.upper()
    if room_code not in rooms:
        await websocket.close(code=4004)
        return

    await websocket.accept()
    room = rooms[room_code]
    room.players[player_id] = {"ws": websocket, "name": username, "avatar": avatar_id}

    await room.broadcast({
        "type": "lobby_update",
        "players": room.get_player_list(),
        "settings": room.settings
    })

    try:
        while True:
            data = await websocket.receive_json()
            action = data.get("action")

            if action == "update_settings" and player_id == room.host_id:
                room.settings.update(data.get("settings", {}))
                await room.broadcast({
                    "type": "lobby_update",
                    "players": room.get_player_list(),
                    "settings": room.settings
                })

            # Старт игры
            elif action == "start_game" and player_id == room.host_id:
                player_ids = list(room.players.keys())
                room.chains = {pid: [] for pid in player_ids}
                room.current_round = 0
                room.turn_submissions.clear()
                room.state = "WRITE_WORD"
                await room.broadcast({
                    "type": "phase_change",
                    "phase": room.state,
                    "settings": room.settings
                })

            # Игрок отправил слово или рисунок 
            elif action == "submit_turn":
                room.turn_submissions[player_id] = {
                    "author": username,
                    "type": data.get("content_type"), # "text" или "image"
                    "content": data.get("content")
                }

                # Уведомляем всех, сколько игроков уже сдали ход
                await room.broadcast({
                    "type": "submission_progress",
                    "submitted": len(room.turn_submissions),
                    "total": len(room.players)
                })

                # Если все сдали — сдвигаем цепочки по кругу
                if len(room.turn_submissions) >= len(room.players):
                    player_ids = list(room.players.keys())
                    n = len(player_ids)

                    for idx, pid in enumerate(player_ids):
                        # Вычисляем, чьей цепочке принадлежит текущий ход игрока
                        chain_owner = player_ids[(idx - room.current_round) % n]
                        room.chains[chain_owner].append(room.turn_submissions[pid])

                    room.turn_submissions.clear()
                    room.current_round += 1

                    # Если число раундов равно числу игроков — игра окончена, показываем альбомы
                    if room.current_round >= n:
                        room.state = "SHOWCASE"
                        await room.broadcast({
                            "type": "game_over",
                            "chains": room.chains
                        })
                    else:
                        # Чередуем фазы: после текста идет рисование, после рисунка — отгадывание
                        room.state = "DRAW" if room.state in ["WRITE_WORD", "GUESS"] else "GUESS"
                        for idx, pid in enumerate(player_ids):
                            # Берем цепочку от предыдущего игрока
                            target_chain_owner = player_ids[(idx - room.current_round) % n]
                            last_entry = room.chains[target_chain_owner][-1]
                            await room.players[pid]["ws"].send_json({
                                "type": "phase_change",
                                "phase": room.state,
                                "prompt": last_entry,
                                "settings": room.settings
                            })

    except WebSocketDisconnect:
        if player_id in room.players:
            del room.players[player_id]
        if not room.players:
            del rooms[room_code]
        else:
            if room.host_id == player_id:
                room.host_id = next(iter(room.players.keys()))
            await room.broadcast({
                "type": "lobby_update",
                "players": room.get_player_list(),
                "settings": room.settings
            })
