---------------------------------------------------------------------------------
-- DE2-35 Top level for FPGA64_027 by Dar (darfpga@aol.fr)
-- http://darfpga.blogspot.fr
--
-- FPGA64 is Copyrighted 2005-2008 by Peter Wendrich (pwsoft@syntiac.com)
-- http://www.syntiac.com/fpga64.html
--
-- Main features
--  15KHz(TV) / 31Khz(VGA) : board switch(0)
--  PAL(50Hz) / NTSC(60Hz) : board switch(1) and F12 key
--  PS2 keyboard input with portA / portB joystick emulation : F11 key
--  wm8731 sound output
--  64Ko of board SRAM used
--  External IEC bus available at gpio_1 (for drive 1541 or IEC/SD ...)
--   activated by switch(5) (activated with no hardware will stuck IEC bus)
--
--  Internal emulated 1541 on raw SD card : D64 images start at 25x6KB boundaries
--  Use hexidecimal disk editor such as HxD (www.mh-nexus.de) to build SD card.
--  Cut D64 file and paste at 0x00000 (first), 0x40000 (second), 0x80000 (third),
--  0xC0000(fourth), 0x100000(fith), 0x140000 (sixth) and so on.
--  BE CAREFUL NOT WRITING ON YOUR OWN HARDDRIVE
--
-- Uses only one pll for 32MHz and 18MHz generation from 50MHz
-- DE1 and DE0 nano Top level also available
--     
---------------------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.std_logic_unsigned.ALL;
use IEEE.numeric_std.all;

library mist;
use mist.mist.ALL;

entity c64_mist is 
generic
(
   VGA_BITS   : integer := 6;
   DIRECT_UPLOAD : boolean := true;
   USE_AUDIO_IN : boolean := false;
   USE_MIDI_PINS : boolean := false;
   BIG_OSD : boolean := false;
   HDMI : boolean := false;
   DRIVE_N : integer := 1;
   BUILD_DATE : string :=""
);
port
(
	C64_KEYS      : in  std_logic_vector(63 downto 0) := (others => '1');
	C64_RESTORE_N : in  std_logic := '1';
	C64_FREEZE_N  : in  std_logic := '1'; -- external freeze button (cartridges)
	C64_RESET_N   : in  std_logic := '1'; -- external reset button (C64 only)
	C64_FULL_RESET_N : in std_logic := '1'; -- long press: full reset (Kawari too)
	C64_RESET_OUT : out std_logic;          -- '1' while the real C64 chips should be in reset
	DBG_REQ       : in  std_logic := '0';  -- USB debug bridge (toggle)
	DBG_WE        : in  std_logic := '0';
	DBG_ADDR      : in  std_logic_vector(31 downto 0) := (others => '0');
	DBG_WDATA     : in  std_logic_vector(7 downto 0) := (others => '0');
	DBG_RDATA     : out std_logic_vector(7 downto 0);
	DBG_ACK       : out std_logic;
	-- real C64 bus (cartridge mode)
	DOTCLK        : in  std_logic := '0';  -- C64 dot clock from the cartridge port
	BUS_PHI_TOG   : in  std_logic := '0';
	BUS_RUN       : in  std_logic := '1';
	BUS_CS        : out std_logic;
	BUS_WE        : out std_logic;
	BUS_A         : out std_logic_vector(15 downto 0);
	BUS_D         : out std_logic_vector(7 downto 0);
	BUS_Q         : in  std_logic_vector(7 downto 0) := (others => '1');
	BUS_IRQ_N     : in  std_logic := '1';
	BUS_NMI_N     : in  std_logic := '1';
	BUS_SCAN      : in  std_logic := '0';  -- menu open: scan keyboard/joysticks for it
	BUS_KEYS      : out std_logic_vector(63 downto 0);
	BUS_JOY1      : out std_logic_vector(4 downto 0);
	BUS_JOY2      : out std_logic_vector(4 downto 0);
	-- Clocks
   CLOCK_IN   : in    std_logic;

   -- LED
   LED        : out   std_logic;

   -- VGA
   VGA_R      : out   std_logic_vector(VGA_BITS-1 downto 0);
   VGA_G      : out   std_logic_vector(VGA_BITS-1 downto 0);
   VGA_B      : out   std_logic_vector(VGA_BITS-1 downto 0);
   VGA_HS     : out   std_logic;
   VGA_VS     : out   std_logic;

   -- HDMI
   HDMI_R     : out   std_logic_vector(7 downto 0) := (others => '0');
   HDMI_G     : out   std_logic_vector(7 downto 0) := (others => '0');
   HDMI_B     : out   std_logic_vector(7 downto 0) := (others => '0');
   HDMI_HS    : out   std_logic := '0';
   HDMI_VS    : out   std_logic := '0';
   HDMI_DE    : out   std_logic := '0';
   HDMI_PCLK  : out   std_logic := '0';
   HDMI_SCL   : inout std_logic;
   HDMI_SDA   : inout std_logic;

   -- SDRAM
   SDRAM_A    : out   std_logic_vector(12 downto 0);
   SDRAM_DQ   : inout std_logic_vector(15 downto 0);
   SDRAM_DQML : out   std_logic;
   SDRAM_DQMH : out   std_logic;
   SDRAM_nWE  : out   std_logic;
   SDRAM_nCAS : out   std_logic;
   SDRAM_nRAS : out   std_logic;
   SDRAM_nCS  : out   std_logic;
   SDRAM_BA   : out   std_logic_vector(1 downto 0);
   SDRAM_CLK  : out   std_logic;
   SDRAM_CKE  : out   std_logic;

   -- AUDIO
   AUDIO_L    : out   std_logic;
   AUDIO_R    : out   std_logic;

   I2S_BCK    : out   std_logic;
   I2S_LRCK   : out   std_logic;
   I2S_DATA   : out   std_logic;
   SPDIF_O    : out   std_logic;

   AUDIO_IN   : in    std_logic;

   -- SPI interface to io controller
   SPI_SCK    : in    std_logic;
   SPI_DO     : inout std_logic;
   SPI_DI     : in    std_logic;
   SPI_SS2    : in    std_logic;
   SPI_SS3    : in    std_logic;
   SPI_SS4    : in    std_logic;
   CONF_DATA0 : in    std_logic;

   MIDI_IN    : in    std_logic;
   MIDI_OUT   : out   std_logic;
   UART_RX    : in    std_logic;
   UART_TX    : out   std_logic;
   UART_CTS   : in    std_logic;
   UART_RTS   : out   std_logic;
   MOTOR_CTRL : inout std_logic
);
end c64_mist;

architecture struct of c64_mist is

component sdram is port
(
   -- interface to the MT48LC16M16 chip
   sd_addr    : out   std_logic_vector(12 downto 0);
   sd_data    : inout std_logic_vector(15 downto 0);
   sd_cs      : out   std_logic;
   sd_ba      : out   std_logic_vector(1 downto 0);
   sd_we      : out   std_logic;
   sd_ras     : out   std_logic;
   sd_cas     : out   std_logic;
   sd_dqml    : out   std_logic;
   sd_dqmh    : out   std_logic;

   -- system interface
   clk        : in    std_logic;
   init       : in    std_logic;

   -- cpu/chipset interface
   addr       : in    std_logic_vector(23 downto 0);
   din        : in    std_logic_vector(15 downto 0);
   dout       : out   std_logic_vector(15 downto 0);
   bs         : in    std_logic_vector( 1 downto 0);
   refresh    : in    std_logic;
   we         : in    std_logic;
   ce         : in    std_logic;

   -- Kawari video RAM: second access of each slot
   slot0      : in    std_logic;
   b_req      : in    std_logic;
   b_we       : in    std_logic;
   b_addr     : in    std_logic_vector(15 downto 0);
   b_din      : in    std_logic_vector(7 downto 0);
   b_pair     : in    std_logic;
   b_din2     : in    std_logic_vector(7 downto 0);
   b_dout     : out   std_logic_vector(7 downto 0);
   b_ok       : out   std_logic;
   b_misalign : out   std_logic_vector(7 downto 0)
);
end component;

function SEP return string is
begin
	if BIG_OSD then return "-;"; else return ""; end if;
end function;

function USER_IO_FEAT return std_logic_vector is
variable feat: std_logic_vector(31 downto 0);
begin
  feat := x"00000000";
	if BIG_OSD then feat := feat or x"00002000"; end if;
	if HDMI    then feat := feat or x"00004000"; end if;
	return feat;
end function;

function ST1541 return string is
variable s: string(1 to DRIVE_N*50);
begin
	for i in 0 to DRIVE_N-1 loop
		--P2Oab(cd,ef,gh)...
		s(i*50+1 to i*50+50):="P2O"&character'val(i*2+97)&character'val(i*2+98)&",1541 drive,Enable,Enable if mounted,Disable;";
	end loop;
	return s;
end function;

function MT1541 return string is
variable s: string(1 to DRIVE_N*27);
begin
	for i in 0 to DRIVE_N-1 loop
		s(i*27+1 to i*27+27):="S"&character'val(i+48)&"U,D64G64,Mount 1541 disk;";
	end loop;
	return s;
end function;

constant CONF_STR : string := 
	"C64;;"&
	MT1541&
	"F2,CRTPRGREU,Load PRG/CRT/REU;"& --2
	"F3,ROM,Load C64/1541 ROM;"& --3
	"F5,VPL,Load Palette (.vpl);"&
	SEP&
	-- Cartridge core: the real C64's SID, CIAs, joystick ports, user port and
	-- cassette port are used, and PAL/NTSC is measured, so there are no profiles
	-- and no SID, audio filter, CIA, joystick swap, user port, tape or
	-- video standard options. The Kawari's own settings are in its registers.
	-- The PS/2 mouse acts as a 1351: the core's CPU sees its pot values at
	-- $D419/$D41A and its buttons on the chosen port's fire/up lines.
	"P1,Video;"&
	"P1O89,Scandoubler Fx,None,CRT 25%,CRT 50%,CRT 75%;"&
	"P1OXZ,Palette,Colodore,Ultimate,Pepto-PAL,Vice,Vice6569R1,Vice6569R5,Vice8565R2,Lemon64;"&
	"P2,System;"&
	ST1541&
	"P2OQR,Drive ID,8,9,10,11;"&
	"P2OG,Disk Write,Enable,Disable;"&
	"P2OAB,Turbo 2x,Off,Software ($D030/31),On;"&
	"P2OKM,REU,Off,512K,1MB,2MB,4MB,8MB,16MB;"&
	"P2Oi,Ultimate UCI,Off,On;"&
	"P2OST,PS/2 Mouse (1351),Off,Port 1,Port 2;"&
	SEP&
	"T1,Reset;"&
	"Tj,Full Reset (VIC-II too);"&
	"T5,Reset & Detach Cartridge;"&
	"V,v"&BUILD_DATE;

type   conf_ram_t is array (CONF_STR'length-1 downto 0) of std_logic_vector(7 downto 0);

-- convert string to RAM to be given to user_io
function to_ram(s: string) return conf_ram_t is 
  constant ss: string(1 to s'length) := s; 
  variable rval: conf_ram_t; 
  variable c: integer; 
begin 
  for i in ss'range loop
    c := character'pos(ss(i));
    rval(i-1) := std_logic_vector(to_unsigned(c,8)); 
  end loop; 
  return rval; 
end function; 

signal conf_ram : conf_ram_t := to_ram(CONF_STR);

-- constants for ioctl_index 
constant FILE_BOOT : std_logic_vector(7 downto 0) := x"00";      -- ROM files sent at boot time
constant FILE_CRT  : std_logic_vector(7 downto 0) := x"02";
constant FILE_PRG  : std_logic_vector(7 downto 0) := x"42";
constant FILE_TAP  : std_logic_vector(7 downto 0) := x"82";
constant FILE_IDX  : std_logic_vector(7 downto 0) := x"04";
constant FILE_REU  : std_logic_vector(7 downto 0) := x"C2";
constant FILE_ROM  : std_logic_vector(7 downto 0) := x"03";
constant FILE_VPL  : std_logic_vector(7 downto 0) := x"05";

component data_io 
generic
(
	ROM_DIRECT_UPLOAD : boolean := true
);
port
(
	clk_sys			      : in std_logic;
	SPI_SCK, SPI_SS2, SPI_SS4, SPI_DI : in std_logic;
	SPI_DO            : inout std_logic;
	clkref_n          : in  std_logic := '0';
	ioctl_download    : out std_logic;
	ioctl_index       : out std_logic_vector(7 downto 0);
	ioctl_wr          : out std_logic;
	ioctl_addr        : out std_logic_vector(24 downto 0);
	ioctl_dout        : out std_logic_vector(7 downto 0)
);
end component data_io;

---------
-- audio
--------

component sigma_delta_dac port
(
	clk      : in std_logic;
	ldatasum : in std_logic_vector(14 downto 0);
	rdatasum : in std_logic_vector(14 downto 0);
	aleft     : out std_logic;
	aright    : out std_logic
);

end component sigma_delta_dac;

component i2s
generic (
	I2S_Freq   : integer := 48000;
	AUDIO_DW   : integer := 16
);
port
(
	clk        : in    std_logic;
	reset      : in    std_logic;
	clk_rate   : in    integer;
	sclk       : out   std_logic;
	lrclk      : out   std_logic;
	sdata      : out   std_logic;
	left_chan  : in    std_logic_vector(AUDIO_DW-1 downto 0);
	right_chan : in    std_logic_vector(AUDIO_DW-1 downto 0)
);
end component i2s;

component spdif port
(
	clk_i      : in    std_logic;
	rst_i      : in    std_logic;
	clk_rate_i : in    integer;
	spdif_o    : out   std_logic;
	sample_i   : in    std_logic_vector(31 downto 0)
);
end component spdif;

--------------------------
-- cartridge - LCA mar17 -
--------------------------
component cartridge port
(
	romL			: in  std_logic;									-- romL signal in
	romH			: in  std_logic;									-- romH signal in
	UMAXromH		: in  std_logic;									-- VIC II ultimax read access flag
	mem_write	: in  std_logic;									-- memory write active
	mem_ce		: in  std_logic;
	mem_ce_out  : out std_logic;
	mem_write_ok : out std_logic;
	IOE			: in  std_logic;									-- IOE signal &DE00
	IOF			: in  std_logic;									-- IOF signal &DF00

	clk32		: in  std_logic;							-- 32mhz clock source
	reset		: in  std_logic;							-- reset signal
	reset_out	: out std_logic;							-- reset signal

	cart_id		: in  std_logic_vector(15 downto 0);		-- cart ID or cart type
	cart_exrom  : in  std_logic_vector(7 downto 0);			-- CRT file EXROM status
	cart_game   : in  std_logic_vector(7 downto 0);			-- CRT file GAME status

	cart_bank_laddr : in std_logic_vector(15 downto 0);	-- 1st bank loading address
	cart_bank_size  : in std_logic_vector(15 downto 0);	-- length of each bank
	cart_bank_num   : in std_logic_vector(15 downto 0);
	cart_bank_type  : in std_logic_vector(7 downto 0);
	cart_bank_raddr : in std_logic_vector(23 downto 0);	-- chip packet address
	cart_bank_wr    : in std_logic;

	cart_attached: in std_logic;									-- FLAG to say cart has been loaded
	cart_loading : in std_logic;

	c64_mem_address_in: in std_logic_vector(15 downto 0);	-- address from cpu
	c64_data_out: in std_logic_vector(7 downto 0);			-- data from cpu going to sdram
	data_out : out std_logic_vector(7 downto 0);            -- IO data out
	data_oe : out std_logic;                                -- IO data output enable

	sdram_address_out: out std_logic_vector(23 downto 0); -- translated address output
	exrom       : out std_logic;									-- exrom line
	game        : out std_logic;									-- game line
	IOE_ena     : out std_logic;
	IOF_ena     : out std_logic;
	max_ram     : out std_logic;
	ext_sid_cs  : out std_logic;
	dbg_bank_lo : out std_logic_vector(7 downto 0);
	dbg_bank_hi : out std_logic_vector(7 downto 0);
	freeze_key  : in  std_logic;
	nmi         : out std_logic;
	nmi_ack     : in  std_logic
);

end component cartridge;

component progressbar
generic
(
	X_OFFSET : in integer := 130;
	Y_OFFSET : in integer := 20
);
port
(
	clk      : in std_logic;
	ce_pix   : in std_logic;
	hblank   : in std_logic;
	vblank   : in std_logic;
	enable   : in std_logic;
	current  : in unsigned(24 downto 0);
	max      : in unsigned(24 downto 0);
	pix      : out std_logic
);
end component progressbar;

	-- sdram layout 
	constant C64_MEM_START : std_logic_vector(23 downto 0) := X"000000"; -- normal C64 RAM
	constant C64_ROM_START : std_logic_vector(23 downto 0) := X"0F0000"; -- kernal/basic ROM
	constant CRT_MEM_START : std_logic_vector(23 downto 0) := X"200000"; -- cartridges
	constant TAP_MEM_START : std_logic_vector(23 downto 0) := X"400000"; -- .tap files

	signal pll_locked_in : std_logic_vector(1 downto 0);
	signal pll_locked : std_logic;
	signal pll_areset : std_logic;
	signal pll_scanclk : std_logic;
	signal pll_scandata : std_logic;
	signal pll_scanclkena : std_logic;
	signal pll_configupdate : std_logic;
	signal pll_scandataout : std_logic;
	signal pll_scandone : std_logic;
	signal pll_rom_address : std_logic_vector(7 downto 0);
	signal pll_write_rom_ena : std_logic;
	signal pll_write_from_rom : std_logic;
	signal pll_reconfig : std_logic;
	signal pll_reconfig_busy : std_logic;
	signal pll_reconfig_reset : std_logic;
	signal pll_reconfig_state : std_logic_vector(1 downto 0) := "00";
	signal pll_reconfig_timeout : integer;
	signal q_reconfig_pal : std_logic_vector(0 downto 0);
	signal q_reconfig_ntsc : std_logic_vector(0 downto 0);
	signal pll_rom_q : std_logic;
	signal pll_reconfig_ena : std_logic;
	signal c64_clk_rate     : integer;

	signal i2c_start : std_logic;
	signal i2c_read : std_logic;
	signal i2c_addr : std_logic_vector(6 downto 0);
	signal i2c_subaddr : std_logic_vector(7 downto 0);
	signal i2c_wdata : std_logic_vector(7 downto 0);
	signal i2c_rdata : std_logic_vector(7 downto 0);
	signal i2c_end : std_logic;
	signal i2c_ack : std_logic;

	signal phi: std_logic;
	signal c1541_reset: std_logic;
	signal c1541_reset_x: std_logic;
	-- 1541 ROM in SDRAM
	constant C1541_ROM_START : std_logic_vector(23 downto 0) := X"0F4000";
	signal drv_cycle      : std_logic;
	signal c64_slot       : std_logic;
	signal cart_wr_ok     : std_logic;
	signal dbg_req_s      : std_logic_vector(2 downto 0) := "000";
	signal dbg_ack_r      : std_logic := '0';
	signal dbg_busy       : std_logic := '0';
	signal dbg_ce         : std_logic := '0';
	signal dbg_res        : std_logic_vector(1 downto 0) := "00";
	signal dbg_idle0_d    : std_logic := '0';
	signal dbg_wr         : std_logic := '0';
	signal dbg_a          : std_logic_vector(31 downto 0) := (others => '0');
	signal dbg_wd         : std_logic_vector(7 downto 0) := (others => '0');
	signal dbg_rd         : std_logic_vector(7 downto 0) := (others => '0');
	signal dbg_snap_hi    : std_logic_vector(7 downto 0) := (others => '0');
	signal dbg_cpu_addr   : unsigned(15 downto 0);
	signal dbg_cpu_io     : unsigned(7 downto 0);
	signal dbg_turbo      : std_logic_vector(1 downto 0) := "00"; -- USB turbo override
	signal dbg_turbo_cnt  : unsigned(15 downto 0);
	signal dbg_turbo_last : unsigned(15 downto 0) := (others => '0');
	signal dbg_turbo_frm  : unsigned(15 downto 0) := (others => '0');
	signal dbg_iec_hold   : std_logic;
	signal dbg_turbo_en   : std_logic;
	signal dbg_vs_d       : std_logic := '0';
	-- USB monitor (debug window $80-$9F)
	signal mon_bp_en      : std_logic_vector(3 downto 0) := "0000";
	signal mon_bp_mode    : std_logic_vector(7 downto 0) := (others => '0');
	signal mon_cause      : std_logic_vector(2 downto 0);
	signal mon_watch      : std_logic_vector(47 downto 0);
	signal mon_bp         : unsigned(63 downto 0) := (others => '0');
	signal mon_brk_t      : std_logic := '0';
	signal mon_run_t      : std_logic := '0';
	signal mon_step_t     : std_logic := '0';
	signal mon_halted     : std_logic;
	signal mon_cnt        : unsigned(7 downto 0);
	signal mon_pc         : unsigned(15 downto 0);
	signal mon_regs       : std_logic_vector(63 downto 0);
	signal turbo_sel_eff  : std_logic_vector(1 downto 0);
	signal dot_locked     : std_logic;
	signal dbg_ext        : std_logic_vector(31 downto 0);
	signal dbg_kaw        : unsigned(39 downto 0);
	signal bus_keys_i     : std_logic_vector(63 downto 0);
	signal bus_joy1_i, bus_joy2_i : std_logic_vector(4 downto 0);
	signal dbg_force      : std_logic := '0';
	signal dbg_bus_req    : std_logic := '0';
	signal dbg_bus_we     : std_logic := '0';
	signal dbg_bus_a      : unsigned(15 downto 0) := (others => '0');
	signal dbg_bus_d      : unsigned(7 downto 0) := (others => '0');
	signal dbg_bus_ack    : std_logic;
	signal dbg_bus_q      : unsigned(7 downto 0);
	signal dbg_tr_filt    : unsigned(7 downto 0) := X"D4";
	signal dbg_tr_q       : std_logic_vector(31 downto 0);
	signal dbg_tr_idx     : unsigned(7 downto 0);
	signal bus_a_u        : unsigned(15 downto 0);
	signal bus_d_u        : unsigned(7 downto 0);
	signal drv_mtr        : std_logic_vector(DRIVE_N-1 downto 0) := (others => '0');
	signal drv_mtr_s      : std_logic_vector(1 downto 0) := "00";
	signal drv_cycleD     : std_logic := '0';
	signal drv_rom_a      : std_logic_vector(13 downto 0);
	signal drv_a_s1, drv_a_s2, drv_a_coh, drv_fetch_a : std_logic_vector(13 downto 0) := (others => '0');
	signal drv_data       : std_logic_vector(7 downto 0) := (others => '1');
	signal drv_tgl        : std_logic := '0';
	signal drv_tgl_s      : std_logic_vector(2 downto 0) := (others => '0');
	signal drv_rom_q      : std_logic_vector(7 downto 0) := (others => '1');
	signal idle0: std_logic;
	signal idle: std_logic;
	signal ces: std_logic_vector(3 downto 0);
	signal reu_cycle: std_logic;
	signal mist_cycle: std_logic;
	signal mist_cycle_wr: std_logic;
	signal mist_cycleD: std_logic;
	signal mist_wr_cycle: std_logic;
	-- REU download FIFO (one M9K): absorbs SPI bursts while REU DMA owns the IEC slot
	type rf_mem_t is array(0 to 511) of std_logic_vector(7 downto 0);
	signal rf_mem : rf_mem_t;
	signal rf_wa, rf_ra : unsigned(9 downto 0) := (others => '0');
	signal rf_q, rf_hold : std_logic_vector(7 downto 0);
	signal rf_we, rf_ne_d, reu_dl_busy : std_logic := '0';
	signal mist_wr_cycleD: std_logic;
	signal mist_cycle_rD: std_logic;
	signal rom_loaded : std_logic;
	signal buttons: std_logic_vector(1 downto 0);

	-- signals to connect "data_io" for direct PRG injection
	signal ioctl_wr: std_logic;
	signal ioctl_addr: std_logic_vector(24 downto 0);
	signal ioctl_data: std_logic_vector(7 downto 0);
	signal ioctl_index: std_logic_vector(7 downto 0);
	signal ioctl_ram_addr: std_logic_vector(23 downto 0);
	signal ioctl_ram_data: std_logic_vector(7 downto 0);
	signal ioctl_load_addr  : std_logic_vector(23 downto 0);
	signal ioctl_ram_wr: std_logic;
	signal ioctl_bs: std_logic_vector(1 downto 0); -- byte select
	signal ioctl_download: std_logic;
	-- USB download port: feeds the same ioctl path as the OSD file loader
	signal dio_download   : std_logic;
	signal dio_index      : std_logic_vector(7 downto 0);
	signal dio_wr         : std_logic;
	signal dio_addr       : std_logic_vector(24 downto 0);
	signal dio_data       : std_logic_vector(7 downto 0);
	signal usb_dl         : std_logic := '0';
	signal usb_sel        : std_logic := '0';  -- USB owns the ioctl signals (kept after close)
	signal usb_dl_index   : std_logic_vector(7 downto 0) := (others => '0');
	signal usb_dl_wr      : std_logic := '0';
	signal usb_dl_addr    : std_logic_vector(24 downto 0) := (others => '0');
	signal usb_dl_next    : std_logic_vector(24 downto 0) := (others => '0');
	signal usb_dl_data    : std_logic_vector(7 downto 0) := (others => '0');
	signal usb_detach     : std_logic := '0';
	signal usb_detach_cnt : unsigned(3 downto 0) := (others => '0');

	signal prg_reg_update: std_logic;
	signal prg_start: std_logic_vector(15 downto 0);
	signal prg_end: std_logic_vector(15 downto 0);
	signal prg_data: std_logic_vector(7 downto 0);

	signal c64_rnw: std_logic;
	signal c64_addr: std_logic_vector(15 downto 0);
	signal c64_data_in: std_logic_vector(7 downto 0);
	signal c64_data_out: std_logic_vector(7 downto 0);

	signal c64_ram_din:  std_logic_vector(7 downto 0);
	signal c64_ram_dout: std_logic_vector(7 downto 0);

	signal sdram_addr: std_logic_vector(23 downto 0);
	signal sdram_data_out: std_logic_vector(15 downto 0);
	signal sdram_data_in: std_logic_vector(15 downto 0);
	signal sdram_bs: std_logic_vector(1 downto 0);

--	cartridge signals LCA
	signal cart_id 			: std_logic_vector(15 downto 0);					-- cart ID or cart type
	signal cart_bank_laddr 	: std_logic_vector(15 downto 0) := (others => '0'); -- 1st bank loading address
	signal cart_bank_size 	: std_logic_vector(15 downto 0) := (others => '0'); -- length of each bank
	signal cart_bank_num 	: std_logic_vector(15 downto 0) := (others => '0'); -- bank number
	signal cart_bank_type 	: std_logic_vector(7 downto 0) := (others => '0');	 -- bank type
	signal cart_exrom			: std_logic_vector(7 downto 0);					-- CRT file EXROM status
	signal cart_game			: std_logic_vector(7 downto 0);					-- CRT file GAME status
	signal cart_attached		: std_logic;
	signal game					: std_logic;											-- game line to cpu
	signal exrom				: std_logic;											-- exrom line to cpu
	signal IOE_rom 			: std_logic;
	signal IOF_rom 			: std_logic;
	signal max_ram 			: std_logic;
	signal cart_loading 			:  std_logic;
	signal cart_data_out    : std_logic_vector(7 downto 0);
	signal cart_data_oe     : std_logic;

	signal cart_hdr_wr	   : std_logic;

	signal IOE					: std_logic;												-- IOE signal
	signal IOF					: std_logic;												-- IOF signal
	signal cartridge_reset	: std_logic;												-- FLAG to reset once cart loaded
	signal reset_crt        : std_logic;	
	signal romL             : std_logic;												-- cart romL from buslogic LCA
	signal romH             : std_logic;												-- cart romH from buslogic LCA
	signal UMAXromH         : std_logic;												-- VIC II Ultimax access - LCA
	signal ext_sid_cs       : std_logic;
	signal cart_bank_lo_d   : std_logic_vector(7 downto 0);
	signal cart_bank_hi_d   : std_logic_vector(7 downto 0);

	signal CPU_hasbus		: std_logic;
	signal c64_ba        : std_logic;
	signal c1541rom_wr   : std_logic;

	-- midi signals
	signal midi_data     : std_logic_vector(7 downto 0);
	signal midi_oe       : std_logic;
	signal midi_irq_n    : std_logic;
	signal midi_nmi_n    : std_logic;
	signal midi_rx       : std_logic;
	signal midi_tx       : std_logic;

	signal joyA : std_logic_vector(31 downto 0);
	signal joyB : std_logic_vector(31 downto 0);
	signal joyC : std_logic_vector(31 downto 0);
	signal joyD : std_logic_vector(31 downto 0);
	signal joyA_int : std_logic_vector(6 downto 0);
	signal joyB_int : std_logic_vector(6 downto 0);
	signal joyA_c64 : std_logic_vector(6 downto 0);
	signal joyB_c64 : std_logic_vector(6 downto 0);
	signal joyC_c64 : std_logic_vector(6 downto 0);
	signal joyD_c64 : std_logic_vector(6 downto 0);
	signal potA_x   : std_logic_vector(7 downto 0);
	signal potA_y   : std_logic_vector(7 downto 0);
	signal potB_x   : std_logic_vector(7 downto 0);
	signal potB_y   : std_logic_vector(7 downto 0);
	signal reset_key : std_logic;
	signal joyA_fire_o : std_logic;
	signal joyB_fire_o : std_logic;

	signal conf_str_addr : std_logic_vector(10 downto 0);
	signal conf_str_char : std_logic_vector(7 downto 0);

	signal status         : std_logic_vector(63 downto 0);

	-- status(7) and status(12) are not used
	type st_drive_t is array(0 to 3) of std_logic_vector(1 downto 0);
	signal st_drive            : st_drive_t;                   -- status(43/42-41/40-39/38-37/36);
	signal st_mouse_neos       : std_logic;                    -- status(32)
	signal st_vic_variant      : std_logic_vector(1 downto 0); -- status(31 downto 30)
	signal st_mouse_port       : std_logic_vector(1 downto 0); -- status(29 downto 28)
	signal st_user_port        : std_logic_vector(1 downto 0); -- (removed)
	signal st_drive_id         : std_logic_vector(1 downto 0); -- status(27 downto 26)
	signal drv_id_d            : std_logic_vector(1 downto 0) := "00";
	signal st_midi             : std_logic_vector(2 downto 0); -- status(23 downto 25)
	signal st_reu              : std_logic_vector(2 downto 0); -- status(22 downto 20)
	signal st_tape_progress    : std_logic;                    -- status(19)
	signal st_tape_sound       : std_logic;                    -- status(18)
	signal st_tap_play_btn     : std_logic;                    -- status(17)
	signal st_disk_readonly    : std_logic;                    -- status(16)
	signal st_sid_mode         : std_logic_vector(2 downto 0); -- status(15 downto 13)
	signal st_turbo            : std_logic_vector(1 downto 0); -- status(11 downto 10)
	signal st_scandoubler_fx   : std_logic_vector(1 downto 0); -- status(9 downto 8)
	signal st_audio_filter_off : std_logic;                    -- status(6)
	signal st_palette          : unsigned(2 downto 0);            -- status(35 downto 33)
	signal st_uci              : std_logic;                       -- status(44)
	signal uci_dout            : std_logic_vector(7 downto 0);
	signal uci_oe              : std_logic;
	signal vpl_download        : std_logic;
	signal pal_sel             : unsigned(3 downto 0);
	signal pal_we              : std_logic;
	signal pal_idx             : unsigned(3 downto 0);
	signal pal_rgb             : std_logic_vector(23 downto 0);
	signal uci_spi_dout        : std_logic_vector(7 downto 0);
	signal uci_reu_base        : std_logic_vector(23 downto 0);
	signal st_detach_cartdrige : std_logic;                    -- status(5)
	signal st_cia_mode         : std_logic;                    -- status(4)
	signal st_swap_joystick    : std_logic;                    -- status(3)
	signal st_ntsc             : std_logic;                    -- status(2)
	signal st_normal_reset     : std_logic;                    -- status(1)
	signal st_reset            : std_logic;                    -- status(0)

	signal sd_lba         : std_logic_vector(31 downto 0);
	signal sd_cnt         : std_logic_vector(7 downto 0);
	signal sd_rd          : std_logic_vector(DRIVE_N-1 downto 0);
	signal sd_wr          : std_logic_vector(DRIVE_N-1 downto 0);
	signal sd_ack_x       : std_logic_vector(DRIVE_N-1 downto 0);
	signal sd_ack_conf    : std_logic;
	signal sd_conf        : std_logic;
	signal sd_sdhc        : std_logic;
	signal sd_buff_addr   : std_logic_vector(16 downto 0);
	signal sd_buff_dout   : std_logic_vector(7 downto 0);
	signal sd_buff_din    : std_logic_vector(7 downto 0);
	signal sd_buff_wr     : std_logic;
	signal sd_change      : std_logic_vector(DRIVE_N-1 downto 0);
	-- USB disk (usb_disk.vhd): user_io side of the SD block interface, and the muxes
	signal sd_rd_io, sd_wr_io, sd_ack_x_io : std_logic_vector(DRIVE_N-1 downto 0);
	signal sd_buff_addr_io : std_logic_vector(16 downto 0);
	signal sd_buff_dout_io : std_logic_vector(7 downto 0);
	signal sd_buff_wr_io   : std_logic;
	signal ud_own, ud_mounted, ud_g64, ud_ro, ud_change, ud_ack, ud_bwr : std_logic;
	signal ud_baddr        : std_logic_vector(8 downto 0);
	signal ud_bdout        : std_logic_vector(7 downto 0);
	signal ud_we           : std_logic := '0';
	signal ud_waddr        : std_logic_vector(3 downto 0) := (others => '0');
	signal ud_wd           : std_logic_vector(7 downto 0) := (others => '0');
	signal ud_rdata        : std_logic_vector(7 downto 0);
	signal ud_pend, ud_mem_ce, ud_mem_we, ud_mem_free : std_logic;
	signal ud_mem_addr     : std_logic_vector(23 downto 0);
	signal ud_mem_wd       : std_logic_vector(7 downto 0);
	signal drv_change_m, drv_mount_m, drv_g64_m : std_logic;
	signal sd_mount       : std_logic;
	signal sd_size        : std_logic_vector(63 downto 0);
	signal disk_readonly  : std_logic;
	signal old_download     : std_logic;	
	signal sdram_we : std_logic;
	signal sdram_ce : std_logic;

	signal ps2_clk : std_logic;
	signal ps2_dat : std_logic;
	signal mouse1_en    : std_logic;
	signal mouse2_en    : std_logic;
	signal mouse_neos   : std_logic;
	signal mouse_x      : signed( 8 downto 0);
	signal mouse_x_l    : signed( 8 downto 0);
	signal mouse_x_pos  : signed(10 downto 0);
	signal mouse_y      : signed( 8 downto 0);
	signal mouse_y_l    : signed( 8 downto 0);
	signal mouse_y_pos  : signed(10 downto 0);
	signal mouse_flags  : std_logic_vector(7 downto 0);
	signal mouse_btns   : std_logic_vector(1 downto 0);
	signal mouse_strobe : std_logic;

	signal neos_timeout : unsigned(14 downto 0);
	signal neos_state   : std_logic_vector(1 downto 0);
	signal neos_data    : std_logic_vector(3 downto 0);
	signal neos_clk     : std_logic;
	signal neos_clk_d   : std_logic;

	signal c64_iec_atn_i  : std_logic;
	signal c64_iec_atn_o  : std_logic;
	signal c64_iec_clk_o  : std_logic;
	signal c64_iec_data_o : std_logic;
	signal c64_iec_data_i : std_logic;
	signal c64_iec_clk_i  : std_logic;

	signal c1541_iec_atn_i  : std_logic;
	signal c1541_iec_clk_o  : std_logic_vector(DRIVE_N-1 downto 0);
	signal c1541_iec_data_o : std_logic_vector(DRIVE_N-1 downto 0);
	signal c1541_iec_atn_o  : std_logic;
	signal c1541_iec_data_i : std_logic;
	signal c1541_iec_clk_i  : std_logic;

	signal pa2_in	: std_logic;
	signal pa2_out  : std_logic;
	signal pb_in	: std_logic_vector(7 downto 0);
	signal pb_out	: std_logic_vector(7 downto 0);
	signal flag2_n  : std_logic;
	signal sp1_out  : std_logic;
	signal sp2_in   : std_logic;
	signal cnt2_in  : std_logic;

	signal tv15Khz_mode   : std_logic;
	signal ypbpr          : std_logic;
	signal no_csync       : std_logic;
	signal ntsc_init_mode : std_logic := '0';
	signal ntsc_init_mode_d: std_logic;
	signal ntsc_init_mode_d2: std_logic;
	signal ntsc_init_mode_d3: std_logic;
	signal ntsc_div   : unsigned(15 downto 0) := (others => '0');
	signal ntsc_win   : std_logic := '0';
	signal ntsc_win_s : std_logic_vector(2 downto 0) := "000";
	signal ntsc_cnt   : unsigned(17 downto 0) := (others => '0');
	signal ntsc_det   : std_logic := '0';   -- the real C64 is NTSC (measured)

	signal rom_ce : std_logic;
	signal c64_rom_addr : unsigned(15 downto 0);

	signal clk_c64 : std_logic;	-- 31.527mhz (PAL), 32.727mhz(NTSC) clock source
	signal clk_ram : std_logic; -- 2 x clk_c64
	signal clk32   : std_logic; -- 32mhz
	signal todclk : std_logic;
	signal toddiv : std_logic_vector(19 downto 0);
	signal toddiv3 : std_logic_vector(1 downto 0);

	signal ram_ce : std_logic;
	signal ram_we : std_logic;
	signal r : unsigned(7 downto 0);
	signal g : unsigned(7 downto 0);
	signal b : unsigned(7 downto 0);
	signal hsync : std_logic;
	signal vsync : std_logic;
	signal hblank : std_logic;
	signal vblank : std_logic;

	signal audio_data_l : std_logic_vector(17 downto 0);
	signal audio_data_r : std_logic_vector(17 downto 0);
	signal audio_data_l_mix : std_logic_vector(17 downto 0);

	signal cass_motor  : std_logic;
	signal cass_write  : std_logic;
	signal cass_sense  : std_logic;
	signal cass_read   : std_logic;
	signal cass_run    : std_logic;
	signal ear_input   : std_logic;
	
	signal tap_mem_ce     : std_logic;
	signal tap_mem_ce_res : std_logic;
	signal tap_play_addr  : std_logic_vector(23 downto 0) := TAP_MEM_START;
	signal tap_last_addr  : std_logic_vector(23 downto 0) := TAP_MEM_START;
	signal tap_reset      : std_logic;
	signal tap_wrreq      : std_logic;
	signal tap_wrfull     : std_logic;
	signal tap_fifo_error : std_logic;
	signal tap_version    : std_logic_vector(1 downto 0);
	signal tap_playstop_key : std_logic;
	signal progress       : std_logic;
	signal progress_ce_pix: std_logic_vector(1 downto 0);

	signal reset_counter    : integer;
	-- the real C64's chips (SID, CIAs) are held in reset for at least this many
	-- clk_c64 ticks (~2 ms) per reset, and the core's CPU starts only after that
	signal real_rst_cnt     : integer range 0 to 65535 := 0;
	signal st_full_reset    : std_logic;
	signal kaw_full         : std_logic := '0';
	-- Kawari video RAM in SDRAM
	signal vram_req, vram_we, vram_ok, vram_ref_inh, vram_slot0 : std_logic;
	signal vram_addr        : std_logic_vector(15 downto 0);
	signal vram_din, vram_q : std_logic_vector(7 downto 0);
	signal vram_pair        : std_logic;
	signal vram_din2        : std_logic_vector(7 downto 0);
	signal vram_misalign    : std_logic_vector(7 downto 0);
	signal reset_n          : std_logic;
	signal led_disks        : std_logic;
	signal freeze_key  :   std_logic;
	signal cart_freeze :   std_logic;
	signal nmi         :  std_logic;
	signal nmi_ack     :  std_logic;
	signal erasing          : std_logic;
	signal c64_addr_temp    : std_logic_vector(23 downto 0);
	signal cart_blk_len     : std_logic_vector(31 downto 0);	
	signal cart_hdr_cnt     : std_logic_vector(3 downto 0);
	signal erase_cartram    : std_logic := '0';
	signal force_erase      : std_logic;
	signal mem_ce           : std_logic;
	
	signal uart_rxD         : std_logic_vector(3 downto 0);
	signal uart_rx_filtered : std_logic;

	-- DMA/REU
	signal reu_enable       : std_logic;
	signal reu_rommask      : std_logic_vector( 4 downto 0);

	signal reu_addr         : std_logic_vector(15 downto 0);
	signal reu_rnw          : std_logic;
	signal reu_din          : std_logic_vector( 7 downto 0);
	signal reu_dout         : std_logic_vector( 7 downto 0);
	signal reu_oe           : std_logic;
	signal reu_dma_act      : std_logic;
	signal reu_irq_n        : std_logic;
	signal dma_n            : std_logic := '1';

	signal reu_ram_addr     : std_logic_vector(23 downto 0);
	signal reu_ram_ce       : std_logic := '0';
	signal reu_ram_we       : std_logic;
	signal reu_ram_di       : std_logic_vector( 7 downto 0);
	signal reu_ram_do       : std_logic_vector( 7 downto 0);
	
begin

	-- 1541/tape activity led
	LED <= not ioctl_download and not led_disks and cass_motor;
	cart_freeze <= freeze_key or not C64_FREEZE_N;

	-- use iec and the first set of idle cycles for mist access
	mist_cycle <= '1' when ces = "1011" or idle0 = '1' else '0'; 

	-- reu uses the iec cycle (mutually exclusive with io-controller access)
	reu_cycle <= '1' when ces ="1011" else '0';
	-- download writes only complete in a mist slot the REU is not using
	mist_wr_cycle <= '1' when mist_cycle = '1' and not (reu_cycle = '1' and reu_ram_ce = '1') else '0';

	rf_we <= '1' when ioctl_wr = '1' and ioctl_index = FILE_REU else '0';
	reu_dl_busy <= '1' when rf_wa /= rf_ra or ioctl_ram_wr = '1' or mist_cycle_wr = '1' else '0';
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			if rf_we = '1' then
				rf_mem(to_integer(rf_wa(8 downto 0))) <= ioctl_data;
			end if;
			rf_q <= rf_mem(to_integer(rf_ra(8 downto 0)));
		end if;
	end process;

	sd_sdhc <= '1';
	sd_conf <= '0';

	-- User io
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			conf_str_char <= conf_ram(to_integer(unsigned(conf_str_addr)));
		end if;
	end process;

	user_io_d : user_io
	generic map (
		--STRLEN => CONF_STR'length,
		ROM_DIRECT_UPLOAD => DIRECT_UPLOAD,
		PS2DIV => 1000,
		FEATURES => USER_IO_FEAT,
		SD_IMAGES => DRIVE_N
	)
	port map (
		clk_sys => clk_c64,
		clk_sd  => clk32,

		SPI_CLK => SPI_SCK,
		SPI_SS_IO => CONF_DATA0,
		uci_dout => uci_spi_dout,
		SPI_MISO => SPI_DO,
		SPI_MOSI => SPI_DI,

		joystick_0 => joyA,
		joystick_1 => joyB,
		joystick_2 => joyC,
		joystick_3 => joyD,

		--conf_str => to_slv(CONF_STR),
		conf_addr => conf_str_addr,
		conf_chr => conf_str_char,

		status => status,
		buttons => buttons,
		scandoubler_disable => tv15Khz_mode,
		ypbpr => ypbpr,
		no_csync => no_csync,

		i2c_start => i2c_start,
		i2c_read => i2c_read,
		i2c_addr => i2c_addr,
		i2c_subaddr => i2c_subaddr,
		i2c_dout => i2c_wdata,
		i2c_din => i2c_rdata,
		i2c_end => i2c_end,
		i2c_ack => i2c_ack,

		sd_lba => sd_lba,
		sd_cnt => sd_cnt,
		sd_rd => sd_rd_io,
		sd_wr => sd_wr_io,
		sd_ack_x => sd_ack_x_io,
		sd_ack_conf => sd_ack_conf,
		sd_conf => sd_conf,
		sd_sdhc => sd_sdhc,
		sd_buff_addr => sd_buff_addr_io,
		sd_dout => sd_buff_dout_io,
		sd_din => sd_buff_din,
		sd_dout_strobe => sd_buff_wr_io,
		img_mounted => sd_change,
		img_size => sd_size,
		ps2_kbd_clk => ps2_clk,
		ps2_kbd_data => ps2_dat,
		mouse_x => mouse_x,
		mouse_y => mouse_y,
		mouse_flags => mouse_flags,
		mouse_strobe => mouse_strobe
	);

	st_drive(3)         <= status(43 downto 42);
	st_drive(2)         <= status(41 downto 40);
	st_drive(1)         <= status(39 downto 38);
	st_drive(0)         <= status(37 downto 36);
	st_mouse_neos       <= '0';   -- options removed (cartridge core), see CONF_STR
	st_vic_variant      <= "00";
	st_mouse_port       <= status(29 downto 28);   -- PS/2 mouse as 1351: off, port 1, port 2
	st_user_port        <= "00";
	st_drive_id         <= status(27 downto 26);   -- internal drive ID: 8, 9, 10, 11
	st_midi             <= "000"; -- MIDI removed
	st_uci              <= status(44);
	st_reu              <= status(22 downto 20);
	st_tape_progress    <= '0';
	st_tape_sound       <= '0';
	st_tap_play_btn     <= '0';
	st_disk_readonly    <= status(16);
	st_sid_mode         <= "000";
	st_turbo            <= status(11 downto 10);
	st_scandoubler_fx   <= status(9 downto 8);
	st_audio_filter_off <= '0';
	st_palette          <= unsigned(status(35 downto 33));
	st_detach_cartdrige <= status(5) or usb_detach;
	st_cia_mode         <= '0';
	st_swap_joystick    <= '0';
	st_ntsc             <= status(2);   -- not in the OSD; only shown in debug $2F
	st_full_reset       <= status(45) or not C64_FULL_RESET_N;
	-- the real C64's /RESET follows every C64 reset (button, OSD, cartridge load);
	-- reset_n stays low until the real chips have had real_rst_cnt ticks of reset
	C64_RESET_OUT       <= not reset_n;
	st_normal_reset     <= status(1) or buttons(1) or not C64_RESET_N or st_full_reset;
	st_reset            <= status(0);

	data_io_d: data_io
	generic map (
		ROM_DIRECT_UPLOAD => DIRECT_UPLOAD
	)
	port map (
		clk_sys => clk_c64,
		SPI_SCK => SPI_SCK,
		SPI_SS2 => SPI_SS2,
		SPI_SS4 => SPI_SS4,
		SPI_DI => SPI_DI,
		SPI_DO => SPI_DO,

		clkref_n => '0',

		ioctl_download => dio_download,
		ioctl_index => dio_index,
		ioctl_wr => dio_wr,
		ioctl_addr => dio_addr,
		ioctl_dout => dio_data
	);

	-- From the start of a USB download until the OSD loader starts its next one, USB
	-- replaces data_io's outputs; the index stays after close so the end-of-download
	-- logic (cartridge attach, PRG pointers) sees which file finished.
	ioctl_download <= usb_dl       when usb_sel = '1' else dio_download;
	ioctl_index    <= usb_dl_index when usb_sel = '1' else dio_index;
	ioctl_wr       <= usb_dl_wr    when usb_sel = '1' else dio_wr;
	ioctl_addr     <= usb_dl_addr  when usb_sel = '1' else dio_addr;
	ioctl_data     <= usb_dl_data  when usb_sel = '1' else dio_data;

	cart_loading <= '1' when ioctl_download = '1' and ioctl_index = FILE_CRT else '0';

	cart : cartridge
	port map (
		romL => romL,		
		romH => romH,	
		UMAXromH => UMAXromH,
		IOE => IOE,
		IOF => IOF,
		mem_write => not ram_we,	
		mem_ce => not ram_ce,
		mem_ce_out => mem_ce,
		mem_write_ok => cart_wr_ok,

		clk32 => clk_c64,
		reset => reset_n,
		reset_out => reset_crt,
		
		cart_id => cart_id,		
		cart_exrom => cart_exrom,
		cart_game => cart_game,

		cart_bank_laddr => cart_bank_laddr,
		cart_bank_size => cart_bank_size,
		cart_bank_num => cart_bank_num,
		cart_bank_type => cart_bank_type,
		cart_bank_raddr => ioctl_load_addr,
		cart_bank_wr => cart_hdr_wr,
		
	 	cart_attached => cart_attached,
		cart_loading => cart_loading,
		
		c64_mem_address_in => c64_addr,
		c64_data_out => c64_data_out,
		data_out => cart_data_out,
		data_oe => cart_data_oe,

		sdram_address_out => c64_addr_temp,
		exrom	=> exrom,							
		game => game,
		IOE_ena => ioE_rom,
		IOF_ena => ioF_rom,
		max_ram => max_ram,
		ext_sid_cs => ext_sid_cs,
		dbg_bank_lo => cart_bank_lo_d,
		dbg_bank_hi => cart_bank_hi_d,
		freeze_key => cart_freeze,
		nmi => nmi,
		nmi_ack => nmi_ack
	);

	-- MIDI removed: the Chameleon has no MIDI/UART pins to drive
	midi_data  <= x"FF";
	midi_oe    <= '0';
	midi_irq_n <= '1';
	midi_nmi_n <= '1';
	midi_tx    <= '1';

	uci_pal : entity work.uci_palette
	port map (
		clk          => clk_c64,
		reset        => not reset_n,
		uci_enable   => st_uci,
		phi          => phi,
		iof          => IOF,
		addr         => c64_addr,
		rnw          => c64_rnw,
		din          => c64_data_out,
		dout         => uci_dout,
		oe           => uci_oe,
		vpl_download => vpl_download,
		vpl_wr       => ioctl_wr,
		vpl_data     => ioctl_data,
		menu_palette => st_palette,
		palette_sel  => pal_sel,
		pal_we       => pal_we,
		pal_idx      => pal_idx,
		pal_rgb      => pal_rgb,
		spi_sck      => SPI_SCK,
		spi_ss       => CONF_DATA0,
		spi_mosi     => SPI_DI,
		spi_dout     => uci_spi_dout,
		reu_base     => uci_reu_base,
		reu_busy     => reu_dl_busy
	);
	vpl_download <= '1' when ioctl_download = '1' and ioctl_index = FILE_VPL else '0';

	process(clk_c64)
	begin
		if rising_edge(clk_c64) then

			old_download <= ioctl_download;
			mist_cycleD <= mist_cycle;
			mist_wr_cycleD <= mist_wr_cycle;
			if rf_we = '1' then
				rf_wa <= rf_wa + 1;
			end if;
			if rf_wa /= rf_ra then rf_ne_d <= '1'; else rf_ne_d <= '0'; end if;
			if ioctl_ram_wr = '0' and rf_ne_d = '1' and rf_wa /= rf_ra then
				rf_hold <= rf_q;
				rf_ra <= rf_ra + 1;
				ioctl_ram_wr <= '1';
			end if;
			cart_hdr_wr <= '0';

			-- prepare mist cycle write
			if mist_cycle = '0' and mist_cycle_wr = '0' and ioctl_ram_wr = '1' then
				ioctl_ram_wr <= '0';
				ioctl_ram_addr <= ioctl_load_addr;
				ioctl_load_addr <= ioctl_load_addr + 1;
				if erasing = '1' then
					-- fill RAM with 64 bytes 0, 64 bytes ff
					-- same as VICE uses
					-- Freeload and probably some more code depend on some kind of pattern
					ioctl_ram_data  <= (others => ioctl_load_addr(6));
				elsif prg_reg_update = '1' then
					ioctl_ram_data <= prg_data;
				elsif ioctl_index = FILE_REU then
					ioctl_ram_data <= rf_hold;
				else
					ioctl_ram_data <= ioctl_data;
				end if;
				mist_cycle_wr <= '1';
			end if;
			-- second mist cycle - SDRAM data written, disable WE on the next
			if mist_wr_cycle = '1' and mist_wr_cycleD = '1' and mist_cycle_wr = '1' then
				mist_cycle_wr <= '0';
			end if;

			if ioctl_wr='1' then
				ioctl_bs <= "01"; -- everything in the low half, except REU

				if ioctl_index = FILE_BOOT or ioctl_index = FILE_ROM then
					if ioctl_addr = 0 then
						ioctl_load_addr <= C64_ROM_START;
					end if;
					if ioctl_addr(24 downto 15) = 0 then
						ioctl_ram_wr <= '1';
					end if;
				end if;

				if ioctl_index = FILE_PRG then
					if ioctl_addr = 0 then
						ioctl_load_addr(7 downto 0) <= ioctl_data;
						prg_start(7 downto 0) <= ioctl_data;
					elsif(ioctl_addr = 1) then
						ioctl_load_addr(23 downto 8) <= x"00"&ioctl_data;
						prg_start(15 downto 8) <= ioctl_data;
					else
						ioctl_ram_wr <= '1';
					end if;
				end if;

				if ioctl_index = FILE_CRT then -- e0(MAX)
					if ioctl_addr = 0 then
						ioctl_load_addr <= CRT_MEM_START;
						cart_blk_len <= (others => '0');
						cart_hdr_cnt <= (others => '0');
					end if;

					if(ioctl_addr = X"16") then cart_id(15 downto 8)  <= ioctl_data; end if;
					if(ioctl_addr = X"17") then cart_id(7 downto 0)   <= ioctl_data; end if;
					if(ioctl_addr = X"18") then cart_exrom(7 downto 0)<= ioctl_data; end if;
					if(ioctl_addr = X"19") then cart_game(7 downto 0) <= ioctl_data; end if;

					if(ioctl_addr >= X"40") then
						if cart_blk_len = 0 and cart_hdr_cnt = 0 then
							cart_hdr_cnt <= X"1";
							if ioctl_load_addr(12 downto 0) /= 0 then
							   -- align to 8KB boundary
								ioctl_load_addr(12 downto 0) <= '0' & X"000";
								ioctl_load_addr(23 downto 13) <= ioctl_load_addr(23 downto 13) + "1";
							end if;
						elsif cart_hdr_cnt /= 0 then
							cart_hdr_cnt <= cart_hdr_cnt + "1";
							if(cart_hdr_cnt = 4)  then cart_blk_len(31 downto 24)  <= ioctl_data; end if;
							if(cart_hdr_cnt = 5)  then cart_blk_len(23 downto 16)  <= ioctl_data; end if;
							if(cart_hdr_cnt = 6)  then cart_blk_len(15 downto 8)   <= ioctl_data; end if;
							if(cart_hdr_cnt = 7)  then cart_blk_len(7 downto 0)    <= ioctl_data; end if;
							if(cart_hdr_cnt = 8)  then cart_blk_len <= cart_blk_len - X"10";		 end if;
							if(cart_hdr_cnt = 9)  then cart_bank_type              <= ioctl_data; end if;
							if(cart_hdr_cnt = 10) then cart_bank_num(15 downto 8)  <= ioctl_data; end if;
							if(cart_hdr_cnt = 11) then cart_bank_num(7 downto 0)   <= ioctl_data; end if;
							if(cart_hdr_cnt = 12) then cart_bank_laddr(15 downto 8)<= ioctl_data; end if;
							if(cart_hdr_cnt = 13) then cart_bank_laddr(7 downto 0) <= ioctl_data; end if;
							if(cart_hdr_cnt = 14) then cart_bank_size(15 downto 8) <= ioctl_data; end if;
							if(cart_hdr_cnt = 15) then cart_bank_size(7 downto 0)  <= ioctl_data; end if;
							if(cart_hdr_cnt = 15) then cart_hdr_wr <= '1';                        end if;
						else
							cart_blk_len <= cart_blk_len - "1";
							ioctl_ram_wr <= '1';
						end if;
					end if;
				end if;

				if ioctl_index = FILE_TAP or ioctl_index = FILE_IDX then
					if ioctl_addr = 0 then
						ioctl_load_addr <= TAP_MEM_START;
						ioctl_ram_data <= ioctl_data;
					end if;
					ioctl_ram_wr <= '1';
				end if;

				if ioctl_index = FILE_REU then
					ioctl_bs <= "10";
					if ioctl_addr = 0 then
						ioctl_load_addr <= uci_reu_base; -- 0 for menu loads, set by UCI LOAD_REU
					end if;
					-- byte goes through rf_mem (pushed by rf_we)
				end if;

			end if;

			-- PRG download finished, start updating system variables
			if old_download ='1' and ioctl_download = '0' and ioctl_index = FILE_PRG then
				ioctl_load_addr <= (others => '0');
				prg_end <= ioctl_ram_addr(15 downto 0) + 1;
				prg_reg_update <= '1';
			end if;

			-- PRG system variable updating control
			if prg_reg_update = '1' and mist_cycle = '1' and mist_cycleD = '1' then
				ioctl_bs <= "01";
				case ioctl_load_addr(7 downto 0) is
				when x"2b"|x"ac" => prg_data <= prg_start(7 downto 0); ioctl_ram_wr <= '1';
				when x"2c"|x"ad" => prg_data <= prg_start(15 downto 8); ioctl_ram_wr <= '1';
				when x"2d"|x"2f"|x"31"|x"ae" => prg_data <= prg_end(7 downto 0); ioctl_ram_wr <= '1';
				when x"2e"|x"30"|x"32"|x"af" => prg_data <= prg_end(15 downto 8); ioctl_ram_wr <= '1';
				when others => ioctl_load_addr <= ioctl_load_addr + 1;
				end case;

				-- finish at $100
				if ioctl_load_addr(15 downto 0) = x"0100" then
					prg_reg_update <= '0';
				end if;
			end if;

			-- cart added
			if old_download /= ioctl_download and ioctl_index = FILE_CRT then
				cart_attached <= old_download;
			end if;

			-- cart removed
			if st_detach_cartdrige = '1' then
				cart_attached <= '0';
				erase_cartram <= '1';
			end if;

			-- start RAM erasing
			-- (not during a download: the boot ROM download shares ioctl_load_addr)
			if erasing='0' and force_erase = '1' and ioctl_download = '0' then
				erasing <='1';
				ioctl_load_addr <= (others => '0');
			end if;

			-- RAM erasing control
			-- a download that starts while erasing wins (NTSC black screen: the erase
			-- overwrote the boot ROM as it arrived)
			if erasing = '1' and ioctl_download = '1' then
				erasing <= '0';
				ioctl_ram_wr <= '0';
			elsif erasing = '1' and mist_cycle = '1' and mist_cycleD = '1' and ioctl_download = '0' then
				ioctl_bs <= "01";
				-- erase up to 0xFFFF
				if ioctl_load_addr(16 downto 0) = '1'&x"0000" then
					if ioctl_load_addr < CRT_MEM_START and erase_cartram = '1' then
						ioctl_load_addr <= CRT_MEM_START;
						ioctl_ram_wr <= '1';
					else
						erasing <= '0';
						erase_cartram <= '0';
					end if;
				else
					ioctl_ram_wr <= '1';
				end if;
			end if;

		end if;
	end process;

	c1541rom_wr <= '0'; -- 1541 ROM is loaded into SDRAM with the boot ROM

	-- 1541 ROM fetch: address into clk_c64 (coherence check), SDRAM read in
	-- drv_cycle slots, data back to clk32 via a toggle handshake.
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			drv_a_s1 <= drv_rom_a;
			drv_a_s2 <= drv_a_s1;
			if drv_a_s1 = drv_a_s2 then
				drv_a_coh <= drv_a_s2;
			end if;
			drv_cycleD <= drv_cycle;
			if drv_cycle = '0' then
				drv_fetch_a <= drv_a_coh;
			end if;
			if drv_cycle = '0' and drv_cycleD = '1' then
				drv_data <= sdram_data_out(7 downto 0);
				drv_tgl <= not drv_tgl;
			end if;
		end if;
	end process;

	process(clk32)
	begin
		if rising_edge(clk32) then
			drv_tgl_s <= drv_tgl_s(1 downto 0) & drv_tgl;
			if drv_tgl_s(2) /= drv_tgl_s(1) then
				drv_rom_q <= drv_data;
			end if;
		end if;
	end process;

	-- keep the drive in reset until its ROM is in SDRAM
	c1541_reset_x <= '1' when c1541_reset = '1' or rom_loaded = '0' or
	                 (ioctl_download = '1' and (ioctl_index = FILE_BOOT or ioctl_index = FILE_ROM)) else '0';

	-- UART_RX synchronizer
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			uart_rxD <= uart_rxD(2 downto 0) & UART_RX;
			if uart_rxD = "0000" then uart_rx_filtered <= '0'; end if;
			if uart_rxD = "1111" then uart_rx_filtered <= '1'; end if;
		end if;
	end process;

	-- PLL Reconfig
	process(clk32, pll_locked)
	begin
		if pll_locked = '0' then
			rom_loaded <= '0';
		elsif rising_edge(clk32) then
			if ioctl_download = '1' then
				rom_loaded <= '1';
			end if;
		end if;
	end process;

	-- don't enable pll reconfig until the initial ROM loaded or in middle of a download
	pll_reconfig_ena <= not ioctl_download and rom_loaded;

	-- PAL/NTSC comes from the real C64: its dot clock drives clk_c64 (PAL 31.52 MHz,
	-- NTSC 32.72 MHz). Count clk_c64 ticks per 65536 ticks of the Chameleon's own
	-- 32.000 MHz clock: PAL ~64550, NTSC ~67010. The OSD setting is not used, so
	-- the Kawari model (6569 / 6567R8), drive speed and TOD always match the machine.
	process(clk32)
	begin
		if rising_edge(clk32) then
			ntsc_div <= ntsc_div + 1;
			if ntsc_div = x"FFFF" then ntsc_win <= not ntsc_win; end if;
		end if;
	end process;
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			ntsc_win_s <= ntsc_win_s(1 downto 0) & ntsc_win;
			if ntsc_win_s(2) /= ntsc_win_s(1) then
				if ntsc_cnt > 65536 then ntsc_det <= '1'; else ntsc_det <= '0'; end if;
				ntsc_cnt <= (others => '0');
			else
				ntsc_cnt <= ntsc_cnt + 1;
			end if;
		end if;
	end process;
	ntsc_init_mode <= ntsc_det;

	pll_rom_pal : entity work.rom_reconfig_pal
	port map(
		address => pll_rom_address,
		clock => clk32,
		rden => pll_write_rom_ena,
		q => q_reconfig_pal
	);

	pll_rom_ntsc : entity work.rom_reconfig_ntsc
	port map(
		address => pll_rom_address,
		clock => clk32,
		rden => pll_write_rom_ena,
		q => q_reconfig_ntsc
	);

	pll_rom_q <= q_reconfig_pal(0) when ntsc_init_mode_d2 = '0' else q_reconfig_ntsc(0);

	-- no PLL reconfiguration: the C64 clock is locked to the real C64's dot clock
	pll_reconfig_busy <= '0';

	process(clk32)
	begin
		if rising_edge(clk32) then
			ntsc_init_mode_d <= ntsc_init_mode;
			ntsc_init_mode_d2 <= ntsc_init_mode_d;
			pll_write_from_rom <= '0';
			pll_reconfig <= '0';
			pll_reconfig_reset <= '0';
			case pll_reconfig_state is
			when "00" =>
				if pll_reconfig_ena = '1' then
					if ntsc_init_mode_d3 /= ntsc_init_mode_d2 then
						ntsc_init_mode_d3 <= ntsc_init_mode_d2;
						pll_write_from_rom <= '1';
						pll_reconfig_state <= "01";
					end if;
				end if;
			when "01" =>
				pll_reconfig_state <= "10";
			when "10" =>
				if pll_reconfig_busy = '0' then
					pll_reconfig <= '1';
					pll_reconfig_state <= "11";
					pll_reconfig_timeout <= 1000;
				end if;
			when "11" =>
				pll_reconfig_timeout <= pll_reconfig_timeout - 1;
				if pll_reconfig_timeout = 1 then
					pll_reconfig_reset <= '1'; -- sometimes pll reconfig stuck in busy state
					pll_reconfig_state <= "00";
				end if;
				if pll_reconfig = '0' and pll_reconfig_busy = '0' then
					pll_reconfig_state <= "00";
				end if;
			when others => null;
			end case;
		end if;
	end process;

	-- clock for C64 and SDRAM
	pll : entity work.dotpll
	port map(
		inclk0 => DOTCLK,
		c0 => SDRAM_CLK,
		c1 => clk_c64,
		c2 => clk_ram,
		locked => dot_locked
	);

	-- clock for 1541
	pll_2 : entity work.pll
	port map(
		inclk0 => CLOCK_IN,
		c0 => clk32,
		locked => pll_locked
	);

	process(clk_c64, pll_locked, dot_locked)
	begin
		-- FPGA startup
		if pll_locked = '0' or dot_locked = '0' then
			reset_n <= '0';
			reset_counter <= 1000000;
		elsif rising_edge(clk_c64) then
			if real_rst_cnt /= 0 then
				real_rst_cnt <= real_rst_cnt - 1;
			end if;
			if st_full_reset = '1' then
				kaw_full <= '1';
			end if;
			-- Reset by IO controller reboot
			if st_reset = '1' then
				reset_counter <= 10000;
				reset_n <= '0';
				real_rst_cnt <= 65535;
			-- reset from cartridge, button, OSD
			elsif st_detach_cartdrige='1' or reset_crt='1' or st_normal_reset = '1' or
			(ioctl_download='1' and (ioctl_index = FILE_BOOT or ioctl_index = FILE_ROM or ioctl_index = FILE_CRT)) then
				-- hard reset
				reset_counter <= 255;
				reset_n <= '0';
				real_rst_cnt <= 65535;
			elsif reset_key = '1' then
				-- soft reset
				reset_counter <= 10;
				reset_n <= '0';
				real_rst_cnt <= 65535;
			elsif erasing ='1' then
				force_erase <= '0';
			elsif reset_counter = 0 and real_rst_cnt = 0 then
				reset_n <= '1';
				kaw_full <= '0';
			elsif ioctl_download = '0' and reset_counter /= 0 then
				reset_counter <= reset_counter - 1;
				if reset_counter = 100 then
						force_erase <='1';
				end if;
			end if;
		end if;
	end process;

	-- reu
	reu_din <= c64_data_out;
	reu_enable <= '0' when st_reu = "000" or (cart_attached = '1' and ioF_rom = '1') else '1';

	with st_reu select reu_rommask <=
		"00000" when "001",
		"00001" when "010",
		"00011" when "011",
		"00111" when "100",
		"01111" when "101",
		"11111" when others;

	reu: work.reu port map(
		clock    => clk_c64,
		reset    => not reset_n,
		enable   => reu_enable,
		rommask  => reu_rommask,
		-- expansion port
		phi      => phi,
		ba       => c64_ba,
		dma_n    => dma_n,
		iof      => IOF,
		addr     => c64_addr,
		rnw      => c64_rnw,
		irq_n    => reu_irq_n, -- useless, but implemented anyway
		din      => reu_din,
		dout     => reu_dout,
		addr_out => reu_addr,
		rnw_out  => reu_rnw,
		oe       => reu_oe,
		io_wait  => '1',      -- SID/CIAs on the real C64 bus
		dma_act  => reu_dma_act,

		-- REU RAM interface
		ram_addr => reu_ram_addr,
		ram_ce   => reu_ram_ce,
		ram_we   => reu_ram_we,
		ram_di   => reu_ram_di,
		ram_do   => reu_ram_do
	);

	-- sdram
	sdram_addr <= std_logic_vector(unsigned(C1541_ROM_START) + unsigned(drv_fetch_a)) when drv_cycle = '1' else
	              std_logic_vector(unsigned(C64_ROM_START) + c64_rom_addr) when mist_cycle = '0' and rom_ce = '0' else
	              c64_addr_temp when mist_cycle='0' else
	              reu_ram_addr when reu_cycle='1' and reu_ram_ce='1' else
	              ioctl_ram_addr when prg_reg_update = '1' or ioctl_download = '1' or erasing = '1' or reu_dl_busy = '1' else
	              dbg_a(23 downto 0) when dbg_ce = '1' else
	              ud_mem_addr when ud_mem_ce = '1' else
	              tap_play_addr;
	sdram_bs <= "01" when drv_cycle = '1' else
	            "10" when reu_ram_ce='1' and reu_cycle='1' else
	            ioctl_bs when mist_cycle_wr = '1' and mist_wr_cycle = '1' else
	            "01";
	sdram_data_in( 7 downto 0) <= c64_ram_dout when mist_cycle='0' else dbg_wd when dbg_ce = '1' else ud_mem_wd when ud_mem_ce = '1' else ioctl_ram_data;
	sdram_data_in(15 downto 8) <= ioctl_ram_data when mist_wr_cycle = '1' and mist_cycle_wr = '1' else reu_ram_do;
	c64_data_in <= uci_dout when uci_oe = '1' else reu_dout when reu_oe = '1' else midi_data when midi_oe = '1' else cart_data_out when cart_data_oe = '1' else sdram_data_out(7 downto 0);
	c64_ram_din <= sdram_data_out(7 downto 0);

	reu_ram_di <= sdram_data_out(15 downto 8);

	-- ram_we and rom_ce are active low
	sdram_ce <= '1' when drv_cycle = '1' else                     -- 1541 ROM fetch
	            ((mem_ce or not rom_ce) and c64_slot) when mist_cycle='0' else  -- C64 RAM/ROM/cart, own slots only
	             '1' when reu_ram_ce='1' and reu_cycle='1' else  -- REU access to REU RAM
	             mist_cycle_wr or tap_mem_ce or dbg_ce or ud_mem_ce;  -- IO-Controller/TAP player/USB debug/USB disk
	sdram_we <= '0' when drv_cycle = '1' else
	            (not ram_we and cart_wr_ok) when mist_cycle = '0' else
	            reu_ram_we when reu_ram_ce = '1' and reu_cycle = '1' else
	            mist_cycle_wr or (dbg_ce and dbg_wr) or ud_mem_we;

	SDRAM_CKE <= '1';

	sdr: sdram port map(
		sd_addr => SDRAM_A,
		sd_data => SDRAM_DQ,
		sd_ba => SDRAM_BA,
		sd_cs => SDRAM_nCS,
		sd_we => SDRAM_nWE,
		sd_ras => SDRAM_nRAS,
		sd_cas => SDRAM_nCAS,
		sd_dqml => SDRAM_DQML,
		sd_dqmh => SDRAM_DQMH,

		clk => clk_ram,
		addr => sdram_addr,
		din => sdram_data_in,
		dout => sdram_data_out,
		bs => sdram_bs,
		init => not pll_locked,
		we => sdram_we,
		refresh => idle and not vram_ref_inh,  -- no refresh while the hires display uses slot 1
		ce => sdram_ce,
		slot0 => vram_slot0,
		b_req => vram_req,
		b_we => vram_we,
		b_addr => vram_addr,
		b_din => vram_din,
		b_pair => vram_pair,
		b_din2 => vram_din2,
		b_dout => vram_q,
		b_ok => vram_ok,
		b_misalign => vram_misalign
	);

	audio_data_l_mix <= audio_data_l when st_tape_sound = '0' else
	                    audio_data_l + ((not (not cass_read or cass_write)) & "00000000000000");
--	                    (cass_read & "00000000000000000");

	dac : sigma_delta_dac
	port map (
		clk => clk_c64,
		ldatasum => audio_data_l_mix(17 downto 3),
		rdatasum => audio_data_r(17 downto 3),
		aleft => AUDIO_L,
		aright => AUDIO_R
	);

	c64_clk_rate <= 31520000 when ntsc_det = '0' else 32720000;
	my_i2s : i2s
	port map (
		clk => clk_c64,
		reset => '0',
		clk_rate => c64_clk_rate,
		sclk => I2S_BCK,
		lrclk => I2S_LRCK,
		sdata => I2S_DATA,
		left_chan  => audio_data_l_mix(17 downto 2),
		right_chan => audio_data_r(17 downto 2)
	);

	my_spdif : spdif
	port map (
		rst_i => '0',
		clk_i => clk_c64,
		clk_rate_i => c64_clk_rate,
		spdif_o => SPDIF_O,
		sample_i => audio_data_r(17 downto 2) & audio_data_l_mix(17 downto 2)
	);

	fpga64 : entity work.fpga64_sid_iec
	port map(
		clk32 => clk_c64,
		reset_n => reset_n,
		turbo_sel => "00",              -- no turbo: the CPU runs in lockstep with the real C64
		kbd_clk => not ps2_clk,
		kbd_dat => ps2_dat,

		std_logic_vector(ramAddr) => c64_addr,
		std_logic_vector(ramDataOut) => c64_ram_dout,
		ramDataIn => unsigned(c64_ram_din),
		ramCE => ram_ce,
		ramWe => ram_we,
		romAddr => c64_rom_addr,
		romCE => rom_ce,

		vic_variant => st_vic_variant,
		ntscInitMode => ntsc_init_mode,
		hsync => hsync,
		vsync => vsync,
		hblank => hblank,
		vblank => vblank,
		r => r,
		g => g,
		b => b,
		phi => phi,
		rnw_o => c64_rnw,
		addr_i => unsigned(reu_addr),
		rnw_i => reu_rnw,
		din => unsigned(c64_data_in),
		std_logic_vector(dout) => c64_data_out,
		game => game,
		exrom => exrom,
		UMAXromH => UMAXromH,
		CPU_hasbus => CPU_hasbus,		
		ioE_rom => ioE_rom or midi_oe,
		ioF_rom => ioF_rom or reu_oe or uci_oe,
		ext_sid_cs => ext_sid_cs,
		max_ram => max_ram,
		irq_n => reu_irq_n and midi_irq_n,
		nmi_n => not nmi and midi_nmi_n,
		nmi_ack => nmi_ack,
		freeze_key => freeze_key,
		dma_n => dma_n,
		dma_act => reu_dma_act,
		romL => romL,
		romH => romH,
		IOE => IOE,									
		IOF => IOF,
		ba => c64_ba,
		ctrl1 => unsigned(joyA_c64),
		ctrl2 => unsigned(joyB_c64),
		ctrl1_fire_o => joyA_fire_o,
		ctrl2_fire_o => joyB_fire_o,
		potA_x => potA_x,
		potA_y => potA_y,
		potB_x => potB_x,
		potB_y => potB_y,
		pot_ovr => mouse1_en or mouse2_en,
		serioclk => open,
		ces => ces,
		SIDclk => open,
		still => open,
		idle0 => idle0, -- first set of idle cycles
		idle => idle, -- second set of idle cycles (for refresh)
		drvCycle => drv_cycle,
		c64Slot  => c64_slot,
		dbgCpuAddr => dbg_cpu_addr,
		dbgCpuIo => dbg_cpu_io,
		dbgTurboCnt => dbg_turbo_cnt,
		dbgIecHold => dbg_iec_hold,
		dbgTurboEn => dbg_turbo_en,
		dbgBpEn    => mon_bp_en,
		dbgBpAddr  => mon_bp,
		dbgBpMode  => mon_bp_mode,
		dbgCause   => mon_cause,
		dbgWatch   => mon_watch,
		dbgBrkTgl  => mon_brk_t,
		dbgRunTgl  => mon_run_t,
		dbgStepTgl => mon_step_t,
		dbgHalted  => mon_halted,
		dbgHaltCnt => mon_cnt,
		dbgBrkPc   => mon_pc,
		dbgRegs    => mon_regs,
		turboBlock => drv_mtr_s(1),
		ext_keys => C64_KEYS,
		ext_restore_n => C64_RESTORE_N,
		palette      => pal_sel,
		pal_we       => pal_we,
		pal_idx      => pal_idx,
		pal_rgb      => pal_rgb,
		audio_data_l => audio_data_l,
		audio_data_r => audio_data_r,
		sid_filter   => (not st_audio_filter_off) & (not st_audio_filter_off),
		sid_mode     => st_sid_mode,
		sid_cfg      => "0000",
		sid_fc_off_l => "0000000000000",
		sid_fc_off_r => "0000000000000",
		sid_ld_clk   => '0',
		sid_ld_addr  => (others => '0'),
		sid_ld_data  => (others => '0'),
		sid_ld_wr    => '0',
		sid_digifix  => '1',                    -- digifix always on (gated per-chip by sid_ver in fpga64_sid_iec)
		iec_data_o => c64_iec_data_o,
		iec_atn_o  => c64_iec_atn_o,
		iec_clk_o  => c64_iec_clk_o,
		iec_data_i => c64_iec_data_i,
		iec_clk_i  => c64_iec_clk_i,
--		iec_atn_i  => not c64_iec_atn_i,
		pa2_in => pa2_in,
		pa2_out => pa2_out,
		pb_in => pb_in,
		pb_out => pb_out,
		flag2_n => flag2_n,
		sp1_out => sp1_out,
		sp2_in => sp2_in,
		cnt2_in => cnt2_in,
		todclk => todclk,
		cia_mode => st_cia_mode,
		disk_num => open,
		ext_bus     => dot_locked,         -- align only once the dot-clock PLL is locked
		ext_run     => BUS_RUN,
		ext_phi_tog => BUS_PHI_TOG,
		ext_cs      => BUS_CS,
		ext_we      => BUS_WE,
		ext_a       => bus_a_u,
		ext_d       => bus_d_u,
		ext_q       => unsigned(BUS_Q),
		ext_irq_n   => BUS_IRQ_N,
		ext_nmi_n   => BUS_NMI_N,
		dbgExt      => dbg_ext,
		dbgKaw      => dbg_kaw,
		ext_scan    => BUS_SCAN,
		scan_keys_o => bus_keys_i,
		scan_joy1_o => bus_joy1_i,
		scan_joy2_o => bus_joy2_i,
		dbg_force   => dbg_force,
		dbg_bus_req => dbg_bus_req,
		dbg_bus_we  => dbg_bus_we,
		dbg_bus_a   => dbg_bus_a,
		dbg_bus_d   => dbg_bus_d,
		dbg_bus_ack => dbg_bus_ack,
		dbg_bus_q   => dbg_bus_q,
		dbg_tr_filt => dbg_tr_filt,
		dbg_tr_rda  => unsigned(DBG_ADDR(9 downto 2)),
		dbg_tr_q    => dbg_tr_q,
		dbg_tr_idx  => dbg_tr_idx,

		cass_motor => cass_motor,
		cass_write => cass_write,
		cass_read  => cass_read,
		cass_sense => cass_sense,

		tap_playstop_key => tap_playstop_key,
		reset_key => reset_key,
		kaw_full_rst => kaw_full,
		vram_req => vram_req,
		vram_we => vram_we,
		vram_addr => vram_addr,
		vram_din => vram_din,
		vram_pair => vram_pair,
		vram_din2 => vram_din2,
		vram_q => vram_q,
		vram_ok => vram_ok,
		vram_ref_inh => vram_ref_inh,
		vram_slot0 => vram_slot0
	);

	mouse1_en <= '1' when st_mouse_port = "01" else '0';
	mouse2_en <= '1' when st_mouse_port = "10" else '0';

	-- paddle pins - mouse or GS controller
	potA_x <= '1' & std_logic_vector(mouse_x_pos)(6 downto 1) & '0' when mouse1_en = '1' and st_mouse_neos = '0'
	          else (others => mouse_btns(1)) when mouse1_en = '1' and st_mouse_neos = '1'
	          else x"00" when joyA_c64(5) = '1' else x"FF";
	potA_y <= '1' & std_logic_vector(mouse_y_pos)(6 downto 1) & '0' when mouse1_en = '1' and st_mouse_neos = '0'
	          else x"00" when joyA_c64(6) = '1' else x"FF";
	potB_x <= '1' & std_logic_vector(mouse_x_pos)(6 downto 1) & '0' when mouse2_en = '1' and st_mouse_neos = '0'
	          else (others => mouse_btns(1)) when mouse2_en = '1' and st_mouse_neos = '1'
	          else x"00" when joyB_c64(5) = '1' else x"FF";
	potB_y <= '1' & std_logic_vector(mouse_y_pos)(6 downto 1) & '0' when mouse2_en = '1'
	          else x"00" when joyB_c64(6) = '1' else x"FF";

	-- swap joysticks if requested
	-- rearrange joystick contacts for c64
	-- 1351 mode: OR mouse buttons with joystick (working logic)
	-- NEOS mode: Replace directions with neos_data, keep button
	joyA_int <= joyA(6 downto 5) & (joyA(4) or (mouse1_en and not st_mouse_neos and mouse_btns(0))) & joyA(0) & joyA(1) & joyA(2) & (joyA(3) or (mouse1_en and not st_mouse_neos and mouse_btns(1))) when st_mouse_neos = '0' or mouse1_en = '0' else
	            joyA(6 downto 5) & mouse_btns(0) & neos_data; -- NEOS mode
	joyB_int <= joyB(6 downto 5) & (joyB(4) or (mouse2_en and not st_mouse_neos and mouse_btns(0))) & joyB(0) & joyB(1) & joyB(2) & (joyB(3) or (mouse2_en and not st_mouse_neos and mouse_btns(1))) when st_mouse_neos = '0' or mouse2_en = '0' else
	            joyB(6 downto 5) & mouse_btns(0) & neos_data; -- NEOS mode
	joyA_c64 <= joyB_int when st_swap_joystick='1' else joyA_int;
	joyB_c64 <= joyA_int when st_swap_joystick='1' else joyB_int;

	joyC_c64 <= joyC(6 downto 4) & joyC(0) & joyC(1) & joyC(2) & joyC(3);
	joyD_c64 <= joyD(6 downto 4) & joyD(0) & joyD(1) & joyD(2) & joyD(3);

	process(clk_c64, reset_n)
		variable mov_x: signed(6 downto 0);
		variable mov_y: signed(6 downto 0);
	begin
		if reset_n = '0' then
			mouse_x_pos <= (others => '0');
			mouse_y_pos <= (others => '0');
		elsif rising_edge(clk_c64) then
			if mouse_strobe = '1' then
				-- due to limited resolution on the c64 side, limit the mouse movement speed
				if mouse_x > 40 then mov_x:="0101000"; elsif mouse_x < -40 then mov_x:= "1011000"; else mov_x := mouse_x(6 downto 0); end if;
				if mouse_y > 40 then mov_y:="0101000"; elsif mouse_y < -40 then mov_y:= "1011000"; else mov_y := mouse_y(6 downto 0); end if;
				mouse_x_pos <= mouse_x_pos + mov_x;
				mouse_y_pos <= mouse_y_pos + mov_y;
				mouse_btns <= mouse_flags(1 downto 0);
			end if;
		end if;
	end process;

	-- neos mouse states
	neos_clk <= joyA_fire_o when mouse1_en = '1' else joyB_fire_o;

	process(clk_c64, reset_n)
	begin
		if reset_n = '0' then
			neos_state <= "00";
			neos_timeout <= (others => '0');
			mouse_x_l <= (others => '1');
			mouse_y_l <= (others => '1');
		elsif rising_edge(clk_c64) then
			if mouse_strobe = '1' then
				mouse_x_l <= mouse_x-1;
				mouse_y_l <= not mouse_y;
			end if;
			neos_clk_d <= neos_clk;
			neos_timeout <= neos_timeout + 1;
			if neos_clk_d /= neos_clk then
				neos_timeout <= (others => '0');
				if neos_state /= 0 or neos_clk = '1' then
					neos_state <= neos_state + 1;
					case neos_state is
						when "00" => neos_data <= std_logic_vector(mouse_x_l(4 downto 1));
						when "01" => neos_data <= std_logic_vector(mouse_y_l(8 downto 5));
						when "10" => neos_data <= std_logic_vector(mouse_y_l(4 downto 1));
						             mouse_x_l <= (others => '1');
						             mouse_y_l <= (others => '1');
						when others => null;
					end case;
				else
					neos_data <= std_logic_vector(mouse_x_l(8 downto 5));
				end if;
			end if;
			if neos_timeout = 32767 then
				neos_state <= "00";
			end if;
		end if;
	end process;

	-- connect user port
	process (pa2_out, pb_out, sp1_out, joyC_c64, joyD_c64, uart_rx_filtered, st_user_port, cass_motor, st_midi, midi_tx, UART_CTS)
	begin
		pa2_in <= pa2_out;
		sp2_in <= '1';
		cnt2_in <= '1';
		pb_in <= pb_out;
		flag2_n <= '1';
		UART_TX <= '1';
		UART_RTS <= '1';
		if cass_motor = '1' then
			MOTOR_CTRL <= '0';
		else
			MOTOR_CTRL <= 'Z';
		end if;

		case st_user_port is
		when "00" =>
			-- Protovision 4 player interface
			UART_TX <= not cass_motor;
			if pb_out(7) = '1' then
				pb_in(3 downto 0) <= not joyC_c64(3 downto 0);
			else
				pb_in(3 downto 0) <= not joyD_c64(3 downto 0);
			end if;
			pb_in(4) <= not joyC_c64(4);
			pb_in(5) <= not joyD_c64(4);
		when "01" =>
			-- UART
			flag2_n <= uart_rx_filtered;
			pb_in(0) <= uart_rx_filtered;
			UART_TX <= pa2_out;
			UART_RTS <= not pb_out(1);
			pb_in(6) <= not UART_CTS;
		when "10" =>
			-- UP9600
			cnt2_in <= pb_out(7);
			UART_TX <= sp1_out;
			pa2_in <= sp1_out;
			sp2_in <= uart_rx_filtered;
			flag2_n <= uart_rx_filtered;
			pb_in(0) <= uart_rx_filtered;
			UART_RTS <= not pb_out(1);
			pb_in(6) <= not UART_CTS;
		when others => null;
		end case;
		if USE_MIDI_PINS then
			MIDI_OUT <= midi_tx;
		elsif st_midi /= "000" then
			UART_TX <= midi_tx;
		end if;
	end process;

	ear_input <= AUDIO_IN when USE_AUDIO_IN else uart_rxD(1) when st_user_port = "00" and st_midi = "000" else '1';
	midi_rx <= MIDI_IN when USE_MIDI_PINS else uart_rxD(1) when st_midi /= "000" else '1';

	-- generate TOD clock from stable 32 MHz
	process(clk32, reset_n)
	begin
		if reset_n = '0' then
			todclk <= '0';
			toddiv <= (others => '0');
		elsif rising_edge(clk32) then
			toddiv <= toddiv + 1;
			if (ntsc_init_mode_d2 = '1' and toddiv = 266665 and toddiv3 = "00") or
			   (ntsc_init_mode_d2 = '1' and toddiv = 266666 and toddiv3 /= "00") or
			    toddiv = 319999 then
				toddiv <= (others => '0');
				todclk <= not todclk;
				toddiv3 <= toddiv3 + 1;
				if toddiv3 = "10" then toddiv3 <= "00"; end if;
			end if;
		end if;
	end process;

	disk_readonly <= st_disk_readonly or (ud_own and ud_ro);

	process(clk_c64, reset_n)
		variable reset_cnt : integer range 0 to 32000000;
	begin
		if reset_n = '0' then
			reset_cnt := 100000;
		elsif rising_edge(clk_c64) then
			if reset_cnt /= 0 then
				reset_cnt := reset_cnt - 1;
			end if;
			-- a new drive ID takes effect at once: the drive restarts with it
			drv_id_d <= st_drive_id;
			if drv_id_d /= st_drive_id then
				reset_cnt := 100000;
			end if;
		end if;

		if reset_cnt = 0 then
			c1541_reset <= '0';
		else 
			c1541_reset <= '1';
		end if;
	end process;

	sd_mount <= '0' when sd_size = 0 else '1';

	-- USB disk: while usb_disk owns the drive, user_io sees no block requests and
	-- the drive's mount inputs come from USB. An OSD mount (sd_change) wins at once.
	sd_rd_io     <= sd_rd when ud_own = '0' else (others => '0');
	sd_wr_io     <= sd_wr when ud_own = '0' else (others => '0');
	sd_ack_x     <= sd_ack_x_io when ud_own = '0' else (0 => ud_ack, others => '0');
	sd_buff_addr <= sd_buff_addr_io when ud_own = '0' else "00000000" & ud_baddr;
	sd_buff_dout <= sd_buff_dout_io when ud_own = '0' else ud_bdout;
	sd_buff_wr   <= sd_buff_wr_io when ud_own = '0' else ud_bwr;
	drv_change_m <= sd_change(0) or ud_change;
	drv_mount_m  <= sd_mount when ud_own = '0' or sd_change(0) = '1' else ud_mounted;
	drv_g64_m    <= ioctl_index(6) when ud_own = '0' or sd_change(0) = '1' else ud_g64;
	ud_mem_free  <= '1' when dbg_busy = '0' and dbg_ce = '0' and tap_mem_ce = '0' and ioctl_download = '0' and
	                         erasing = '0' and prg_reg_update = '0' and reu_dl_busy = '0' else '0';

	b_c1541: block
		signal c1541_iec_atn_i_r  : std_logic;
		signal c1541_iec_data_i_r : std_logic;
		signal c1541_iec_clk_i_r  : std_logic;
		signal c64_iec_data_i_r   : std_logic;
		signal c64_iec_clk_i_r    : std_logic;
		signal c64_iec_data_i_r2  : std_logic;
		signal c64_iec_clk_i_r2   : std_logic;
		type sd_lba_t is array (0 to DRIVE_N-1) of std_logic_vector(31 downto 0);
		signal sd_lbas            : sd_lba_t;
		type sd_cnt_t is array (0 to DRIVE_N-1) of std_logic_vector(7 downto 0);
		signal sd_cnts            : sd_cnt_t;
		type sd_buff_din_t is array (0 to DRIVE_N-1) of std_logic_vector(7 downto 0);
		signal sd_buff_dins       : sd_buff_din_t;
		-- sector splitter (drive 0 <-> user_io)
		signal drv_rd, drv_wr, drv_ack : std_logic := '0';
		signal drv_lba            : std_logic_vector(31 downto 0);
		signal drv_cnt            : std_logic_vector(7 downto 0);
		signal drv_buff_addr      : std_logic_vector(16 downto 0);
		signal spl_busy, spl_wr, spl_up_rd, spl_up_wr, spl_ack_d : std_logic := '0';
		signal spl_idx, spl_total : unsigned(7 downto 0) := (others => '0');
		signal spl_base           : unsigned(31 downto 0) := (others => '0');
		signal led_disk           : std_logic_vector(DRIVE_N-1 downto 0);
		signal spl_idle           : std_logic;
	begin

	-- synchronizers
	process(clk32) begin
		if rising_edge(clk32) then
			c1541_iec_atn_i_r  <= c64_iec_atn_o;
			c1541_iec_data_i_r <= c64_iec_data_o;
			c1541_iec_clk_i_r  <= c64_iec_clk_o;
			c1541_iec_atn_i  <= c1541_iec_atn_i_r;
			c1541_iec_data_i <= c1541_iec_data_i_r;
			c1541_iec_clk_i  <= c1541_iec_clk_i_r;
		end if;
	end process;

	process(clk_c64) begin
		if rising_edge(clk_c64) then
			c64_iec_data_i_r2 <= c64_iec_data_i_r;
			c64_iec_clk_i_r2 <= c64_iec_clk_i_r;
			c64_iec_data_i <= c64_iec_data_i_r2;
			c64_iec_clk_i <= c64_iec_clk_i_r2;
		end if;
	end process;

	-- muxes
	process(c1541_iec_clk_o, c1541_iec_data_o, sd_rd, sd_wr, sd_lbas, sd_cnts, sd_buff_dins, sd_ack_x, led_disk)
		variable iec_data_o: std_logic;
		variable iec_clk_o: std_logic;
		variable leds: std_logic;
	begin
		iec_data_o := '1';
		iec_clk_o := '1';
		leds := '0';
		sd_buff_din <= (others => '0');
		sd_lba <= (others => '0');
		sd_cnt <= (others => '0');
		for i in 0 to DRIVE_N-1 loop
			if sd_rd(i) = '1' or sd_wr(i) = '1' then
				sd_lba <= sd_lbas(i);
				sd_cnt <= sd_cnts(i);
			end if;
			if sd_ack_x(i) = '1' then
				sd_buff_din <= sd_buff_dins(i);
			end if;
			iec_data_o := iec_data_o and c1541_iec_data_o(i);
			iec_clk_o := iec_clk_o and c1541_iec_clk_o(i);
			leds := leds or led_disk(i);
		end loop;
		c64_iec_data_i_r <= iec_data_o;
		c64_iec_clk_i_r <= iec_clk_o;

		led_disks <= leds;
	end process;

	g_c1541: for i in 0 to DRIVE_N-1 generate

	c1541_sd_inst : entity work.c1541_sd
	port map
	(
		clk32 => clk32,
		reset => c1541_reset_x,
		enable => st_drive(i),
		ds => std_logic_vector(unsigned(st_drive_id) + to_unsigned(i,2)),   -- OSD drive ID (8-11)

		c1541rom_clk => clk_c64,
		c1541rom_addr => ioctl_addr(13 downto 0),
		c1541rom_data => ioctl_data,
		c1541rom_wr => c1541rom_wr,
		c1541rom_ext_addr => drv_rom_a,   -- DRIVE_N = 1 only
		c1541rom_ext_data => drv_rom_q,

		disk_change => drv_change_m,   -- DRIVE_N = 1 only
		disk_mount => drv_mount_m,
		disk_num  => (others => '0'), -- always 0 on MiST, the image is selected by the OSD menu
		disk_readonly => disk_readonly,
		disk_g64 => drv_g64_m,

		iec_atn_i  => c1541_iec_atn_i,
		iec_data_i => c1541_iec_data_i,
		iec_clk_i  => c1541_iec_clk_i,

		--iec_atn_o  => c1541_iec_atn_o,
		iec_data_o => c1541_iec_data_o(i),
		iec_clk_o  => c1541_iec_clk_o(i),

		sd_lba => drv_lba,      -- via sector splitter (DRIVE_N = 1)
		sd_cnt => drv_cnt,
		sd_rd  => drv_rd,
		sd_wr  => drv_wr,
		sd_ack => drv_ack,
		sd_buff_addr => drv_buff_addr,
		sd_buff_dout => sd_buff_dout,
		sd_buff_din  => sd_buff_dins(i),
		sd_buff_wr   => sd_buff_wr,

		dbg_mtr => drv_mtr(i),
		led => led_disk(i)
	);
	end generate;

	-- Sector splitter: one 512-byte block per controller transfer.
	sd_lbas(0) <= std_logic_vector(spl_base + resize(spl_idx, 32));
	sd_cnts(0) <= x"01";
	sd_rd(0)   <= spl_up_rd;
	sd_wr(0)   <= spl_up_wr;
	drv_buff_addr <= std_logic_vector(unsigned(sd_buff_addr) + shift_left(resize(spl_idx, 17), 9));
	spl_idle <= not spl_busy;

	usbdisk : entity work.usb_disk
	port map (
		clk_c64    => clk_c64,
		reg_we     => ud_we,
		reg_waddr  => ud_waddr,
		reg_raddr  => DBG_ADDR(3 downto 0),
		reg_wd     => ud_wd,
		reg_rd     => ud_rdata,
		mist_cycle => mist_cycle,
		mem_free   => ud_mem_free,
		mem_pend   => ud_pend,
		mem_ce     => ud_mem_ce,
		mem_we     => ud_mem_we,
		mem_addr   => ud_mem_addr,
		mem_wd     => ud_mem_wd,
		mem_rdata  => sdram_data_out(7 downto 0),
		clk32      => clk32,
		osd_change => sd_change(0),
		spl_idle   => spl_idle,
		req_rd     => sd_rd(0),
		req_wr     => sd_wr(0),
		req_lba    => sd_lbas(0),
		own        => ud_own,
		mounted    => ud_mounted,
		g64        => ud_g64,
		ds         => open,          -- no 1571 in this core
		readonly   => ud_ro,
		change     => ud_change,
		ack        => ud_ack,
		buff_addr  => ud_baddr,
		buff_dout  => ud_bdout,
		buff_wr    => ud_bwr,
		buff_din   => sd_buff_dins(0)
	);

	process(clk32)
	begin
		if rising_edge(clk32) then
			spl_ack_d <= sd_ack_x(0);
			if spl_busy = '0' then
				drv_ack <= '0';
				if drv_rd = '1' or drv_wr = '1' then
					spl_busy <= '1';
					spl_wr   <= drv_wr and not drv_rd;
					spl_base <= unsigned(drv_lba);
					spl_idx  <= (others => '0');
					if unsigned(drv_cnt) = 0 then
						spl_total <= to_unsigned(1, 8);
					else
						spl_total <= unsigned(drv_cnt);
					end if;
					spl_up_rd <= drv_rd;
					spl_up_wr <= drv_wr and not drv_rd;
				end if;
			else
				if sd_ack_x(0) = '1' then
					spl_up_rd <= '0';
					spl_up_wr <= '0';
					drv_ack   <= '1';
				end if;
				if spl_ack_d = '1' and sd_ack_x(0) = '0' then
					if spl_idx + 1 < spl_total then
						spl_idx   <= spl_idx + 1;
						spl_up_rd <= not spl_wr;
						spl_up_wr <= spl_wr;
					else
						spl_busy <= '0';
						drv_ack  <= '0';
					end if;
				end if;
			end if;
		end if;
	end process;
	end block b_c1541;

	-- USB debug bridge (chameleon_usb in the Chameleon top, clk_100 -> clk_c64).
	-- A(30)=0: SDRAM byte A(23:0) in the menu-CPU slot (C64 RAM = $000000-$00FFFF).
	-- A(30)=1: debug window - byte 2 = CPU $01 port, byte 3 = cart_attached/EXROM/GAME,
	--          other even/odd pairs = live CPU address lo/hi.
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			dbg_req_s <= dbg_req_s(1 downto 0) & DBG_REQ;
			dbg_idle0_d <= idle0;
			dbg_res <= dbg_res(0) & '0';
			usb_dl_wr <= '0';
			ud_we <= '0';
			if dio_download = '1' and usb_dl = '0' then
				usb_sel <= '0';
			end if;
			if usb_detach_cnt /= 0 then
				usb_detach_cnt <= usb_detach_cnt - 1;
			else
				usb_detach <= '0';
			end if;
			if dbg_busy = '0' then
				if dbg_req_s(2) /= dbg_ack_r then
					dbg_a  <= DBG_ADDR;
					dbg_wr <= DBG_WE;
					dbg_wd <= DBG_WDATA;
					if DBG_ADDR(30) = '1' then
						if DBG_WE = '1' and DBG_ADDR(12) = '1' then
							-- $1000-$1FFF: next download byte (address ignored)
							if usb_dl = '1' then
								usb_dl_data <= DBG_WDATA;
								usb_dl_addr <= usb_dl_next;
								usb_dl_next <= std_logic_vector(unsigned(usb_dl_next) + 1);
								usb_dl_wr   <= '1';
							end if;
						elsif DBG_WE = '1' then
							if DBG_ADDR(7 downto 0) = x"A0" then
								-- open a download with this file index (2 = CRT, $42 = PRG, $C2 = REU)
								usb_dl_index <= DBG_WDATA;
								usb_dl_next  <= (others => '0');
								usb_dl       <= '1';
								usb_sel      <= '1';
							elsif DBG_ADDR(7 downto 0) = x"A1" then
								usb_dl <= '0';          -- close the download
							elsif DBG_ADDR(7 downto 0) = x"A2" then
								usb_detach <= '1';      -- detach cartridge (like the OSD item)
								usb_detach_cnt <= (others => '1');
							end if;
							if DBG_ADDR(7 downto 4) = x"B" then
								-- $B0-$BF: USB disk (usb_disk.vhd)
								ud_we    <= '1';
								ud_waddr <= DBG_ADDR(3 downto 0);
								ud_wd    <= DBG_WDATA;
							end if;
							if DBG_ADDR(7 downto 0) = x"10" then
								dbg_turbo <= DBG_WDATA(1 downto 0);
							elsif DBG_ADDR(7 downto 0) = x"11" then
								dbg_force <= DBG_WDATA(0);
							elsif DBG_ADDR(7 downto 0) = x"12" then
								dbg_tr_filt <= unsigned(DBG_WDATA);
							elsif DBG_ADDR(7 downto 0) = x"14" then
								dbg_bus_a(7 downto 0) <= unsigned(DBG_WDATA);
							elsif DBG_ADDR(7 downto 0) = x"15" then
								dbg_bus_a(15 downto 8) <= unsigned(DBG_WDATA);
							elsif DBG_ADDR(7 downto 0) = x"16" then
								dbg_bus_d <= unsigned(DBG_WDATA);
							elsif DBG_ADDR(7 downto 0) = x"17" then
								dbg_bus_we <= DBG_WDATA(0);
								dbg_bus_req <= not dbg_bus_req;
							elsif DBG_ADDR(7 downto 0) = x"80" then
								-- monitor command: 1 break now, 2 run, 3 step
								case DBG_WDATA(1 downto 0) is
									when "01" => mon_brk_t <= not mon_brk_t;
									when "10" => mon_run_t <= not mon_run_t;
									when "11" => mon_step_t <= not mon_step_t;
									when others => null;
								end case;
							elsif DBG_ADDR(7 downto 0) = x"81" then
								mon_bp_en <= DBG_WDATA(3 downto 0);
							elsif DBG_ADDR(7 downto 0) = x"83" then
								mon_bp_mode <= DBG_WDATA;
							end if;
							if DBG_ADDR(7 downto 4) = x"8" and DBG_ADDR(3 downto 2) /= "00" then
								-- $84-$8B: breakpoint 0-3, lo/hi at $84+2n
								case DBG_ADDR(3 downto 0) is
									when x"4" => mon_bp(7 downto 0)   <= unsigned(DBG_WDATA);
									when x"5" => mon_bp(15 downto 8)  <= unsigned(DBG_WDATA);
									when x"6" => mon_bp(23 downto 16) <= unsigned(DBG_WDATA);
									when x"7" => mon_bp(31 downto 24) <= unsigned(DBG_WDATA);
									when x"8" => mon_bp(39 downto 32) <= unsigned(DBG_WDATA);
									when x"9" => mon_bp(47 downto 40) <= unsigned(DBG_WDATA);
									when x"A" => mon_bp(55 downto 48) <= unsigned(DBG_WDATA);
									when x"B" => mon_bp(63 downto 56) <= unsigned(DBG_WDATA);
									when others => null;
								end case;
							end if;
						elsif DBG_ADDR(7 downto 0) = x"04" then
							dbg_rd <= std_logic_vector(dbg_turbo_frm(7 downto 0));
						elsif DBG_ADDR(7 downto 0) = x"05" then
							dbg_rd <= std_logic_vector(dbg_turbo_frm(15 downto 8));
						elsif DBG_ADDR(7 downto 0) = x"06" then
							dbg_rd <= dbg_iec_hold & dbg_turbo_en & "0000" & turbo_sel_eff;
						elsif DBG_ADDR(7 downto 0) = x"10" then
							dbg_rd <= "000000" & dbg_turbo;
						elsif DBG_ADDR(10) = '1' then
							case DBG_ADDR(1 downto 0) is
							when "00" => dbg_rd <= dbg_tr_q(31 downto 24);
							when "01" => dbg_rd <= dbg_tr_q(23 downto 16);
							when "10" => dbg_rd <= dbg_tr_q(15 downto 8);
							when others => dbg_rd <= dbg_tr_q(7 downto 0);
							end case;
						elsif DBG_ADDR(7 downto 4) = x"A" then
							case DBG_ADDR(3 downto 0) is
								when x"0" => dbg_rd <= "000000" & cart_attached & usb_dl;
								when x"1" => dbg_rd <= usb_dl_index;
								when x"4" => dbg_rd <= usb_dl_next(7 downto 0);
								when x"5" => dbg_rd <= usb_dl_next(15 downto 8);
								when x"6" => dbg_rd <= usb_dl_next(23 downto 16);
								-- live ROML / ROMH 8K block (SDRAM address >> 13)
								when x"8" => dbg_rd <= cart_bank_lo_d;
								when x"9" => dbg_rd <= x"01";
								when x"A" => dbg_rd <= cart_bank_hi_d;
								when x"B" => dbg_rd <= x"01";
								when x"E" => dbg_rd <= x"44";   -- 'D': USB download present
								when x"F" => dbg_rd <= x"02";   -- version 2: live bank at $A8-$AB
								when others => dbg_rd <= x"00";
							end case;
						elsif DBG_ADDR(7 downto 4) = x"B" then
							dbg_rd <= ud_rdata;   -- USB disk registers
						elsif DBG_ADDR(7 downto 5) = "100" then
							-- monitor reads $80-$9F
							case DBG_ADDR(4 downto 0) is
								when "00000" => dbg_rd <= "0000000" & mon_halted;
								when "00001" => dbg_rd <= "0000" & mon_bp_en;
								when "00010" => dbg_rd <= std_logic_vector(mon_cnt);
								when "00011" => dbg_rd <= mon_bp_mode;
								when "01100" => dbg_rd <= "00000" & mon_cause;
								when "00100" => dbg_rd <= std_logic_vector(mon_bp(7 downto 0));
								when "00101" => dbg_rd <= std_logic_vector(mon_bp(15 downto 8));
								when "00110" => dbg_rd <= std_logic_vector(mon_bp(23 downto 16));
								when "00111" => dbg_rd <= std_logic_vector(mon_bp(31 downto 24));
								when "01000" => dbg_rd <= std_logic_vector(mon_bp(39 downto 32));
								when "01001" => dbg_rd <= std_logic_vector(mon_bp(47 downto 40));
								when "01010" => dbg_rd <= std_logic_vector(mon_bp(55 downto 48));
								when "01011" => dbg_rd <= std_logic_vector(mon_bp(63 downto 56));
								when "01110" => dbg_rd <= x"4D";   -- 'M': monitor present
								when "01111" => dbg_rd <= x"02";   -- monitor version (2: watch)
								when "10000" => dbg_rd <= std_logic_vector(mon_pc(7 downto 0));
								when "10001" => dbg_rd <= std_logic_vector(mon_pc(15 downto 8));
								when "10010" => dbg_rd <= mon_regs(7 downto 0);    -- A
								when "10011" => dbg_rd <= mon_regs(15 downto 8);   -- X
								when "10100" => dbg_rd <= mon_regs(23 downto 16);  -- Y
								when "10101" => dbg_rd <= mon_regs(39 downto 32);  -- S
								when "10110" => dbg_rd <= mon_regs(31 downto 24);  -- P
								when "10111" => dbg_rd <= std_logic_vector(dbg_cpu_io);
								when "11000" => dbg_rd <= mon_regs(55 downto 48);  -- live PC lo
								when "11001" => dbg_rd <= mon_regs(63 downto 56);  -- live PC hi
								when "11010" => dbg_rd <= mon_watch(7 downto 0);    -- watch: address lo
								when "11011" => dbg_rd <= mon_watch(15 downto 8);   --        address hi
								when "11100" => dbg_rd <= mon_watch(23 downto 16);  --        data
								when "11101" => dbg_rd <= mon_watch(31 downto 24);  --        bit 0 = write
								when "11110" => dbg_rd <= mon_watch(39 downto 32);  --        PC of the instruction lo
								when "11111" => dbg_rd <= mon_watch(47 downto 40);  --        hi
								when others  => dbg_rd <= x"00";
							end case;
						elsif DBG_ADDR(7 downto 3) = "00110" then
							case DBG_ADDR(2 downto 0) is   -- key matrix row r (bit = column)
							when "000" => dbg_rd <= bus_keys_i(7 downto 0);
							when "001" => dbg_rd <= bus_keys_i(15 downto 8);
							when "010" => dbg_rd <= bus_keys_i(23 downto 16);
							when "011" => dbg_rd <= bus_keys_i(31 downto 24);
							when "100" => dbg_rd <= bus_keys_i(39 downto 32);
							when "101" => dbg_rd <= bus_keys_i(47 downto 40);
							when "110" => dbg_rd <= bus_keys_i(55 downto 48);
							when others => dbg_rd <= bus_keys_i(63 downto 56);
							end case;
						elsif DBG_ADDR(7 downto 0) = x"38" then
							dbg_rd <= "000" & bus_joy1_i;
						elsif DBG_ADDR(7 downto 0) = x"39" then
							dbg_rd <= "000" & bus_joy2_i;
						elsif DBG_ADDR(7 downto 0) = x"3A" then
							dbg_rd <= std_logic_vector(dbg_tr_idx);
						elsif DBG_ADDR(7 downto 0) = x"3B" then
							dbg_rd <= std_logic_vector(dbg_bus_q);
						elsif DBG_ADDR(7 downto 0) = x"3C" then
							dbg_rd <= "000000" & dbg_bus_req & dbg_bus_ack;
						elsif DBG_ADDR(7 downto 0) = x"3D" then
							dbg_rd <= vram_misalign;   -- SDRAM accesses that started off a slot boundary
						elsif DBG_ADDR(7 downto 0) = x"20" then
							dbg_rd <= dbg_ext(7 downto 0);
						elsif DBG_ADDR(7 downto 0) = x"21" then
							dbg_rd <= dbg_ext(15 downto 8);
						elsif DBG_ADDR(7 downto 0) = x"22" then
							dbg_rd <= dbg_ext(23 downto 16);
						elsif DBG_ADDR(7 downto 0) = x"23" then
							dbg_rd <= dbg_ext(31 downto 24);
						elsif DBG_ADDR(7 downto 0) = x"24" then
							dbg_rd <= "0000000" & dot_locked;
						elsif DBG_ADDR(7 downto 0) = x"25" then
							dbg_rd <= std_logic_vector(dbg_kaw(7 downto 0));
						elsif DBG_ADDR(7 downto 0) = x"26" then
							dbg_rd <= std_logic_vector(dbg_kaw(15 downto 8));
						elsif DBG_ADDR(7 downto 0) = x"27" then
							dbg_rd <= std_logic_vector(dbg_kaw(23 downto 16));
						elsif DBG_ADDR(7 downto 0) = x"28" then
							dbg_rd <= std_logic_vector(dbg_kaw(31 downto 24));
						elsif DBG_ADDR(7 downto 0) = x"29" then
							dbg_rd <= std_logic_vector(dbg_kaw(39 downto 32));
						elsif DBG_ADDR(7 downto 0) = x"02" then
							dbg_rd <= std_logic_vector(dbg_cpu_io);
						elsif DBG_ADDR(7 downto 0) = x"2F" then
							dbg_rd <= "000000" & st_ntsc & ntsc_det;   -- old OSD NTSC bit, measured NTSC
						elsif DBG_ADDR(7 downto 0) = x"03" then
							dbg_rd <= cart_attached & exrom & game & "00000";
						elsif DBG_ADDR(0) = '0' then
							dbg_rd      <= std_logic_vector(dbg_cpu_addr(7 downto 0));
							dbg_snap_hi <= std_logic_vector(dbg_cpu_addr(15 downto 8));
						else
							dbg_rd <= dbg_snap_hi;
						end if;
						dbg_ack_r <= not dbg_ack_r;
					else
						dbg_busy <= '1';
					end if;
				end if;
			else
				-- same pattern as the TAP reader, but only in the menu-CPU (idle0) slot
				if dbg_ce = '0' and dbg_res = "00" and idle0 = '0' and dbg_idle0_d = '1' and
				   ioctl_download = '0' and erasing = '0' and prg_reg_update = '0' and tap_mem_ce = '0' and
				   ud_mem_ce = '0' then
					dbg_ce <= '1';
				end if;
				if dbg_ce = '1' and dbg_res = "00" and idle0 = '1' and dbg_idle0_d = '1' then
					dbg_res(0) <= '1';
				end if;
				if dbg_res(0) = '1' then
					dbg_ce <= '0';
				end if;
				if dbg_res(1) = '1' then
					dbg_rd    <= sdram_data_out(7 downto 0);
					dbg_busy  <= '0';
					dbg_ack_r <= not dbg_ack_r;
				end if;
			end if;
		end if;
	end process;
	turbo_sel_eff <= st_turbo when dbg_turbo = "00" else
	                 "00"     when dbg_turbo = "01" else
	                 "10"     when dbg_turbo = "10" else
	                 "01";

	-- drive motor (clk32 domain) -> clk_c64: keeps the C64 at 1 MHz while loading
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			drv_mtr_s <= drv_mtr_s(0) & (drv_mtr(0));
		end if;
	end process;

	-- turbo cycles per video frame
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			dbg_vs_d <= vsync;
			if vsync = '1' and dbg_vs_d = '0' then
				dbg_turbo_frm  <= dbg_turbo_cnt - dbg_turbo_last;
				dbg_turbo_last <= dbg_turbo_cnt;
			end if;
		end if;
	end process;

	DBG_RDATA <= dbg_rd;
	DBG_ACK   <= dbg_ack_r;
	BUS_A <= std_logic_vector(bus_a_u);
	BUS_KEYS <= bus_keys_i;
	BUS_JOY1 <= bus_joy1_i;
	BUS_JOY2 <= bus_joy2_i;
	BUS_D <= std_logic_vector(bus_d_u);

	-- TAP playback controller
	process(clk_c64, reset_n)
	begin
		if reset_n = '0' then
			tap_reset <= '0';
			tap_mem_ce <= '0';
			tap_mem_ce_res <= '0';
		elsif rising_edge(clk_c64) then
			tap_reset <= '0';
			if ioctl_download = '1' and (ioctl_index = FILE_TAP or ioctl_index = FILE_IDX) then
				tap_play_addr <= TAP_MEM_START;
				tap_last_addr <= ioctl_load_addr;
				tap_reset <= '1';
				if ioctl_addr = x"00000C" and ioctl_wr = '1' then
					tap_version <= ioctl_data(1 downto 0);
				end if;
			end if;

--			if tap_fifo_error = '1' then tap_play <= '0'; end if;

			mist_cycle_rD <= mist_cycle;
			tap_wrreq <= '0';
			if false and mist_cycle = '0' and mist_cycle_rD = '1' and dbg_busy = '0' and ud_pend = '0' and
			  ioctl_download = '0' and tap_play_addr /= tap_last_addr and tap_wrfull = '0' then
				tap_mem_ce <= '1';
			end if;
			-- second mist cycle - SDRAM data ready on the next
			if mist_cycle = '1' and mist_cycle_rD = '1' and tap_mem_ce = '1' then
				tap_mem_ce_res <= '1';
			end if;
			if tap_mem_ce_res = '1' then
				tap_mem_ce_res <= '0';
				tap_mem_ce <= '0';
				tap_wrreq <= '1';
				tap_play_addr <= tap_play_addr + 1;
			end if;
		end if;
	end process;

	-- TAP player removed (no OSD entry on this core; frees ~290 LEs and an M9K)
	cass_read <= '1'; cass_sense <= '1'; cass_run <= '1'; tap_wrfull <= '0'; tap_fifo_error <= '0';


	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			progress_ce_pix <= progress_ce_pix + 1;
		end if;
	end process;

	bar : progressbar
	port map(
		clk => clk_c64,
		ce_pix => progress_ce_pix(1) and progress_ce_pix(0),
		hblank => hblank,
		vblank => vblank,
		enable => not cass_run and st_tape_progress,
		current => '0'&unsigned(tap_play_addr-TAP_MEM_START),
		max => '0'&unsigned(tap_last_addr-TAP_MEM_START),
		pix => progress
	);

	-- The Kawari's hires modes put 2 pixels per dot on the colour stream, so the
	-- scandoubler samples at 16 MHz (ce_divider 1): up to 1040 samples per line (NTSC).
	vga_video : mist_video
	generic map (
		SD_HCNT_WIDTH => 11,
		COLOR_DEPTH => 8,
		OSD_COLOR => "011",
		OSD_AUTO_CE => false,
		USE_BLANKS => true,
		OUT_COLOR_DEPTH => VGA_BITS,
		BIG_OSD => BIG_OSD
	)
	port map (
		clk_sys     => clk_c64,
		scanlines   => st_scandoubler_fx,
		ce_divider  => "001",
		scandoubler_disable => tv15Khz_mode,
		ypbpr       => '0',   -- VGA only
		no_csync    => no_csync,
		rotate      => "00",
		blend       => '0',

		SPI_SCK     => SPI_SCK,
		SPI_SS3     => SPI_SS3,
		SPI_DI      => SPI_DI,

		HSync       => not hsync,
		VSync       => not vsync,
		HBlank      => hblank,
		VBlank      => vblank,
		R           => std_logic_vector(r) or (progress&progress&progress&progress&progress&progress&progress&progress),
		G           => std_logic_vector(g) or (progress&progress&progress&progress&progress&progress&progress&progress),
		B           => std_logic_vector(b) or (progress&progress&progress&progress&progress&progress&progress&progress),

		VGA_HS      => VGA_HS,
		VGA_VS      => VGA_VS,
		VGA_R       => VGA_R,
		VGA_G       => VGA_G,
		VGA_B       => VGA_B
	);

hdmi_block : if HDMI generate

	i2c_master_d : i2c_master
	generic map (
		CLK_Freq => 32000000
	)
	port map (
		CLK => clk_c64,
		I2C_START => i2c_start,
		I2C_READ => i2c_read,
		I2C_ADDR => i2c_addr,
		I2C_SUBADDR => i2c_subaddr,
		I2C_WDATA => i2c_wdata,
		I2C_RDATA => i2c_rdata,
		I2C_END => i2c_end,
		I2C_ACK => i2c_ack,
		I2C_SCL => HDMI_SCL,
		I2C_SDA => HDMI_SDA
	);

	hdmi_video : mist_video
	generic map (
		SD_HCNT_WIDTH => 10,
		COLOR_DEPTH => 8,
		OSD_COLOR => "011",
		OSD_AUTO_CE => false,
		USE_BLANKS => true,
		OUT_COLOR_DEPTH => 8,
		BIG_OSD => BIG_OSD
	)
	port map (
		clk_sys     => clk_c64,
		scanlines   => st_scandoubler_fx,
		scandoubler_disable => '0',
		ypbpr       => '0',
		no_csync    => '1',
		rotate      => "00",
		blend       => '0',

		SPI_SCK     => SPI_SCK,
		SPI_SS3     => SPI_SS3,
		SPI_DI      => SPI_DI,

		HSync       => not hsync,
		VSync       => not vsync,
		HBlank      => hblank,
		VBlank      => vblank,
		R           => std_logic_vector(r) or (progress&progress&progress&progress&progress&progress&progress&progress),
		G           => std_logic_vector(g) or (progress&progress&progress&progress&progress&progress&progress&progress),
		B           => std_logic_vector(b) or (progress&progress&progress&progress&progress&progress&progress&progress),

		VGA_HS      => HDMI_HS,
		VGA_VS      => HDMI_VS,
		VGA_R       => HDMI_R,
		VGA_G       => HDMI_G,
		VGA_B       => HDMI_B,
		VGA_DE      => HDMI_DE
	);

	HDMI_PCLK <= clk_c64;
end generate;

end struct;
