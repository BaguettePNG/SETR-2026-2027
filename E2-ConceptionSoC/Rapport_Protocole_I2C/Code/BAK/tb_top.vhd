--
-- VHDL Testbench complet pour l'entité IP_I2C_Top
-- Couvre : Ecriture/Lecture (1 à 4 octets), Vitesses (100k à 3.4M),
--          Modes d'interruption (00 à 11), Erreurs NACK (Adresse & Data)
--
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY tb_IP_I2C_Top IS
END tb_IP_I2C_Top;

ARCHITECTURE sim OF tb_IP_I2C_Top IS

    -- Constantes système et adresses I2C
    CONSTANT C_F_CLK : INTEGER := 50000000; -- 50 MHz
    CONSTANT C_CLK_PER : TIME := 20 ns;
    CONSTANT SLAVE_ADDR_OK : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1010010"; -- 0x52 (Esclave normal)
    CONSTANT SLAVE_ADDR_NACK_D : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1010011"; -- 0x53 (Esclave refusant la donnée)
    CONSTANT SLAVE_ADDR_ERR : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0101010"; -- 0x2A (Esclave inexistant)

    -- Adresses des registres internes (Addr(23 downto 1))
    CONSTANT REG_CONFIG : STD_LOGIC_VECTOR(23 DOWNTO 1) := "000" & x"00000"; -- Offset 0x00
    CONSTANT REG_STATUS : STD_LOGIC_VECTOR(23 DOWNTO 1) := "000" & x"00001"; -- Offset 0x02
    CONSTANT REG_DATA_R : STD_LOGIC_VECTOR(23 DOWNTO 1) := "000" & x"00002"; -- Offset 0x04
    CONSTANT REG_DATA_W : STD_LOGIC_VECTOR(23 DOWNTO 1) := "000" & x"00003"; -- Offset 0x06

    -- Signaux du bus processeur
    SIGNAL s_Addr : STD_LOGIC_VECTOR(23 DOWNTO 1) := (OTHERS => '0');
    SIGNAL s_CLK : STD_LOGIC := '0';
    SIGNAL s_RnW : STD_LOGIC := '1';
    SIGNAL s_nAs : STD_LOGIC := '1';
    SIGNAL s_nBE : STD_LOGIC := '1';
    SIGNAL s_nCS : STD_LOGIC := '1';
    SIGNAL s_nRST : STD_LOGIC := '0';
    SIGNAL s_nWait : STD_LOGIC := '1';
    SIGNAL s_DBus : STD_LOGIC_VECTOR(15 DOWNTO 0) := (OTHERS => 'Z');

    -- Signaux externes I2C et IT
    SIGNAL s_IT : STD_LOGIC;
    SIGNAL s_SCL : STD_LOGIC;
    SIGNAL s_SDA : STD_LOGIC;

    -- Signaux de contrôle de simulation
    SIGNAL s_sim_done : BOOLEAN := false;
    SIGNAL s_slave_sda : STD_LOGIC := 'Z';
    SIGNAL s_slave_data : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"10";
    SIGNAL s_read_val : STD_LOGIC_VECTOR(15 DOWNTO 0) := (OTHERS => '0');
    SIGNAL s_it_count : INTEGER := 0;

BEGIN

    -- Modélisation open-drain de SDA et SCL avec résistance de pull-up ('H')
    s_SDA <= 'H';
    s_SCL <= 'H';
    s_SDA <= s_slave_sda;

    -- Instanciation du composant sous test (UUT)
    UUT : ENTITY work.IP_I2C_Top
        GENERIC MAP(
            F_CLK => C_F_CLK -- Vérifier le nom exact du generic dans IP_I2C_Top
        )
        PORT MAP(
            Addr  => s_Addr,
            CLK   => s_CLK,
            RnW   => s_RnW,
            nAs   => s_nAs,
            nBE   => s_nBE,
            nCS   => s_nCS,
            nRST  => s_nRST,
            nWait => s_nWait,
            DBus  => s_DBus,
            IT    => s_IT,
            SCL   => s_SCL,
            SDA   => s_SDA
        );

    -- Génération de l'horloge système 50 MHz
    p_clk : PROCESS
    BEGIN
        WHILE NOT s_sim_done LOOP
            s_CLK <= '0';
            WAIT FOR C_CLK_PER / 2;
            s_CLK <= '1';
            WAIT FOR C_CLK_PER / 2;
        END LOOP;
        WAIT;
    END PROCESS p_clk;

    -- Compteur d'impulsions d'interruption pour vérification
    p_it_mon : PROCESS (s_CLK)
    BEGIN
        IF rising_edge(s_CLK) THEN
            IF s_nRST = '0' THEN
                s_it_count <= 0;
            ELSIF s_IT = '1' THEN
                s_it_count <= s_it_count + 1;
            END IF;
        END IF;
    END PROCESS p_it_mon;

    -- =========================================================================
    -- Modèle comportemental d'esclave I2C multi-scénarios :
    --   * 0x52 : Esclave standard (ACK adresse + ACK données / envoi incrémental)
    --   * 0x53 : Esclave qui ACK son adresse mais NACK le 1er octet de donnée
    --   * Autre: Pas de réponse (NACK adresse)
    -- =========================================================================
    p_i2c_slave : PROCESS
        VARIABLE v_rx_byte : STD_LOGIC_VECTOR(7 DOWNTO 0);
        VARIABLE v_addr : STD_LOGIC_VECTOR(6 DOWNTO 0);
        VARIABLE v_rw : STD_LOGIC;
    BEGIN
        s_slave_sda <= 'Z';
        LOOP
            -- Attente condition START (front descendant de SDA avec SCL haut)
            WAIT UNTIL falling_edge(s_SDA);
            IF to_x01(s_SCL) = '1' THEN
                -- Lecture de l'octet d'adresse (7 bits + R/W)
                FOR i IN 7 DOWNTO 0 LOOP
                    WAIT UNTIL rising_edge(s_SCL);
                    v_rx_byte(i) := to_x01(s_SDA);
                END LOOP;

                v_addr := v_rx_byte(7 DOWNTO 1);
                v_rw := v_rx_byte(0);

                IF (v_addr = SLAVE_ADDR_OK) OR (v_addr = SLAVE_ADDR_NACK_D) THEN
                    -- Envoi ACK sur le 9ème coup d'horloge
                    WAIT UNTIL falling_edge(s_SCL);
                    s_slave_sda <= '0';
                    WAIT UNTIL falling_edge(s_SCL);
                    s_slave_sda <= 'Z';

                    IF v_rw = '0' THEN
                        -- Mode Écriture (Maître -> Esclave)
                        LOOP
                            FOR i IN 7 DOWNTO 0 LOOP
                                WAIT UNTIL rising_edge(s_SCL) OR (rising_edge(s_SDA) AND to_x01(s_SCL) = '1');
                                IF to_x01(s_SDA) = '1' AND to_x01(s_SCL) = '1' AND i = 7 THEN
                                    EXIT; -- Condition STOP détectée
                                END IF;
                                v_rx_byte(i) := to_x01(s_SDA);
                            END LOOP;
                            EXIT WHEN (to_x01(s_SDA) = '1' AND to_x01(s_SCL) = '1');

                            -- Réponse ACK ou NACK selon l'esclave ciblé
                            WAIT UNTIL falling_edge(s_SCL);
                            IF v_addr = SLAVE_ADDR_OK THEN
                                s_slave_sda <= '0'; -- ACK
                            ELSE
                                s_slave_sda <= '1'; -- NACK sur la donnée
                            END IF;
                            WAIT UNTIL falling_edge(s_SCL);
                            s_slave_sda <= 'Z';
                        END LOOP;
                    ELSE
                        -- Mode Lecture (Esclave -> Maître)
                        LOOP
                            FOR i IN 7 DOWNTO 0 LOOP
                                s_slave_sda <= s_slave_data(i);
                                WAIT UNTIL falling_edge(s_SCL);
                            END LOOP;
                            s_slave_sda <= 'Z'; -- Relâche SDA pour ACK/NACK du maître
                            WAIT UNTIL rising_edge(s_SCL);
                            IF to_x01(s_SDA) = '1' THEN
                                -- NACK du maître : fin de lecture
                                WAIT UNTIL falling_edge(s_SCL);
                                EXIT;
                            END IF;
                            WAIT UNTIL falling_edge(s_SCL);
                            s_slave_data <= STD_LOGIC_VECTOR(unsigned(s_slave_data) + 1);
                        END LOOP;
                    END IF;
                END IF;
            END IF;
        END LOOP;
    END PROCESS p_i2c_slave;

    -- =========================================================================
    -- Scénarios de stimulation du processeur
    -- =========================================================================
    p_cpu_stim : PROCESS

        PROCEDURE cpu_write(
            CONSTANT c_addr : IN STD_LOGIC_VECTOR(23 DOWNTO 1);
            CONSTANT c_data : IN STD_LOGIC_VECTOR(15 DOWNTO 0)
        ) IS
        BEGIN
            WAIT UNTIL rising_edge(s_CLK);
            s_Addr <= c_addr;
            s_DBus <= c_data;
            s_RnW <= '0';
            s_nCS <= '0';
            s_nAs <= '0';
            s_nBE <= '0';
            WAIT UNTIL rising_edge(s_CLK);
            s_nCS <= '1';
            s_nAs <= '1';
            s_nBE <= '1';
            s_RnW <= '1';
            s_DBus <= (OTHERS => 'Z');
        END PROCEDURE;

        PROCEDURE cpu_read(
            CONSTANT c_addr : IN STD_LOGIC_VECTOR(23 DOWNTO 1);
            SIGNAL s_data : OUT STD_LOGIC_VECTOR(15 DOWNTO 0)
        ) IS
        BEGIN
            WAIT UNTIL rising_edge(s_CLK);
            s_Addr <= c_addr;
            s_DBus <= (OTHERS => 'Z');
            s_RnW <= '1';
            s_nCS <= '0';
            s_nAs <= '0';
            s_nBE <= '0';
            WAIT FOR C_CLK_PER / 2;
            s_data <= s_DBus;
            WAIT UNTIL rising_edge(s_CLK);
            s_nCS <= '1';
            s_nAs <= '1';
            s_nBE <= '1';
        END PROCEDURE;

        -- Fonction utilitaire pour construire le mot de configuration 16 bits
        FUNCTION build_config(
            addr : STD_LOGIC_VECTOR(6 DOWNTO 0);
            speed : STD_LOGIC_VECTOR(1 DOWNTO 0);
            nb_bytes : STD_LOGIC_VECTOR(1 DOWNTO 0);
            int_mode : STD_LOGIC_VECTOR(1 DOWNTO 0);
            enable : STD_LOGIC
        ) RETURN STD_LOGIC_VECTOR IS
        BEGIN
            RETURN addr & "00" & speed & nb_bytes & int_mode & enable;
        END FUNCTION;

    BEGIN
        -- Initialisation / Reset
        s_nRST <= '0';
        WAIT FOR 100 ns;
        s_nRST <= '1';
        WAIT FOR 100 ns;

        -- =====================================================================
        -- SCÉNARIO 1 : Écriture 1 octet @ 100 kHz (Standard) - Sans interruption
        -- Vérifie le mode lent et IntMode = "00" (aucune IT ne doit être générée)
        -- =====================================================================
        REPORT "SCENARIO 1 : Ecriture 1 octet @ 100 kHz, IntMode=00";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_OK, "00", "00", "00", '1'));
        cpu_write(REG_DATA_W, x"0055");
        WAIT FOR 220 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : bit 3 = 1 (EmissionOK)

        -- =====================================================================
        -- SCÉNARIO 2 : Écriture 3 octets @ 400 kHz (Fast) - IT Emission ("01")
        -- Vérifie le transfert multi-octets et la génération d'IT à chaque octet
        -- =====================================================================
        REPORT "SCENARIO 2 : Ecriture 3 octets @ 400 kHz, IntMode=01";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_OK, "01", "10", "01", '1'));
        cpu_write(REG_DATA_W, x"00A1");
        WAIT FOR 30 us; -- Attente 1er octet + ACK
        cpu_write(REG_DATA_W, x"00B2");
        WAIT FOR 25 us; -- Attente 2ème octet + ACK
        cpu_write(REG_DATA_W, x"00C3");
        WAIT FOR 40 us; -- Attente 3ème octet + ACK + STOP
        cpu_read(REG_STATUS, s_read_val); -- Attendu : EmissionOK = 1
        -- =====================================================================
        -- SCÉNARIO 3 : Lecture 4 octets @ 1 MHz (Fast Plus) - IT Réception ("10")
        -- Vérifie la lecture maximale (4 octets), les ACK maître et le NACK final
        -- =====================================================================
        REPORT "SCENARIO 3 : Lecture 4 octets @ 1 MHz, IntMode=10";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_OK, "10", "11", "10", '1'));
        cpu_read(REG_DATA_R, s_read_val); -- Déclenche la transaction de lecture
        FOR k IN 1 TO 4 LOOP
            WAIT UNTIL rising_edge(s_IT); -- Synchronisation sur l'IT de réception d'octet
            WAIT FOR 100 ns;
            cpu_read(REG_DATA_R, s_read_val); -- Lit l'octet reçu (0x10, 0x11, 0x12, 0x13)
        END LOOP;
        WAIT FOR 10 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : ReceptionOK = 1
        -- =====================================================================
        -- SCÉNARIO 4 : Écriture 2 octets @ 3.4 MHz (High Speed) - IT Both ("11")
        -- Vérifie la fréquence maximale et le mode d'interruption mixte
        -- =====================================================================
        REPORT "SCENARIO 4 : Ecriture 2 octets @ 3.4 MHz, IntMode=11";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_OK, "11", "01", "11", '1'));
        cpu_write(REG_DATA_W, x"0077");
        WAIT FOR 4 us;
        cpu_write(REG_DATA_W, x"0088");
        WAIT FOR 6 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : EmissionOK = 1
        -- =====================================================================
        -- SCÉNARIO 5 : Gestion d'erreur NACK sur l'adresse (Ecriture & Lecture)
        -- =====================================================================
        REPORT "SCENARIO 5a : Erreur NACK adresse en Ecriture (0x2A)";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_ERR, "01", "00", "11", '1'));
        cpu_write(REG_DATA_W, x"00FF");
        WAIT FOR 35 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : bit 1 = 1 (EmissionError)
        REPORT "SCENARIO 5b : Erreur NACK adresse en Lecture (0x2A)";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_ERR, "01", "00", "11", '1'));
        cpu_read(REG_DATA_R, s_read_val);
        WAIT FOR 35 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : bit 0 = 1 (ReceptionError)
        -- =====================================================================
        -- SCÉNARIO 6 : Gestion d'erreur NACK sur une donnée (Esclave 0x53)
        -- =====================================================================
        REPORT "SCENARIO 6 : Erreur NACK sur donnee en Ecriture (0x53)";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_NACK_D, "01", "01", "01", '1'));
        cpu_write(REG_DATA_W, x"0099");
        WAIT FOR 60 us;
        cpu_read(REG_STATUS, s_read_val); -- Attendu : bit 1 = 1 (EmissionError)
        -- =====================================================================
        -- SCÉNARIO 7 : Désactivation du périphérique (Enable = '0')
        -- Vérifie qu'aucune trame n'est lancée lorsque le bloc est désactivé
        -- =====================================================================
        REPORT "SCENARIO 7 : Tentative d'ecriture avec Enable = 0";
        cpu_write(REG_CONFIG, build_config(SLAVE_ADDR_OK, "01", "00", "01", '0'));
        cpu_write(REG_DATA_W, x"00AA");
        WAIT FOR 20 us;
        -- Fin de simulation
        REPORT "Fin de tous les scenarios de test." SEVERITY note;
        s_sim_done <= true;
        WAIT;
    END PROCESS p_cpu_stim;
END ARCHITECTURE sim;