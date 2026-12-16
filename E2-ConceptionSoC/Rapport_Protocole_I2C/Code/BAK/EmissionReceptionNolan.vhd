--
-- VHDL Architecture IP_I2C_lib.EmissionReception.arch
--
-- Created:
--          by - E222963B.UNKNOWN (923-P-206928)
--          at - 14:10:45 30/11/2026
--
-- using Mentor Graphics HDL Designer(TM) 2022.1 Built on 21 Jan 2022 at 13:00:30
--
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_arith.all;

ENTITY EmissionReception IS
   PORT( 
      CLK            : IN     std_logic;
      Config         : IN     std_logic_vector (15 DOWNTO 0);
      DataReq        : IN     std_logic;
      DataToSend     : IN     std_logic_vector (7 DOWNTO 0);
      SCL_Interne    : IN     std_logic;
      DataToReceived : OUT    std_logic_vector (7 DOWNTO 0);
      IT             : OUT    std_logic;
      Status         : OUT    std_logic_vector (7 DOWNTO 0);
      SDA            : INOUT  std_logic
   );

-- Declarations

END EmissionReception ;

--
ARCHITECTURE arch OF EmissionReception IS

	type state_t is (AUTRE, START, ADDRESS, ACK_ADDR, WRITE, ADC_WRITE, READ, ACK_READ, STOP);
	signal curr_state, next_state : state_t;
	
	-- Signaux interne
	signal bit_cnt : integer range 0 to 7 := 7;
	signal byte_cnt : integer range 1 to 4 := 1;
	signal shreg : std_logic_vector(7 downto 0) := (others => '0');
	signal recslave : integer range 0 to 1 := 0;
  
BEGIN

curr_state = ;
next_state = ;

-- Clock
p_reg : process(CLK, SCL_Interne)
begin 

	if(rising_edge(CLK)) then 
		if (SCL_Interne = '1') then

		end if;
	else 
	
	end if;
	
end process
  
-- Next State
p_next : process(state)
begin
      next_state <= curr_state;

      case curr_state is
         when AUTRE =>
            if (falling_edge(SDA) AND Config(0) = '0') then
               next_state <= START;
            end if;

         when START =>
			if (SDA = 1) then 
				next_state <= ADDRESS;
			end if;
			
         when ADDRESS =>
            if bit_cnt <= 8 then
               next_state <= ADDRESS;
			else if bit_cnt < 8 then 
				nex_state <= ACK_ADDR;
            end if;

         when ACK_ADDR =>
			if recslave = '0' then 
				nex_state = AUTRE;
			else if recslave = '1' and DataReq = '0' then 
				next_state = WRITE;
			else if recslave = '1' and DataReq = '1' then 
				next_state = READ
			end if;
         when WRITE =>
			if bit_cnt < 8 then 
				next_state = WRITE;
			else if bit_cnt == 8 then 
				next_state = ADC_WRITE;
			end if
		   
         when ADC_WRITE =>
			if recslave = '1' and byte_cnt != ToInteger(Config(4 DOWNTO 3))
				next_state = WRITE;
			else if recslave = '1' and byte_cnt ==  ToInteger(Config(4 DOWNTO 3))
				next_state = STOP;
			else if recslave = '0' then 
				next_state = AUTRE;
				
         when READ =>
 			if bit_cnt < 8 then 
				next_state = READ;
			else if bit_cnt == 8 then 
				next_state = ADC_READ;
			end if

         when ACK_READ =>
			if recslave = '0' and byte_cnt != ToInteger(Config(4 DOWNTO 3))
				next_state = READ;
			else if recslave = '1' and byte_cnt ==  ToInteger(Config(4 DOWNTO 3))
				next_state = STOP;
			else if recslave = '0' then 
				next_state = AUTRE;

         when STOP =>
            next_state <= AUTRE;

         when others =>
            next_state <= AUTRE;
			
      end case;
   end process p_next;
end process


-- Outputs
p_out : process(
      case curr_state is
         when AUTRE =>
            if (falling_edge(SDA) AND Config(0) = '0') then
               bit_cnt = 0;
			   shreg = 0;
            end if;

         when START =>
			if (SDA = 1) then 
				shreg(7 DOWNTO 1) = Config(15 downto 9);
				shreg(0) = DataReq;
			end if;
			
         when ADDRESS =>
            if bit_cnt < 8 then
               bit_cnt = bit_cnt + 1;
			   SDA = shreg(8 - bit_cnt);
			else if bit_cnt < 8 then 
				SDA = shreg(7 - bit_cnt);
            end if;

         when ACK_ADDR =>
			recslave = SDA;
			if recslave = '0' then 
				Status = 
			else if recslave = '1' and DataReq = '0' then 
				next_state = WRITE;
			else if recslave = '1' and DataReq = '1' then 
				next_state = READ
			end if;
         when WRITE =>
			if bit_cnt < 8 then 
				next_state = WRITE;
			else if bit_cnt == 8 then 
				next_state = ADC_WRITE;
			end if
		   
         when ADC_WRITE =>
			if recslave = '1' and byte_cnt != ToInteger(Config(4 DOWNTO 3))
				next_state = WRITE;
			else if recslave = '1' and byte_cnt ==  ToInteger(Config(4 DOWNTO 3))
				next_state = STOP;
			else if recslave = '0' then 
				next_state = AUTRE;
				
         when READ =>
 			if bit_cnt < 8 then 
				next_state = READ;
			else if bit_cnt == 8 then 
				next_state = ADC_READ;
			end if

         when ACK_READ =>
			if recslave = '0' and byte_cnt != ToInteger(Config(4 DOWNTO 3))
				next_state = READ;
			else if recslave = '1' and byte_cnt ==  ToInteger(Config(4 DOWNTO 3))
				next_state = STOP;
			else if recslave = '0' then 
				next_state = AUTRE;

         when STOP =>
            next_state <= AUTRE;

         when others =>
            next_state <= AUTRE;
			
      end case;
end process

END ARCHITECTURE arch;

