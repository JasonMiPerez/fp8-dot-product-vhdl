-- dot_product_tb.vhd
-- Testbench for dot_product: X1*Y1 + X2*Y2 + X3*Y3 + X4*Y4
-- Inputs: FP8 E4M3  |  Output: FP16 E5M10
-- Four-example testbench; compile with VHDL-2008.
--
-- Pipeline latency: four capture edges (input edge n to output edge n+3).
--   Cycle 1: R1, R2 registers latch r1_in, r2_in
--   Cycle 2: fp8_multiplier input regs latch X1..X4, Y1..Y4
--   Cycle 3: fp8_multiplier output regs latch products P1..P4
--   Cycle 4: output register latches DOTPR = XY12 + XY34
--
-- R1 layout: X4[31:24] | X3[23:16] | X2[15:8] | X1[7:0]
-- R2 layout: Y4[31:24] | Y3[23:16] | Y2[15:8] | Y1[7:0]
--
-- FP8 E4M3 (bias=7) encodings used:
--   0.0  = 0x00   1.0  = 0x38   2.0  = 0x40
--   3.0  = 0x44   4.0  = 0x48  -1.0  = 0xB8
--  -3.0  = 0xC4  -1.0  = 0xB8
--
-- FP16 E5M10 expected results (bias=15):
--   1.0  = 0x3C00   2.0  = 0x4000   16.0 = 0x4C00
--  30.0  = 0x4F80  -4.0  = 0xC400

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dot_product_tb is
end dot_product_tb;

architecture sim of dot_product_tb is

    component dot_product is
        port (
            clk      : in  std_logic;
            reset    : in  std_logic;
            r1_in    : in  std_logic_vector(31 downto 0);
            r2_in    : in  std_logic_vector(31 downto 0);
            dotpr_out: out std_logic_vector(15 downto 0);
            pos_inf  : out std_logic;
            neg_inf  : out std_logic;
            nan_out  : out std_logic
        );
    end component;

    signal clk      : std_logic := '0';
    signal reset    : std_logic := '1';
    signal r1_in    : std_logic_vector(31 downto 0) := (others => '0');
    signal r2_in    : std_logic_vector(31 downto 0) := (others => '0');
    signal dotpr_out: std_logic_vector(15 downto 0);
    signal pos_inf  : std_logic;
    signal neg_inf  : std_logic;
    signal nan_out  : std_logic;

    constant CLK_PERIOD : time := 20 ns;

    function slv16_to_hex(slv : std_logic_vector(15 downto 0)) return string is
        variable s : string(1 to 4);
        variable n : integer;
        constant h : string(1 to 16) := "0123456789ABCDEF";
    begin
        n := to_integer(unsigned(slv(15 downto 12))); s(1) := h(n+1);
        n := to_integer(unsigned(slv(11 downto  8))); s(2) := h(n+1);
        n := to_integer(unsigned(slv( 7 downto  4))); s(3) := h(n+1);
        n := to_integer(unsigned(slv( 3 downto  0))); s(4) := h(n+1);
        return s;
    end function;

begin

    DUT : dot_product port map (
        clk=>clk, reset=>reset,
        r1_in=>r1_in, r2_in=>r2_in,
        dotpr_out=>dotpr_out,
        pos_inf=>pos_inf, neg_inf=>neg_inf, nan_out=>nan_out
    );

    CLK_GEN : process
    begin
        clk <= '0'; wait for CLK_PERIOD/2;
        clk <= '1'; wait for CLK_PERIOD/2;
    end process;

    STIM : process
    begin
        -- ── Reset ──────────────────────────────────────────────────────
        reset <= '1';
        r1_in <= x"00000000";
        r2_in <= x"00000000";
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        reset <= '0';

        -- ══════════════════════════════════════════════════════════════
        -- TEST 1: [1.0, 2.0, 3.0, 4.0] · [1.0, 2.0, 3.0, 4.0]
        --
        -- R1 = X4|X3|X2|X1 = 0x48|0x44|0x40|0x38
        --    X1=1.0(0x38), X2=2.0(0x40), X3=3.0(0x44), X4=4.0(0x48)
        -- R2 = Y4|Y3|Y2|Y1 = same
        --
        -- Products (parallel):
        --   P1 = 1.0 x 1.0 = 1.0  (0x3C00)
        --   P2 = 2.0 x 2.0 = 4.0  (0x4400)
        --   P3 = 3.0 x 3.0 = 9.0  (0x4880)
        --   P4 = 4.0 x 4.0 = 16.0 (0x4C00)
        --
        -- Tree additions:
        --   XY12 = P1 + P2 = 1.0 + 4.0  = 5.0  (0x4500)
        --   XY34 = P3 + P4 = 9.0 + 16.0 = 25.0 (0x4E40)
        --   DOTPR = XY12 + XY34 = 5.0 + 25.0 = 30.0
        --
        -- Expected: 0x4F80 (FP16 30.0)
        -- ══════════════════════════════════════════════════════════════
        r1_in <= x"48444038";   -- X4=4.0 | X3=3.0 | X2=2.0 | X1=1.0
        r2_in <= x"48444038";   -- Y4=4.0 | Y3=3.0 | Y2=2.0 | Y1=1.0
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait for 1 ns;

        assert dotpr_out = x"4F80"
            report "TEST 1 FAIL: [1,2,3,4].[1,2,3,4] expected 0x4F80 got 0x" &
                   slv16_to_hex(dotpr_out) severity error;
        assert pos_inf = '0' report "TEST 1 FAIL: unexpected +Inf" severity error;
        assert nan_out = '0' report "TEST 1 FAIL: unexpected NaN"  severity error;
        report "TEST 1: [1,2,3,4].[1,2,3,4]       = 0x" & slv16_to_hex(dotpr_out) &
               "  (exp 0x4F80 = 30.0)";

        -- ══════════════════════════════════════════════════════════════
        -- TEST 2: [2.0, 2.0, 2.0, 2.0] · [2.0, 2.0, 2.0, 2.0]
        --
        -- R1 = R2 = 0x40404040
        --
        -- Products (all identical, parallel):
        --   P1=P2=P3=P4 = 2.0 x 2.0 = 4.0 (0x4400)
        --
        -- Tree:
        --   XY12 = 4.0 + 4.0 = 8.0  (0x4800, carry norm: exp++)
        --   XY34 = 4.0 + 4.0 = 8.0  (0x4800)
        --   DOTPR = 8.0 + 8.0 = 16.0 (0x4C00, carry norm: exp++)
        --
        -- Expected: 0x4C00 (FP16 16.0)
        -- ══════════════════════════════════════════════════════════════
        r1_in <= x"40404040";   -- X1=X2=X3=X4=2.0
        r2_in <= x"40404040";   -- Y1=Y2=Y3=Y4=2.0
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait for 1 ns;

        assert dotpr_out = x"4C00"
            report "TEST 2 FAIL: [2,2,2,2].[2,2,2,2] expected 0x4C00 got 0x" &
                   slv16_to_hex(dotpr_out) severity error;
        report "TEST 2: [2,2,2,2].[2,2,2,2]         = 0x" & slv16_to_hex(dotpr_out) &
               "  (exp 0x4C00 = 16.0)";

        -- ══════════════════════════════════════════════════════════════
        -- TEST 3: [-1.0, 2.0, -3.0, 4.0] · [1.0, 1.0, 1.0, 1.0]
        --
        -- R1 = X4|X3|X2|X1 = 0x48|0xC4|0x40|0xB8
        --    X1=-1.0(0xB8), X2=2.0(0x40), X3=-3.0(0xC4), X4=4.0(0x48)
        -- R2 = 0x38383838
        --
        -- Products (parallel):
        --   P1 = -1.0 x 1.0 = -1.0  (0xBC00)
        --   P2 =  2.0 x 1.0 =  2.0  (0x4000)
        --   P3 = -3.0 x 1.0 = -3.0  (0xC200)
        --   P4 =  4.0 x 1.0 =  4.0  (0x4400)
        --
        -- Tree (exercises FP16 subtraction path):
        --   XY12 = -1.0 + 2.0 =  1.0 (subtraction, left-shift normalize)
        --   XY34 = -3.0 + 4.0 =  1.0 (subtraction, left-shift normalize)
        --   DOTPR = 1.0 + 1.0 = 2.0
        --
        -- Expected: 0x4000 (FP16 2.0)
        -- ══════════════════════════════════════════════════════════════
        r1_in <= x"48C440B8";   -- X4=4.0 | X3=-3.0 | X2=2.0 | X1=-1.0
        r2_in <= x"38383838";   -- Y1=Y2=Y3=Y4=1.0
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait for 1 ns;

        assert dotpr_out = x"4000"
            report "TEST 3 FAIL: [-1,2,-3,4].[1,1,1,1] expected 0x4000 got 0x" &
                   slv16_to_hex(dotpr_out) severity error;
        report "TEST 3: [-1,2,-3,4].[1,1,1,1]       = 0x" & slv16_to_hex(dotpr_out) &
               "  (exp 0x4000 = 2.0)";

        -- ══════════════════════════════════════════════════════════════
        -- TEST 4: [1.0, 1.0, 1.0, 1.0] · [-1.0, -1.0, -1.0, -1.0]
        --
        -- R1 = 0x38383838  (X1=X2=X3=X4=1.0)
        -- R2 = 0xB8B8B8B8  (Y1=Y2=Y3=Y4=-1.0)
        --
        -- Products (all identical, parallel):
        --   P1=P2=P3=P4 = 1.0 x (-1.0) = -1.0  (0xBC00)
        --
        -- Tree (all same-sign additions, negative accumulation):
        --   XY12 = -1.0 + (-1.0) = -2.0  (carry norm: exp++)
        --   XY34 = -1.0 + (-1.0) = -2.0
        --   DOTPR = -2.0 + (-2.0) = -4.0  (carry norm: exp++)
        --
        -- Expected: 0xC400 (FP16 -4.0), neg_inf stays 0
        -- ══════════════════════════════════════════════════════════════
        r1_in <= x"38383838";   -- X1=X2=X3=X4=1.0
        r2_in <= x"B8B8B8B8";   -- Y1=Y2=Y3=Y4=-1.0
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait for 1 ns;

        assert dotpr_out = x"C400"
            report "TEST 4 FAIL: [1,1,1,1].[-1,-1,-1,-1] expected 0xC400 got 0x" &
                   slv16_to_hex(dotpr_out) severity error;
        assert neg_inf = '0' report "TEST 4 FAIL: unexpected -Inf" severity error;
        assert nan_out = '0' report "TEST 4 FAIL: unexpected NaN"  severity error;
        report "TEST 4: [1,1,1,1].[-1,-1,-1,-1]    = 0x" & slv16_to_hex(dotpr_out) &
               "  (exp 0xC400 = -4.0)";

        report "================================================";
        report "All 4 dot product test cases complete.";
        report "Inputs:  FP8 E4M3 (8-bit, stored in 32-bit R1/R2)";
        report "Output:  FP16 E5M10 (binary16 encoding)";
        report "================================================";
        std.env.stop;
        wait;
    end process;

end sim;
