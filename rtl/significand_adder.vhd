-- =============================================================
-- significand_adder.vhd
-- FP8 E4M3 Adder -- CSC 342 Midterm Project
--
-- This is the "Big ALU" from Figure 3.15.
-- Adds or subtracts the two aligned significands.
--
-- Sign logic:
--   Same signs  → add magnitudes, keep sign
--   Diff signs  → subtract smaller from larger, keep sign of
--                 whichever has greater magnitude
--
-- The 9-bit output captures any carry/overflow from addition.
-- =============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity significand_adder is
    port (
        sig_large  : in  std_logic_vector(7 downto 0);  -- larger mag significand
        sig_small  : in  std_logic_vector(7 downto 0);  -- smaller (aligned) sig
        sign_large : in  std_logic;                      -- sign of larger operand
        sign_small : in  std_logic;                      -- sign of smaller operand
        sum        : out std_logic_vector(8 downto 0);  -- 9-bit result (captures carry)
        sign_out   : out std_logic                       -- sign of the result
    );
end significand_adder;

architecture behavioral of significand_adder is
begin
    process(sig_large, sig_small, sign_large, sign_small)
        variable a      : unsigned(8 downto 0);
        variable b      : unsigned(8 downto 0);
        variable result : unsigned(8 downto 0);
    begin
        -- Zero-extend to 9 bits for safe arithmetic
        a := unsigned('0' & sig_large);
        b := unsigned('0' & sig_small);

        if sign_large = sign_small then
            -- -------------------------------------------------------
            -- Same sign: add magnitudes, result sign = either sign
            -- -------------------------------------------------------
            result   := a + b;
            sign_out <= sign_large;
        else
            -- -------------------------------------------------------
            -- Different signs: subtract, result sign = sign of the
            -- operand with the LARGER magnitude
            -- NOTE: when exponents were equal, sig_small may actually
            -- be larger in magnitude, so we compare and swap signs.
            -- -------------------------------------------------------
            if a >= b then
                result   := a - b;
                sign_out <= sign_large;
            else
                result   := b - a;
                sign_out <= sign_small;  -- smaller operand was actually bigger
            end if;
        end if;

        sum <= std_logic_vector(result);
    end process;
end behavioral;
