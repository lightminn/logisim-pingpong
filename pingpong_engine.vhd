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
