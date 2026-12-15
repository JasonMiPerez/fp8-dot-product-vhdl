library ieee;
use ieee.std_logic_1164.all;

entity output_register_16 is
    port (
        clk      : in  std_logic;
        reset    : in  std_logic;
        data_in  : in  std_logic_vector(15 downto 0);
        data_out : out std_logic_vector(15 downto 0)
    );
end output_register_16;

architecture behavioral of output_register_16 is
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                data_out <= (others => '0');
            else
                data_out <= data_in;
            end if;
        end if;
    end process;
end behavioral;
