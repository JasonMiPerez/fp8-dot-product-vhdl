-- mantissa_multiplier.vhd
-- Multiplies two 4-bit unsigned significands (implicit leading 1 already prepended)
-- via shift-and-add, instantiating significand_adder three times.
--
-- sig_a, sig_b : 4-bit values in range [8,15]  (1.000 to 1.111)
-- product      : 8-bit result  in range [64,225] (1.000000 to 11.100001)
--
-- Shift-and-add:
--   pp[i] = sig_a shifted left i  when sig_b[i]='1',  else 0
--   product = pp0 + pp1 + pp2 + pp3   (3 chained adder instances)
--
-- significand_adder is reused from the FP8 adder design.
-- Both sign inputs are tied to '0' so it always adds magnitudes.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mantissa_multiplier is
    port (
        sig_a   : in  std_logic_vector(3 downto 0);
        sig_b   : in  std_logic_vector(3 downto 0);
        product : out std_logic_vector(7 downto 0)
    );
end mantissa_multiplier;

architecture structural of mantissa_multiplier is

    component significand_adder is
        port (
            sig_large  : in  std_logic_vector(7 downto 0);
            sig_small  : in  std_logic_vector(7 downto 0);
            sign_large : in  std_logic;
            sign_small : in  std_logic;
            sum        : out std_logic_vector(8 downto 0);
            sign_out   : out std_logic
        );
    end component;

    -- Partial products (8-bit zero-extended and shifted)
    -- pp0 = sig_a x 1  = "0000" & sig_a
    -- pp1 = sig_a x 2  = "000"  & sig_a & "0"
    -- pp2 = sig_a x 4  = "00"   & sig_a & "00"
    -- pp3 = sig_a x 8  = "0"    & sig_a & "000"
    signal pp0 : std_logic_vector(7 downto 0);
    signal pp1 : std_logic_vector(7 downto 0);
    signal pp2 : std_logic_vector(7 downto 0);
    signal pp3 : std_logic_vector(7 downto 0);

    -- Intermediate sums from adder chain
    -- Max values: sum1<=45, sum2<=105, sum3<=225 — all fit in 8 bits, carry never set
    signal sum1 : std_logic_vector(8 downto 0);
    signal sum2 : std_logic_vector(8 downto 0);
    signal sum3 : std_logic_vector(8 downto 0);

begin

    -- Compute partial products combinatorially
    pp0 <= ("0000" & sig_a)        when sig_b(0) = '1' else x"00";
    pp1 <= ("000"  & sig_a & "0")  when sig_b(1) = '1' else x"00";
    pp2 <= ("00"   & sig_a & "00") when sig_b(2) = '1' else x"00";
    pp3 <= ("0"    & sig_a & "000")when sig_b(3) = '1' else x"00";

    -- Stage 1: pp0 + pp1
    U1 : significand_adder port map (
        sig_large  => pp1,
        sig_small  => pp0,
        sign_large => '0',
        sign_small => '0',
        sum        => sum1,
        sign_out   => open
    );

    -- Stage 2: sum1 + pp2
    U2 : significand_adder port map (
        sig_large  => pp2,
        sig_small  => sum1(7 downto 0),
        sign_large => '0',
        sign_small => '0',
        sum        => sum2,
        sign_out   => open
    );

    -- Stage 3: sum2 + pp3
    U3 : significand_adder port map (
        sig_large  => pp3,
        sig_small  => sum2(7 downto 0),
        sign_large => '0',
        sign_small => '0',
        sum        => sum3,
        sign_out   => open
    );

    product <= sum3(7 downto 0);

end structural;
