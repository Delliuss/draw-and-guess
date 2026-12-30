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
SILLY_PHRASES = [
    "Скрипучая дверь", "Взрыв на фоне заката", "Бег Наруто", "Лунная тень",
    "Грустный пельмень в джакузи", "Кот-программист уронил прод", "Голубь-культурист",
    "Пингвин на скейтборде в пустыне", "Бабушка паркурит через забор",
    "Кактус обнимает воздушный шарик", "Скелет пьёт молоко через трубочку",
    "Таракан в смокинге", "Енот ворует вай-фай", "Спящий вулкан в носках",
    "Капибара в горячих источниках", "Утка-детектив ищет улики",
    "Холодильник убегает от диеты", "Рыба на велосипеде", "Дракон чихает конфетти",
    "НЛО похищает корову, но она тяжёлая", "Снеговик в сауне", "Мопс в костюме балерины",
    "Чайник закипает от злости", "Бобёр строит небоскрёб", "Страус спрятал голову в бетон"
]

class Room:
    def __init__(self, code: str, host_id: str):
        self.code = code
        self.host_id = host_id
        self.players: Dict[str, dict] = {}
        self.state = "LOBBY" # LOBBY, CHOOSE_PHRASE, DRAW, GUESS, SHOWCASE
        self.settings = {
            "rounds": 1,
            "choose_time": 15,
            "draw_time": 60,
            "guess_time": 30,
            "invisible_ink": False,
            "limited_ink": False,
            "no_eraser": False,
            "blind_mode": False
        }
        self.player_order: List[str] = []
        self.chains: Dict[str, List[dict]] = {}
        self.turn_submissions: Dict[str, dict] = {}
        self.current_step = 0
        self.current_round_num = 1
        self.scores: Dict[str, int] = {}

        # Состояние синхронного показа в конце раунда
        self.showcase_chain_idx = 0
        self.showcase_step_idx = 1 
        self.showcase_votes: Dict[str, bool] = {}

    async def broadcast(self, message: dict):
        for p in self.players.values():
            await p["ws"].send_json(message)

    def get_player_list(self):
        return [
            {
                "id": pid,
                "name": p["name"],
                "avatar": p["avatar"],
                "is_host": pid == self.host_id,
                "score": self.scores.get(pid, 0)
            }
            for pid, p in self.players.items()
        ]

    async def start_new_round(self):
        self.player_order = list(self.players.keys())
        random.shuffle(self.player_order)
        self.chains = {pid: [] for pid in self.player_order}
        self.current_step = 0
        self.turn_submissions.clear()
        self.state = "CHOOSE_PHRASE"

        pool = SILLY_PHRASES.copy()
        random.shuffle(pool)
        for idx, pid in enumerate(self.player_order):
            choices = pool[idx * 3 : (idx + 1) * 3]
            if len(choices) < 3:
                choices = random.sample(SILLY_PHRASES, 3)
            await self.players[pid]["ws"].send_json({
                "type": "phase_change",
                "phase": "CHOOSE_PHRASE",
                "round_info": {"current": self.current_round_num, "total": int(self.settings.get("rounds", 1))},
                "prompt": {"choices": choices},
                "settings": self.settings
            })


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

    room = rooms[room_code]
    if len(room.players) >= 8 and player_id not in room.players:
        await websocket.close(code=4003) # Комната заполнена (макс. 8 игроков)
        return

    await websocket.accept()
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

            # Старт игры (проверка: от 3 до 8 игроков)
            elif action == "start_game" and player_id == room.host_id:
                n = len(room.players)
                if n < 3 or n > 8:
                    await websocket.send_json({
                        "type": "error_msg",
                        "message": "Для игры нужно от 3 до 8 игроков!"
                    })
                    continue
                room.scores = {pid: 0 for pid in room.players.keys()}
                room.current_round_num = 1
                await room.start_new_round()

            elif action == "submit_turn":
                room.turn_submissions[player_id] = {
                    "author_id": player_id,
                    "author": username,
                    "author_avatar": avatar_id,
                    "type": data.get("content_type"),
                    "content": data.get("content")
                }

                await room.broadcast({
                    "type": "submission_progress",
                    "submitted": len(room.turn_submissions),
                    "total": len(room.player_order)
                })

                if len(room.turn_submissions) >= len(room.player_order):
                    n = len(room.player_order)
                    for idx, pid in enumerate(room.player_order):
                        chain_owner = room.player_order[(idx - room.current_step) % n]
                        room.chains[chain_owner].append(room.turn_submissions[pid])
                    room.turn_submissions.clear()

                    # 1. Все выбрали фразу -> рисуем
                    if room.state == "CHOOSE_PHRASE":
                        room.state = "DRAW"
                        for pid in room.player_order:
                            await room.players[pid]["ws"].send_json({
                                "type": "phase_change",
                                "phase": "DRAW",
                                "prompt": room.chains[pid][-1],
                                "settings": room.settings
                            })

                    # 2. Все дорисовали -> проверяем круги
                    elif room.state == "DRAW":
                        room.current_step += 1
                        if room.current_step >= n:
                            room.state = "SHOWCASE"
                            room.showcase_chain_idx = 0
                            room.showcase_step_idx = 2
                            room.showcase_votes.clear()
                            await room.broadcast({
                                "type": "game_over",
                                "chains": [room.chains[pid] for pid in room.player_order],
                                "chain_idx": room.showcase_chain_idx,
                                "step_idx": room.showcase_step_idx,
                                "is_host_id": room.host_id,
                                "scores": room.scores
                            })
                        else:
                            room.state = "GUESS"
                            for idx, pid in enumerate(room.player_order):
                                target_owner = room.player_order[(idx - room.current_step) % n]
                                await room.players[pid]["ws"].send_json({
                                    "type": "phase_change",
                                    "phase": "GUESS",
                                    "prompt": room.chains[target_owner][-1],
                                    "settings": room.settings
                                })

                    # 3. Все угадали -> снова рисуем
                    elif room.state == "GUESS":
                        room.state = "DRAW"
                        for idx, pid in enumerate(room.player_order):
                            target_owner = room.player_order[(idx - room.current_step) % n]
                            await room.players[pid]["ws"].send_json({
                                "type": "phase_change",
                                "phase": "DRAW",
                                "prompt": room.chains[target_owner][-1],
                                "settings": room.settings
                            })
            # Синхронное перелистывание презентации хостом
            elif action == "showcase_next" and player_id == room.host_id and room.state == "SHOWCASE":
                chains_list = [room.chains[pid] for pid in room.player_order]
                current_chain = chains_list[room.showcase_chain_idx]

                # 1. Листаем шаги внутри текущего альбома
                if room.showcase_step_idx > 0 and room.showcase_step_idx < len(current_chain):
                    room.showcase_step_idx = min(len(current_chain), room.showcase_step_idx + 2)
                # 2. Альбом досмотрен -> открываем голосование "Верно угадано?" (-1)
                elif room.showcase_step_idx >= len(current_chain):
                    room.showcase_step_idx = -1
                    room.showcase_votes.clear()
                # 3. Голосование завершено -> показываем результат с анимацией (-2)
                elif room.showcase_step_idx == -1:
                    if len(room.showcase_votes) < len(room.players):
                        continue # Игнорируем нажатие, пока не проголосовали все

                    room.showcase_step_idx = -2
                    yes_count = sum(1 for v in room.showcase_votes.values() if v)
                    total_votes = len(room.showcase_votes)
                    matched = (total_votes > 0) and (yes_count >= total_votes / 2.0)
                    await room.broadcast({
                        "type": "vote_result",
                        "matched": matched,
                        "yes": yes_count,
                        "total": total_votes
                    })
                    continue
                # 4. Результат посмотрели -> переходим к следующему альбому или в лобби
                else:
                    if room.showcase_chain_idx + 1 < len(chains_list):
                        room.showcase_chain_idx += 1
                        room.showcase_step_idx = 2
                        room.showcase_votes.clear()
                    else:
                        total_rounds = int(room.settings.get("rounds", 1))
                        if room.current_round_num < total_rounds:
                            room.current_round_num += 1
                            await room.start_new_round()
                            continue
                        else:
                            room.state = "LOBBY"
                            await room.broadcast({
                                "type": "lobby_update",
                                "players": room.get_player_list(),
                                "settings": room.settings
                            })
                            continue

                await room.broadcast({
                    "type": "showcase_sync",
                    "chain_idx": room.showcase_chain_idx,
                    "step_idx": room.showcase_step_idx,
                    "votes": room.showcase_votes,
                    "scores": room.scores
                })

            # Голосование игроков "Верно угадано?"
            elif action == "showcase_vote" and room.state == "SHOWCASE" and room.showcase_step_idx == -1:
                vote_yes = bool(data.get("vote", False))
                if player_id not in room.showcase_votes:
                    room.showcase_votes[player_id] = vote_yes
                    if vote_yes:
                        chains_list = [room.chains[pid] for pid in room.player_order]
                        chain = chains_list[room.showcase_chain_idx]
                        owner_id = chain[0].get("author_id")
                        last_guesser_id = chain[-1].get("author_id")
                        if owner_id in room.scores:
                            room.scores[owner_id] += 100
                        if last_guesser_id in room.scores and last_guesser_id != owner_id:
                            room.scores[last_guesser_id] += 100

                await room.broadcast({
                    "type": "showcase_sync",
                    "chain_idx": room.showcase_chain_idx,
                    "step_idx": room.showcase_step_idx,
                    "votes": room.showcase_votes,
                    "scores": room.scores
                })

            elif action == "lobby_draw":
                for pid, p in room.players.items():
                    if pid != player_id:
                        await p["ws"].send_json({
                            "type": "lobby_draw",
                            "points": data.get("points", [])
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

