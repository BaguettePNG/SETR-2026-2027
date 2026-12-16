library ieee;
use ieee.std_logic_1164.all;

entity Interface is
    port (
        CLK          : in    std_logic;
        nRST         : in    std_logic;
        DBus         : inout std_logic_vector(15 downto 0);
        Addr         : in    std_logic_vector(1 downto 0);
        nAS          : in    std_logic;
        RnW          : in    std_logic;
        nBE0         : in    std_logic;
        nBE1         : in    std_logic;
        nCS_I2C      : in    std_logic;
        DataReceived : in    std_logic_vector(7 downto 0);
        Status       : in    std_logic_vector(15 downto 0);
        IT_I2C       : in    std_logic;
        DataReq      : out   std_logic;
        ReqType      : out   std_logic;
        DataToSend   : out   std_logic_vector(7 downto 0);
        Config       : out   std_logic_vector(15 downto 0);
        nIT_I2C      : out   std_logic
    );
end entity Interface;

architecture RTL of Interface is

    signal reg_config  : std_logic_vector(15 downto 0);
    signal reg_data_tx : std_logic_vector(7 downto 0);
    signal read_data   : std_logic_vector(15 downto 0);
    signal bus_en      : boolean;
    signal read_en     : boolean;

begin

    bus_en     <= (nCS_I2C = '0') and (nAS = '0');
    read_en    <= bus_en and (RnW = '1');
    Config     <= reg_config;
    DataToSend <= reg_data_tx;

    with Addr select
        read_data <= reg_config                  when "00",
                     x"000" & Status(3 downto 0) when "01",
                     x"00"  & DataReceived       when "10",
                     x"00"  & reg_data_tx        when others;

    DBus(7 downto 0)  <= read_data(7 downto 0)  when (read_en and (nBE0 = '0')) else (others => 'Z');
    DBus(15 downto 8) <= read_data(15 downto 8) when (read_en and (nBE1 = '0')) else (others => 'Z');

    p_write : process (CLK, nRST)
    begin
        if nRST = '0' then
            reg_config  <= (others => '0');
            reg_data_tx <= (others => '0');
            DataReq     <= '0';
            ReqType     <= '0';
        elsif rising_edge(CLK) then
            DataReq <= '0';

            if bus_en and (RnW = '0') then
                case Addr is
                    when "00" =>
                        if nBE1 = '0' then
                            reg_config(15 downto 9) <= DBus(15 downto 9);
                        end if;
                        if nBE0 = '0' then
                            reg_config(6 downto 0) <= DBus(6 downto 0);
                        end if;

                    when "10" =>
                        ReqType <= '1';
                        DataReq <= '1';

                    when "11" =>
                        if nBE0 = '0' then
                            reg_data_tx <= DBus(7 downto 0);
                            ReqType     <= '0';
                            DataReq     <= '1';
                        end if;

                    when others =>
                        null;
                end case;
            end if;
        end if;
    end process p_write;

    p_it : process (CLK, nRST)
    begin
        if nRST = '0' then
            nIT_I2C <= '1';
        elsif rising_edge(CLK) then
            if IT_I2C = '1' then
                nIT_I2C <= '0';
            elsif read_en and (Addr = "01") then
                nIT_I2C <= '1';
            end if;
        end if;
    end process p_it;

end architecture RTL;