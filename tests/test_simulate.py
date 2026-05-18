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


if __name__ == "__main__":
    unittest.main()
