-- Continuous-input scoreboard: a new vector every cycle, exactly four capture edges.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity stream_tb is end;
architecture test of stream_tb is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal x, y : std_logic_vector(31 downto 0) := (others => '0');
    signal result : std_logic_vector(15 downto 0);
    signal pi, ni, nan : std_logic;
begin
    clk <= not clk after 5 ns;
    dut : entity work.dot_product port map(clk, reset, x, y, result, pi, ni, nan);
    process
        file vectors : text open read_mode is "vectors.txt";
        variable row : line;
        variable vx, vy : std_logic_vector(31 downto 0);
        type queue_type is array(0 to 3) of std_logic_vector(15 downto 0);
        variable q : queue_type := (others => (others => '0'));
        variable expected : std_logic_vector(15 downto 0);
        variable count : natural := 0;
        variable pending : natural := 0;
        variable valid : boolean;
        procedure check_value(value : std_logic_vector(15 downto 0)) is
        begin
            assert result = value report "Vector " & integer'image(count) &
                " expected " & to_hstring(value) & " got " & to_hstring(result) severity failure;
            assert (pi = '1') = (value = x"7C00") report "+Inf flag mismatch" severity failure;
            assert (ni = '1') = (value = x"FC00") report "-Inf flag mismatch" severity failure;
            assert (nan = '1') = (value(14 downto 10) = "11111" and unsigned(value(9 downto 0)) /= 0)
                report "NaN flag mismatch" severity failure;
        end;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        assert result = x"0000" report "Synchronous reset failed" severity failure;
        wait until falling_edge(clk);
        reset <= '0';
        while not endfile(vectors) or pending > 0 loop
            valid := not endfile(vectors);
            if valid then
                readline(vectors, row);
                hread(row, vx); hread(row, vy); hread(row, expected);
                x <= vx; y <= vy;
            else
                x <= (others => '0'); y <= (others => '0');
                expected := (others => '0');
            end if;
            q(3) := q(2); q(2) := q(1); q(1) := q(0); q(0) := expected;
            wait until rising_edge(clk);
            wait for 1 ns;
            if count >= 3 then check_value(q(3)); end if;
            count := count + 1;
            if valid then pending := 3; else pending := pending - 1; end if;
            wait until falling_edge(clk);
        end loop;
        reset <= '1';
        wait until rising_edge(clk); wait for 1 ns;
        assert result = x"0000" and pi = '0' and ni = '0' and nan = '0'
            report "Reset did not flush output/flags" severity failure;
        report "Continuous four-capture-edge scoreboard passed " & integer'image(count - 3) & " vectors";
        std.env.stop;
        wait;
    end process;
end;
