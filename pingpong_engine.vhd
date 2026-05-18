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

  -- Main process
  process(clk)
  begin
    if rising_edge(clk) then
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
        snd_sel    <= "00";
        snd_active <= (others => '0');
        snd_cnt    <= (others => '0');
      else
        tick_cnt <= tick_cnt + 1;
        snd_cnt <= snd_cnt + 1;
        if snd_active > 0 then
          snd_active <= snd_active - 1;
        end if;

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

            if ball_tick = '1' then
              -- Score detection (boundary based, mirrors simulate.py).
              -- Ball physically reaches x=0/63 first; scoring fires on the next ball_tick.
              if ball_x = 0 then
                if scp2 = 9 then scp2 <= (others => '0');
                else scp2 <= scp2 + 1;
                end if;
                state <= S_SCORED;
                ball_div <= BALL_DIV_INIT;
                rally_cnt <= (others => '0');
                snd_sel    <= "11";
                snd_active <= SND_DUR_LONG;
              elsif ball_x = SCREEN_W - 1 then
                if scp1 = 9 then scp1 <= (others => '0');
                else scp1 <= scp1 + 1;
                end if;
                state <= S_SCORED;
                ball_div <= BALL_DIV_INIT;
                rally_cnt <= (others => '0');
                snd_sel    <= "11";
                snd_active <= SND_DUR_LONG;
              else
                -- Obstacle collision
                if ball_x = OBS_X then
                  if ball_y >= obs_y_s and ball_y <= obs_y_s + OBS_LEN - 1 then
                    ball_dx <= not ball_dx;
                    snd_sel    <= "10";
                    snd_active <= SND_DUR_SHORT;
                  end if;
                end if;

                -- P1 paddle collision
                if ball_x = P1_X + 1 and ball_dx = '1' then
                  if ball_y >= p1_y_s and ball_y <= p1_y_s + PADDLE_LEN - 1 then
                    ball_dx <= '0';
                    if (ball_y - p1_y_s) < 4 then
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
                    snd_sel    <= "01";
                    snd_active <= SND_DUR_SHORT;
                  end if;
                end if;

                -- P2 paddle collision
                if ball_x = P2_X - 1 and ball_dx = '0' then
                  if ball_y >= p2_y_s and ball_y <= p2_y_s + PADDLE_LEN - 1 then
                    ball_dx <= '1';
                    if (ball_y - p2_y_s) < 4 then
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
                    snd_sel    <= "01";
                    snd_active <= SND_DUR_SHORT;
                  end if;
                end if;

                -- Wall reflect (top/bottom)
                if ball_y = 0 then
                  ball_dy <= '0';
                  snd_sel    <= "00";
                  snd_active <= SND_DUR_SHORT;
                elsif ball_y = SCREEN_H - 1 then
                  ball_dy <= '1';
                  snd_sel    <= "00";
                  snd_active <= SND_DUR_SHORT;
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
            end if;

          when S_SCORED =>
            state <= S_IDLE;
        end case;
      end if;
    end if;
  end process;

  -- Outputs
  px       <= std_logic_vector(ball_x);
  py       <= std_logic_vector(ball_y);
  color    <= x"FFFF00";
  we       <= '1' when state = S_PLAY else '0';
  score_p1 <= std_logic_vector(scp1);
  score_p2 <= std_logic_vector(scp2);
  snd_out <= '0' when snd_active = 0 else
             snd_cnt(7) when snd_sel = "00" else
             snd_cnt(8) when snd_sel = "01" else
             snd_cnt(6) when snd_sel = "10" else
             snd_cnt(9);

end architecture rtl;
