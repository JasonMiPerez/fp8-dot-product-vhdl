-- fp8_multiplier.vhd
-- FP8 E4M3 x FP8 E4M3 -> FP16 E5M10 (IEEE 754 Half Precision)
--
-- Input  FP8 E4M3:  bit7=S | bits6:3=E(4 bits, bias=7)  | bits2:0=M(3 bits)
-- Output FP16 E5M10: bit15=S| bits14:10=E(5 bits, bias=15)| bits9:0=M(10 bits)
--
-- Algorithm:
--   result_sign     = S_A XOR S_B
--   result_exp_fp16 = E_A + E_B - 14 + 15 = E_A + E_B + 1
--   result_sig      = (1.M_A) x (1.M_B) via mantissa_multiplier
--   Normalize:  if product[7]='1' shift right 1, exp++
--   Special:    Zero, Inf, NaN, Inf x 0 = NaN
--   Portfolio revision: exponent-zero inputs flush to zero; flags follow registered output.
--
-- Components reused from FP8 adder design:
--   significand_adder.vhd  (inside mantissa_multiplier)
--   input_register.vhd     (two instances, same as adder)
-- New components:
--   output_register_16.vhd (16-bit version of adder output_register)
--   mantissa_multiplier.vhd
--   flag_detector_16.vhd
--
-- Pipeline: 2 clock cycles (input register + output register)

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fp8_multiplier is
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
end fp8_multiplier;

architecture structural of fp8_multiplier is

    component input_register is
        port (
            clk      : in  std_logic;
            reset    : in  std_logic;
            data_in  : in  std_logic_vector(7 downto 0);
            data_out : out std_logic_vector(7 downto 0)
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

    component mantissa_multiplier is
        port (
            sig_a   : in  std_logic_vector(3 downto 0);
            sig_b   : in  std_logic_vector(3 downto 0);
            product : out std_logic_vector(7 downto 0)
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

    -- Registered operands (captured by input registers on rising edge)
    signal ra_out : std_logic_vector(7 downto 0);
    signal rb_out : std_logic_vector(7 downto 0);

    -- FP8 E4M3 extracted fields
    signal sign_a  : std_logic;
    signal sign_b  : std_logic;
    signal exp_a   : std_logic_vector(3 downto 0);
    signal exp_b   : std_logic_vector(3 downto 0);
    signal mant_a  : std_logic_vector(2 downto 0);
    signal mant_b  : std_logic_vector(2 downto 0);

    -- Special case flags
    signal a_is_zero : std_logic;
    signal b_is_zero : std_logic;
    signal a_is_nan  : std_logic;
    signal b_is_nan  : std_logic;
    signal a_is_inf  : std_logic;
    signal b_is_inf  : std_logic;

    -- Multiplication intermediates
    signal sign_result : std_logic;
    signal exp_sum     : unsigned(5 downto 0);  -- E_A + E_B + 1, max = 29
    signal sig_a_4     : std_logic_vector(3 downto 0); -- "1" & M_A
    signal sig_b_4     : std_logic_vector(3 downto 0); -- "1" & M_B
    signal product_8   : std_logic_vector(7 downto 0); -- 8-bit significand product

    -- Final result before output register
    signal result_pre_reg : std_logic_vector(15 downto 0);

begin

    -- ── Input registers (Part C — reused from adder design) ──────────
    U_REGA : input_register port map (
        clk      => clk,
        reset    => reset,
        data_in  => a_in,
        data_out => ra_out
    );

    U_REGB : input_register port map (
        clk      => clk,
        reset    => reset,
        data_in  => b_in,
        data_out => rb_out
    );

    -- ── Extract FP8 E4M3 fields ───────────────────────────────────────
    sign_a <= ra_out(7);
    exp_a  <= ra_out(6 downto 3);
    mant_a <= ra_out(2 downto 0);

    sign_b <= rb_out(7);
    exp_b  <= rb_out(6 downto 3);
    mant_b <= rb_out(2 downto 0);

    -- ── Special case detection ────────────────────────────────────────
    a_is_zero <= '1' when exp_a = "0000" else '0';
    b_is_zero <= '1' when exp_b = "0000" else '0';
    a_is_nan  <= '1' when exp_a = "1111" and mant_a /= "000" else '0';
    b_is_nan  <= '1' when exp_b = "1111" and mant_b /= "000" else '0';
    a_is_inf  <= '1' when exp_a = "1111" and mant_a =  "000" else '0';
    b_is_inf  <= '1' when exp_b = "1111" and mant_b =  "000" else '0';

    -- ── Result sign: XOR of input signs ──────────────────────────────
    sign_result <= sign_a xor sign_b;

    -- ── Result exponent (FP16 biased) ─────────────────────────────────
    -- Derivation:
    --   result_exp_unbiased = (E_A - 7) + (E_B - 7) = E_A + E_B - 14
    --   result_exp_fp16     = (E_A + E_B - 14) + 15 = E_A + E_B + 1
    -- Use resize() to zero-extend to 6 bits before adding — avoids
    -- the VHDL-2002 type ambiguity of mixing string literals with unsigned
    exp_sum <= resize(unsigned(exp_a), 6) + resize(unsigned(exp_b), 6) + 1;

    -- ── 4-bit significands with implicit leading 1 ────────────────────
    sig_a_4 <= '1' & mant_a;
    sig_b_4 <= '1' & mant_b;

    -- ── Significand multiplication ─────────────────────────────────────
    -- Uses mantissa_multiplier which chains 3 x significand_adder
    U_MULT : mantissa_multiplier port map (
        sig_a   => sig_a_4,
        sig_b   => sig_b_4,
        product => product_8
    );

    -- ── Normalize, assemble FP16 result, handle special cases ─────────
    --
    -- product_8 is in [64,225] = [01000000, 11100001]:
    --
    --   product_8[7]=0  (01XXXXXX):
    --     Implicit 1 at bit 6, fractional = bits 5:0  (6 bits)
    --     FP16 mantissa = bits5:0 & "0000"  (6 + 4 = 10 bits)
    --     Exponent unchanged
    --
    --   product_8[7]=1  (1XXXXXXX):
    --     Carry — implicit 1 at bit 7, fractional = bits 6:0  (7 bits)
    --     FP16 mantissa = bits6:0 & "000"  (7 + 3 = 10 bits)
    --     Exponent + 1
    --
    -- FP16 has 10 mantissa bits; product gives 6 or 7 fractional bits
    -- which fit exactly with zero-padding (no rounding loss).
    process(product_8, exp_sum, sign_result,
            a_is_zero, b_is_zero, a_is_nan, b_is_nan, a_is_inf, b_is_inf)
        variable exp_v  : unsigned(5 downto 0);
        variable mant_v : std_logic_vector(9 downto 0);
    begin
        exp_v := exp_sum;

        if product_8(7) = '1' then
            mant_v := product_8(6 downto 0) & "000";  -- 7 + 3 = 10 bits
            exp_v  := exp_v + 1;
        else
            mant_v := product_8(5 downto 0) & "0000"; -- 6 + 4 = 10 bits
        end if;

        -- Special case priority
        if a_is_nan = '1' or b_is_nan = '1' then
            result_pre_reg <= "0111111111111111";  -- NaN

        elsif (a_is_inf = '1' and b_is_zero = '1') or
              (a_is_zero = '1' and b_is_inf = '1') then
            result_pre_reg <= "0111111111111111";  -- Inf x 0 = NaN

        elsif a_is_inf = '1' or b_is_inf = '1' then
            result_pre_reg <= sign_result & "11111" & "0000000000";  -- ±Inf

        elsif a_is_zero = '1' or b_is_zero = '1' then
            result_pre_reg <= (others => '0');  -- zero

        elsif exp_v(5) = '1' or exp_v(4 downto 0) = "11111" then
            -- Overflow: exp >= 31 (reserved in FP16 for Inf/NaN)
            -- Not reachable with normal E4M3 inputs (max = 14+14+1+1 = 30)
            -- but included for robustness
            result_pre_reg <= sign_result & "11111" & "0000000000";

        else
            result_pre_reg <= sign_result
                              & std_logic_vector(exp_v(4 downto 0))
                              & mant_v;
        end if;
    end process;

    -- ── Output register (Part D — 16-bit version for FP16 result) ────
    U_REGOUT : output_register_16 port map (
        clk      => clk,
        reset    => reset,
        data_in  => result_pre_reg,
        data_out => result
    );

    -- ── Flag detection on FP16 result ─────────────────────────────────
    U_FLAGS : flag_detector_16 port map (
        result  => result,
        pos_inf => pos_inf,
        neg_inf => neg_inf,
        nan     => nan_out
    );

end structural;
