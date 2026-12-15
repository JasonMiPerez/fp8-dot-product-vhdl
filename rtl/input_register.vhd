-- =============================================================
-- input_register.vhd
-- FP8 E4M3 Adder -- CSC 342 Midterm Project
-- Part C: 8-bit register for storing input operands
--
-- Rising-edge triggered D flip-flop register, 8 bits wide.
-- Both input operands A and B each get their own instance.
-- Active-high synchronous reset clears the register to 0x00.
-- =============================================================

library ieee;
use ieee.std_logic_1164.all;

entity input_register is
    port (
        clk      : in  std_logic;                     -- clock
        reset    : in  std_logic;                     -- synchronous reset (active high)
        data_in  : in  std_logic_vector(7 downto 0);  -- 8-bit FP8 input operand
        data_out : out std_logic_vector(7 downto 0)   -- registered output
    );
end input_register;

architecture behavioral of input_register is
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                data_out <= (others => '0');  -- clear register
            else
                data_out <= data_in;          -- capture input on rising edge
            end if;
        end if;
    end process;
end behavioral;
