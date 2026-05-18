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
        self.assertEqual(s2.ball_y, 1, "after top wall hit, ball should move down to y=1")

    def test_ball_reflects_off_bottom_wall(self):
        s = GameState.initial()
        s.state = "PLAY"
        s.ball_x, s.ball_y = 30, 63
        s.ball_dy = 0  # moving down (+1)
        s2 = step(s, NO_INPUT)
        self.assertEqual(s2.ball_dy, 1, "ball_dy must flip to 1 (up) after bottom wall hit")
        self.assertEqual(s2.ball_y, 62, "after bottom wall hit, ball should move up to y=62")

    def test_ball_stays_in_y_range(self):
        s = GameState.initial()
        s.state = "PLAY"
        for _ in range(500):
            s = step(s, NO_INPUT)
            self.assertGreaterEqual(s.ball_y, 0)
            self.assertLessEqual(s.ball_y, 63)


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


if __name__ == "__main__":
    unittest.main()
