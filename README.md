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
python3 -m unittest tests.test_simulate -v   # 29 unit tests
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

- **Screen**: 16×16 pixels (4-bit coordinates). Originally drafted at 64×64
  but downsized — the Logisim VHDL simulator's per-cycle overhead made 64×64
  unplayable. 16×16 is the sweet spot between playable speed and visible
  gameplay.
- **Game elements**: ball (1 px, yellow), paddles (3 px tall, white), central
  obstacle (2 px, grey).
- **Timing divisors** (engine ticks):
  - `BALL_DIV_INIT = 36` (with rally acceleration, clamped at `BALL_DIV_MIN = 18`)
  - `PADDLE_DIV = 24`
  - `OBS_DIV = 24`
  - All ≥ `RENDER_SLOT_TOTAL = 18` to guarantee one full frame redraw
    between object moves (otherwise objects would visibly multiply).
- `simulationFrequency` is set to 4096 Hz. Bump higher (or lower) to taste.
- Score wraps at 10 (no WIN state — this is a PoC).
- Paddles and ball use the convention `dy=0 → +1 (down)`, `dy=1 → -1 (up)`.
- Pixels are written to the RGB Video one per clock. The internal render
  slot sweeps slots 0–17 per render cycle (1 ball + 3 + 3 paddles + 2
  obstacle, erase + draw), then idles slots 18–31.

## Backups

The original incomplete attempts live outside this folder, untouched:
- `Project/PingPong.circ`
- `Project/PingPong_VHDL/`

## Next step

After this PoC is confirmed working, the same game is to be re-implemented
using **pure Logisim components** (no VHDL) — that variant will live in a
separate folder.
