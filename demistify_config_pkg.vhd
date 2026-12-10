-- DeMiSTifyConfig_pkg.vhd
-- Copyright 2021 by Alastair M. Robinson

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package demistify_config_pkg is
constant demistify_romspace : integer := 15; -- 32k address space for 24K of ROM
constant demistify_romsize1 : integer := 14; -- 16k for the first chunk
constant demistify_romsize2 : integer := 13; -- 8k for the second chunk (24k total)

-- Core-specific button mapping.
-- Joysticks are (currently) 8 bits width, with the directions in the lower four bits.
-- Button 1 is the main fire button, Button 2 is the secondary fire button to the right of button 1
-- Button 3 is a third (possibly less conveniently placed) button 
-- Button 4 is mapped as a "start" or "run" button.

-- By adjusting the following constants you can assign each button a place in the joystick bitmap.
-- The Megadrive core, for instance, expects the following bitmap:
-- start(7) C(6) B(5) A(4) directions(3:0)
-- Since Megadrive button B is the most important, we map button 1 -> B, button 2 -> C, button 3 -> A
-- and button 4 -> Start, hence button1 = 5, button2 = 6, button3 = 4 and button4 = 7,

constant demistify_joybits : integer := 8;

constant demistify_button1 : integer := 4;
constant demistify_button2 : integer := 5;
constant demistify_button3 : integer := 6;
constant demistify_button4 : integer := 7;
constant demistify_button5 : integer := 8;
constant demistify_button6 : integer := 9;

constant demistify_serialdebug : std_logic := '0';


	-- Declare the guest component

	COMPONENT c64_mist_top
		PORT
		(
			CLOCK_27   : IN STD_LOGIC;
			LED        : OUT STD_LOGIC;
			VGA_R      : OUT STD_LOGIC_VECTOR(5 DOWNTO 0);
			VGA_G      : OUT STD_LOGIC_VECTOR(5 DOWNTO 0);
			VGA_B      : OUT STD_LOGIC_VECTOR(5 DOWNTO 0);
			VGA_HS     : OUT STD_LOGIC;
			VGA_VS     : OUT STD_LOGIC;
			SPI_SCK    : IN STD_LOGIC;
			SPI_DO     : INOUT STD_LOGIC;
			SPI_DI     : IN STD_LOGIC;
			SPI_SS2    : IN STD_LOGIC;
			SPI_SS3    : IN STD_LOGIC;
			CONF_DATA0 : IN STD_LOGIC;
			SPI_SS4    : IN STD_LOGIC;
			SDRAM_A    : OUT STD_LOGIC_VECTOR(12 DOWNTO 0);
			SDRAM_DQ   : INOUT STD_LOGIC_VECTOR(15 DOWNTO 0);
			SDRAM_DQML : OUT STD_LOGIC;
			SDRAM_DQMH : OUT STD_LOGIC;
			SDRAM_nWE  : OUT STD_LOGIC;
			SDRAM_nCAS : OUT STD_LOGIC;
			SDRAM_nRAS : OUT STD_LOGIC;
			SDRAM_nCS  : OUT STD_LOGIC;
			SDRAM_BA   : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
			SDRAM_CLK  : OUT STD_LOGIC;
			SDRAM_CKE  : OUT STD_LOGIC;
			AUDIO_L    : OUT STD_LOGIC;
			AUDIO_R    : OUT STD_LOGIC;
			C64_KEYS   : IN STD_LOGIC_VECTOR(63 DOWNTO 0);
			C64_RESTORE_N : IN STD_LOGIC;
			C64_FREEZE_N  : IN STD_LOGIC;
			C64_RESET_N   : IN STD_LOGIC;
			C64_FULL_RESET_N : IN STD_LOGIC;
			C64_RESET_OUT : OUT STD_LOGIC;
			DBG_REQ    : IN STD_LOGIC;
			DBG_WE     : IN STD_LOGIC;
			DBG_ADDR   : IN STD_LOGIC_VECTOR(31 DOWNTO 0);
			DBG_WDATA  : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
			DBG_RDATA  : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
			DBG_ACK    : OUT STD_LOGIC;
			DOTCLK     : IN STD_LOGIC;
			BUS_PHI_TOG: IN STD_LOGIC;
			BUS_RUN    : IN STD_LOGIC;
			BUS_CS     : OUT STD_LOGIC;
			BUS_WE     : OUT STD_LOGIC;
			BUS_A      : OUT STD_LOGIC_VECTOR(15 DOWNTO 0);
			BUS_D      : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
			BUS_Q      : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
			BUS_IRQ_N  : IN STD_LOGIC;
			BUS_NMI_N  : IN STD_LOGIC;
			BUS_SCAN   : IN STD_LOGIC;
			BUS_KEYS   : OUT STD_LOGIC_VECTOR(63 DOWNTO 0);
			BUS_JOY1   : OUT STD_LOGIC_VECTOR(4 DOWNTO 0);
			BUS_JOY2   : OUT STD_LOGIC_VECTOR(4 DOWNTO 0);
			UART_RX    : IN STD_LOGIC;
			UART_TX    : OUT STD_LOGIC
		);
	END COMPONENT;

end package;
