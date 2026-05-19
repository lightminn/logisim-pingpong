"""
Reference model for PingPong PoC. Mirror of pingpong_engine.vhd.
Spec: SPEC.md
"""
from copy import deepcopy
from dataclasses import dataclass

# --- constants ---
SCREEN_W = 16
SCREEN_H = 16
P1_X = 1
P2_X = 14
OBS_X = 8
PADDLE_LEN = 3
OBS_LEN = 2

BALL_DIV_INIT = 36
PADDLE_DIV = 24
OBS_DIV = 24
BALL_DIV_MIN = 18      # Lower clamp for ball_div under rally acceleration (>= render_slot_total=18)
RALLY_THRESH = 8       # Number of paddle hits before ball_div halves

SND_DUR_SHORT = 0x4000
SND_DUR_LONG = 0x8000

SND_SEL_WALL   = 0b00
SND_SEL_PADDLE = 0b01
SND_SEL_OBS    = 0b10
SND_SEL_SCORE  = 0b11


@dataclass
class Inputs:
    p1_up: int
    p1_dn: int
    p2_up: int
    p2_dn: int
    rst: int
    start: int


NO_INPUT = Inputs(p1_up=0, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)


@dataclass
class GameState:
    state: str = "IDLE"            # "IDLE" | "PLAY" | "SCORED"
    ball_x: int = 3
    ball_y: int = 8
    ball_dx: int = 0               # 0=+1 (right), 1=-1 (left)
    ball_dy: int = 0               # 0=+1 (down),  1=-1 (up)
    p1_y: int = 6
    p2_y: int = 6
    obs_y: int = 6
    obs_dy: int = 0
    score_p1: int = 0
    score_p2: int = 0
    ball_div: int = BALL_DIV_INIT
    rally_cnt: int = 0
    tick_cnt: int = 0
    snd_sel: int = 0
    snd_active: int = 0

    @classmethod
    def initial(cls) -> "GameState":
        return cls()


def _ball_step(s: GameState) -> None:
    """Advance ball one pixel, handle wall reflection. PLAY state only."""
    # Top/bottom wall reflection — checked BEFORE move (mirror of VHDL synchronous logic).
    if s.ball_y == 0 or s.ball_y == SCREEN_H - 1:
        _trigger_sound(s, SND_SEL_WALL, SND_DUR_SHORT)
    if s.ball_y == 0:
        s.ball_dy = 0  # force down
    elif s.ball_y == SCREEN_H - 1:
        s.ball_dy = 1  # force up

    if s.ball_dx == 0:
        s.ball_x += 1
    else:
        s.ball_x -= 1
    if s.ball_dy == 0:
        s.ball_y += 1
    else:
        s.ball_y -= 1


def _move_paddle(y: int, up: int, dn: int) -> int:
    if up and not dn and y > 0:
        return y - 1
    if dn and not up and y + PADDLE_LEN < SCREEN_H:
        return y + 1
    return y


def _paddle_collision(s: GameState) -> None:
    """Apply paddle reflection BEFORE the ball moves this tick.
    Detection: ball is one pixel away from paddle column and heading toward it."""
    # P1 collision
    if s.ball_x == P1_X + 1 and s.ball_dx == 1:
        if s.p1_y <= s.ball_y <= s.p1_y + PADDLE_LEN - 1:
            s.ball_dx = 0
            offset = s.ball_y - s.p1_y
            s.ball_dy = 1 if offset < PADDLE_LEN // 2 else 0
            s.rally_cnt += 1
            if s.rally_cnt >= RALLY_THRESH:
                s.rally_cnt = 0
                new_div = s.ball_div // 2
                if new_div >= BALL_DIV_MIN:
                    s.ball_div = new_div
            _trigger_sound(s, SND_SEL_PADDLE, SND_DUR_SHORT)
    # P2 collision
    if s.ball_x == P2_X - 1 and s.ball_dx == 0:
        if s.p2_y <= s.ball_y <= s.p2_y + PADDLE_LEN - 1:
            s.ball_dx = 1
            offset = s.ball_y - s.p2_y
            s.ball_dy = 1 if offset < PADDLE_LEN // 2 else 0
            s.rally_cnt += 1
            if s.rally_cnt >= RALLY_THRESH:
                s.rally_cnt = 0
                new_div = s.ball_div // 2
                if new_div >= BALL_DIV_MIN:
                    s.ball_div = new_div
            _trigger_sound(s, SND_SEL_PADDLE, SND_DUR_SHORT)


def _obstacle_step(s: GameState) -> None:
    """Advance obstacle 1px, handle top/bottom wall clamp.
    Clamp check happens BEFORE move (mirror of VHDL synchronous logic)."""
    if s.obs_y == 0:
        s.obs_dy = 0  # force down
    elif s.obs_y + OBS_LEN - 1 == SCREEN_H - 1:
        s.obs_dy = 1  # force up
    s.obs_y += 1 if s.obs_dy == 0 else -1


def _obstacle_collision(s: GameState) -> None:
    """Flip ball_dx if ball is at OBS_X column AND inside obstacle vertical range."""
    if s.ball_x == OBS_X:
        if s.obs_y <= s.ball_y <= s.obs_y + OBS_LEN - 1:
            s.ball_dx = 1 - s.ball_dx
            _trigger_sound(s, SND_SEL_OBS, SND_DUR_SHORT)


def _trigger_sound(s: GameState, sel: int, dur: int) -> None:
    s.snd_sel = sel
    s.snd_active = dur


def step(s: GameState, inp: Inputs) -> GameState:
    """One clock tick. Returns a NEW state (no in-place mutation of caller's state)."""
    s = deepcopy(s)

    if s.snd_active > 0:
        s.snd_active -= 1

    if inp.rst:
        return GameState.initial()

    if s.state == "IDLE":
        # Reset ball position when entering IDLE; resume on START
        s.ball_x, s.ball_y = 3, 8
        s.ball_dx, s.ball_dy = 0, 0
        s.ball_div = BALL_DIV_INIT
        s.rally_cnt = 0
        if inp.start:
            s.state = "PLAY"
        # Note: tick_cnt is NOT advanced in IDLE (we return early). This pauses paddle
        # and ball divisors so they don't drift while waiting for START.
        return s

    if s.state == "PLAY":
        if s.tick_cnt % PADDLE_DIV == 0:
            s.p1_y = _move_paddle(s.p1_y, inp.p1_up, inp.p1_dn)
            s.p2_y = _move_paddle(s.p2_y, inp.p2_up, inp.p2_dn)

        if s.tick_cnt % OBS_DIV == 0:
            _obstacle_step(s)

        if s.tick_cnt % s.ball_div == 0:
            if s.ball_x == 0:
                s.score_p2 = (s.score_p2 + 1) % 10
                s.state = "IDLE"
                s.ball_div = BALL_DIV_INIT
                s.rally_cnt = 0
                _trigger_sound(s, SND_SEL_SCORE, SND_DUR_LONG)
            elif s.ball_x == SCREEN_W - 1:
                s.score_p1 = (s.score_p1 + 1) % 10
                s.state = "IDLE"
                s.ball_div = BALL_DIV_INIT
                s.rally_cnt = 0
                _trigger_sound(s, SND_SEL_SCORE, SND_DUR_LONG)
            else:
                _obstacle_collision(s)
                _paddle_collision(s)
                _ball_step(s)

    s.tick_cnt = (s.tick_cnt + 1) & 0xFFFF

    return s


def trace(cycles: int = 200) -> None:
    """Print one line per ball move for visual inspection."""
    s = GameState.initial()
    s.state = "PLAY"
    last_xy = (s.ball_x, s.ball_y)
    print(f"{'tick':>6}  {'state':>6}  {'ball':>8}  dx dy  p1_y p2_y  obs_y  p1 p2  div  rally")
    for t in range(cycles * 64):
        s = step(s, NO_INPUT)
        if (s.ball_x, s.ball_y) != last_xy:
            print(f"{t:>6}  {s.state:>6}  ({s.ball_x:>2},{s.ball_y:>2})   "
                  f"{s.ball_dx}  {s.ball_dy}    {s.p1_y:>2}   {s.p2_y:>2}    {s.obs_y:>2}   "
                  f"{s.score_p1}  {s.score_p2}  {s.ball_div:>3}    {s.rally_cnt}")
            last_xy = (s.ball_x, s.ball_y)


if __name__ == "__main__":
    trace(20)
