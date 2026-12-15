-- flag_detector_16.vhd
-- Detects +Infinity, -Infinity, NaN in a 16-bit FP16 result.
--
-- FP16 bit layout:  bit15=S | bits14:10=E(5 bits) | bits9:0=M(10 bits)
-- +Inf:  E=11111, M=0000000000, S=0
-- -Inf:  E=11111, M=0000000000, S=1
-- NaN:   E=11111, M/=0000000000

library ieee;
use ieee.std_logic_1164.all;

entity flag_detector_16 is
    port (
        result  : in  std_logic_vector(15 downto 0);
        pos_inf : out std_logic;
        neg_inf : out std_logic;
        nan     : out std_logic
    );
end flag_detector_16;

architecture behavioral of flag_detector_16 is
    signal sign_bit   : std_logic;
    signal exp_field  : std_logic_vector(4 downto 0);
    signal mant_field : std_logic_vector(9 downto 0);
begin
    sign_bit   <= result(15);
    exp_field  <= result(14 downto 10);
    mant_field <= result(9  downto 0);

    process(sign_bit, exp_field, mant_field)
    begin
        pos_inf <= '0';
        neg_inf <= '0';
        nan     <= '0';

        if exp_field = "11111" then
            if mant_field /= "0000000000" then
                nan     <= '1';
            elsif sign_bit = '0' then
                pos_inf <= '1';
            else
                neg_inf <= '1';
            end if;
        end if;
    end process;
end behavioral;
