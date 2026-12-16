library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity EmissionReception is
    port (
        CLK          : in    std_logic;
        nRST         : in    std_logic;
        DataReq      : in    std_logic;
        ReqType      : in    std_logic;
        DataToSend   : in    std_logic_vector(7 downto 0);
        Config       : in    std_logic_vector(15 downto 0);
        SCL_Interne  : in    std_logic;
        Mi_Haut      : in    std_logic;
        DataReceived : out   std_logic_vector(7 downto 0);
        Status       : out   std_logic_vector(15 downto 0);
        IT_I2C       : out   std_logic;
        Actif        : out   std_logic;
        Pause        : out   std_logic;
        SDA          : inout std_logic
    );
end entity EmissionReception;

architecture RTL of EmissionReception is

    type state_type is (
        IDLE, START, ADDR, ACK_ADDR,
        WRITE, ACK_WRITE, ATTENTE,
        READ, ACK_READ, STOP
    );

    signal state       : state_type;
    signal scl_prev    : std_logic;
    signal sda_drv     : std_logic;
    signal shreg       : std_logic_vector(7 downto 0);
    signal rx_reg      : std_logic_vector(7 downto 0);
    signal status_reg  : std_logic_vector(15 downto 0);
    signal rw_bit      : std_logic;
    signal ack_rx      : std_logic;
    signal bit_cnt     : integer range 0 to 8;
    signal byte_cnt    : integer range 0 to 4;
    signal nb_bytes    : integer range 1 to 4;

begin

    SDA <= '0' when sda_drv = '0' else 'Z';
    DataReceived <= rx_reg;
    Status <= status_reg;

    process (CLK, nRST)
        variable fm, fd : boolean;
    begin
        if nRST = '0' then
            state      <= IDLE;
            scl_prev   <= '1';
            sda_drv    <= '1';
            shreg      <= (others => '0');
            rx_reg     <= (others => '0');
            status_reg <= (others => '0');
            IT_I2C     <= '0';
            Actif      <= '0';
            Pause      <= '0';
            rw_bit     <= '0';
            ack_rx     <= '1';
            bit_cnt    <= 0;
            byte_cnt   <= 0;
            nb_bytes   <= 1;

        elsif rising_edge(CLK) then
            fm := (scl_prev = '0') and (SCL_Interne = '1');
            fd := (scl_prev = '1') and (SCL_Interne = '0');
            scl_prev <= SCL_Interne;
            IT_I2C   <= '0';

            case state is

                when IDLE =>
                    sda_drv <= '1';
                    Actif   <= '0';
                    Pause   <= '0';
                    if (DataReq = '1') and (Config(0) = '1') then
                        status_reg <= (others => '0');
                        nb_bytes   <= to_integer(unsigned(Config(4 downto 3))) + 1;
                        bit_cnt    <= 0;
                        byte_cnt   <= 0;
                        rw_bit     <= ReqType;
                        shreg      <= Config(15 downto 9) & ReqType;
                        sda_drv    <= '0';
                        Actif      <= '1';
                        state      <= START;
                    end if;

                when START =>
                    if fd then
                        sda_drv <= shreg(7);
                        bit_cnt <= 1;
                        state   <= ADDR;
                    end if;

                when ADDR =>
                    if fd then
                        if bit_cnt < 8 then
                            sda_drv <= shreg(7 - bit_cnt);
                            bit_cnt <= bit_cnt + 1;
                        else
                            sda_drv <= '1';
                            state   <= ACK_ADDR;
                        end if;
                    end if;

                when ACK_ADDR =>
                    if fm then
                        ack_rx <= SDA;
                    end if;
                    if fd then
                        if ack_rx = '0' then
                            if rw_bit = '0' then
                                shreg   <= DataToSend;
                                sda_drv <= DataToSend(7);
                                bit_cnt <= 1;
                                state   <= WRITE;
                            else
                                shreg   <= (others => '0');
                                sda_drv <= '1';
                                bit_cnt <= 0;
                                state   <= READ;
                            end if;
                        else
                            if rw_bit = '0' then
                                status_reg(1) <= '1';
                            else
                                status_reg(0) <= '1';
                            end if;
                            if Config(2 downto 1) /= "00" then
                                IT_I2C <= '1';
                            end if;
                            sda_drv <= '0';
                            state   <= STOP;
                        end if;
                    end if;

                when WRITE =>
                    if fd then
                        if bit_cnt < 8 then
                            sda_drv <= shreg(7 - bit_cnt);
                            bit_cnt <= bit_cnt + 1;
                        else
                            sda_drv <= '1';
                            state   <= ACK_WRITE;
                        end if;
                    end if;

                when ACK_WRITE =>
                    if fm then
                        ack_rx <= SDA;
                    end if;
                    if fd then
                        if ack_rx = '0' then
                            byte_cnt <= byte_cnt + 1;
                            if Config(2) = '1' then
                                IT_I2C <= '1';
                            end if;
                            if byte_cnt + 1 < nb_bytes then
                                Pause <= '1';
                                state <= ATTENTE;
                            else
                                status_reg(3) <= '1';
                                sda_drv       <= '0';
                                state         <= STOP;
                            end if;
                        else
                            status_reg(1) <= '1';
                            if Config(2 downto 1) /= "00" then
                                IT_I2C <= '1';
                            end if;
                            sda_drv <= '0';
                            state   <= STOP;
                        end if;
                    end if;

                when ATTENTE =>
                    if DataReq = '1' then
                        shreg   <= DataToSend;
                        sda_drv <= DataToSend(7);
                        bit_cnt <= 1;
                        Pause   <= '0';
                        state   <= WRITE;
                    end if;

                when READ =>
                    if fm and (bit_cnt < 8) then
                        shreg(7 - bit_cnt) <= SDA;
                        bit_cnt <= bit_cnt + 1;
                    elsif fd and (bit_cnt = 8) then
                        byte_cnt <= byte_cnt + 1;
                        rx_reg   <= shreg;
                        if Config(1) = '1' then
                            IT_I2C <= '1';
                        end if;
                        if byte_cnt + 1 < nb_bytes then
                            sda_drv <= '0';
                        else
                            sda_drv <= '1';
                        end if;
                        state <= ACK_READ;
                    end if;

                when ACK_READ =>
                    if fd then
                        if byte_cnt < nb_bytes then
                            sda_drv <= '1';
                            bit_cnt <= 0;
                            state   <= READ;
                        else
                            status_reg(2) <= '1';
                            sda_drv       <= '0';
                            state         <= STOP;
                        end if;
                    end if;

                when STOP =>
                    if (Mi_Haut = '1') and (SCL_Interne = '1') then
                        sda_drv <= '1';
                        Actif   <= '0';
                        state   <= IDLE;
                    end if;

            end case;
        end if;
    end process;

end architecture RTL;