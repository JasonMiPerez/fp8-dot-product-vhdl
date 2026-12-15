-- dot_product.vhd
-- FP8 E4M3 Parallel Dot Product: X1*Y1 + X2*Y2 + X3*Y3 + X4*Y4
-- Output: FP16 E5M10 (IEEE 754 Half Precision)
--
-- PART 2 — Input registers R1 and R2:
--   R1 (r1_in, 32 bits): X4[31:24] | X3[23:16] | X2[15:8] | X1[7:0]
--   R2 (r2_in, 32 bits): Y4[31:24] | Y3[23:16] | Y2[15:8] | Y1[7:0]
--   Both registered on rising clock edge.
--
-- PART 3 — Parallel multiplications (4 concurrent fp8_multiplier instances):
--   P1 = X1 x Y1,  P2 = X2 x Y2,  P3 = X3 x Y3,  P4 = X4 x Y4
--   All produce FP16 E5M10 results. All run simultaneously (structural).
--
-- PART 4 — Tree adder structure (3 concurrent fp16_adder instances):
--   Level 1 (parallel): XY12 = P1 + P2
--                       XY34 = P3 + P4
--   Level 2:            DOTPR = XY12 + XY34
--   fp16_adder is purely combinational (no internal registers).
--
-- Pipeline:
--   Cycle 1: R1, R2 registers latch r1_in, r2_in
--   Cycle 2: fp8_multiplier input registers latch X1..X4, Y1..Y4 from R1, R2
--   Cycle 3: fp8_multiplier output registers latch products P1..P4
--            fp16_adder tree computes XY12, XY34, DOTPR combinationally
--   Cycle 4: Output register latches final DOTPR
--   Four capture edges: inputs captured at edge n appear at edge n+3.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dot_product is
    port (
        clk      : in  std_logic;
        reset    : in  std_logic;
        r1_in    : in  std_logic_vector(31 downto 0);   -- X4|X3|X2|X1 (FP8 E4M3)
        r2_in    : in  std_logic_vector(31 downto 0);   -- Y4|Y3|Y2|Y1 (FP8 E4M3)
        dotpr_out: out std_logic_vector(15 downto 0);   -- FP16 dot product
        pos_inf  : out std_logic;
        neg_inf  : out std_logic;
        nan_out  : out std_logic
    );
end dot_product;

architecture structural of dot_product is

    component fp8_multiplier is
        port (
            clk     : in  std_logic;
            reset   : in  std_logic;
            a_in    : in  std_logic_vector(7 downto 0);
            b_in    : in  std_logic_vector(7 downto 0);
            result  : out std_logic_vector(15 downto 0);
            pos_inf : out std_logic;
            neg_inf : out std_logic;
            nan_out : out std_logic
        );
    end component;

    component fp16_adder is
        port (
            a_in   : in  std_logic_vector(15 downto 0);
            b_in   : in  std_logic_vector(15 downto 0);
            result : out std_logic_vector(15 downto 0)
        );
    end component;

    component output_register_16 is
        port (
            clk      : in  std_logic;
            reset    : in  std_logic;
            data_in  : in  std_logic_vector(15 downto 0);
            data_out : out std_logic_vector(15 downto 0)
        );
    end component;

    component flag_detector_16 is
        port (
            result  : in  std_logic_vector(15 downto 0);
            pos_inf : out std_logic;
            neg_inf : out std_logic;
            nan     : out std_logic
        );
    end component;

    -- ── PART 2: 32-bit operand registers R1 and R2 ───────────────────
    signal r1_reg : std_logic_vector(31 downto 0);
    signal r2_reg : std_logic_vector(31 downto 0);

    -- ── PART 3: Four parallel FP16 products ──────────────────────────
    signal p1, p2, p3, p4 : std_logic_vector(15 downto 0);

    -- ── PART 4: Tree adder intermediate and final sums ───────────────
    signal xy12  : std_logic_vector(15 downto 0);   -- P1 + P2
    signal xy34  : std_logic_vector(15 downto 0);   -- P3 + P4
    signal dotpr : std_logic_vector(15 downto 0);   -- XY12 + XY34

begin

    -- ── Register R1 and R2 on rising edge ────────────────────────────
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                r1_reg <= (others => '0');
                r2_reg <= (others => '0');
            else
                r1_reg <= r1_in;
                r2_reg <= r2_in;
            end if;
        end if;
    end process;

    -- ── PART 3: Parallel multiplications (4 concurrent instances) ────
    -- Each fp8_multiplier has its own 2-cycle internal pipeline.
    -- All four run simultaneously using concurrent port map statements.

    U_M1 : fp8_multiplier port map (
        clk     => clk,
        reset   => reset,
        a_in    => r1_reg(7  downto 0),    -- X1
        b_in    => r2_reg(7  downto 0),    -- Y1
        result  => p1,
        pos_inf => open,
        neg_inf => open,
        nan_out => open
    );

    U_M2 : fp8_multiplier port map (
        clk     => clk,
        reset   => reset,
        a_in    => r1_reg(15 downto 8),    -- X2
        b_in    => r2_reg(15 downto 8),    -- Y2
        result  => p2,
        pos_inf => open,
        neg_inf => open,
        nan_out => open
    );

    U_M3 : fp8_multiplier port map (
        clk     => clk,
        reset   => reset,
        a_in    => r1_reg(23 downto 16),   -- X3
        b_in    => r2_reg(23 downto 16),   -- Y3
        result  => p3,
        pos_inf => open,
        neg_inf => open,
        nan_out => open
    );

    U_M4 : fp8_multiplier port map (
        clk     => clk,
        reset   => reset,
        a_in    => r1_reg(31 downto 24),   -- X4
        b_in    => r2_reg(31 downto 24),   -- Y4
        result  => p4,
        pos_inf => open,
        neg_inf => open,
        nan_out => open
    );

    -- ── PART 4: Tree adder (parallel Level 1, then Level 2) ──────────
    -- Level 1 — both adders run in parallel (concurrent instantiation)

    U_ADD12 : fp16_adder port map (
        a_in   => p1,
        b_in   => p2,
        result => xy12
    );

    U_ADD34 : fp16_adder port map (
        a_in   => p3,
        b_in   => p4,
        result => xy34
    );

    -- Level 2 — final accumulation
    U_ADDOUT : fp16_adder port map (
        a_in   => xy12,
        b_in   => xy34,
        result => dotpr
    );

    -- ── Output register: stores DOTPR on rising edge ──────────────────
    U_OUTREG : output_register_16 port map (
        clk      => clk,
        reset    => reset,
        data_in  => dotpr,
        data_out => dotpr_out
    );

    -- ── Flag detection on registered DOTPR output ─────────────────────
    U_FLAGS : flag_detector_16 port map (
        result  => dotpr_out,
        pos_inf => pos_inf,
        neg_inf => neg_inf,
        nan     => nan_out
    );

end structural;
