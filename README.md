# PingPong PoC

Logisim Evolution 기반 2인용 Pong 구현. Logisim에서 핑퐁 게임을 돌릴 수
있는지 검증하는 PoC(개념 증명)다. 게임 로직 전부는 `pingpong_engine.vhd`
한 파일에 들어 있고, `.circ` 파일은 I/O 배선만 담당한다.

## 빠른 시작

1. **Logisim Evolution (v4.1.0 이상)** 으로 `PingPong_PoC.circ` 열기.
2. 툴바에서 **Poke 도구**(손가락 아이콘) 선택.
3. **RST** 한 번 눌러 초기화.
4. **START** 누르면 공이 출발.
5. 패들 조작은 네 방향 버튼:
   - **P1_UP / P1_DN** — 왼쪽 패들
   - **P2_UP / P2_DN** — 오른쪽 패들

노란 점이 공, 흰 막대가 패들, 가운데 회색 막대가 움직이는 장애물이다.
점수는 화면 하단의 7세그먼트 두 자리(`SCORE_P1`, `SCORE_P2`)에 표시되며
0~9 범위로 순환한다.

득점 후에는 공이 멈춘다. **START** 를 다시 눌러 재개.

### Logisim 레이아웃 주의

`.circ` 를 처음 열면 VHDL 엔진의 포트 핀이 Tunnel 위치와 정확히
맞지 않을 수 있다(Logisim 이 VHDL 엔티티 포트를 표시 시점에 자동 배치하기
때문). Tunnel 이 빨간색(미연결) 으로 보이면:

- 엔진 박스를 드래그해서 포트 핀이 같은 이름의 Tunnel 위에 오도록
  맞춰준다.
- 동일한 라벨의 Tunnel 끼리는 자동 연결되므로 별도 배선은 필요 없다.

## 추가 기능

- **랠리 가속(Rally Acceleration)** — 패들에 8번 맞을 때마다 공 속도가
  빨라지고, 득점 시 기본 속도로 리셋된다.
- **사운드 효과** — 벽/패들/장애물 충돌, 득점마다 서로 다른 톤이 부저로
  출력된다.
- **중앙 장애물** — 회색 막대가 화면 중앙에서 위아래로 움직이며 공을
  튕겨낸다.

## Python 레퍼런스 모델 실행

`simulate.py` 는 알고리즘의 정답지(ground truth) 다. VHDL 엔진은 이
모델을 그대로 미러링했다. Logisim 을 띄우지 않고도 게임 규칙을 검증할 수
있다:

```bash
python3 -m unittest tests.test_simulate -v   # 29개 단위 테스트
python3 simulate.py                            # 공 궤적 ASCII 트레이스
```

## 파일 구성

| 파일 | 용도 |
|---|---|
| `SPEC.md`              | 설계 명세 |
| `PLAN.md`              | 구현 계획 |
| `pingpong_engine.vhd`  | 게임 엔진 (단일 VHDL 엔티티) |
| `PingPong_PoC.circ`    | Logisim 래퍼 (XML, VHDL 인라인) |
| `simulate.py`          | Python 레퍼런스 모델 |
| `tests/test_simulate.py` | 게임 규칙 단위 테스트 |

## 구현 노트

- **화면**: 16×16 픽셀 (4비트 좌표). 처음엔 64×64로 설계했으나, Logisim
  VHDL 시뮬레이터의 사이클당 오버헤드 때문에 64×64는 플레이가 불가능할
  만큼 느려서 다운사이즈했다. 16×16이 플레이 가능한 속도와 시각적 게임성
  사이의 균형점.
- **게임 요소**: 공 (1px, 노랑), 패들 (높이 3px, 흰색), 중앙 장애물
  (2px, 회색).
- **타이밍 분주값(divisor, 엔진 틱)**:
  - `BALL_DIV_INIT = 36` (랠리 가속으로 감소, `BALL_DIV_MIN = 18` 에서
    클램프)
  - `PADDLE_DIV = 24`
  - `OBS_DIV = 24`
  - 모두 `RENDER_SLOT_TOTAL = 18` 이상이어야 함. 그래야 객체가 움직이는
    사이에 한 프레임 전체 redraw 가 보장되어 잔상이 생기지 않는다.
- `simulationFrequency` 는 4096 Hz 로 설정. 취향에 따라 올리거나 내려도
  된다.
- 점수는 10에서 순환 (WIN 상태 없음 — PoC 이므로).
- 패들/공의 `dy` 방향 규약: `dy=0 → +1 (아래)`, `dy=1 → -1 (위)`.
- 픽셀은 RGB Video 에 클럭당 하나씩 기록된다. 내부 렌더 슬롯은 한
  렌더 사이클마다 슬롯 0~17 을 스윕(공 1 + 패들 3+3 + 장애물 2,
  erase + draw)한 뒤 18~31 슬롯에서 대기한다.

## 백업

기존의 미완성 시도는 이 폴더 바깥에 그대로 보존되어 있다:
- `Project/PingPong.circ`
- `Project/PingPong_VHDL/`

## 다음 단계

이 PoC 가 정상 동작함이 확인된 뒤에는, 동일한 게임을 **순수 Logisim
컴포넌트로만**(VHDL 없이) 다시 구현할 예정이다. 그 버전은 별도 폴더에서
관리한다.
