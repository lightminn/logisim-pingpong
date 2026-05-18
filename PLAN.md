# PingPong PoC Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a working 2-player Pong PoC for Logisim Evolution. All game logic in one VHDL entity; `.circ` only wires I/O. Includes rally acceleration, buzzer SFX, and a moving central obstacle.

**Architecture:** A Python reference model (`simulate.py`) is built first with unit tests covering every game rule from `SPEC.md`. Then the same algorithm is mirrored into `pingpong_engine.vhd`. Finally the `.circ` wrapper hooks the entity to Clock, Buttons, RGB Video, Hex Digit Displays, and a Buzzer.

**Tech Stack:** Python 3 (unittest), VHDL-93, Logisim Evolution v4.1.0.

---

## File Structure

```
Project/PingPong_PoC/
├── SPEC.md                      (already exists — design)
├── PLAN.md                      (this file)
├── simulate.py                  Reference game model + CLI test runner
├── tests/
│   └── test_simulate.py         Unit tests for game rules
├── pingpong_engine.vhd          Single VHDL entity, all game logic
├── PingPong_PoC.circ            Logisim wrapper (hand-written XML)
└── README.md                    How to play / how to run
```

**Decomposition decisions:**

- `simulate.py` keeps **pure functions** (no class state) so each rule is unit-testable in isolation. State is held in a `GameState` dataclass that gets transformed by `step(state, inputs)`.
- `pingpong_engine.vhd` is one entity with one process. The spec is small enough that splitting into sub-entities adds complexity without payoff.
- `.circ` is hand-written XML. Components and wires are sparse (≈12 components) so this is faster than scripting.

---

## Task 1: Python reference — minimal `GameState` + ball wall reflection

**Files:**
- Create: `simulate.py`
- Create: `tests/test_simulate.py`
- Create: `tests/__init__.py` (empty)

- [ ] **Step 1: Create `tests/__init__.py` (empty)**

```bash
mkdir -p tests
touch tests/__init__.py
```

- [ ] **Step 2: Write the failing test**

Create `tests/test_simulate.py`:

```python
import unittest
from simulate import GameState, step, Inputs

NO_INPUT = Inputs(p1_up=0, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)


class TestWallReflection(unittest.TestCase):
    def test_ball_reflects_off_top_wall(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 30, 0
        s.ball_dy = 1  # currently moving up (-1)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 0, "ball_dy must flip to 0 (down) after top wall hit")

    def test_ball_reflects_off_bottom_wall(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 30, 63
        s.ball_dy = 0  # moving down (+1)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 1, "ball_dy must flip to 1 (up) after bottom wall hit")

    def test_ball_stays_in_y_range(self):
        s = GameState.initial()
        s.state = "PLAY"
        for _ in range(500):
            s = step(s, NO_INPUT)
            self.assertGreaterEqual(s.ball_y, 0)
            self.assertLessEqual(s.ball_y, 63)


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 3: Run test to verify it fails**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: `ModuleNotFoundError: No module named 'simulate'` (file doesn't exist yet).

- [ ] **Step 4: Write minimal `simulate.py`**

```python
"""
Reference model for PingPong PoC. Mirror of pingpong_engine.vhd.
Spec: SPEC.md
"""
from dataclasses import dataclass, field

# --- constants ---
SCREEN_W = 64
SCREEN_H = 64
P1_X = 1
P2_X = 62
OBS_X = 31
PADDLE_LEN = 8
OBS_LEN = 8

BALL_DIV_INIT = 64
PADDLE_DIV = 32
OBS_DIV = 48


@dataclass
class Inputs:
    p1_up: int
    p1_dn: int
    p2_up: int
    p2_dn: int
    rst: int
    start: int


@dataclass
class GameState:
    state: str = "IDLE"            # "IDLE" | "PLAY" | "SCORED"
    ball_x: int = 5
    ball_y: int = 32
    ball_dx: int = 0               # 0=+1 (right), 1=-1 (left)
    ball_dy: int = 0               # 0=+1 (down),  1=-1 (up)
    p1_y: int = 28
    p2_y: int = 28
    obs_y: int = 28
    obs_dy: int = 0
    score_p1: int = 0
    score_p2: int = 0
    ball_div: int = BALL_DIV_INIT
    rally_cnt: int = 0
    tick_cnt: int = 0

    @classmethod
    def initial(cls) -> "GameState":
        return cls()


def _ball_step(s: GameState) -> None:
    """Advance ball one pixel, handle wall reflection. PLAY state only."""
    # Top/bottom wall reflection — checked BEFORE move (mirror of VHDL synchronous logic).
    if s.ball_y == 0:
        s.ball_dy = 0  # force down
    elif s.ball_y == 63:
        s.ball_dy = 1  # force up

    if s.ball_dx == 0:
        s.ball_x += 1
    else:
        s.ball_x -= 1
    if s.ball_dy == 0:
        s.ball_y += 1
    else:
        s.ball_y -= 1


def step(s: GameState, inp: Inputs) -> GameState:
    """One clock tick. Returns a NEW state (no in-place mutation of caller's state)."""
    from copy import deepcopy
    s = deepcopy(s)

    s.tick_cnt = (s.tick_cnt + 1) & 0xFFFF

    if inp.rst:
        return GameState.initial()

    if s.state == "PLAY":
        if s.tick_cnt % s.ball_div == 0:
            _ball_step(s)

    return s
```

- [ ] **Step 5: Run test to verify it passes**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 3 tests pass.

- [ ] **Step 6: Commit**

```bash
git add simulate.py tests/
git commit -m "Add Python reference model with ball wall reflection"
```

---

## Task 2: Python reference — scoring (left/right walls)

**Files:**
- Modify: `simulate.py`
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_simulate.py`:

```python
class TestScoring(unittest.TestCase):
    def test_left_wall_gives_p2_a_point(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 0, 30
        s.ball_dx = 1  # moving left
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p2, 1)
        self.assertEqual(s2.score_p1, 0)
        self.assertEqual(s2.state, "IDLE")

    def test_right_wall_gives_p1_a_point(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 63, 30
        s.ball_dx = 0  # moving right
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p1, 1)
        self.assertEqual(s2.score_p2, 0)
        self.assertEqual(s2.state, "IDLE")

    def test_score_wraps_at_10(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.score_p1 = 9
        s.ball_x, s.ball_y = 63, 30
        s.ball_dx = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p1, 0)

    def test_idle_then_start_resumes_play(self):
        s = GameState.initial()  # state == IDLE
        inp = Inputs(0, 0, 0, 0, 0, start=1)
        s2 = step(s, inp)
        self.assertEqual(s2.state, "PLAY")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 4 new tests fail (scoring not implemented).

- [ ] **Step 3: Modify `simulate.py` step() — add scoring & FSM transitions**

Replace the body of `step()` (everything after `s.tick_cnt = ...`):

```python
    if inp.rst:
        return GameState.initial()

    if s.state == "IDLE":
        # Reset ball position when entering IDLE; resume on START
        s.ball_x, s.ball_y = 5, 32
        s.ball_dx, s.ball_dy = 0, 0
        s.ball_div = BALL_DIV_INIT
        s.rally_cnt = 0
        if inp.start:
            s.state = "PLAY"
        return s

    if s.state == "PLAY":
        if s.tick_cnt % s.ball_div == 0:
            _ball_step(s)
            # Score check — happens AFTER move so ball_x reaches 0 / 63 transiently.
            if s.ball_x == 0:
                s.score_p2 = (s.score_p2 + 1) % 10
                s.state = "IDLE"
            elif s.ball_x == 63:
                s.score_p1 = (s.score_p1 + 1) % 10
                s.state = "IDLE"

    return s
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 7 tests pass.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add scoring, IDLE/PLAY FSM and 0-9 score rollover"
```

---

## Task 3: Python reference — paddle input + paddle collision with angle reflection

**Files:**
- Modify: `simulate.py`
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_simulate.py`:

```python
class TestPaddleInput(unittest.TestCase):
    def test_p1_up_moves_paddle_up(self):
        s = GameState.initial()
        s.p1_y = 30
        # Advance tick_cnt to a multiple of PADDLE_DIV
        from simulate import PADDLE_DIV
        s.tick_cnt = PADDLE_DIV - 1
        inp = Inputs(p1_up=1, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 29)

    def test_p1_cannot_go_above_top(self):
        s = GameState.initial()
        s.p1_y = 0
        from simulate import PADDLE_DIV
        s.tick_cnt = PADDLE_DIV - 1
        inp = Inputs(p1_up=1, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 0)

    def test_p1_cannot_go_below_bottom(self):
        s = GameState.initial()
        s.p1_y = 56  # paddle bottom = 56+7 = 63 (max)
        from simulate import PADDLE_DIV
        s.tick_cnt = PADDLE_DIV - 1
        inp = Inputs(p1_up=0, p1_dn=1, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 56)


class TestPaddleCollision(unittest.TestCase):
    def _setup_play(self, ball_x, ball_y, ball_dx, p1_y=28):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = ball_x, ball_y, ball_dx
        s.p1_y = p1_y
        # Force ball_step to execute this tick
        s.tick_cnt = s.ball_div - 1
        return s

    def test_top_half_hit_sends_ball_up(self):
        # ball just to right of P1 paddle, moving left, hits top of paddle
        s = self._setup_play(ball_x=2, ball_y=28, ball_dx=1, p1_y=28)
        s.ball_dy = 0  # was going down
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 0, "ball_dx must flip to +1 (right)")
        self.assertEqual(s2.ball_dy, 1, "top-half hit must send ball up")

    def test_bottom_half_hit_sends_ball_down(self):
        s = self._setup_play(ball_x=2, ball_y=35, ball_dx=1, p1_y=28)  # 35-28 = 7
        s.ball_dy = 1  # was going up
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 0)
        self.assertEqual(s2.ball_dy, 0, "bottom-half hit must send ball down")

    def test_miss_paddle_no_collision(self):
        # ball y=10, paddle p1_y=28..35 — miss
        s = self._setup_play(ball_x=2, ball_y=10, ball_dx=1, p1_y=28)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "missed paddle — direction unchanged")

    def test_p2_paddle_mirror_works(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 61, 30, 0  # moving right, just left of P2
        s.p2_y = 28
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "P2 paddle must flip ball to left")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 7 new tests fail.

- [ ] **Step 3: Modify `simulate.py` — add paddle movement and collision**

Add this helper above `step()`:

```python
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
    # P2 collision
    if s.ball_x == P2_X - 1 and s.ball_dx == 0:
        if s.p2_y <= s.ball_y <= s.p2_y + PADDLE_LEN - 1:
            s.ball_dx = 1
            offset = s.ball_y - s.p2_y
            s.ball_dy = 1 if offset < PADDLE_LEN // 2 else 0
            s.rally_cnt += 1
```

Modify the PLAY branch in `step()`:

```python
    if s.state == "PLAY":
        if s.tick_cnt % PADDLE_DIV == 0:
            s.p1_y = _move_paddle(s.p1_y, inp.p1_up, inp.p1_dn)
            s.p2_y = _move_paddle(s.p2_y, inp.p2_up, inp.p2_dn)

        if s.tick_cnt % s.ball_div == 0:
            _paddle_collision(s)
            _ball_step(s)
            if s.ball_x == 0:
                s.score_p2 = (s.score_p2 + 1) % 10
                s.state = "IDLE"
            elif s.ball_x == 63:
                s.score_p1 = (s.score_p1 + 1) % 10
                s.state = "IDLE"

    return s
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 14 tests pass.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add paddle input and angle-reflection paddle collision"
```

---

## Task 4: Python reference — central obstacle bar

**Files:**
- Modify: `simulate.py`
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_simulate.py`:

```python
class TestObstacle(unittest.TestCase):
    def test_obstacle_oscillates_y(self):
        from simulate import OBS_DIV
        s = GameState.initial()
        s.state = "PLAY"
        s.obs_y = 0
        s.obs_dy = 1  # moving up (clamped)
        s.tick_cnt = OBS_DIV - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.obs_dy, 0, "obstacle at top must flip direction to down")
        self.assertEqual(s2.obs_y, 1)

    def test_ball_reflects_off_obstacle(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 31, 30, 0  # at OBS_X, moving right
        s.obs_y = 28  # obstacle covers 28..35, includes y=30
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "ball must reverse at obstacle")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 2 new tests fail.

- [ ] **Step 3: Modify `simulate.py` — add obstacle**

Add helper above `step()`:

```python
def _obstacle_step(s: GameState) -> None:
    if s.obs_y == 0:
        s.obs_dy = 0  # force down
    elif s.obs_y + OBS_LEN - 1 == SCREEN_H - 1:
        s.obs_dy = 1  # force up
    s.obs_y += 1 if s.obs_dy == 0 else -1


def _obstacle_collision(s: GameState) -> None:
    if s.ball_x == OBS_X:
        if s.obs_y <= s.ball_y <= s.obs_y + OBS_LEN - 1:
            s.ball_dx = 1 - s.ball_dx
```

In `step()` PLAY branch, before the ball_div block:

```python
        if s.tick_cnt % OBS_DIV == 0:
            _obstacle_step(s)
```

And inside the `if s.tick_cnt % s.ball_div == 0:` block, **before** `_paddle_collision(s)`:

```python
            _obstacle_collision(s)
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 16 tests pass.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add central obstacle bar with oscillation and ball reflection"
```

---

## Task 5: Python reference — rally acceleration

**Files:**
- Modify: `simulate.py`
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_simulate.py`:

```python
class TestRallyAccel(unittest.TestCase):
    def test_eight_paddle_hits_halves_ball_div(self):
        s = GameState.initial()
        s.state = "PLAY"
        initial_div = s.ball_div
        # Simulate 8 paddle hits by directly calling helper paths
        from simulate import _paddle_collision
        s.ball_x = 2
        s.ball_dx = 1
        s.p1_y = 28
        s.ball_y = 30
        for _ in range(8):
            _paddle_collision(s)
            # Reset ball for next "hit"
            s.ball_dx = 1
            s.ball_x = 2
        # rally_cnt should have wrapped, ball_div halved
        self.assertEqual(s.ball_div, initial_div // 2)
        self.assertEqual(s.rally_cnt, 0)

    def test_score_resets_ball_div(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_div = 8  # minimum
        s.ball_x, s.ball_y, s.ball_dx = 63, 30, 0
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_div, BALL_DIV_INIT)

    def test_ball_div_clamps_at_8(self):
        s = GameState.initial()
        s.ball_div = 8
        from simulate import _paddle_collision
        s.ball_x = 2
        s.ball_dx = 1
        s.p1_y = 28
        s.ball_y = 30
        for _ in range(16):
            _paddle_collision(s)
            s.ball_dx = 1
            s.ball_x = 2
        self.assertGreaterEqual(s.ball_div, 8)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 3 new tests fail.

- [ ] **Step 3: Modify `_paddle_collision()` — wrap rally_cnt and accelerate**

Inside the P1 branch, replace `s.rally_cnt += 1` with:

```python
            s.rally_cnt += 1
            if s.rally_cnt >= 8:
                s.rally_cnt = 0
                if s.ball_div > 8:
                    s.ball_div //= 2
```

Make the same change inside the P2 branch.

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 19 tests pass.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add rally acceleration: ball speed doubles every 8 paddle hits"
```

---

## Task 6: Python reference — sound output (tone selector)

**Files:**
- Modify: `simulate.py`
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_simulate.py`:

```python
class TestSound(unittest.TestCase):
    def test_wall_hit_sets_snd_sel_00(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dy = 30, 0, 1
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b00)
        self.assertGreater(s2.snd_active, 0)

    def test_paddle_hit_sets_snd_sel_01(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 2, 30, 1
        s.p1_y = 28
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b01)

    def test_obstacle_hit_sets_snd_sel_10(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 31, 30, 0
        s.obs_y = 28
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b10)

    def test_score_sets_snd_sel_11(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 63, 30, 0
        s.tick_cnt = s.ball_div - 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b11)

    def test_snd_active_decays(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.snd_active = 5
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_active, 4)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 5 new tests fail (snd_sel / snd_active not on GameState).

- [ ] **Step 3: Add sound fields and update helpers**

Add to `GameState`:

```python
    snd_sel: int = 0
    snd_active: int = 0
```

Add constants near the top:

```python
SND_DUR_SHORT = 0x4000
SND_DUR_LONG = 0x8000
```

Add a small helper above `step()`:

```python
def _trigger_sound(s: GameState, sel: int, dur: int) -> None:
    s.snd_sel = sel
    s.snd_active = dur
```

Now in the existing helpers:

- In `_ball_step()`, set sound BEFORE flipping dy when at a wall:
  ```python
  if s.ball_y == 0 or s.ball_y == 63:
      _trigger_sound(s, 0b00, SND_DUR_SHORT)
  ```
  (Place this right above the `if s.ball_y == 0:` block.)

- In `_paddle_collision()`, inside each successful-hit block:
  ```python
  _trigger_sound(s, 0b01, SND_DUR_SHORT)
  ```

- In `_obstacle_collision()`, inside the successful-hit block:
  ```python
  _trigger_sound(s, 0b10, SND_DUR_SHORT)
  ```

- In `step()` PLAY branch, after each score:
  ```python
  _trigger_sound(s, 0b11, SND_DUR_LONG)
  ```
  (Place inside both the `if s.ball_x == 0:` and `elif s.ball_x == 63:` blocks.)

- In `step()`, after the rst check, decay snd_active each tick:
  ```python
  if s.snd_active > 0:
      s.snd_active -= 1
  ```

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: 24 tests pass.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add sound trigger fields and snd_sel mapping per event type"
```

---

## Task 7: Python reference — long-run invariant test + smoke runner

**Files:**
- Modify: `simulate.py` (add `__main__` block)
- Modify: `tests/test_simulate.py`

- [ ] **Step 1: Write the failing test**

Append to `tests/test_simulate.py`:

```python
class TestInvariants(unittest.TestCase):
    def test_2000_tick_run_stays_in_bounds_and_progresses(self):
        s = GameState.initial()
        s.state = "PLAY"
        scored = False
        for _ in range(20000):
            s = step(s, NO_INPUT)
            self.assertGreaterEqual(s.ball_x, 0)
            self.assertLessEqual(s.ball_x, 63)
            self.assertGreaterEqual(s.ball_y, 0)
            self.assertLessEqual(s.ball_y, 63)
            if s.score_p1 + s.score_p2 > 0:
                scored = True
        self.assertTrue(scored, "no score after 20000 ticks — ball stuck")
```

- [ ] **Step 2: Run test**

Run: `python3 -m unittest tests.test_simulate -v`
Expected: PASS (no implementation change needed — this is a regression guard).
If it fails, investigate the offending tick and fix the root cause in `simulate.py`.

- [ ] **Step 3: Add CLI runner to `simulate.py`**

Append at end of `simulate.py`:

```python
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
```

- [ ] **Step 4: Smoke-test the runner**

Run: `python3 simulate.py | head -30`
Expected: lines showing ball trajectory across the screen.

- [ ] **Step 5: Commit**

```bash
git add simulate.py tests/test_simulate.py
git commit -m "Add long-run invariant test and CLI trace runner"
```

---

## Task 8: VHDL engine — entity + ports + constants + clock divider

**Files:**
- Create: `pingpong_engine.vhd`

- [ ] **Step 1: Write the entity skeleton**

```vhdl
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pingpong_engine is
  port (
    clk      : in  std_logic;
    rst      : in  std_logic;
    start    : in  std_logic;
    p1_up    : in  std_logic;
    p1_dn    : in  std_logic;
    p2_up    : in  std_logic;
    p2_dn    : in  std_logic;

    px       : out std_logic_vector(5 downto 0);
    py       : out std_logic_vector(5 downto 0);
    color    : out std_logic_vector(23 downto 0);
    we       : out std_logic;

    score_p1 : out std_logic_vector(3 downto 0);
    score_p2 : out std_logic_vector(3 downto 0);

    snd_out  : out std_logic
  );
end entity pingpong_engine;

architecture rtl of pingpong_engine is
  -- Geometry
  constant SCREEN_W   : integer := 64;
  constant SCREEN_H   : integer := 64;
  constant P1_X       : integer := 1;
  constant P2_X       : integer := 62;
  constant OBS_X      : integer := 31;
  constant PADDLE_LEN : integer := 8;
  constant OBS_LEN    : integer := 8;

  -- Timing divisors (must match simulate.py)
  constant BALL_DIV_INIT : unsigned(15 downto 0) := to_unsigned(64, 16);
  constant PADDLE_DIV    : unsigned(15 downto 0) := to_unsigned(32, 16);
  constant OBS_DIV       : unsigned(15 downto 0) := to_unsigned(48, 16);

  -- Sound durations (clk ticks)
  constant SND_DUR_SHORT : unsigned(15 downto 0) := x"4000";
  constant SND_DUR_LONG  : unsigned(15 downto 0) := x"8000";

  -- FSM
  type state_t is (S_IDLE, S_PLAY, S_SCORED);
  signal state : state_t := S_IDLE;

  -- Game state
  signal ball_x   : unsigned(5 downto 0) := to_unsigned(5, 6);
  signal ball_y   : unsigned(5 downto 0) := to_unsigned(32, 6);
  signal ball_dx  : std_logic := '0';
  signal ball_dy  : std_logic := '0';
  signal p1_y_s   : unsigned(5 downto 0) := to_unsigned(28, 6);
  signal p2_y_s   : unsigned(5 downto 0) := to_unsigned(28, 6);
  signal obs_y_s  : unsigned(5 downto 0) := to_unsigned(28, 6);
  signal obs_dy_s : std_logic := '0';

  signal scp1 : unsigned(3 downto 0) := (others => '0');
  signal scp2 : unsigned(3 downto 0) := (others => '0');

  signal ball_div  : unsigned(15 downto 0) := BALL_DIV_INIT;
  signal rally_cnt : unsigned(2 downto 0)  := (others => '0');

  signal tick_cnt : unsigned(15 downto 0) := (others => '0');

  -- Sound
  signal snd_sel    : std_logic_vector(1 downto 0) := "00";
  signal snd_active : unsigned(15 downto 0) := (others => '0');
  signal snd_cnt    : unsigned(15 downto 0) := (others => '0');

  -- Tick enable flags (computed combinationally from tick_cnt)
  signal ball_tick   : std_logic;
  signal paddle_tick : std_logic;
  signal obs_tick    : std_logic;
begin
  -- Combinational tick flags
  ball_tick   <= '1' when (tick_cnt mod ball_div) = 0 else '0';
  paddle_tick <= '1' when (tick_cnt mod PADDLE_DIV) = 0 else '0';
  obs_tick    <= '1' when (tick_cnt mod OBS_DIV) = 0 else '0';

  -- Main process: stub for now, just tick_cnt increment
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        tick_cnt <= (others => '0');
      else
        tick_cnt <= tick_cnt + 1;
      end if;
    end if;
  end process;

  -- Outputs (stubbed)
  px       <= std_logic_vector(ball_x);
  py       <= std_logic_vector(ball_y);
  color    <= x"FFFF00";
  we       <= '0';
  score_p1 <= std_logic_vector(scp1);
  score_p2 <= std_logic_vector(scp2);
  snd_out  <= '0';

end architecture rtl;
```

- [ ] **Step 2: Syntax check via Logisim (optional, manual)**

Open Logisim Evolution → File → New → in any circuit, right-click background → Add → Add VHDL Entity → paste contents.
Expected: parser accepts it. (If ghdl is installed: `ghdl -a pingpong_engine.vhd` also works.)

- [ ] **Step 3: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add pingpong_engine.vhd skeleton with ports, constants, FSM type"
```

---

## Task 9: VHDL engine — ball movement, wall reflection, IDLE/PLAY transition

**Files:**
- Modify: `pingpong_engine.vhd`

- [ ] **Step 1: Expand the main process**

Replace the body of `if rising_edge(clk) then ... end if;` with:

```vhdl
      if rst = '1' then
        state    <= S_IDLE;
        ball_x   <= to_unsigned(5, 6);
        ball_y   <= to_unsigned(32, 6);
        ball_dx  <= '0';
        ball_dy  <= '0';
        p1_y_s   <= to_unsigned(28, 6);
        p2_y_s   <= to_unsigned(28, 6);
        obs_y_s  <= to_unsigned(28, 6);
        obs_dy_s <= '0';
        scp1     <= (others => '0');
        scp2     <= (others => '0');
        ball_div <= BALL_DIV_INIT;
        rally_cnt<= (others => '0');
        tick_cnt <= (others => '0');
      else
        tick_cnt <= tick_cnt + 1;

        case state is
          when S_IDLE =>
            ball_x   <= to_unsigned(5, 6);
            ball_y   <= to_unsigned(32, 6);
            ball_dx  <= '0';
            ball_dy  <= '0';
            ball_div <= BALL_DIV_INIT;
            rally_cnt<= (others => '0');
            if start = '1' then
              state <= S_PLAY;
            end if;

          when S_PLAY =>
            if ball_tick = '1' then
              -- Wall reflect (top/bottom)
              if ball_y = 0 then
                ball_dy <= '0';
              elsif ball_y = SCREEN_H - 1 then
                ball_dy <= '1';
              end if;

              -- Advance ball
              if ball_dx = '0' then
                ball_x <= ball_x + 1;
              else
                ball_x <= ball_x - 1;
              end if;
              if (ball_y = 0) or (ball_dy = '0' and ball_y /= SCREEN_H - 1) then
                ball_y <= ball_y + 1;
              else
                ball_y <= ball_y - 1;
              end if;
            end if;

          when S_SCORED =>
            state <= S_IDLE;
        end case;
      end if;
```

(The `ball_y` update uses the same trick as the wall-reflect: it reads the current `ball_dy` and the boundary condition to pick +1 / -1 in one expression.)

- [ ] **Step 2: Update the wire-output `px`, `py`, `we`**

For now show only the ball:
```vhdl
  px    <= std_logic_vector(ball_x);
  py    <= std_logic_vector(ball_y);
  color <= x"FFFF00";
  we    <= '1' when state = S_PLAY else '0';
```

- [ ] **Step 3: Syntax/logic sanity (manual)**

Load in Logisim, wire a Clock + Reset Pin + Start Pin to the entity, observe `px`/`py` outputs change.

- [ ] **Step 4: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add ball movement, wall reflection, IDLE/PLAY transition"
```

---

## Task 10: VHDL engine — paddle movement + paddle collision + scoring

**Files:**
- Modify: `pingpong_engine.vhd`

- [ ] **Step 1: Add paddle movement in S_PLAY (inside the case branch, above the ball_tick block)**

```vhdl
            -- Paddle movement
            if paddle_tick = '1' then
              if p1_up = '1' and p1_dn = '0' and p1_y_s > 0 then
                p1_y_s <= p1_y_s - 1;
              elsif p1_dn = '1' and p1_up = '0' and p1_y_s + PADDLE_LEN < SCREEN_H then
                p1_y_s <= p1_y_s + 1;
              end if;
              if p2_up = '1' and p2_dn = '0' and p2_y_s > 0 then
                p2_y_s <= p2_y_s - 1;
              elsif p2_dn = '1' and p2_up = '0' and p2_y_s + PADDLE_LEN < SCREEN_H then
                p2_y_s <= p2_y_s + 1;
              end if;
            end if;
```

- [ ] **Step 2: Add paddle collision (inside `if ball_tick = '1' then`, BEFORE the "Advance ball" block)**

```vhdl
              -- P1 paddle collision
              if ball_x = P1_X + 1 and ball_dx = '1' then
                if ball_y >= p1_y_s and ball_y <= p1_y_s + PADDLE_LEN - 1 then
                  ball_dx <= '0';
                  if (ball_y - p1_y_s) < PADDLE_LEN/2 then
                    ball_dy <= '1';
                  else
                    ball_dy <= '0';
                  end if;
                  if rally_cnt = 7 then
                    rally_cnt <= (others => '0');
                    if ball_div > 8 then
                      ball_div <= '0' & ball_div(15 downto 1);  -- divide by 2
                    end if;
                  else
                    rally_cnt <= rally_cnt + 1;
                  end if;
                end if;
              end if;

              -- P2 paddle collision
              if ball_x = P2_X - 1 and ball_dx = '0' then
                if ball_y >= p2_y_s and ball_y <= p2_y_s + PADDLE_LEN - 1 then
                  ball_dx <= '1';
                  if (ball_y - p2_y_s) < PADDLE_LEN/2 then
                    ball_dy <= '1';
                  else
                    ball_dy <= '0';
                  end if;
                  if rally_cnt = 7 then
                    rally_cnt <= (others => '0');
                    if ball_div > 8 then
                      ball_div <= '0' & ball_div(15 downto 1);
                    end if;
                  else
                    rally_cnt <= rally_cnt + 1;
                  end if;
                end if;
              end if;
```

- [ ] **Step 3: Add scoring detection (replace the "Advance ball" block to check ball_x bounds)**

After the ball advance lines, add:

```vhdl
              -- Score detection (after move). ball_x will be 0 if moved past P1, 63 if past P2.
              if ball_dx = '1' and ball_x = 1 then  -- about to become 0
                if scp2 = 9 then scp2 <= (others => '0');
                else scp2 <= scp2 + 1;
                end if;
                state <= S_SCORED;
              elsif ball_dx = '0' and ball_x = SCREEN_W - 2 then  -- about to become 63
                if scp1 = 9 then scp1 <= (others => '0');
                else scp1 <= scp1 + 1;
                end if;
                state <= S_SCORED;
              end if;
```

- [ ] **Step 4: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add paddle movement, paddle collision with angle reflection, scoring, rally acceleration"
```

---

## Task 11: VHDL engine — central obstacle

**Files:**
- Modify: `pingpong_engine.vhd`

- [ ] **Step 1: Add obstacle movement (inside S_PLAY case, above paddle_tick block)**

```vhdl
            -- Obstacle oscillation
            if obs_tick = '1' then
              if obs_y_s = 0 then
                obs_dy_s <= '0';
                obs_y_s <= obs_y_s + 1;
              elsif obs_y_s + OBS_LEN = SCREEN_H then
                obs_dy_s <= '1';
                obs_y_s <= obs_y_s - 1;
              else
                if obs_dy_s = '0' then
                  obs_y_s <= obs_y_s + 1;
                else
                  obs_y_s <= obs_y_s - 1;
                end if;
              end if;
            end if;
```

- [ ] **Step 2: Add obstacle collision (inside `if ball_tick = '1' then`, BEFORE paddle collision)**

```vhdl
              -- Obstacle collision
              if ball_x = OBS_X then
                if ball_y >= obs_y_s and ball_y <= obs_y_s + OBS_LEN - 1 then
                  ball_dx <= not ball_dx;
                end if;
              end if;
```

- [ ] **Step 3: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add central obstacle bar with oscillation and ball reflection"
```

---

## Task 12: VHDL engine — sound output

**Files:**
- Modify: `pingpong_engine.vhd`

- [ ] **Step 1: Add `_trigger_sound` equivalent — assign snd_sel / snd_active at events**

Inside each event location, add the corresponding assignments:

- At top/bottom wall hit (inside the `if ball_y = 0` / `elsif ball_y = SCREEN_H - 1` branches), add:
  ```vhdl
                snd_sel    <= "00";
                snd_active <= SND_DUR_SHORT;
  ```

- Inside each paddle-collision success block (right after `ball_dx <= ...`):
  ```vhdl
                  snd_sel    <= "01";
                  snd_active <= SND_DUR_SHORT;
  ```

- Inside obstacle-collision success block:
  ```vhdl
                  snd_sel    <= "10";
                  snd_active <= SND_DUR_SHORT;
  ```

- Inside each scoring branch (right after `state <= S_SCORED;`):
  ```vhdl
                snd_sel    <= "11";
                snd_active <= SND_DUR_LONG;
  ```

- [ ] **Step 2: Add snd_active decay + snd_out generation**

Inside the else branch of `if rst = '1'` (top of process body), after `tick_cnt <= ...`:

```vhdl
        snd_cnt <= snd_cnt + 1;
        if snd_active > 0 then
          snd_active <= snd_active - 1;
        end if;
```

Then drive `snd_out` combinationally below `architecture begin`:

```vhdl
  snd_out <= '0' when snd_active = 0 else
             snd_cnt(7) when snd_sel = "00" else
             snd_cnt(8) when snd_sel = "01" else
             snd_cnt(6) when snd_sel = "10" else
             snd_cnt(9);
```

(Place this near the other output assignments, replacing the stub `snd_out <= '0';`.)

- [ ] **Step 3: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add sound output: per-event tone selection and snd_out squarewave"
```

---

## Task 13: VHDL engine — render slot (sweep paddles, obstacle, ball)

**Files:**
- Modify: `pingpong_engine.vhd`

This is the trickiest task — the ball position cache, the render counter, and the pixel sweep.

- [ ] **Step 1: Add new signals**

In the architecture's signal section:

```vhdl
  -- Render cache (previous frame positions)
  signal pball_x, pball_y : unsigned(5 downto 0) := to_unsigned(5, 6);
  signal pp1_y, pp2_y     : unsigned(5 downto 0) := to_unsigned(28, 6);
  signal pobs_y           : unsigned(5 downto 0) := to_unsigned(28, 6);

  -- Render slot
  signal render_idx : unsigned(5 downto 0) := (others => '0');
  signal r_px, r_py : unsigned(5 downto 0);
  signal r_color    : std_logic_vector(23 downto 0);
  signal r_we       : std_logic;
```

- [ ] **Step 2: Drive render_idx**

Inside the rising_edge clock process (not the rst branch), add at the very end:

```vhdl
        -- Render slot counter rolls 0..63 continuously
        render_idx <= render_idx + 1;

        -- Update previous-position cache once per game tick (use ball_tick as proxy)
        if ball_tick = '1' then
          pball_x <= ball_x;
          pball_y <= ball_y;
          pp1_y   <= p1_y_s;
          pp2_y   <= p2_y_s;
          pobs_y  <= obs_y_s;
        end if;
```

- [ ] **Step 3: Add combinational render logic (above `process(clk)`)**

```vhdl
  -- Render slot dispatcher.
  -- Slot 0      : erase prev ball
  -- 1..8        : erase prev P1 paddle pixels
  -- 9..16       : erase prev P2 paddle pixels
  -- 17..24      : erase prev obstacle pixels
  -- 25          : draw new ball
  -- 26..33      : draw new P1 paddle pixels
  -- 34..41      : draw new P2 paddle pixels
  -- 42..49      : draw new obstacle pixels
  -- 50..63      : idle (we = 0)
  process(render_idx, pball_x, pball_y, pp1_y, pp2_y, pobs_y,
          ball_x, ball_y, p1_y_s, p2_y_s, obs_y_s)
    variable idx : integer;
  begin
    idx := to_integer(render_idx);
    r_we    <= '1';
    r_color <= x"000000";
    r_px    <= (others => '0');
    r_py    <= (others => '0');

    if idx = 0 then
      r_px <= pball_x; r_py <= pball_y; r_color <= x"000000";
    elsif idx >= 1 and idx <= 8 then
      r_px <= to_unsigned(P1_X, 6);
      r_py <= pp1_y + to_unsigned(idx - 1, 6);
      r_color <= x"000000";
    elsif idx >= 9 and idx <= 16 then
      r_px <= to_unsigned(P2_X, 6);
      r_py <= pp2_y + to_unsigned(idx - 9, 6);
      r_color <= x"000000";
    elsif idx >= 17 and idx <= 24 then
      r_px <= to_unsigned(OBS_X, 6);
      r_py <= pobs_y + to_unsigned(idx - 17, 6);
      r_color <= x"000000";
    elsif idx = 25 then
      r_px <= ball_x; r_py <= ball_y; r_color <= x"FFFF00";
    elsif idx >= 26 and idx <= 33 then
      r_px <= to_unsigned(P1_X, 6);
      r_py <= p1_y_s + to_unsigned(idx - 26, 6);
      r_color <= x"FFFFFF";
    elsif idx >= 34 and idx <= 41 then
      r_px <= to_unsigned(P2_X, 6);
      r_py <= p2_y_s + to_unsigned(idx - 34, 6);
      r_color <= x"FFFFFF";
    elsif idx >= 42 and idx <= 49 then
      r_px <= to_unsigned(OBS_X, 6);
      r_py <= obs_y_s + to_unsigned(idx - 42, 6);
      r_color <= x"808080";
    else
      r_we <= '0';
    end if;
  end process;
```

- [ ] **Step 4: Replace top-level output assignments**

Replace the stubs at the bottom of the architecture:

```vhdl
  px    <= std_logic_vector(r_px);
  py    <= std_logic_vector(r_py);
  color <= r_color;
  we    <= r_we;
```

- [ ] **Step 5: Commit**

```bash
git add pingpong_engine.vhd
git commit -m "Add render slot: per-clock pixel sweep clears stale objects and redraws"
```

---

## Task 14: Logisim wrapper — `.circ` XML

**Files:**
- Create: `PingPong_PoC.circ`

Logisim Evolution `.circ` files are XML. Components are placed at integer pixel coordinates; nets connect via either explicit `<wire>` segments or `<comp Tunnel>` named tunnels.

- [ ] **Step 1: Write the XML**

```xml
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<project source="4.1.0" version="1.0">
  <lib desc="#Wiring" name="0">
    <tool name="Pin"><a name="appearance" val="classic"/></tool>
  </lib>
  <lib desc="#Gates" name="1"/>
  <lib desc="#Plexers" name="2"/>
  <lib desc="#Arithmetic" name="3"/>
  <lib desc="#Memory" name="4"/>
  <lib desc="#I/O" name="5"/>
  <lib desc="#Base" name="6"/>
  <main name="main"/>
  <options>
    <a name="gateUndefined" val="ignore"/>
    <a name="simlimit" val="1000"/>
  </options>

  <circuit name="main">
    <a name="appearance" val="logisim_evolution"/>
    <a name="circuit" val="main"/>
    <a name="simulationFrequency" val="4096.0"/>

    <!-- Clock -->
    <comp lib="0" loc="(60,60)" name="Clock"><a name="label" val="CLK"/></comp>
    <comp lib="0" loc="(120,60)" name="Tunnel"><a name="label" val="clk"/></comp>

    <!-- Buttons (input pins) -->
    <comp lib="0" loc="(60,90)" name="Pin"><a name="label" val="RST"/></comp>
    <comp lib="0" loc="(120,90)" name="Tunnel"><a name="label" val="rst"/></comp>

    <comp lib="0" loc="(60,120)" name="Pin"><a name="label" val="START"/></comp>
    <comp lib="0" loc="(120,120)" name="Tunnel"><a name="label" val="start"/></comp>

    <comp lib="0" loc="(60,150)" name="Pin"><a name="label" val="P1_UP"/></comp>
    <comp lib="0" loc="(120,150)" name="Tunnel"><a name="label" val="p1_up"/></comp>

    <comp lib="0" loc="(60,180)" name="Pin"><a name="label" val="P1_DN"/></comp>
    <comp lib="0" loc="(120,180)" name="Tunnel"><a name="label" val="p1_dn"/></comp>

    <comp lib="0" loc="(60,210)" name="Pin"><a name="label" val="P2_UP"/></comp>
    <comp lib="0" loc="(120,210)" name="Tunnel"><a name="label" val="p2_up"/></comp>

    <comp lib="0" loc="(60,240)" name="Pin"><a name="label" val="P2_DN"/></comp>
    <comp lib="0" loc="(120,240)" name="Tunnel"><a name="label" val="p2_dn"/></comp>

    <!-- Wires from pins to tunnels -->
    <wire from="(60,60)" to="(120,60)"/>
    <wire from="(60,90)" to="(120,90)"/>
    <wire from="(60,120)" to="(120,120)"/>
    <wire from="(60,150)" to="(120,150)"/>
    <wire from="(60,180)" to="(120,180)"/>
    <wire from="(60,210)" to="(120,210)"/>
    <wire from="(60,240)" to="(120,240)"/>

    <!-- VHDL engine instance -->
    <comp loc="(300,200)" name="pingpong_engine"><a name="appearance" val="logisim_evolution"/></comp>

    <!-- Tunnels feeding engine inputs (placed at engine ports — exact coordinates determined by entity port order) -->
    <!-- NOTE: After dragging engine into Logisim once, port coordinates become deterministic; -->
    <!-- adjust if the visual placement differs. For initial XML we group tunnels in a column to the left of (300,200). -->
    <comp lib="0" loc="(270,200)" name="Tunnel"><a name="label" val="clk"/></comp>
    <comp lib="0" loc="(270,220)" name="Tunnel"><a name="label" val="rst"/></comp>
    <comp lib="0" loc="(270,240)" name="Tunnel"><a name="label" val="start"/></comp>
    <comp lib="0" loc="(270,260)" name="Tunnel"><a name="label" val="p1_up"/></comp>
    <comp lib="0" loc="(270,280)" name="Tunnel"><a name="label" val="p1_dn"/></comp>
    <comp lib="0" loc="(270,300)" name="Tunnel"><a name="label" val="p2_up"/></comp>
    <comp lib="0" loc="(270,320)" name="Tunnel"><a name="label" val="p2_dn"/></comp>

    <!-- Engine outputs via tunnels -->
    <comp lib="0" loc="(330,200)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="px"/><a name="width" val="6"/></comp>
    <comp lib="0" loc="(330,220)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="py"/><a name="width" val="6"/></comp>
    <comp lib="0" loc="(330,240)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="color"/><a name="width" val="24"/></comp>
    <comp lib="0" loc="(330,260)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="we"/></comp>
    <comp lib="0" loc="(330,280)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="score_p1"/><a name="width" val="4"/></comp>
    <comp lib="0" loc="(330,300)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="score_p2"/><a name="width" val="4"/></comp>
    <comp lib="0" loc="(330,320)" name="Tunnel"><a name="facing" val="west"/><a name="label" val="snd_out"/></comp>

    <!-- RGB Video display -->
    <comp lib="5" loc="(600,200)" name="RGB Video">
      <a name="width" val="64"/>
      <a name="height" val="64"/>
    </comp>
    <comp lib="0" loc="(580,200)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="px"/><a name="width" val="6"/></comp>
    <comp lib="0" loc="(580,220)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="py"/><a name="width" val="6"/></comp>
    <comp lib="0" loc="(580,240)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="color"/><a name="width" val="24"/></comp>
    <comp lib="0" loc="(580,260)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="we"/></comp>
    <!-- RGB Video also needs clk: tap directly -->
    <comp lib="0" loc="(580,280)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="clk"/></comp>

    <!-- Hex Digit Displays for scores -->
    <comp lib="5" loc="(700,400)" name="Hex Digit Display"/>
    <comp lib="0" loc="(680,400)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="score_p1"/><a name="width" val="4"/></comp>

    <comp lib="5" loc="(800,400)" name="Hex Digit Display"/>
    <comp lib="0" loc="(780,400)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="score_p2"/><a name="width" val="4"/></comp>

    <!-- Buzzer -->
    <comp lib="5" loc="(900,400)" name="Buzzer"/>
    <comp lib="0" loc="(880,400)" name="Tunnel"><a name="facing" val="east"/><a name="label" val="snd_out"/></comp>

  </circuit>

  <!-- VHDL source embedded -->
  <vhdl name="pingpong_engine">
    INCLUDE_PINGPONG_ENGINE_VHD_HERE
  </vhdl>
</project>
```

- [ ] **Step 2: Inline the VHDL source**

`.circ` requires the VHDL embedded inside `<vhdl>...</vhdl>` with `<` and `>` escaped as `&lt;`/`&gt;`. Write a small helper script:

```bash
python3 -c "
import xml.sax.saxutils as su
with open('pingpong_engine.vhd') as f:
    body = f.read()
with open('PingPong_PoC.circ') as f:
    template = f.read()
escaped = su.escape(body)
out = template.replace('INCLUDE_PINGPONG_ENGINE_VHD_HERE', escaped)
with open('PingPong_PoC.circ', 'w') as f:
    f.write(out)
print('inlined OK')
"
```

- [ ] **Step 3: Open in Logisim Evolution and verify load**

Run: `logisim-evolution PingPong_PoC.circ` (this is a manual GUI step)
Expected: file opens without error. The engine appears as a labeled box. RGB Video shows a 64×64 black square.

Notes for manual fixup if needed:
- If tunnels don't align with engine ports, drag the engine box and re-route. Use `Help → Tutorial` if unfamiliar.
- Buttons must be **type=input** (default for Pin). The Constant value defaults to 0; click them in poke mode to toggle.

- [ ] **Step 4: Commit**

```bash
git add PingPong_PoC.circ
git commit -m "Add Logisim wrapper: I/O wiring around pingpong_engine"
```

---

## Task 15: README — how to play / how to run

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write the README**

```markdown
# PingPong PoC

Logisim Evolution implementation of a 2-player Pong, used as a feasibility
proof-of-concept. All game logic lives in `pingpong_engine.vhd`; the
`.circ` only wires I/O.

## Quick Start

1. Open `PingPong_PoC.circ` in Logisim Evolution (v4.1.0+).
2. Switch to **Poke** tool (hand icon).
3. Click the **RST** button once.
4. Click **START** to launch the ball.
5. Click the four direction buttons to move paddles:
   - **P1_UP / P1_DN** — left paddle
   - **P2_UP / P2_DN** — right paddle

The yellow dot is the ball, white bars are paddles, grey bar in the middle
is the moving obstacle. Scores show on the two hex digits at the bottom.

## Creative features

- **Rally acceleration**: ball speeds up every 8 paddle hits, resets on score.
- **Sound effects**: buzzer tones for wall/paddle/obstacle/score events.
- **Central obstacle**: a moving bar bounces the ball back, adds chaos.

## Running the reference model

```bash
python3 -m unittest tests.test_simulate -v  # 25+ unit tests
python3 simulate.py                          # ascii trace of ball trajectory
```

## File map

| File | Purpose |
|---|---|
| `SPEC.md`              | Design spec |
| `PLAN.md`              | Implementation plan |
| `pingpong_engine.vhd`  | Game engine (VHDL) |
| `PingPong_PoC.circ`    | Logisim wrapper |
| `simulate.py`          | Python reference model |
| `tests/test_simulate.py` | Unit tests for game rules |

## Notes

- `simulationFrequency` is set to 4096 Hz. Increase if the game feels slow.
- Score wraps at 10 (no WIN state — this is PoC).
- Backups of the original incomplete implementation remain in
  `Project/PingPong.circ` and `Project/PingPong_VHDL/` (outside this folder).
```

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "Add README with quick-start, feature list, and file map"
```

---

## Task 16: Final acceptance — run game end-to-end in Logisim

**Files:** none (manual verification)

- [ ] **Step 1: Open `.circ` in Logisim Evolution**

Run: `logisim-evolution PingPong_PoC.circ`

- [ ] **Step 2: Run the acceptance checklist**

For each item, observe the named behavior in the running circuit:

| # | Action | Expected |
|---|---|---|
| 1 | Click RST | All displays clear; score = 00 |
| 2 | Click START | Yellow ball appears, starts moving right-down |
| 3 | Wait until ball reaches right edge | P1 score increments by 1 |
| 4 | Click START again | Ball re-launches from left |
| 5 | Tap P1_UP/P1_DN | Left paddle visibly moves up/down |
| 6 | Tap P2_UP/P2_DN | Right paddle visibly moves up/down |
| 7 | Position a paddle to catch the ball | Ball reverses x direction on contact |
| 8 | Catch with top-half of paddle | Ball deflects upward (dy='1') |
| 9 | Catch with bottom-half of paddle | Ball deflects downward (dy='0') |
| 10 | Watch the grey bar in center | Oscillates up/down continuously |
| 11 | Let ball hit the grey bar | Ball reverses x direction |
| 12 | Listen to buzzer | Different tones for wall vs paddle vs obstacle vs score |
| 13 | Catch the ball 8+ times in a row | Ball speed visibly doubles |
| 14 | Let score reach 9, then score again | Display rolls to 0 |

- [ ] **Step 3: Note any failures inline in this plan**

If any item fails, add a `- [BUG] ...` entry under that task's section pointing at the broken code and the spec rule it violates. Do NOT mark the plan complete with open bugs.

- [ ] **Step 4: Final commit**

```bash
git commit --allow-empty -m "Acceptance: 14-item checklist passed in Logisim Evolution"
```

---

## Task 17: Push to GitHub

**Files:** none (git remote operation)

- [ ] **Step 1: Confirm repo name with user**

Ask: "Repo name? Default: `pingpong-poc`. Visibility: public or private?"

- [ ] **Step 2: Create remote via `gh` CLI (if available)**

```bash
gh repo create <REPO_NAME> --<public|private> --source=. --push
```

If `gh` isn't installed, instead:

```bash
# User creates empty repo at https://github.com/new manually, then:
git remote add origin https://github.com/<USER>/<REPO>.git
git push -u origin main
```

- [ ] **Step 3: Verify**

Run: `git remote -v` — expected: `origin` set to GitHub URL.
Run: `gh repo view --web` (if gh) — opens repo in browser.

- [ ] **Step 4: Done**

Plan complete. The PoC lives at the GitHub URL and runs locally via Logisim Evolution.

---

## Self-Review Notes

Coverage cross-check vs `SPEC.md`:
- Game spec summary table → Task 8 (constants), Task 9 (ball), Task 10 (paddles), Task 11 (obstacle).
- FSM (S_IDLE / S_PLAY / S_SCORED) → Task 9 + Task 10 (S_SCORED entry).
- Collision rules #1–#4 → Task 9 (#1), Task 10 (#2, #3), Task 11 (#4).
- Rally accel → Task 5 (Python) + Task 10 (VHDL — folded into paddle collision).
- Buzzer (snd_sel/snd_active/snd_out) → Task 6 (Python) + Task 12 (VHDL).
- Render slot → Task 13.
- `.circ` wrapper → Task 14.
- README → Task 15.
- Acceptance → Task 16.

All spec sections have at least one task. No `TODO` / `TBD` left in steps. Helper names (`_ball_step`, `_paddle_collision`, `_obstacle_collision`, `_trigger_sound`, `_move_paddle`, `_obstacle_step`) are introduced in earlier tasks and reused in later ones with the same signature.
