# PingPong PoC

Logisim Evolution implementation of a 2-player Pong, used as a feasibility
proof-of-concept. All game logic lives in `pingpong_engine.vhd`; the `.circ`
only wires I/O.

## Quick Start

1. Open `PingPong_PoC.circ` in **Logisim Evolution (v4.1.0+)**.
2. Switch to **Poke tool** (hand icon in the toolbar).
3. Click **RST** once to initialize.
4. Click **START** to launch the ball.
5. Move paddles with the four direction buttons:
   - **P1_UP / P1_DN** — left paddle
   - **P2_UP / P2_DN** — right paddle

The yellow dot is the ball. White bars are paddles. The grey bar in the
middle is the moving obstacle. Scores show on the two hex digits at the
bottom (`SCORE_P1` and `SCORE_P2`, 0–9 with wrap).

After a score the ball stops; click **START** again to resume.

### Logisim layout notes

When you first open the `.circ`, the VHDL engine's port pins may not align
perfectly with the named Tunnels (Logisim auto-lays out VHDL entity ports
at view time). If a tunnel appears red (unconnected):

- Click the engine box and drag it so its port pins sit on top of the
  matching tunnel by name.
- All tunnels with the same label auto-connect — you don't need explicit
  wires between them.

## Creative features

- **Rally acceleration** — the ball speeds up every 8 paddle hits, resets
  to base speed on each score.
- **Sound effects** — distinct tones for wall hits, paddle hits, obstacle
  hits, and scoring (via the Buzzer).
- **Central obstacle** — a moving grey bar bounces the ball back in the
  middle of the screen.

## Running the Python reference model

The Python model (`simulate.py`) is the algorithmic ground truth. The VHDL
engine mirrors it exactly. Use it to verify game rules without booting
Logisim:

```bash
python3 -m unittest tests.test_simulate -v   # 30 unit tests
python3 simulate.py                            # ASCII trace of ball trajectory
```

## File map

| File | Purpose |
|---|---|
| `SPEC.md`              | Design spec |
| `PLAN.md`              | Implementation plan |
| `pingpong_engine.vhd`  | Game engine (single VHDL entity) |
| `PingPong_PoC.circ`    | Logisim wrapper (XML, engine inlined) |
| `simulate.py`          | Python reference model |
| `tests/test_simulate.py` | Unit tests for game rules |

## Implementation notes

- `simulationFrequency` is set to 4096 Hz. Bump it higher if the game feels
  slow on your hardware. The engine uses internal divisors (`BALL_DIV_INIT=64`,
  `PADDLE_DIV=32`, `OBS_DIV=48`) to drop game-tick frequency to a playable
  rate.
- Score wraps at 10 (no WIN state — this is a PoC).
- Paddles and ball use the convention `dy=0 → +1 (down)`, `dy=1 → -1 (up)`.
- Pixels are written to the RGB Video one at a time. The internal render
  slot sweeps slots 0–49 per render cycle (erase 4 old objects → draw 4
  new objects), idle for slots 50–63.

## Backups

The original incomplete attempts live outside this folder, untouched:
- `Project/PingPong.circ`
- `Project/PingPong_VHDL/`

## Next step

After this PoC is confirmed working, the same game is to be re-implemented
using **pure Logisim components** (no VHDL) — that variant will live in a
separate folder.
