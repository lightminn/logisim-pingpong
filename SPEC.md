# PingPong PoC — Design Spec

작성일: 2026-05-19

## 목적

Logisim Evolution 위에서 핑퐁(Pong) 게임이 실제로 구현 가능한지 **실증(PoC)** 한다.
1차 목표는 "두 명이 패들로 공을 주고받으며 점수가 누적되는 동작" 확인까지.

이 PoC가 성공하면, 추후 VHDL 비중을 줄이고 Logisim 내장 컴포넌트(레지스터, MUX, 비교기 등)로
재구현하는 두 번째 단계로 넘어간다 (이 단계는 별도 사양으로 관리).

## 산출물 폴더

```
Project/PingPong_PoC/
├── SPEC.md                  ← 본 문서
├── pingpong_engine.vhd      ← 게임 엔진 (단일 VHDL 엔티티)
├── PingPong_PoC.circ        ← Logisim 회로 (I/O 배선만)
├── simulate.py              ← 게임 규칙 Python 레퍼런스 모델
└── README.md                ← 조작/실행법
```

기존 미완성 파일들(`Project/PingPong.circ`, `Project/PingPong_VHDL/`)은 그대로 보존.

## 게임 사양 요약

| 항목 | 값 |
|---|---|
| 화면 | 64 × 64 픽셀 RGB Video |
| 모드 | 2인용 클래식 Pong |
| 패들 길이 | 8 픽셀 (세로) |
| P1 패들 X | 1 |
| P2 패들 X | 62 |
| 공 속도 | 1칸 / N tick (N은 가변, §"창의 기능" 참조) |
| 패들 속도 | 1칸 / 32 tick (공보다 느림) |
| 충돌 시 y 방향 | 패들 위쪽 절반 맞으면 위로, 아래쪽 절반 맞으면 아래로 (angle reflection) |
| 점수 표시 | 7-세그먼트(Hex Digit Display) 2개, 누적 |
| 점수 상한 | 없음 (0~9 후 자동 롤오버) — PoC에선 종료 FSM 생략 |
| 입력 버튼 | P1↑, P1↓, P2↑, P2↓, RST, START (총 6) |
| 부저 | 1개 (충돌/득점 시 톤) |

## 모듈 구조

**원칙**: 모든 게임 로직은 `pingpong_engine.vhd` 단일 엔티티 안에. `.circ`는 클럭/버튼/디스플레이/부저
배선만.

```
                ┌─────────────────────┐
   buttons ────▶│                     │──▶ px, py, color, we ──▶ RGB Video
   clk     ────▶│  pingpong_engine    │──▶ score_p1 (4b)      ──▶ HexDigit #1
   rst     ────▶│       (VHDL)        │──▶ score_p2 (4b)      ──▶ HexDigit #2
                │                     │──▶ snd_out            ──▶ Buzzer
                └─────────────────────┘
```

## 엔진 인터페이스 (`pingpong_engine.vhd`)

```vhdl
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
end entity;
```

`snd_out`은 squarewave를 직접 출력 — `.circ`에는 Buzzer 한 개만 연결.

## 게임 로직

### 좌표계 / 시그널

```
원점 (0,0): 좌상단. x→오른쪽, y→아래.

ball_x, ball_y   : unsigned(5 downto 0)   -- 0~63
ball_dx, ball_dy : std_logic              -- 0=+1, 1=-1
p1_y, p2_y       : unsigned(5 downto 0)   -- 패들 윗 픽셀 좌표
obs_y            : unsigned(5 downto 0)   -- 장애물 막대 윗 픽셀
obs_dy           : std_logic

상수:
  P1_X = 1, P2_X = 62, OBS_X = 31
  PADDLE_LEN = 8, OBS_LEN = 8
```

### 타이밍 분주

```
tick_cnt : unsigned(15 downto 0)  -- 매 clk마다 +1

ball_div   (가변): 초기 64, 랠리 8회마다 ÷2 (최소 8)
paddle_div (고정): 32
obs_div    (고정): 48

각 분주값으로 나누어떨어지는 tick에서만 해당 객체가 1칸 이동.
```

### FSM (2-bit)

```
S_IDLE   : 공 정지 (위치: P1_X+5, y=32). START 대기. 패들은 입력에 따라 움직임.
S_PLAY   : 모든 객체 이동.
S_SCORED : 1 사이클만 머무름. 점수 +1, 부저(득점톤) 발화, S_IDLE로.

전이:
  RST → S_IDLE (점수 0, 위치 초기화, ball_div 64로)
  S_IDLE: start='1' → S_PLAY
  S_PLAY: ball_x=0 → P2점수+1 후 S_SCORED
  S_PLAY: ball_x=63 → P1점수+1 후 S_SCORED
  S_SCORED → S_IDLE (다음 cycle)
```

### 충돌 규칙 (우선순위 순)

1. **상하 벽**: `ball_y=0` 또는 `ball_y=63` → `ball_dy` 반전, 부저 sel="00".
2. **득점 벽**: `ball_x=0` → P2 +1; `ball_x=63` → P1 +1. S_SCORED 진입.
3. **패들** (P1 기준; P2 대칭):
   ```
   ball_x == P1_X+1  AND  ball_dx == 1  AND  p1_y ≤ ball_y ≤ p1_y+7
   ```
   조건 만족 시 `ball_dx` 반전.
   - Angle reflection: `(ball_y - p1_y) < 4` → `ball_dy='1'` (위로), 그 외 → `'0'` (아래로).
   - 부저 sel="01". rally_cnt += 1.
4. **중앙 장애물**: `ball_x = OBS_X` AND `obs_y ≤ ball_y ≤ obs_y+7` → `ball_dx` 반전, 부저 sel="10".

### 패들 입력

각 패들마다:
- p1_up='1' AND p1_y > 0 → p1_y -= 1 (paddle_div tick에서만)
- p1_dn='1' AND p1_y+8 < 64 → p1_y += 1
- 둘 다 0 또는 둘 다 1 → 이동 없음

### 장애물

스스로 obs_dy 방향으로 obs_div tick마다 1칸 이동. obs_y=0 또는 obs_y+8=64 도달 시 obs_dy 반전.

## 창의 기능 통합

### A. 랠리 가속

```
rally_cnt : unsigned(2 downto 0)  -- 0~7

패들 충돌 시: rally_cnt += 1
rally_cnt == 7 (다음 충돌 시 8 = wrap):
  ball_div >>= 1 (최저 8 클램프), rally_cnt 0으로

RST 또는 S_SCORED 진입 시: rally_cnt = 0, ball_div = 64로 복귀
```

### B. 부저 효과음

```
snd_active : 충돌/득점 직후 N tick 동안 high
  벽/패들/장애물 충돌 → N = 0x4000  (~짧음)
  득점 → N = 0x8000 (~길음)

snd_sel  : 2-bit, 충돌 종류
  "00" 벽       → 분주 0x100  (높은 톤)
  "01" 패들     → 분주 0x200  (중간 톤)
  "10" 장애물   → 분주 0x80   (가장 높음)
  "11" 득점     → 분주 0x400  (낮은 톤)

snd_cnt : 매 clk +1. snd_active='1' 동안 (snd_cnt mod 분주값) < 분주값/2 → snd_out='1'.
구현은 snd_cnt의 특정 비트를 직접 사용 (snd_sel별로 다른 비트):
  "00" → snd_cnt(7)
  "01" → snd_cnt(8)
  "10" → snd_cnt(6)
  "11" → snd_cnt(9)
```

### C. 중앙 장애물 막대

위 "충돌 규칙 #4" 및 "장애물" 섹션 참조.

## 렌더링

Logisim RGB Video는 한 clk에 한 픽셀만 쓸 수 있음. 매 게임 틱마다 한 번씩 화면을 다시 그림.

**캐시**: 직전 게임 틱의 ball/paddle/obs 위치를 별도 시그널에 저장 (각각 prev_*).

**렌더 슬롯** (game_tick 발생 직후 64 clk 동안 진행):

| render_idx | 동작 | we | color |
|---|---|---|---|
| 0 | prev_ball 지움 | 1 | 0x000000 |
| 1~8 | prev_p1_y[0..7] 지움 | 1 | 0x000000 |
| 9~16 | prev_p2_y[0..7] 지움 | 1 | 0x000000 |
| 17~24 | prev_obs_y[0..7] 지움 | 1 | 0x000000 |
| 25 | 새 ball 그림 | 1 | 0xFFFF00 (노랑) |
| 26~33 | 새 p1_y[0..7] 그림 | 1 | 0xFFFFFF (흰색) |
| 34~41 | 새 p2_y[0..7] 그림 | 1 | 0xFFFFFF (흰색) |
| 42~49 | 새 obs_y[0..7] 그림 | 1 | 0x808080 (회색) |
| 50~63 | idle | 0 | — |

렌더 슬롯 동작 중에는 게임 카운터를 멈추지 않아도 됨 (분주값이 충분히 커서 충돌하지 않음).

## `.circ` 부품 목록

| 부품 | lib | 개수 | 메모 |
|---|---|---|---|
| Clock | #Wiring | 1 | simulationFrequency 높게 (≥1kHz) |
| Pin (input) | #Wiring | 6 | P1↑/↓, P2↑/↓, RST, START |
| pingpong_engine | (VHDL) | 1 | |
| RGB Video | #I/O | 1 | 64×64 |
| Hex Digit Display | #I/O | 2 | 4-bit 직결 (내장 디코더) |
| Buzzer | #I/O | 1 | snd_out 1-bit 직결 |

배선은 모두 단순 1:1 연결. XML로 직접 작성.

## 검증

`simulate.py`로 회로 합치기 전에 다음 항목을 시뮬레이션:

1. 공이 화면 밖으로 나가지 않음 (0 ≤ x,y ≤ 63).
2. 공이 패들 정중앙에 맞으면 (ball_y - p1_y == 4) 다음 틱에 ball_dy='0' (아래로).
3. 공이 패들 윗쪽 끝에 맞으면 (ball_y - p1_y == 0) ball_dy='1' (위로).
4. ball_x=0 도달 시 P2 점수 +1, S_IDLE로 복귀.
5. 8회 연속 패들 충돌 후 ball_div가 32로 감소.
6. 중앙 장애물과 충돌 시 ball_dx 반전.

## 비범위 (PoC에선 빼는 것)

- 5점 승리 / WIN 상태 (점수는 0~9 롤오버)
- 일시정지 (Pause)
- 서브 방향 랜덤화 (LFSR)
- 점수 표시를 RGB Video 안에 그리기 (외부 7-seg 사용)
- 궤적 잔상 효과 (별도 프레임버퍼 RAM 필요)
- AI 패들

## 다음 단계

이 PoC가 정상 동작 확인되면:
1. 별도 폴더(`PingPong_Logisim/`)에서 동일 사양을 **순수 Logisim 컴포넌트**로 재구현 (교수님 선호).
2. VHDL은 최소화하거나 제거. 본 PoC를 동작 레퍼런스로 활용.
