import unittest
from simulate import GameState, step, Inputs, BALL_DIV_INIT

NO_INPUT = Inputs(p1_up=0, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)


class TestWallReflection(unittest.TestCase):
    def test_ball_reflects_off_top_wall(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 7, 0
        s.ball_dy = 1  # currently moving up (-1)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 0, "ball_dy must flip to 0 (down) after top wall hit")
        self.assertEqual(s2.ball_y, 1, "after top wall hit, ball should move down to y=1")

    def test_ball_reflects_off_bottom_wall(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 7, 15
        s.ball_dy = 0  # moving down (+1)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 1, "ball_dy must flip to 1 (up) after bottom wall hit")
        self.assertEqual(s2.ball_y, 14, "after bottom wall hit, ball should move up to y=14")

    def test_ball_stays_in_y_range(self):
        s = GameState.initial()
        s.state = "PLAY"
        for _ in range(500):
            s = step(s, NO_INPUT)
            self.assertGreaterEqual(s.ball_y, 0)
            self.assertLessEqual(s.ball_y, 15)


class TestScoring(unittest.TestCase):
    def test_left_wall_gives_p2_a_point(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 0, 7
        s.ball_dx = 1  # moving left
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p2, 1)
        self.assertEqual(s2.score_p1, 0)
        self.assertEqual(s2.state, "IDLE")

    def test_right_wall_gives_p1_a_point(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 15, 7
        s.ball_dx = 0  # moving right
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p1, 1)
        self.assertEqual(s2.score_p2, 0)
        self.assertEqual(s2.state, "IDLE")

    def test_score_wraps_at_10(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.score_p1 = 9
        s.ball_x, s.ball_y = 15, 7
        s.ball_dx = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.score_p1, 0)

    def test_idle_then_start_resumes_play(self):
        s = GameState.initial()  # state == IDLE
        inp = Inputs(0, 0, 0, 0, 0, start=1)
        s2 = step(s, inp)
        self.assertEqual(s2.state, "PLAY")


class TestPaddleInput(unittest.TestCase):
    def test_p1_up_moves_paddle_up(self):
        s = GameState.initial()
        s.p1_y = 30
        s.state = "PLAY"
        s.tick_cnt = 0
        inp = Inputs(p1_up=1, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 29)

    def test_p1_cannot_go_above_top(self):
        s = GameState.initial()
        s.p1_y = 0
        s.state = "PLAY"
        s.tick_cnt = 0
        inp = Inputs(p1_up=1, p1_dn=0, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 0)

    def test_p1_cannot_go_below_bottom(self):
        s = GameState.initial()
        s.p1_y = 13  # paddle bottom = 13+2 = 15 (max for 16x16, PADDLE_LEN=3)
        s.state = "PLAY"
        s.tick_cnt = 0
        inp = Inputs(p1_up=0, p1_dn=1, p2_up=0, p2_dn=0, rst=0, start=0)
        s2 = step(s, inp)
        self.assertEqual(s2.p1_y, 13)


class TestPaddleCollision(unittest.TestCase):
    def _setup_play(self, ball_x, ball_y, ball_dx, p1_y=6):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = ball_x, ball_y, ball_dx
        s.p1_y = p1_y
        # Force ball_step to execute this tick
        s.tick_cnt = 0
        return s

    def test_top_half_hit_sends_ball_up(self):
        # ball just to right of P1 paddle, moving left, hits top of paddle
        s = self._setup_play(ball_x=2, ball_y=6, ball_dx=1, p1_y=6)
        s.ball_dy = 0  # was going down
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 0, "ball_dx must become 0 (right)")
        self.assertEqual(s2.ball_dy, 1, "top-half hit must send ball up")

    def test_bottom_half_hit_sends_ball_down(self):
        # offset=2 (bottom half of PADDLE_LEN=3, midpoint=1): ball goes DOWN
        s = self._setup_play(ball_x=2, ball_y=8, ball_dx=1, p1_y=6)  # 8-6 = 2
        s.ball_dy = 1  # was going up
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 0)
        self.assertEqual(s2.ball_dy, 0, "bottom-half hit must send ball down")

    def test_angle_boundary_top_half_last_pixel(self):
        # offset 0 = last "top half" pixel (PADDLE_LEN=3, midpoint=1) → ball goes UP
        s = self._setup_play(ball_x=2, ball_y=6, ball_dx=1, p1_y=6)
        s.ball_dy = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 1, "offset 0 must classify as top half (dy=1, up)")

    def test_angle_boundary_bottom_half_first_pixel(self):
        # offset 1 = PADDLE_LEN//2 = first "bottom half" pixel → ball goes DOWN
        s = self._setup_play(ball_x=2, ball_y=7, ball_dx=1, p1_y=6)
        s.ball_dy = 1
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 0, "offset 1 must classify as bottom half (dy=0, down)")

    def test_miss_paddle_no_collision(self):
        # ball y=2, paddle p1_y=6..9 — miss
        s = self._setup_play(ball_x=2, ball_y=2, ball_dx=1, p1_y=6)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "missed paddle — direction unchanged")

    def test_p2_paddle_mirror_works(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 13, 7, 0  # moving right, just left of P2 (P2_X=14)
        s.p2_y = 6
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "P2 paddle must flip ball to left")


class TestObstacle(unittest.TestCase):
    def test_obstacle_oscillates_y(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.obs_y = 0
        s.obs_dy = 1  # moving up (clamped)
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.obs_dy, 0, "obstacle at top must flip direction to down")
        self.assertEqual(s2.obs_y, 1)

    def test_ball_reflects_off_obstacle(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 8, 7, 0  # at OBS_X=8, moving right
        s.obs_y = 6  # obstacle covers 6,7 (OBS_LEN=2), includes y=7
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 1, "ball must reverse at obstacle")

    def test_obstacle_bottom_wall_clamp(self):
        # obs_y = 14 makes obstacle bottom = 14+1 = 15 = SCREEN_H-1 (OBS_LEN=2)
        s = GameState.initial()
        s.state = "PLAY"
        s.obs_y = 14
        s.obs_dy = 0  # moving down (clamped at bottom)
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.obs_dy, 1, "obstacle at bottom must flip direction to up")
        self.assertEqual(s2.obs_y, 13)

    def test_ball_misses_obstacle(self):
        # ball at OBS_X but outside obstacle's y range — no reflection
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 8, 0, 0  # at OBS_X=8, y outside obs range
        s.obs_y = 6  # obstacle covers 6,7 (OBS_LEN=2)
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dx, 0, "ball missed obstacle — direction unchanged")


class TestRallyAccel(unittest.TestCase):
    def test_eight_paddle_hits_halves_ball_div(self):
        # BALL_DIV_INIT=36, BALL_DIV_MIN=18. After 8 hits: 36//2=18 >= 18 → ball_div=18.
        s = GameState.initial()
        s.state = "PLAY"
        # Simulate 8 paddle hits by directly calling helper paths
        from simulate import _paddle_collision
        s.ball_x = 2
        s.ball_dx = 1
        s.p1_y = 6
        s.ball_y = 7
        for _ in range(8):
            _paddle_collision(s)
            # Reset ball for next "hit"
            s.ball_dx = 1
            s.ball_x = 2
        # rally_cnt should have wrapped, ball_div halved from 36 to 18
        self.assertEqual(s.ball_div, 18)
        self.assertEqual(s.rally_cnt, 0)

    def test_score_resets_ball_div(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_div = 18  # minimum in use
        s.ball_x, s.ball_y, s.ball_dx = 15, 7, 0
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_div, BALL_DIV_INIT)

    def test_ball_div_clamps_at_min(self):
        # After 16 hits from BALL_DIV_INIT=36: first 8 hits → 18, next 8 hits:
        # 18//2=9 < BALL_DIV_MIN=18 → blocked → stays 18
        s = GameState.initial()
        s.ball_div = 36
        from simulate import _paddle_collision
        s.ball_x = 2
        s.ball_dx = 1
        s.p1_y = 6
        s.ball_y = 7
        for _ in range(16):
            _paddle_collision(s)
            s.ball_dx = 1
            s.ball_x = 2
        self.assertGreaterEqual(s.ball_div, 18)


class TestSound(unittest.TestCase):
    def test_wall_hit_sets_snd_sel_00(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dy = 7, 0, 1
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b00)
        self.assertGreater(s2.snd_active, 0)

    def test_paddle_hit_sets_snd_sel_01(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 2, 7, 1
        s.p1_y = 6
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b01)

    def test_obstacle_hit_sets_snd_sel_10(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 8, 7, 0
        s.obs_y = 6
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b10)

    def test_score_sets_snd_sel_11(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y, s.ball_dx = 15, 7, 0
        s.tick_cnt = 0
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_sel, 0b11)

    def test_snd_active_decays(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.snd_active = 5
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.snd_active, 4)


class TestInvariants(unittest.TestCase):
    def test_2000_tick_run_stays_in_bounds_and_progresses(self):
        s = GameState.initial()
        s.state = "PLAY"
        scored = False
        for _ in range(20000):
            s = step(s, NO_INPUT)
            self.assertGreaterEqual(s.ball_x, 0)
            self.assertLessEqual(s.ball_x, 15)
            self.assertGreaterEqual(s.ball_y, 0)
            self.assertLessEqual(s.ball_y, 15)
            if s.score_p1 + s.score_p2 > 0:
                scored = True
        self.assertTrue(scored, "no score after 20000 ticks — ball stuck")


if __name__ == "__main__":
    unittest.main()
