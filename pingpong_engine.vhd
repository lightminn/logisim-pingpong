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

    px       : out std_logic_vector(3 downto 0);
    py       : out std_logic_vector(3 downto 0);
    color    : out std_logic_vector(23 downto 0);
    we       : out std_logic;

    score_p1 : out std_logic_vector(3 downto 0);
    score_p2 : out std_logic_vector(3 downto 0);

    snd_out  : out std_logic
  );
end entity pingpong_engine;

architecture rtl of pingpong_engine is
  -- Geometry
  constant SCREEN_W   : integer := 16;
  constant SCREEN_H   : integer := 16;
  constant P1_X       : integer := 1;
  constant P2_X       : integer := 14;
  constant OBS_X      : integer := 8;
  constant PADDLE_LEN : integer := 3;
  constant OBS_LEN    : integer := 2;

  -- Timing divisors (must match simulate.py; all must be >= render_slot_total=18)
  constant BALL_DIV_INIT : unsigned(15 downto 0) := to_unsigned(36, 16);
  constant PADDLE_DIV    : unsigned(15 downto 0) := to_unsigned(24, 16);
  constant OBS_DIV       : unsigned(15 downto 0) := to_unsigned(24, 16);

  -- Sound durations (clk ticks)
  constant SND_DUR_SHORT : unsigned(15 downto 0) := x"4000";
  constant SND_DUR_LONG  : unsigned(15 downto 0) := x"8000";

  -- FSM
  type state_t is (S_IDLE, S_PLAY, S_SCORED);
  signal state : state_t := S_IDLE;

  -- Game state
  signal ball_x   : unsigned(3 downto 0) := to_unsigned(3, 4);
  signal ball_y   : unsigned(3 downto 0) := to_unsigned(8, 4);
  signal ball_dx  : std_logic := '0';
  signal ball_dy  : std_logic := '0';
  signal p1_y_s   : unsigned(3 downto 0) := to_unsigned(6, 4);
  signal p2_y_s   : unsigned(3 downto 0) := to_unsigned(6, 4);
  signal obs_y_s  : unsigned(3 downto 0) := to_unsigned(6, 4);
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

  -- Render cache (previous frame positions)
  signal pball_x : unsigned(3 downto 0) := to_unsigned(3, 4);
  signal pball_y : unsigned(3 downto 0) := to_unsigned(8, 4);
  signal pp1_y, pp2_y : unsigned(3 downto 0) := to_unsigned(6, 4);
  signal pobs_y       : unsigned(3 downto 0) := to_unsigned(6, 4);

  -- Render slot (5-bit; counts 0..31, we use 0..23 meaningfully)
  signal render_idx : unsigned(4 downto 0) := (others => '0');
  signal r_px, r_py : unsigned(3 downto 0);
  signal r_color    : std_logic_vector(23 downto 0);
  signal r_we       : std_logic;
begin
  -- Combinational tick flags
  ball_tick   <= '1' when (tick_cnt mod ball_div) = 0 else '0';
  paddle_tick <= '1' when (tick_cnt mod PADDLE_DIV) = 0 else '0';
  obs_tick    <= '1' when (tick_cnt mod OBS_DIV) = 0 else '0';

  -- Render slot dispatcher.
  -- Slot 0      : erase prev ball
  -- 1..3        : erase prev P1 paddle (3 pixels)
  -- 4..6        : erase prev P2 paddle (3 pixels)
  -- 7..8        : erase prev obstacle (2 pixels)
  -- 9           : draw new ball
  -- 10..12      : draw new P1 paddle (3 pixels)
  -- 13..15      : draw new P2 paddle (3 pixels)
  -- 16..17      : draw new obstacle (2 pixels)
  -- 18..31      : idle (we = 0)   -- render_slot_total = 18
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
    elsif idx >= 1 and idx <= 3 then
      r_px <= to_unsigned(P1_X, 4);
      r_py <= pp1_y + to_unsigned(idx - 1, 4);
      r_color <= x"000000";
    elsif idx >= 4 and idx <= 6 then
      r_px <= to_unsigned(P2_X, 4);
      r_py <= pp2_y + to_unsigned(idx - 4, 4);
      r_color <= x"000000";
    elsif idx >= 7 and idx <= 8 then
      r_px <= to_unsigned(OBS_X, 4);
      r_py <= pobs_y + to_unsigned(idx - 7, 4);
      r_color <= x"000000";
    elsif idx = 9 then
      r_px <= ball_x; r_py <= ball_y; r_color <= x"FFFF00";
    elsif idx >= 10 and idx <= 12 then
      r_px <= to_unsigned(P1_X, 4);
      r_py <= p1_y_s + to_unsigned(idx - 10, 4);
      r_color <= x"FFFFFF";
    elsif idx >= 13 and idx <= 15 then
      r_px <= to_unsigned(P2_X, 4);
      r_py <= p2_y_s + to_unsigned(idx - 13, 4);
      r_color <= x"FFFFFF";
    elsif idx >= 16 and idx <= 17 then
      r_px <= to_unsigned(OBS_X, 4);
      r_py <= obs_y_s + to_unsigned(idx - 16, 4);
      r_color <= x"808080";
    else
      r_we <= '0';
    end if;
  end process;

  -- Main process
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state    <= S_IDLE;
        ball_x   <= to_unsigned(3, 4);
        ball_y   <= to_unsigned(8, 4);
        ball_dx  <= '0';
        ball_dy  <= '0';
        p1_y_s   <= to_unsigned(6, 4);
        p2_y_s   <= to_unsigned(6, 4);
        obs_y_s  <= to_unsigned(6, 4);
        obs_dy_s <= '0';
        scp1     <= (others => '0');
        scp2     <= (others => '0');
        ball_div <= BALL_DIV_INIT;
        rally_cnt<= (others => '0');
        tick_cnt <= (others => '0');
        snd_sel    <= "00";
        snd_active <= (others => '0');
        snd_cnt    <= (others => '0');
        pball_x    <= to_unsigned(3, 4);
        pball_y    <= to_unsigned(8, 4);
        pp1_y      <= to_unsigned(6, 4);
        pp2_y      <= to_unsigned(6, 4);
        pobs_y     <= to_unsigned(6, 4);
        render_idx <= (others => '0');
      else
        tick_cnt <= tick_cnt + 1;
        snd_cnt <= snd_cnt + 1;
        if snd_active > 0 then
          snd_active <= snd_active - 1;
        end if;

        case state is
          when S_IDLE =>
            ball_x   <= to_unsigned(3, 4);
            ball_y   <= to_unsigned(8, 4);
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
              elsif obs_y_s = SCREEN_H - OBS_LEN then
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
              elsif p1_dn = '1' and p1_up = '0' and p1_y_s < SCREEN_H - PADDLE_LEN then
                p1_y_s <= p1_y_s + 1;
              end if;
              if p2_up = '1' and p2_dn = '0' and p2_y_s > 0 then
                p2_y_s <= p2_y_s - 1;
              elsif p2_dn = '1' and p2_up = '0' and p2_y_s < SCREEN_H - PADDLE_LEN then
                p2_y_s <= p2_y_s + 1;
              end if;
            end if;

            if ball_tick = '1' then
              -- Score detection (boundary based, mirrors simulate.py).
              -- Ball physically reaches x=0/15 first; scoring fires on the next ball_tick.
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
                    if (ball_y - p1_y_s) < 1 then
                      ball_dy <= '1';
                    else
                      ball_dy <= '0';
                    end if;
                    if rally_cnt = 7 then
                      rally_cnt <= (others => '0');
                      -- Only halve if result >= BALL_DIV_MIN=18 (i.e., ball_div >= 36)
                      if ('0' & ball_div(15 downto 1)) >= to_unsigned(18, 16) then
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
                    if (ball_y - p2_y_s) < 1 then
                      ball_dy <= '1';
                    else
                      ball_dy <= '0';
                    end if;
                    if rally_cnt = 7 then
                      rally_cnt <= (others => '0');
                      -- Only halve if result >= BALL_DIV_MIN=18 (i.e., ball_div >= 36)
                      if ('0' & ball_div(15 downto 1)) >= to_unsigned(18, 16) then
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

        -- Render slot counter rolls 0..31 continuously (5-bit natural overflow)
        render_idx <= render_idx + 1;

        -- Update previous-position cache per object tick (trail fix)
        if ball_tick = '1' then
          pball_x <= ball_x;
          pball_y <= ball_y;
        end if;
        if paddle_tick = '1' then
          pp1_y <= p1_y_s;
          pp2_y <= p2_y_s;
        end if;
        if obs_tick = '1' then
          pobs_y <= obs_y_s;
        end if;
      end if;
    end if;
  end process;

  -- Outputs
  px       <= std_logic_vector(r_px);
  py       <= std_logic_vector(r_py);
  color    <= r_color;
  we       <= r_we;
  score_p1 <= std_logic_vector(scp1);
  score_p2 <= std_logic_vector(scp2);
  snd_out <= '0' when snd_active = 0 else
             snd_cnt(7) when snd_sel = "00" else
             snd_cnt(8) when snd_sel = "01" else
             snd_cnt(6) when snd_sel = "10" else
             snd_cnt(9);

end architecture rtl;
