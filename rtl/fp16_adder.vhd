-- fp16_adder.vhd
-- Purely combinational FP16 E5M10 adder (no registers).
-- Used three times in the dot product tree structure:
--   Level 1 (parallel): XY12 = P1 + P2,  XY34 = P3 + P4
--   Level 2:            DOTPR = XY12 + XY34
--
-- FP16 E5M10 format (IEEE 754 Half Precision):
--   bit15=S | bits14:10=E(5 bits, bias=15) | bits9:0=M(10 bits)
--   Value = (-1)^S x 2^(E-15) x 1.M
--   Special: E=11111,M=0 -> +-Inf;  E=11111,M/=0 -> NaN
--
-- Internal 18-bit significand format used during computation:
--   bit17 = 0 (padding)
--   bit16 = 1 (implicit leading 1)
--   bits15:6 = mantissa (10 bits)
--   bits5:0  = guard bits (6 bits, initially zero)
--
-- Algorithm (same 5-step Figure 3.15 approach as FP8 adder):
--   1. Compare exponents, identify larger and shift difference
--   2. Align smaller significand (shift right by exponent diff)
--   3. Add or subtract significands based on signs
--   4. Normalize (carry: shift right + exp++, leading zeros: shift left + exp--)
--   5. Truncate to 10 mantissa bits (no rounding for simplicity)
-- Portfolio revision: exponent-zero inputs/results flush to zero (no gradual underflow).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fp16_adder is
    port (
        a_in   : in  std_logic_vector(15 downto 0);
        b_in   : in  std_logic_vector(15 downto 0);
        result : out std_logic_vector(15 downto 0)
    );
end fp16_adder;

architecture behavioral of fp16_adder is
begin
    process(a_in, b_in)
        variable sa, sb     : std_logic;
        variable ea, eb     : unsigned(4 downto 0);
        variable ma, mb     : unsigned(9 downto 0);
        variable sig_a, sig_b   : unsigned(17 downto 0);
        variable sig_l, sig_s   : unsigned(17 downto 0);
        variable sign_l, sign_s : std_logic;
        variable exp_l          : integer;
        variable diff           : integer;
        variable sum            : unsigned(17 downto 0);
        variable sign_r         : std_logic;
        variable exp_r          : integer;
        variable res            : std_logic_vector(15 downto 0);
        variable i              : integer;
    begin
        -- ── Extract FP16 fields ───────────────────────────────────────
        sa := a_in(15);
        ea := unsigned(a_in(14 downto 10));
        ma := unsigned(a_in(9 downto 0));
        sb := b_in(15);
        eb := unsigned(b_in(14 downto 10));
        mb := unsigned(b_in(9 downto 0));

        -- ── Build 18-bit internal significands ───────────────────────
        -- "01" & M & "000000" :  0_1_mmmmmmmmmm_000000
        sig_a := unsigned("01" & std_logic_vector(ma) & "000000");
        sig_b := unsigned("01" & std_logic_vector(mb) & "000000");

        -- ── Defaults ─────────────────────────────────────────────────
        res    := (others => '0');
        sign_r := '0';
        exp_r  := 0;
        sum    := (others => '0');

        -- ── Special case priority chain ───────────────────────────────
        if (ea = "11111" and ma /= 0) or (eb = "11111" and mb /= 0) then
            -- NaN input -> NaN output
            res := "0111111111111111";

        elsif ea = "11111" and eb = "11111" then
            -- Both infinity
            if sa = sb then
                res := sa & "11111" & "0000000000";  -- same sign -> Inf
            else
                res := "0111111111111111";             -- +Inf + -Inf = NaN
            end if;

        elsif ea = "11111" then
            res := a_in;                              -- A is Inf, pass through

        elsif eb = "11111" then
            res := b_in;                              -- B is Inf, pass through

        elsif ea = 0 and eb = 0 then
            res := (others => '0');

        elsif ea = 0 then
            res := b_in;                              -- A is zero

        elsif eb = 0 then
            res := a_in;                              -- B is zero

        else
            -- ── Step 1: Identify larger exponent ─────────────────────
            if ea >= eb then
                sig_l  := sig_a;  sign_l := sa;  exp_l := to_integer(ea);
                sig_s  := sig_b;  sign_s := sb;
                diff   := to_integer(ea - eb);
            else
                sig_l  := sig_b;  sign_l := sb;  exp_l := to_integer(eb);
                sig_s  := sig_a;  sign_s := sa;
                diff   := to_integer(eb - ea);
            end if;

            -- ── Step 2: Align smaller significand ────────────────────
            if diff >= 18 then
                sig_s := (others => '0');
            else
                sig_s := shift_right(sig_s, diff);
            end if;

            exp_r := exp_l;

            -- ── Step 3: Add or subtract ───────────────────────────────
            if sign_l = sign_s then
                -- Same sign: add magnitudes
                sum    := sig_l + sig_s;
                sign_r := sign_l;
            else
                -- Different signs: subtract smaller from larger
                if sig_l >= sig_s then
                    sum    := sig_l - sig_s;
                    sign_r := sign_l;
                else
                    sum    := sig_s - sig_l;
                    sign_r := sign_s;
                end if;
            end if;

            -- ── Step 4: Normalize ─────────────────────────────────────
            if sum = 0 then
                res := (others => '0');

            else
                if sum(17) = '1' then
                    -- Carry out of bit 17: shift right 1, exponent++
                    -- (both significands had bit16=1; max sum has bit17=1)
                    sum   := shift_right(sum, 1);
                    exp_r := exp_r + 1;
                else
                    -- No carry: left-shift until implicit 1 is at bit 16
                    -- (subtraction may have produced leading zeros)
                    for i in 1 to 16 loop
                        if sum(16) = '0' and exp_r > 0 then
                            sum   := shift_left(sum, 1);
                            exp_r := exp_r - 1;
                        end if;
                    end loop;
                end if;

                -- ── Overflow / assemble result ────────────────────────
                if exp_r >= 31 then
                    -- Exponent overflow -> Infinity
                    res := sign_r & "11111" & "0000000000";
                elsif exp_r <= 0 then
                    -- Underflow -> zero
                    res := (others => '0');
                else
                    -- ── Step 5: Extract 10-bit mantissa (truncate) ────
                    -- Mantissa = bits 15:6 of normalized sum
                    res := sign_r
                           & std_logic_vector(to_unsigned(exp_r, 5))
                           & std_logic_vector(sum(15 downto 6));
                end if;
            end if;
        end if;

        result <= res;
    end process;
end behavioral;
