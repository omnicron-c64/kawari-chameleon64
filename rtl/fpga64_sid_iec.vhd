-- -----------------------------------------------------------------------
--
--                                 FPGA 64
--
--     A fully functional commodore 64 implementation in a single FPGA
--
-- -----------------------------------------------------------------------
-- Peter Wendrich (pwsoft@syntiac.com)
-- http://www.syntiac.com/fpga64.html
-- -----------------------------------------------------------------------
--
-- System runs on 32 Mhz (derived from a 50MHz clock). 
-- The VIC-II runs in the first 4 cycles of 32 Mhz clock.
-- The CPU runs in the last 16 cycles. Effective cpu speed is 1 Mhz.
-- 4 additional cycles are used to interface with the C-One IEC port.
--
-- -----------------------------------------------------------------------
-- Dar 08/03/2014 
--
-- Based on fpga64_cone
-- add external selection for 15KHz(TV)/31KHz(VGA)
-- add external selection for power on NTSC(60Hz)/PAL(50Hz)
-- add external conection in/out for IEC signal
-- add sid entity 
-- -----------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.std_logic_unsigned.ALL;
use IEEE.numeric_std.all;

use work.mos6526.all;
-- -----------------------------------------------------------------------

entity fpga64_sid_iec is
	generic (
		resetCycles : integer := 4095
	);
	port(
		clk32       : in  std_logic;
		reset_n     : in  std_logic;
		turbo_sel   : in  std_logic_vector(1 downto 0);
		-- keyboard interface (use any ordinairy PS2 keyboard)
		kbd_clk     : in  std_logic;
		kbd_dat     : in  std_logic;
		reset_key   : out std_logic;
		kaw_full_rst : in std_logic := '0';  -- full reset: Kawari extensions off, default palette
		-- Kawari video RAM in SDRAM (second access of each SDRAM slot, see sdram.v)
		vram_req    : out std_logic;
		vram_we     : out std_logic;
		vram_addr   : out std_logic_vector(15 downto 0);
		vram_din    : out std_logic_vector(7 downto 0);
		vram_pair   : out std_logic;   -- write vram_din2 to vram_addr+1 as well
		vram_din2   : out std_logic_vector(7 downto 0);
		vram_q      : in  std_logic_vector(7 downto 0) := (others => '0');
		vram_ok     : in  std_logic := '0';
		vram_ref_inh : out std_logic;  -- no SDRAM refresh in this phi
		vram_slot0  : out std_logic;   -- first tick of every 4-tick SDRAM slot
		tap_playstop_key : out std_logic;

		-- external memory
		ramAddr     : out unsigned(15 downto 0);
		ramDataIn   : in  unsigned(7 downto 0);
		ramDataOut  : out unsigned(7 downto 0);
		romAddr     : out unsigned(15 downto 0);

		ramCE       : out std_logic;
		ramWe       : out std_logic;
		romCE       : out std_logic;

		idle0       : out std_logic;
		idle        : out std_logic;
		drvCycle    : out std_logic; -- SDRAM slots for the 1541 ROM fetch
		c64Slot     : out std_logic; -- SDRAM slots the C64 side (CPU/VIC/cartridge) may use
		dbgCpuAddr  : out unsigned(15 downto 0); -- USB debug: CPU address bus
		dbgCpuIo    : out unsigned(7 downto 0);  -- USB debug: 6510 port ($01)
		dbgTurboCnt : out unsigned(15 downto 0); -- USB debug: free-running count of early (turbo) CPU cycles
		dbgIecHold  : out std_logic;             -- USB debug: CIA2 1 MHz hold active
		dbgTurboEn  : out std_logic;             -- USB debug: turbo requested (menu/$D030/$D031)
		-- USB monitor: breakpoints at opcode fetches, break/run/step (toggles), registers
		dbgBpEn     : in  std_logic_vector(3 downto 0) := "0000";
		dbgBpAddr   : in  unsigned(63 downto 0) := (others => '0');
		dbgBpMode   : in  std_logic_vector(7 downto 0) := (others => '0');
		dbgCause    : out std_logic_vector(2 downto 0);
		dbgWatch    : out std_logic_vector(47 downto 0);  -- PC of the access, R/W, data, address
		dbgBrkTgl   : in  std_logic := '0';
		dbgRunTgl   : in  std_logic := '0';
		dbgStepTgl  : in  std_logic := '0';
		dbgHalted   : out std_logic;
		dbgHaltCnt  : out unsigned(7 downto 0);
		dbgBrkPc    : out unsigned(15 downto 0);
		dbgRegs     : out std_logic_vector(63 downto 0);
		turboBlock  : in  std_logic := '0';      -- drive busy (motor on): keep 1 MHz

		-- VGA/SCART interface
		vic_variant : in  std_logic_vector(1 downto 0);
		ntscInitMode: in  std_logic;
		hsync       : out std_logic;
		vsync       : out std_logic;
		hblank      : out std_logic;
		vblank      : out std_logic;
		r           : out unsigned(7 downto 0);
		g           : out unsigned(7 downto 0);
		b           : out unsigned(7 downto 0);

		-- cartridge port
		phi         : out std_logic;
		rnw_i       : in  std_logic;
		rnw_o       : out std_logic;
		addr_i      : in  unsigned(15 downto 0);
		din         : in  unsigned( 7 downto 0);
		dout        : out unsigned( 7 downto 0);
		game        : in  std_logic;
		exrom       : in  std_logic;
		ioE_rom     : in  std_logic;
		ioF_rom     : in  std_logic;
		ext_sid_cs  : in  std_logic;
		max_ram     : in  std_logic;
		irq_n       : in  std_logic;
		nmi_n       : in  std_logic;
		nmi_ack     : out std_logic;
		-- external C64 keyboard matrix (Chameleon on a C64): low = pressed, index row*8+col
		ext_keys      : in  std_logic_vector(63 downto 0) := (others => '1');
		ext_restore_n : in  std_logic := '1';
		dma_n       : in  std_logic := '1';
		dma_act     : in  std_logic := '1';    -- REU: this DMA cycle is a real C64 access
		ba          : out std_logic;
		romL        : out std_logic;        -- cart signals LCA
		romH        : out std_logic;        -- cart signals LCA
		UMAXromH    : out std_logic;        -- cart signals LCA
		IOE         : out std_logic;        -- cart signals LCA
		IOF         : out std_logic;        -- cart signals LCA
		CPU_hasbus  : out std_logic;        -- CPU has the bus STROBE
		freeze_key  : out std_logic;

		-- joystick interface
		ctrl1       : in  unsigned(6 downto 0);
		ctrl2       : in  unsigned(6 downto 0);
		ctrl1_fire_o: out std_logic;
		ctrl2_fire_o: out std_logic;
		potA_x      : in  std_logic_vector(7 downto 0);
		potA_y      : in  std_logic_vector(7 downto 0);
		potB_x      : in  std_logic_vector(7 downto 0);
		potB_y      : in  std_logic_vector(7 downto 0);
		pot_ovr     : in  std_logic := '0';   -- 1 = $D419/$D41A reads see potX/potY (PS/2 mouse as 1351)

		-- serial port, for connection to pheripherals
		serioclk    : out std_logic;
		ces         : out std_logic_vector(3 downto 0);

		palette     : in  unsigned(3 downto 0);
		pal_we      : in  std_logic := '0';
		pal_idx     : in  unsigned(3 downto 0) := (others => '0');
		pal_rgb     : in  std_logic_vector(23 downto 0) := (others => '0');
		--Connector to the SID
		SIDclk      : buffer std_logic;
		still       : out unsigned(15 downto 0);
		audio_data_l: out std_logic_vector(17 downto 0);
		audio_data_r: out std_logic_vector(17 downto 0);
		sid_filter  : in  std_logic_vector(1 downto 0);
		sid_mode    : in  std_logic_vector(2 downto 0);
		sid_cfg     : in  std_logic_vector(3 downto 0);
		sid_fc_off_l: in  std_logic_vector(12 downto 0);
		sid_fc_off_r: in  std_logic_vector(12 downto 0);
		sid_ld_clk  : in  std_logic;
		sid_ld_addr : in  std_logic_vector(11 downto 0);
		sid_ld_data : in  std_logic_vector(15 downto 0);
		sid_ld_wr   : in  std_logic;
		sid_digifix : in  std_logic;

		-- IEC
		iec_data_o	: out std_logic;
		iec_data_i	: in  std_logic;
		iec_clk_o	: out std_logic;
		iec_clk_i	: in  std_logic;
		iec_atn_o	: out std_logic;
--		iec_atn_i	: in  std_logic;

		-- user port
		cnt1_in		: in std_logic := '1';
		cnt1_out	: out std_logic;
		cnt2_in		: in std_logic := '1';
		cnt2_out	: out std_logic;
		sp1_in		: in std_logic := '1';
		sp1_out		: out std_logic;
		sp2_in		: in std_logic := '1';
		sp2_out		: out std_logic;
		flag2_n		: in std_logic := '1';
		pc2_n		: out std_logic;
		pa2_in		: in std_logic;
		pa2_out		: out std_logic;
		pb_in 		: in std_logic_vector(7 downto 0);
		pb_out		: out std_logic_vector(7 downto 0);

		-- CIA
		cia_mode    : in std_logic;
		todclk      : in std_logic;

		cass_motor  : out std_logic;
		cass_write  : out std_logic;
		cass_sense  : in  std_logic;
		cass_read   : in  std_logic;

		disk_num    : out std_logic_vector(7 downto 0);

		-- Real C64 bus (Chameleon in a C64, 6510 halted): SID and CIA accesses go to
		-- the real chips through chameleon_io, one access per (locked) phi2 cycle.
		ext_bus     : in  std_logic := '0';    -- 1 = use the real SID/CIAs
		ext_run     : in  std_logic := '1';    -- 0 = real bus still being initialised
		ext_phi_tog : in  std_logic := '0';    -- toggles at chameleon_io phi_end_1 (async)
		ext_cs      : out std_logic;
		ext_we      : out std_logic;
		ext_a       : out unsigned(15 downto 0);
		ext_d       : out unsigned(7 downto 0);
		ext_q       : in  unsigned(7 downto 0) := (others => '1');
		ext_irq_n   : in  std_logic := '1';    -- real /IRQ (CIA 1), async
		ext_nmi_n   : in  std_logic := '1';    -- real /NMI (CIA 2 + Restore), async
		dbgExt      : out std_logic_vector(31 downto 0);
		dbgKaw      : out unsigned(39 downto 0);  -- Kawari: write data/addr+aec+ba/write count/read count, locked & relocks
		-- Chameleon menu open: scan the real keyboard/joysticks in free cycles for the
		-- menu and hide them from the C64 program (async input)
		ext_scan    : in  std_logic := '0';
		scan_keys_o : out std_logic_vector(63 downto 0);  -- low = pressed, index row*8+col
		scan_joy1_o : out std_logic_vector(4 downto 0);   -- low active: fire,right,left,down,up
		scan_joy2_o : out std_logic_vector(4 downto 0);
		-- USB debug: force the menu scan (CPU paused), one real-bus access, access trace
		dbg_force   : in  std_logic := '0';
		dbg_bus_req : in  std_logic := '0';    -- toggle
		dbg_bus_we  : in  std_logic := '0';
		dbg_bus_a   : in  unsigned(15 downto 0) := (others => '0');
		dbg_bus_d   : in  unsigned(7 downto 0) := (others => '0');
		dbg_bus_ack : out std_logic;
		dbg_bus_q   : out unsigned(7 downto 0);
		dbg_tr_filt : in  unsigned(7 downto 0) := (others => '0');  -- address high byte, 0 = all
		dbg_tr_rda  : in  unsigned(7 downto 0) := (others => '0');
		dbg_tr_q    : out std_logic_vector(31 downto 0);           -- addr, data, flags
		dbg_tr_idx  : out unsigned(7 downto 0)
);
end fpga64_sid_iec;

-- -----------------------------------------------------------------------

architecture rtl of fpga64_sid_iec is
	-- System state machine
	type sysCycleDef is (
		CYCLE_IDLE0, CYCLE_IDLE1, CYCLE_IDLE2, CYCLE_IDLE3, -- idle0 (IO controller use)
		CYCLE_IDLE4, CYCLE_IDLE5, CYCLE_IDLE6, CYCLE_IDLE7, -- idle (SDRAM refresh usage)
		CYCLE_IEC0, CYCLE_IEC1, CYCLE_IEC2, CYCLE_IEC3, -- iec  (IO controller, REU use)
		CYCLE_VIC0, CYCLE_VIC1, CYCLE_VIC2, CYCLE_VIC3, -- VIC/turbo CPU
		CYCLE_CPU0, CYCLE_CPU1, CYCLE_CPU2, CYCLE_CPU3, -- idle0 (IO controller use)
		CYCLE_CPU4, CYCLE_CPU5, CYCLE_CPU6, CYCLE_CPU7,
		CYCLE_CPU8, CYCLE_CPU9, CYCLE_CPUA, CYCLE_CPUB, -- idle0 (IO controller use)
		CYCLE_CPUC, CYCLE_CPUD, CYCLE_CPUE, CYCLE_CPUF  -- VIC bad line/CPU
	);

	signal sysCycle : sysCycleDef := sysCycleDef'low;
	signal sysCycleCnt : unsigned(2 downto 0);

	-- real C64 bus
	signal ext_phi_s   : std_logic_vector(2 downto 0) := "000";
	signal ext_evt     : std_logic;
	signal ext_aligned : std_logic := '0';
	signal ext_misalign: unsigned(7 downto 0) := (others => '0');
	signal ext_acc_cnt : unsigned(15 downto 0) := (others => '0');
	signal ext_sel     : std_logic;
	signal ext_cs_r    : std_logic := '0';
	signal ext_irq_s   : std_logic_vector(1 downto 0) := "11";
	signal ext_nmi_s   : std_logic_vector(1 downto 0) := "11";
	signal cia2DoBus   : unsigned(7 downto 0);
	signal sidDataBus  : unsigned(7 downto 0);
	signal cia1DoBus   : unsigned(7 downto 0);
	signal ext_scan_s  : std_logic_vector(1 downto 0) := "00";
	signal scan_on_d   : std_logic := '0';
	signal scan_restore: std_logic := '0';
	signal aux_scan    : std_logic := '0';
	signal aux_usb     : std_logic := '0';
	signal aux_cyc     : std_logic;
	signal cpu_pause   : std_logic;
	signal ext_we_i    : std_logic;
	signal ext_a_i     : unsigned(15 downto 0);
	signal ext_d_i     : unsigned(7 downto 0);
	signal scan_keys_d : std_logic_vector(63 downto 0) := (others => '1');
	signal scan_wait   : unsigned(12 downto 0) := (others => '0');
	signal scan_keys_out : std_logic_vector(63 downto 0) := (others => '1');
	signal dbg_bus_ack_r : std_logic := '0';
	signal dbg_bus_q_r : unsigned(7 downto 0) := (others => '1');
	type tr_ram_t is array(0 to 255) of std_logic_vector(31 downto 0);
	signal tr_ram      : tr_ram_t;
	signal tr_snap     : std_logic_vector(31 downto 0) := (others => '0');
	signal tr_idx      : unsigned(7 downto 0) := (others => '0');
	signal scan_cur    : integer range 0 to 19 := 0;
	signal scan_step   : integer range 0 to 18 := 0;
	signal scan_ddr    : integer range 0 to 2 := 0;   -- DDR writes done this round
	signal rst_seq     : integer range 0 to 2 := 0;   -- restore writes after the menu
	signal aux_a       : unsigned(15 downto 0) := X"DC00";
	signal aux_we      : std_logic := '0';
	signal aux_d       : unsigned(7 downto 0) := X"FF";
	signal scan_keys   : std_logic_vector(63 downto 0) := (others => '1');
	signal scan_j1     : std_logic_vector(4 downto 0) := (others => '1');
	signal scan_j2     : std_logic_vector(4 downto 0) := (others => '1');
	signal phi0_cpu : std_logic;
	signal cpuHasBus : std_logic;

	signal baVic: std_logic;
	signal baLoc: std_logic;
	signal baCpu: std_logic := '1';
	signal baHist: std_logic_vector(1 downto 0) := "11";
	signal cpu_rsv: std_logic := '0';
	signal irqLoc: std_logic;
	signal nmiLoc: std_logic;
	signal addrValidVic: std_logic;
	signal aecVic: std_logic;
	signal aecLoc: std_logic;
	signal border: std_logic;

	signal turbo_en: std_logic;
	signal turbo_en_sync: std_logic;
	signal turbo_switch: unsigned(1 downto 0);
	signal turbo_reg_en: std_logic;
	signal turbo_dis: std_logic;
	signal turbo: std_logic;
	signal turbo_ok: std_logic;   -- pending CPU cycle may run early in the CPU4-7 slot
	signal turbo_slot: std_logic; -- CPU4-6 SDRAM access is for the early CPU cycle
	signal iec_hold: unsigned(10 downto 0) := (others => '0'); -- 1 MHz hold after CIA2 access (serial bus)
	signal turbo_cnt: unsigned(15 downto 0) := (others => '0');
	signal turbo_after: std_logic := '0'; -- an early turbo cycle ran in this microsecond
	signal io_next: std_logic;               -- the CPU's pending access is in the I/O area
	signal turbo_stall: std_logic;           -- defer that I/O access to the next microsecond
	signal iec_lines_d: std_logic_vector(4 downto 0) := (others => '1');
	signal iec_evt: std_logic := '0';

	signal enableCpu: std_logic;
	signal enableCpuRaw: std_logic;
	-- USB monitor
	signal cpuSync    : std_logic;
	signal cpuRegs    : std_logic_vector(63 downto 0);
	signal mon_halt   : std_logic := '0';
	signal mon_step   : std_logic := '0';
	signal mon_brk    : std_logic := '0';
	signal mon_hit    : std_logic;
	signal mon_whit   : std_logic;
	signal mon_m      : std_logic_vector(3 downto 0);
	signal mon_wpend  : std_logic := '0';
	signal mon_cause  : std_logic_vector(2 downto 0) := "000";
	signal mon_ipc    : unsigned(15 downto 0) := (others => '0');
	signal mon_wpc    : unsigned(15 downto 0) := (others => '0');
	signal mon_wa     : unsigned(15 downto 0) := (others => '0');
	signal mon_wd     : unsigned(7 downto 0) := (others => '0');
	signal mon_wwe    : std_logic := '0';
	signal mon_cnt    : unsigned(7 downto 0) := (others => '0');
	signal mon_pc     : unsigned(15 downto 0) := (others => '0');
	signal mon_brk_d  : std_logic := '0';
	signal mon_run_d  : std_logic := '0';
	signal mon_step_d : std_logic := '0';
	signal enableVic : std_logic;
	signal enablePixel : std_logic;

	signal irq_cia1: std_logic;
	signal irq_cia2: std_logic;
	signal irq_vic: std_logic;

	signal systemWe: std_logic;
	signal pulseWrRam: std_logic;
	signal colorWe : std_logic;
	signal systemAddr: unsigned(15 downto 0);

	signal cs_vic: std_logic;
	signal cs_sid: std_logic;
	signal cs_color: std_logic;
	signal cs_cia1: std_logic;
	signal cs_cia2: std_logic;
	signal cs_ram: std_logic;
	signal cs_rom: std_logic;
	signal cs_ioE: std_logic;
	signal cs_ioF: std_logic;
	signal cs_romL: std_logic;
	signal cs_romH: std_logic;
	signal cs_UMAXromH: std_logic;							-- romH VIC II read flag
	
	signal reset: std_logic := '1';
	signal reset_cnt: integer range 0 to resetCycles := 0;

	signal bankSwitch: unsigned(2 downto 0);
	
	-- SID signals
	signal sid_do : std_logic_vector(7 downto 0);

	-- CIA signals
	signal enableCia_p : std_logic;
	signal enableCia_n : std_logic;
	signal cia1Do: unsigned(7 downto 0);
	signal cia2Do: unsigned(7 downto 0);

	-- keyboard
	signal newScanCode: std_logic;
	signal theScanCode: unsigned(7 downto 0);

	-- I/O
	signal cia1_pai: std_logic_vector(7 downto 0);
	signal cia1_pao: std_logic_vector(7 downto 0);
	signal cia1_pbi: std_logic_vector(7 downto 0);
	signal cia1_pbo: std_logic_vector(7 downto 0);
	signal cia2_pai: std_logic_vector(7 downto 0);
	signal cia2_pao: std_logic_vector(7 downto 0);
	signal cia2_pbi: std_logic_vector(7 downto 0);
	signal cia2_pbo: std_logic_vector(7 downto 0);

	signal debugWE: std_logic := '0';
	signal debugData: unsigned(7 downto 0) := (others => '0');
	signal debugAddr: integer range 2047 downto 0 := 0;

	signal busWe: std_logic;
	signal busAddr: unsigned(15 downto 0);
	signal busDo: unsigned(7 downto 0);

	signal cpuWe: std_logic;
	signal cpuAddr: unsigned(15 downto 0);
	signal cpuDi: unsigned(7 downto 0);
	signal cpuDo: unsigned(7 downto 0);
	signal cpuIO: unsigned(7 downto 0);

	signal ioF_ext: std_logic;
	signal ioE_ext: std_logic;
	signal io_data: unsigned(7 downto 0);

	signal vicBus: unsigned(7 downto 0);
	signal vicDi: unsigned(7 downto 0);
	signal vicDiAec: unsigned(7 downto 0);
	signal vicAddr: unsigned(15 downto 0);
	signal vicData: unsigned(7 downto 0);
	signal lastVicDi : unsigned(7 downto 0);
	signal vicAddr1514: std_logic_vector(1 downto 0);

	signal colorQ : unsigned(3 downto 0);
	signal colorData : unsigned(3 downto 0);
	signal colorDataAec : unsigned(3 downto 0);

	signal cpuStep : std_logic;
	signal traceKey : std_logic;
	signal trace2Key : std_logic;

	-- video
	signal vicColorIndex : unsigned(3 downto 0);
	signal vicHSync : std_logic;
	signal vicVSync : std_logic;
	signal vicHBlank : std_logic;
	signal vicVBlank : std_logic;

	signal debuggerOn : std_logic;
	signal traceStep : std_logic;
	
	-- config
	signal videoKey : std_logic;
	signal ntscMode : std_logic;
	signal ntscModeInvert : std_logic := '0' ;
	signal restore_key : std_logic;
	signal restore_key_ps2 : std_logic;
	signal kbd_pai, kbd_pbi : std_logic_vector(7 downto 0);
	signal ext_pa, ext_pb   : std_logic_vector(7 downto 0);
	signal ext_keys_r      : std_logic_vector(63 downto 0) := (others => '1');

	signal cd4066_sigA  : std_logic_vector(7 downto 0);
	signal cd4066_sigB  : std_logic_vector(7 downto 0);
	signal cd4066_sigC  : std_logic_vector(7 downto 0);
	signal cd4066_sigD  : std_logic_vector(7 downto 0);

	signal clk_1MHz     : std_logic_vector(31 downto 0);
	signal sid_do_new   : std_logic_vector(7 downto 0);
	signal sid_ver      : std_logic_vector(1 downto 0);
	signal audio_new_l  : std_logic_vector(17 downto 0);
	signal audio_new_r  : std_logic_vector(17 downto 0);
	signal pot_x        : std_logic_vector(7 downto 0);
	signal pot_y        : std_logic_vector(7 downto 0);
	signal sid_sel_l    : std_logic;
	signal sid_ext_in_l : std_logic_vector(17 downto 0);
	signal sid_ext_in_r : std_logic_vector(17 downto 0);
	signal sid_sel_r    : std_logic;
	component sid_top_wrap
		port (
			reset       : in  std_logic;
			clk         : in  std_logic;
			ce_1m       : in  std_logic;

			cs          : in  std_logic_vector(1 downto 0);
			we          : in  std_logic;
			addr        : in  std_logic_vector(4 downto 0);
			data_in     : in  std_logic_vector(7 downto 0);
			data_out    : out std_logic_vector(7 downto 0);

			fc_offset_l : in  std_logic_vector(12 downto 0);
			pot_x_l     : in  std_logic_vector(7 downto 0);
			pot_y_l     : in  std_logic_vector(7 downto 0);
			ext_in_l    : in  std_logic_vector(17 downto 0);
			audio_l     : out std_logic_vector(17 downto 0);

			fc_offset_r : in  std_logic_vector(12 downto 0);
			pot_x_r     : in  std_logic_vector(7 downto 0);
			pot_y_r     : in  std_logic_vector(7 downto 0);
			ext_in_r    : in  std_logic_vector(17 downto 0);
			audio_r     : out std_logic_vector(17 downto 0);

			filter_en   : in  std_logic_vector(1 downto 0);
			mode        : in  std_logic_vector(1 downto 0);
			cfg         : in  std_logic_vector(3 downto 0);

			ld_clk      : in  std_logic;
			ld_addr     : in  std_logic_vector(11 downto 0);
			ld_data     : in  std_logic_vector(15 downto 0);
			ld_wr       : in  std_logic
		);
	end component;

	signal enableSid    : std_logic;

	-- CIA port/DDR mirrors (the CIAs are the real ones)
	signal cia1_pra, cia1_prb, cia1_ddra, cia1_ddrb : std_logic_vector(7 downto 0) := (others => '0');
	signal cia2_pra, cia2_prb, cia2_ddra, cia2_ddrb : std_logic_vector(7 downto 0) := (others => '0');

	-- VIC-II Kawari
	component kawari_c64
		port (
			clk     : in  std_logic;
			enable  : in  std_logic;
			tick    : in  std_logic_vector(4 downto 0);
			pal     : in  std_logic;
			cs      : in  std_logic;
			we      : in  std_logic;
			a       : in  std_logic_vector(5 downto 0);
			d       : in  std_logic_vector(7 downto 0);
			q       : out std_logic_vector(7 downto 0);
			mdata   : in  std_logic_vector(11 downto 0);
			vaddr   : out std_logic_vector(13 downto 0);
			vwe     : out std_logic;
			aec     : out std_logic;
			ba      : out std_logic;
			irq_n   : out std_logic;
			lp_n    : in  std_logic;
			cpu_rst : in  std_logic;
			full_rst : in  std_logic;
			color   : out std_logic_vector(3 downto 0);
			rgb     : out std_logic_vector(17 downto 0);
			kpal    : out std_logic;
			hires   : out std_logic;
			hsync   : out std_logic;
			vsync   : out std_logic;
			hblank  : out std_logic;
			vblank  : out std_logic;
			locked  : out std_logic;
			relocks : out std_logic_vector(6 downto 0);
			vram_req : out std_logic;
			vram_we  : out std_logic;
			vram_addr : out std_logic_vector(15 downto 0);
			vram_din : out std_logic_vector(7 downto 0);
			vram_pair : out std_logic;
			vram_din2 : out std_logic_vector(7 downto 0);
			vram_q   : in  std_logic_vector(7 downto 0);
			vram_ok  : in  std_logic;
			vram_ref_inhibit : out std_logic;
			dbg     : out std_logic_vector(31 downto 0)
		);
	end component;
	signal kaw_tick    : std_logic_vector(4 downto 0);
	signal kaw_en      : std_logic;
	signal kaw_mdata   : std_logic_vector(11 downto 0);
	signal kaw_q       : std_logic_vector(7 downto 0);
	signal kaw_vaddr   : std_logic_vector(13 downto 0);
	signal kaw_vwe     : std_logic;
	signal vicWr       : std_logic;
	signal kaw_aec     : std_logic;
	signal kaw_color   : std_logic_vector(3 downto 0);
	signal kaw_rgb     : std_logic_vector(17 downto 0);
	signal kaw_kpal    : std_logic;
	signal pal_r       : unsigned(7 downto 0);
	signal pal_g       : unsigned(7 downto 0);
	signal pal_b       : unsigned(7 downto 0);
	signal kaw_locked  : std_logic;
	signal kaw_relocks : std_logic_vector(6 downto 0);
	signal kaw_dbg     : std_logic_vector(31 downto 0);

begin
-- -----------------------------------------------------------------------
-- Local signal to outside world
-- -----------------------------------------------------------------------
	ba <= baVic;

	-- IDLE0-3 and CPU0-3 now fetch the 1541 ROM from SDRAM (Chameleon build);
	-- the IO controller keeps CPU8-B (plus the IEC slot).
	-- 3 of the 4 clocks only: the SDRAM controller starts an access on a rising
	-- ce, so the slot that follows (CPU4-6 turbo) needs a low clock in between.
	drvCycle <= '1' when
	  (sysCycle = CYCLE_IDLE0) or (sysCycle = CYCLE_IDLE1) or
	  (sysCycle = CYCLE_IDLE2) or
	  (sysCycle = CYCLE_CPU0) or (sysCycle = CYCLE_CPU1) or
	  (sysCycle = CYCLE_CPU2) else '0';

	idle0 <= '1' when
	  (sysCycle = CYCLE_CPU8) or (sysCycle = CYCLE_CPU9) or
	  (sysCycle = CYCLE_CPUA) or (sysCycle = CYCLE_CPUB) 
	  else '0';
	dbgCpuAddr <= cpuAddr;
	dbgCpuIo <= cpuIO;
	dbgIecHold <= '1' when iec_hold /= 0 else '0';

	-- any change on the serial bus (ATN/CLK/DATA out, CLK/DATA in) re-arms the 1 MHz hold
	process(clk32)
	begin
		if rising_edge(clk32) then
			iec_lines_d <= cia2_pao(5 downto 3) & iec_clk_i & iec_data_i;
			if iec_lines_d /= (cia2_pao(5 downto 3) & iec_clk_i & iec_data_i) then
				iec_evt <= '1';
			elsif sysCycle = CYCLE_CPUE then
				iec_evt <= '0';
			end if;
		end if;
	end process;
	dbgTurboEn <= turbo_en_sync;
	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = CYCLE_CPU6 and turbo_en_sync = '1' and turbo_ok = '1' then
				turbo_cnt <= turbo_cnt + 1;
			end if;
		end if;
	end process;
	dbgTurboCnt <= turbo_cnt;

	c64Slot <= '1' when
	  (sysCycle = CYCLE_VIC0) or (sysCycle = CYCLE_VIC1) or (sysCycle = CYCLE_VIC2) or
	  (sysCycle = CYCLE_CPUC) or (sysCycle = CYCLE_CPUD) or (sysCycle = CYCLE_CPUE) or
	  turbo_slot = '1' else '0';

	idle <= '1' when
	  (sysCycle = CYCLE_IDLE4) or (sysCycle = CYCLE_IDLE5) or
	  (sysCycle = CYCLE_IDLE6) or (sysCycle = CYCLE_IDLE7) else '0';

	phi <= phi0_cpu;
	rnw_o <= not systemWe;
	dout <= cpuDo when cpuWe = '1' else cpuDi;

-- -----------------------------------------------------------------------
-- System state machine, controls bus accesses
-- and triggers enables of other components
-- -----------------------------------------------------------------------
	-- On the real bus clk32 is the C64 dot clock x4, so a cycle is exactly 32 ticks
	-- of real phi2. Once, the cycle is placed so that tick 0 (CPU latch, new
	-- address) falls just after chameleon_io's phi_end_1: read data from the real
	-- chips is then valid and the next address is out before chameleon_io samples it.
	ext_evt <= ext_phi_s(2) xor ext_phi_s(1);
	process(clk32)
	begin
		if rising_edge(clk32) then
			ext_phi_s <= ext_phi_s(1 downto 0) & ext_phi_tog;
			if sysCycle = sysCycleDef'high then
				sysCycle <= sysCycleDef'low;
			else
				sysCycle <= sysCycleDef'succ(sysCycle);
			end if;
			-- only once the real bus runs (before that phi_end_1 is not yet steady)
			if ext_bus = '1' and ext_run = '1' and ext_evt = '1' then
				if ext_aligned = '0' then
					sysCycle <= CYCLE_IDLE1;           -- this tick becomes tick 0
					ext_aligned <= '1';
				elsif sysCycle /= CYCLE_IDLE0 and sysCycle /= CYCLE_IDLE1 and sysCycle /= CYCLE_CPUF then
					-- more than one tick off (should never happen while the PLL is locked)
					ext_misalign <= ext_misalign + 1;
					ext_aligned <= '0';
				end if;
			end if;
		end if;
	end process;

	-- I/O chips on the real bus: SID $D400-$D7FF, CIA 1 $DC00, CIA 2 $DD00, when I/O is
	-- banked in. Reserved on tick 0 from the new CPU address, issued on tick 8 (see
	-- CYCLE_IEC0 below); chameleon_io takes cs only in phi2 (MUX_BUS, ~tick 17).
	ext_sel <= '1' when io_next = '1' and (busAddr(11 downto 10) = "01" or busAddr(11 downto 8) = X"C" or
	                                       busAddr(11 downto 8) = X"D") else '0';
	-- Tick 0: CPU accesses (address valid from the latch). Tick 2: REU DMA accesses
	-- (the REU puts a SID/CIA address out a cycle early and flags the access cycle
	-- with dma_act). Cycles without either are "aux" cycles:
	-- a USB debug access, the menu scanner, or the $DC00 restore after the menu.
	-- While the menu is open the CPU is paused (no enables), so the scanner has the
	-- bus to itself: 8 x (write $DC00 column, read $DC01 rows), then $DC00=$FF and
	-- reads of $DC00 (joystick 2) and $DC01 (joystick 1). A key only counts once it
	-- is seen in two rounds in a row. When the menu closes, the program's $DC00
	-- (shadow CIA 1 port A) is written back.
	cpu_pause <= ext_scan_s(1);
	process(clk32)
		variable cpu_go : std_logic;
		variable step   : integer range 0 to 18;
		variable rec    : std_logic;
	begin
		if rising_edge(clk32) then
			ext_irq_s <= ext_irq_s(0) & ext_irq_n;
			ext_nmi_s <= ext_nmi_s(0) & ext_nmi_n;
			-- snapshot of this cycle's access for the trace (all variants valid by tick 9)
			if sysCycle = CYCLE_IEC1 then
				tr_snap <= std_logic_vector(ext_a_i) & std_logic_vector(ext_d_i) &
				           ext_we_i & aux_scan & aux_usb & (not dma_n) & ext_cs_r & "000";
			end if;
			if sysCycle = CYCLE_IDLE0 then
				ext_scan_s <= ext_scan_s(0) & (ext_scan or dbg_force);
				scan_on_d <= ext_scan_s(1);
				if scan_on_d = '1' and ext_scan_s(1) = '0' then
					scan_restore <= '1';
				end if;
				-- trace the access of the cycle that just ended (reads with their result)
				rec := '0';
				if tr_snap(3) = '1' and (dbg_tr_filt = X"00" or tr_snap(31 downto 24) = std_logic_vector(dbg_tr_filt)) then
					rec := '1';
				end if;
				if rec = '1' then
					if tr_snap(7) = '1' then
						tr_ram(to_integer(tr_idx)) <= tr_snap;
					else
						tr_ram(to_integer(tr_idx)) <= tr_snap(31 downto 16) & std_logic_vector(ext_q) & tr_snap(7 downto 0);
					end if;
					tr_idx <= tr_idx + 1;
				end if;
				-- results of last cycle's aux access
				step := scan_step;
				if scan_wait /= 0 then
					scan_wait <= scan_wait - 1;
				end if;
				if aux_usb = '1' then
					dbg_bus_q_r <= ext_q;
					dbg_bus_ack_r <= dbg_bus_req;
				end if;
				if aux_scan = '1' and scan_cur <= 18 then
					if scan_cur < 16 and (scan_cur mod 2) = 1 then
						for r in 0 to 7 loop
							scan_keys(r*8 + scan_cur/2) <= ext_q(r);
						end loop;
					elsif scan_cur = 17 then
						scan_j2 <= std_logic_vector(ext_q(4 downto 0));
					elsif scan_cur = 18 then
						scan_j1 <= std_logic_vector(ext_q(4 downto 0));
						scan_keys_out <= scan_keys or scan_keys_d;   -- two rounds in a row
						scan_keys_d <= scan_keys;
					end if;
					if scan_cur = 18 then step := 0; else step := scan_cur + 1; end if;
					scan_step <= step;
				end if;
				-- this cycle: a CPU I/O access reserves the cycle; whether it goes out is
				-- decided on tick 8, once the Kawari's BA for this cycle is known (tick 4)
				cpu_go := '0';
				if ext_bus = '1' and ext_run = '1' and ext_aligned = '1' and dma_n = '1' and cpu_pause = '0' and mon_halt = '0' and
				   ext_sel = '1' then
					cpu_go := '1';
				end if;
				cpu_rsv <= cpu_go;
				ext_cs_r <= '0';
				aux_scan <= '0';
				aux_usb <= '0';
				if cpu_go = '1' then
					null;
				elsif ext_bus = '1' and ext_run = '1' and ext_aligned = '1' and dma_n = '1' then
					if dbg_bus_req /= dbg_bus_ack_r and aux_usb = '0' then
						ext_cs_r <= '1';
						aux_usb <= '1';
						aux_a <= dbg_bus_a; aux_we <= dbg_bus_we; aux_d <= dbg_bus_d;
					elsif ext_scan_s(1) = '1' and scan_wait = 0 and step = 0 and scan_ddr < 2 then
						-- each round starts by setting CIA 1's data directions ($DC03 = $00,
						-- $DC02 = $FF): a real C64 reset (OSD Reset while the menu is open)
						-- leaves them all inputs, and the paused KERNAL cannot set them again
						ext_cs_r <= '1';
						aux_scan <= '1';
						scan_cur <= 19;
						aux_we <= '1';
						if scan_ddr = 0 then
							aux_a <= X"DC03"; aux_d <= X"00";
						else
							aux_a <= X"DC02"; aux_d <= X"FF";
						end if;
						scan_ddr <= scan_ddr + 1;
					elsif ext_scan_s(1) = '1' and scan_wait = 0 then
						-- after a column write, let the matrix lines settle 15 cycles (the
						-- pull-ups are weak), as the original Chameleon scanner does
						ext_cs_r <= '1';
						aux_scan <= '1';
						scan_cur <= step;
						if step < 17 and (step mod 2) = 0 then
							scan_wait <= to_unsigned(15, 13);
						elsif step = 18 then
							-- one round every ~8 ms (like the original): keys must be seen in two
							-- rounds, which also filters contact bounce
							scan_wait <= to_unsigned(8000, 13);
							scan_ddr <= 0;
						end if;
						if step < 16 then
							if (step mod 2) = 0 then
								aux_a <= X"DC00"; aux_we <= '1';
								aux_d <= not shift_left(to_unsigned(1, 8), step/2);
							else
								aux_a <= X"DC01"; aux_we <= '0';
							end if;
						elsif step = 16 then
							aux_a <= X"DC00"; aux_we <= '1'; aux_d <= X"FF";
						elsif step = 17 then
							aux_a <= X"DC00"; aux_we <= '0';
						else
							aux_a <= X"DC01"; aux_we <= '0';
						end if;
					elsif scan_restore = '1' then
						scan_restore <= '0';
						ext_cs_r <= '1';
						aux_scan <= '1';
						scan_cur <= 19;
						-- menu closed: give CIA 1 back the program's port A and data
						-- directions ($DC00, $DC03, $DC02 from the shadow registers)
						aux_we <= '1';
						if rst_seq = 0 then
							aux_a <= X"DC00"; aux_d <= unsigned(cia1_pra);
							rst_seq <= 1;
							scan_restore <= '1';
						elsif rst_seq = 1 then
							aux_a <= X"DC03"; aux_d <= unsigned(cia1_ddrb);
							rst_seq <= 2;
							scan_restore <= '1';
						else
							aux_a <= X"DC02"; aux_d <= unsigned(cia1_ddra);
							rst_seq <= 0;
						end if;
					end if;
				end if;
			elsif sysCycle = CYCLE_IEC0 then
				-- tick 8: a write always goes out; a read while BA is high, and also while
				-- BA is low but AEC is still high in phi2 (the first 3 BA-low cycles): a
				-- halted 6510 keeps reading the bus, which matters for read side effects
				-- ($DC0D/$DD0D). baVic = BA of this cycle, baCpu/baHist = 3 cycles before.
				if cpu_rsv = '1' and dma_n = '1' and
				   (cpuWe = '1' or baVic = '1' or baCpu = '1' or baHist /= "00") then
					ext_cs_r <= '1';
					ext_acc_cnt <= ext_acc_cnt + 1;
				end if;
			elsif sysCycle = CYCLE_IDLE2 and dma_n = '0' then
				if ext_bus = '1' and ext_run = '1' and ext_aligned = '1' and ext_sel = '1' and dma_act = '1' then
					ext_cs_r <= '1';
					ext_acc_cnt <= ext_acc_cnt + 1;
				end if;
			end if;
			dbg_tr_q <= tr_ram(to_integer(dbg_tr_rda));
		end if;
	end process;
	aux_cyc <= aux_scan or aux_usb;
	ext_we_i <= aux_we when aux_cyc = '1' else busWe;
	ext_a_i  <= aux_a  when aux_cyc = '1' else busAddr;
	ext_d_i  <= aux_d  when aux_cyc = '1' else busDo;
	ext_cs <= ext_cs_r;
	ext_we <= ext_we_i;
	ext_a  <= ext_a_i;
	ext_d  <= ext_d_i;
	scan_keys_o <= scan_keys_out;
	scan_joy1_o <= scan_j1;
	scan_joy2_o <= scan_j2;
	dbg_bus_ack <= dbg_bus_ack_r;
	dbg_bus_q <= dbg_bus_q_r;
	dbg_tr_idx <= tr_idx;
	dbgExt <= std_logic_vector(ext_acc_cnt) & std_logic_vector(ext_misalign) &
	          ext_aligned & ext_run & ext_bus & ext_irq_s(1) & ext_nmi_s(1) & cpu_pause & "00";
	-- read data: the real chip's byte for SID/CIA 1/CIA 2. $DD00 bits 7/6 (serial
	-- DATA/CLK in) also see the FPGA 1541, via the shadow CIA 2's input latch.
	-- With the PS/2 mouse on, POTX/POTY reads see the 1351 value of the port
	-- selected by the shadow CIA 1's PA7/PA6 (CD4066), ANDed with the real SID.
	sidDataBus <= ext_q and unsigned(pot_x) when pot_ovr = '1' and cs_sid = '1' and busAddr(4 downto 0) = "11001" else
	              ext_q and unsigned(pot_y) when pot_ovr = '1' and cs_sid = '1' and busAddr(4 downto 0) = "11010" else
	              ext_q when ext_bus = '1' and cs_sid = '1' else unsigned(sid_do);
	-- CIA 1 ports also see the PS/2 keyboard (matrix against the mirrored columns)
	cia1DoBus  <= X"FF" when ext_scan_s(1) = '1' and busAddr(3 downto 1) = "000" else
	              ext_q and unsigned(cia1_pai) when busAddr(3 downto 0) = X"0" else
	              ext_q and unsigned(cia1_pbi) when busAddr(3 downto 0) = X"1" else ext_q;
	cia2DoBus  <= (ext_q(7) and cia2_pai(7)) & (ext_q(6) and cia2_pai(6)) & ext_q(5 downto 0)
	                 when busAddr(3 downto 0) = X"0" else ext_q;

	iecClock: process(clk32)
	begin
		if rising_edge(clk32) then
			serioclk <= '1';
			if sysCycle = CYCLE_IEC0
			or sysCycle = CYCLE_IEC1 then
				serioclk <= '0'; --for iec write
			end if;	
		end if;
	end process;

	sidClock: process(clk32)
	begin
		if rising_edge(clk32) then
			-- Toggle SIDclk early to compensate for the delay caused by the gbridge
			if sysCycle = CYCLE_VIC3 then
				SIDclk <= '1';
			end if;
			if sysCycle = CYCLE_CPUD then
				SIDclk <= '0';
			end if;
		end if;
	end process;

	-- PHI0/2-clock emulation
	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = sysCycleDef'pred(CYCLE_CPU0) then
				phi0_cpu <= '1';
			end if;
			if sysCycle = sysCycleDef'high then
				phi0_cpu <= '0';
			end if;
		end if;
	end process;

	cpuHasBus <= '0' when turbo_stall = '1' else '1' when
	                      (dma_n = '0' and phi0_cpu = '1' and aecVic = '1') or -- dma access counts as CPU access in this context
	                      (aecLoc = '1' and (baLoc = '1' or cpuWe = '1')) else '0';

	turbo_reg_en <= '1' when turbo_sel = "01" else '0';

	turbo_en <= '1' when (turbo_sel = "10") or
	                     (turbo_sel = "01" and turbo_switch(0) = '1') else
	            '0';
	turbo <= '1' when turbo_en_sync = '1' and turbo_dis = '0' else '0';
	-- only plain RAM/ROM cycles run early; any I/O chip, colour RAM, cartridge I/O,
	-- DMA or VIC bus steal keeps the cycle at normal 1 MHz timing
	-- any CIA2 ($DDxx, serial bus) access holds turbo off for ~2 ms so the KERNAL
	-- and fast loaders keep their 1 MHz IEC timing
	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = CYCLE_CPUE then
				if iec_evt = '1' or turboBlock = '1' then
					iec_hold <= (others => '1');
				elsif iec_hold /= 0 then
					iec_hold <= iec_hold - 1;
				end if;
			end if;
		end if;
	end process;

	turbo_ok <= '1' when dma_n = '1' and baLoc = '1' and aecLoc = '1' and iec_hold = 0 and
	                     cs_color = '0' and cs_vic = '0' and cs_cia1 = '0' and cs_cia2 = '0' and
	                     cs_sid = '0' and cs_ioE = '0' and cs_ioF = '0' else '0';
	-- I/O visible at $Dxxx: Ultimax, or CHAREN=1 with LORAM/HIRAM not both 0
	io_next <= '1' when busAddr(15 downto 12) = X"D" and
	                    ((exrom = '1' and game = '0') or (cpuIO(2) = '1' and cpuIO(1 downto 0) /= "00")) else '0';
	turbo_stall <= turbo_after and io_next;

	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = CYCLE_CPU6 and turbo_en_sync = '1' and turbo_ok = '1' then
				turbo_after <= '1';
			elsif sysCycle = CYCLE_CPUF then
				turbo_after <= '0';
			end if;
		end if;
	end process;

	turbo_slot <= '1' when turbo_en_sync = '1' and turbo_ok = '1' and
	                       (sysCycle = CYCLE_CPU4 or sysCycle = CYCLE_CPU5 or sysCycle = CYCLE_CPU6) else '0';

	process(clk32)
	begin
		if rising_edge(clk32) then
			enableVic <= '0';
			enableCia_n <= '0';
			enableCia_p <= '0';
			enableCpuRaw <= '0';

			case sysCycle is
			when CYCLE_VIC2 =>
				enableVic <= '1';
			when CYCLE_CPU6 =>
				if turbo_en_sync = '1' and turbo_ok = '1' then
					enableCpuRaw <= '1';
				end if;
				turbo_dis <= '0';
			when CYCLE_CPUE =>
				enableVic <= '1';
				if turbo_stall = '0' and cpu_pause = '0' then   -- paused while the menu is open
					enableCpuRaw <= '1';
				end if;
				turbo_en_sync <= turbo_en;
				if dma_n = '0' or cs_color = '1' or cs_vic = '1' or cs_cia1 = '1' or cs_cia2 = '1' or cs_sid = '1' or cs_ioE = '1' or cs_ioF = '1' then
					turbo_dis <= '1'; -- stretch the CPU clock when a peripheral is selected
				end if;
			when CYCLE_CPUC =>
				enableCia_n <= '1';
			when CYCLE_CPUF =>
				enableCia_p <= '1';
			when CYCLE_IDLE1 =>
				if dma_n = '0' or cs_color = '1' or cs_vic = '1' or cs_cia1 = '1' or cs_cia2 = '1' or cs_sid = '1' or cs_ioE = '1' or cs_ioF = '1' then
					turbo_dis <= '1'; -- stretch the CPU clock when a peripheral is selected
				end if;
			when others =>
				null;
			end case;
		end if;
	end process;

	hSync <= vicHSync;
	vSync <= vicVSync;
	hBlank <= vicHBlank;
	vBlank <= vicVBlank;

	c64colors: entity work.fpga64_rgbcolor
		port map (
			clk => clk32,
			palette => palette,
			we => pal_we,
			windex => pal_idx,
			wrgb => pal_rgb,
			index => vicColorIndex,
			r => pal_r,
			g => pal_g,
			b => pal_b
		);
	-- menu palette, or the Kawari's palette once a program has written it (6:6:6)
	r <= unsigned(std_logic_vector'(kaw_rgb(17 downto 12) & kaw_rgb(17 downto 16))) when kaw_kpal = '1' else pal_r;
	g <= unsigned(std_logic_vector'(kaw_rgb(11 downto 6)  & kaw_rgb(11 downto 10))) when kaw_kpal = '1' else pal_g;
	b <= unsigned(std_logic_vector'(kaw_rgb(5 downto 0)   & kaw_rgb(5 downto 4)))   when kaw_kpal = '1' else pal_b;
-- -----------------------------------------------------------------------
-- Color RAM
-- -----------------------------------------------------------------------
	colorram: entity work.gen_ram
		generic map (
			dWidth => 4,
			aWidth => 10
		)
		port map (
			clk => clk32,
			we => colorWe,
			addr => systemAddr(9 downto 0),
			d => busDo(3 downto 0),
			q => colorQ
		);

	process(clk32)
	begin
		if rising_edge(clk32) then
			colorWe <= (cs_color and pulseWrRam);
			colorData <= colorQ;
		end if;
	end process;

-- -----------------------------------------------------------------------
-- PLA and bus-switches
-- -----------------------------------------------------------------------
	aecVic <= not addrValidVic;
	aecLoc <= aecVic and dma_n;

	busWe <= cpuWe when dma_n = '1' else not rnw_i;
	busAddr <= cpuAddr when dma_n = '1' else addr_i;
	busDo <= cpuDo when dma_n = '1' else din;

	buslogic: entity work.fpga64_buslogic
	port map (
		clk => clk32,
		reset => reset,
		cpuHasBus => cpuHasBus,
		aec => aecLoc,

		bankSwitch => cpuIO(2 downto 0),

		game => game,
		exrom => exrom,
		ioE_rom => ioE_rom,
		ioF_rom => ioF_rom,
		max_ram => max_ram,
		ext_sid_cs => ext_sid_cs,

		ramData => ramDataIn,
--		ioF_ext => ioF_ext,
--		ioE_ext => ioE_ext,
--		io_data => io_data,

		busWe => busWe,
		busAddr => busAddr,
		busData => din,
		vicAddr => vicAddr,
		vicData => vicData,
		sidData => sidDataBus,
		colorData => colorData,
		cia1Data => cia1DoBus,
		cia2Data => cia2DoBus,
		lastVicData => lastVicDi,

		systemWe => systemWe,
		systemAddr => systemAddr,
		dataToCpu => cpuDi,
		dataToVic => vicDi,

		cs_vic => cs_vic,
		cs_sid => cs_sid,
		cs_color => cs_color,
		cs_cia1 => cs_cia1,
		cs_cia2 => cs_cia2,
		cs_ram => cs_ram,
		cs_rom => cs_rom,
		cs_ioE => cs_ioE,
		cs_ioF => cs_ioF,
		cs_romL => cs_romL,
		cs_romH => cs_romH,
		cs_UMAXromH => cs_UMAXromH
	);

	process(clk32)
	begin
		if rising_edge(clk32) then
			pulseWrRam <= '0';
			if busWe = '1' then
				if sysCycle = CYCLE_CPUC then
					pulseWrRam <= '1';
				end if;
			end if;
		end if;
	end process;

-- -----------------------------------------------------------------------
-- VIC-II video interface chip
-- -----------------------------------------------------------------------
	process(clk32)
	begin
		if rising_edge(clk32) then
			if phi0_cpu = '1' then
				if busWe = '1' and cs_vic = '1' then
					vicBus <= busDo;
				else
					vicBus <= x"FF";
				end if;
			end if;
		end if;
	end process;

	-- In the first three cycles after BA went low, the VIC reads
	-- $ff as character pointers and
	-- as color information the lower 4 bits of the opcode after the access to $d011.
	vicDiAec <= vicBus when aecLoc = '1' else vicDi;
	colorDataAec <= cpuDi(3 downto 0) when aecLoc = '1' else colorData;

	-- VIC-II Kawari (rtl/kawari), locked to this cycle: phi2 low on ticks 0-15,
	-- fetches in the VIC0-2 / CPUC-E slots, register accesses held into tick 0.
	kaw_tick <= std_logic_vector(to_unsigned(sysCycleDef'pos(sysCycle), 5));
	kaw_en <= ext_bus and ext_run and ext_aligned;
	vram_slot0 <= '1' when (sysCycleDef'pos(sysCycle) mod 4) = 0 else '0';
	kaw_mdata <= std_logic_vector(colorDataAec) & std_logic_vector(vicDiAec);
	vic: kawari_c64
		port map (
			clk => clk32,
			enable => kaw_en,
			tick => kaw_tick,
			pal => not ntscMode,
			cs => cs_vic,
			we => busWe,
			a => std_logic_vector(busAddr(5 downto 0)),
			d => std_logic_vector(busDo),
			q => kaw_q,
			mdata => kaw_mdata,
			vaddr => kaw_vaddr,
			vwe => kaw_vwe,
			aec => kaw_aec,
			ba => baVic,
			irq_n => irq_vic,
			lp_n => cia1_pbi(4),
			cpu_rst => reset,
			full_rst => kaw_full_rst,
			color => kaw_color,
			rgb => kaw_rgb,
			kpal => kaw_kpal,
			hires => open,
			hsync => vicHSync,
			vsync => vicVSync,
			hblank => vicHBlank,
			vblank => vicVBlank,
			locked => kaw_locked,
			relocks => kaw_relocks,
			vram_req => vram_req,
			vram_we => vram_we,
			vram_addr => vram_addr,
			vram_din => vram_din,
			vram_pair => vram_pair,
			vram_din2 => vram_din2,
			vram_q => vram_q,
			vram_ok => vram_ok,
			vram_ref_inhibit => vram_ref_inh,
			dbg => kaw_dbg
		);
	vicData <= unsigned(kaw_q);
	vicAddr(13 downto 0) <= unsigned(kaw_vaddr);
	vicColorIndex <= unsigned(kaw_color);
	-- the VIC owns the address bus in phi2 low and in the phi2 high cycles it steals
	addrValidVic <= not (phi0_cpu and kaw_aec);
	turbo_switch <= "00";
	dbgKaw <= unsigned(kaw_dbg) & kaw_locked & unsigned(kaw_relocks);

	-- Pixel timing
	process(clk32)
	begin
		if rising_edge(clk32) then
			enablePixel <= '0';
			if sysCycle = CYCLE_VIC2
			or sysCycle = CYCLE_IDLE2
			or sysCycle = CYCLE_IDLE6
			or sysCycle = CYCLE_IEC2
			or sysCycle = CYCLE_CPU2
			or sysCycle = CYCLE_CPU6
			or sysCycle = CYCLE_CPUA
			or sysCycle = CYCLE_CPUE then
				enablePixel <= '1';
			end if;
		end if;
	end process;

-- -----------------------------------------------------------------------
-- SID
-- -----------------------------------------------------------------------
div1m: process(clk32)          -- this process divides 32 MHz to 1MHz (ce pulse for the SID)
	begin
		if (rising_edge(clk32)) then
			if (reset = '1') then
				clk_1MHz <= "00000000000000000000000000000001";
				enableSid <= '0';
			else
				clk_1MHz(31 downto 1) <= clk_1MHz(30 downto 0);
				clk_1MHz(0)           <= clk_1MHz(31);
				enableSid <= clk_1MHz(31);
			end if;
		end if;
	end process;

	-- CD4066 analogue switch
	cd4066_sigA <= x"FF" when cia1_pao(7) = '0' else potB_x;
	cd4066_sigB <= x"FF" when cia1_pao(7) = '0' else potB_y;
	cd4066_sigC <= x"FF" when cia1_pao(6) = '0' else potA_x;
	cd4066_sigD <= x"FF" when cia1_pao(6) = '0' else potA_y;

	pot_x <= cd4066_sigA and cd4066_sigC;
	pot_y <= cd4066_sigB and cd4066_sigD;

	-- sid_ver: chip model per channel (0=6581, 1=8580)
	-- sid_mode: 000=6581 Mono, 001=6581 Stereo, 010=8580 Mono,
	--           011=8580 Stereo, 100=Pseudo Stereo (6581L/8580R)
	sid_ver(0) <= sid_mode(1);                              -- left  chip: 8580 if mode(1)=1
	sid_ver(1) <= sid_mode(1) or sid_mode(2);              -- right chip: 8580 if mode>=010, or pseudo stereo

	-- Left SID: always receives writes to $D400-$D41F
	sid_sel_l <= cs_sid and not busAddr(5);

	-- Right SID: D420-D43F in stereo modes, OR cartridge ext SID chip-select
	sid_sel_r <= (cs_sid and busAddr(5) and sid_mode(0)) or ext_sid_cs;

	sid_do <= sid_do_new;
	audio_data_l <= audio_new_l;
	-- In mono modes (sid_mode(0)=0) mirror left to right; in stereo use right SID
	audio_data_r <= audio_new_l when sid_mode(0) = '0' else audio_new_r;

	sid_ext_in_l <= (not sid_ver(0) and sid_digifix) & "00000000000000000"; -- digifix active for 6581 (sid_ver=0)
	sid_ext_in_r <= (not sid_ver(1) and sid_digifix) & "00000000000000000"; -- digifix active for 6581 (sid_ver=0)

	-- No FPGA SID: every $D400-$D7FF access goes to the C64's own SID over the
	-- cartridge bus (ext_bus), so the emulated SID was only a muted copy. Removed
	-- to make room for the Kawari co-processor.
	sid_do_new  <= (others => '1');
	audio_new_l <= (others => '0');
	audio_new_r <= (others => '0');

-- -----------------------------------------------------------------------
-- CIAs
-- -----------------------------------------------------------------------
	-- The CIAs are the real ones on the C64 bus. The core only mirrors the port and
	-- data direction registers the C64 program writes ($DC00-$DC03, $DD00-$DD03,
	-- repeated every 16 bytes): CIA 2 port A gives the VIC bank and the serial bus
	-- lines for the FPGA 1541, CIA 1 the keyboard columns for the PS/2 keyboard and
	-- the menu-scan restore. A pin set to input reads as 1 (pull-up).
	process(clk32)
	begin
		if rising_edge(clk32) then
			if pulseWrRam = '1' and phi0_cpu = '1' then
				if cs_cia1 = '1' then
					case busAddr(3 downto 0) is
					when X"0" => cia1_pra <= std_logic_vector(busDo);
					when X"1" => cia1_prb <= std_logic_vector(busDo);
					when X"2" => cia1_ddra <= std_logic_vector(busDo);
					when X"3" => cia1_ddrb <= std_logic_vector(busDo);
					when others => null;
					end case;
				end if;
				if cs_cia2 = '1' then
					case busAddr(3 downto 0) is
					when X"0" => cia2_pra <= std_logic_vector(busDo);
					when X"1" => cia2_prb <= std_logic_vector(busDo);
					when X"2" => cia2_ddra <= std_logic_vector(busDo);
					when X"3" => cia2_ddrb <= std_logic_vector(busDo);
					when others => null;
					end case;
				end if;
			end if;
			if reset = '1' then
				cia1_pra <= (others => '0'); cia1_prb <= (others => '0');
				cia1_ddra <= (others => '0'); cia1_ddrb <= (others => '0');
				cia2_pra <= (others => '0'); cia2_prb <= (others => '0');
				cia2_ddra <= (others => '0'); cia2_ddrb <= (others => '0');
			end if;
		end if;
	end process;
	cia1_pao <= cia1_pra or not cia1_ddra;
	cia1_pbo <= cia1_prb or not cia1_ddrb;
	cia2_pao <= cia2_pra or not cia2_ddra;
	cia2_pbo <= cia2_prb or not cia2_ddrb;
	irq_cia1 <= '1';
	irq_cia2 <= '1';
	sp1_out <= '1';
	cnt1_out <= '1';
	sp2_out <= '1';
	cnt2_out <= '1';
	pc2_n <= '1';

-- -----------------------------------------------------------------------
-- 6510 CPU
-- -----------------------------------------------------------------------
	-- The Kawari changes BA on tick 4 of a cycle (phi1, as a real VIC). The CPU's RDY
	-- is BA taken once on tick 8 of the same cycle, the tick the real-bus decision is
	-- made, so that decision and the CPU's read on tick 31 always agree (otherwise a
	-- read that was not put on the bus could take a stale byte). baHist keeps the two
	-- cycles before for the AEC-still-high test (VIC takes phi2 3 cycles after BA falls).
	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = CYCLE_IEC0 then
				baCpu <= baVic;
				baHist <= baHist(0) & baCpu;
			end if;
		end if;
	end process;
	baLoc <= baCpu and dma_n;

	-- USB monitor. A breakpoint (or break request, or the end of a single step) is
	-- taken on an opcode fetch: that fetch cycle still runs, so the previous
	-- instruction's register results are committed (T65 writes them during the next
	-- fetch), then the CPU enable is held low. The instruction at the break PC has
	-- not executed yet; run/step simply let the CPU continue.
	enableCpu <= enableCpuRaw and not mon_halt;
	-- address matches; a breakpoint's mode says when it counts: 00 opcode fetch,
	-- 01 data read, 10 data write, 11 either (watch: stop after that instruction)
	mon_m(0) <= '1' when dbgBpEn(0) = '1' and cpuAddr = dbgBpAddr(15 downto 0)  else '0';
	mon_m(1) <= '1' when dbgBpEn(1) = '1' and cpuAddr = dbgBpAddr(31 downto 16) else '0';
	mon_m(2) <= '1' when dbgBpEn(2) = '1' and cpuAddr = dbgBpAddr(47 downto 32) else '0';
	mon_m(3) <= '1' when dbgBpEn(3) = '1' and cpuAddr = dbgBpAddr(63 downto 48) else '0';
	process(mon_m, dbgBpMode, cpuWe)
		variable x, w : std_logic;
	begin
		x := '0'; w := '0';
		for i in 0 to 3 loop
			if mon_m(i) = '1' then
				if dbgBpMode(2 * i + 1 downto 2 * i) = "00" then
					x := '1';
				elsif (dbgBpMode(2 * i) = '1' and cpuWe = '0') or (dbgBpMode(2 * i + 1) = '1' and cpuWe = '1') then
					w := '1';
				end if;
			end if;
		end loop;
		mon_hit <= x;
		mon_whit <= w;
	end process;
	process(clk32)
	begin
		if rising_edge(clk32) then
			mon_brk_d <= dbgBrkTgl;
			mon_run_d <= dbgRunTgl;
			mon_step_d <= dbgStepTgl;
			if dbgBrkTgl /= mon_brk_d then
				mon_brk <= '1';
			end if;
			if mon_halt = '1' then
				if dbgRunTgl /= mon_run_d then
					mon_halt <= '0';
				end if;
				if dbgStepTgl /= mon_step_d then
					mon_halt <= '0';
					mon_step <= '1';
				end if;
			elsif enableCpu = '1' and cpuSync = '1' and baLoc = '1' then
				mon_ipc <= cpuAddr;
				if mon_brk = '1' or mon_step = '1' or mon_hit = '1' or mon_wpend = '1' then
					mon_halt <= '1';
					mon_pc   <= cpuAddr;
					mon_cnt  <= mon_cnt + 1;
					mon_brk  <= '0';
					mon_step <= '0';
					mon_wpend <= '0';
					if mon_wpend = '1' then    mon_cause <= "100";
					elsif mon_hit = '1' then   mon_cause <= "001";
					elsif mon_brk = '1' then   mon_cause <= "010";
					else                       mon_cause <= "011";
					end if;
				end if;
			elsif enableCpu = '1' and cpuSync = '0' and (baLoc = '1' or cpuWe = '1') and
			      mon_whit = '1' and mon_wpend = '0' then
				mon_wpend <= '1';
				mon_wa  <= cpuAddr;
				if cpuWe = '1' then mon_wd <= cpuDo; else mon_wd <= cpuDi; end if;
				mon_wwe <= cpuWe;
				mon_wpc <= mon_ipc;
			end if;
			if reset = '1' then
				mon_halt <= '0';
				mon_step <= '0';
				mon_brk  <= '0';
				mon_wpend <= '0';
			end if;
		end if;
	end process;
	dbgHalted  <= mon_halt;
	dbgHaltCnt <= mon_cnt;
	dbgBrkPc   <= mon_pc;
	dbgCause   <= mon_cause;
	dbgWatch   <= std_logic_vector(mon_wpc) & "0000000" & mon_wwe & std_logic_vector(mon_wd) & std_logic_vector(mon_wa);
	dbgRegs    <= cpuRegs;

	cpu: entity work.cpu_6510

		port map (
			clk => clk32,
			reset => reset,
			enable => enableCpu,
			nmi_n => nmiLoc,
			nmi_ack => nmi_ack,
			irq_n => irqLoc,
			rdy => baLoc,

			di => cpuDi,
			addr => cpuAddr,
			do => cpuDo,
			we => cpuWe,

			diIO => cpuIO(7) & cpuIO(6) & '0' & cass_sense & cpuIO(3) & "111",
			doIO => cpuIO,
			sync => cpuSync,
			regs => cpuRegs
		);

	cass_motor <= cpuIO(5);
	cass_write <= cpuIO(3);
-- -----------------------------------------------------------------------
-- Keyboard
-- -----------------------------------------------------------------------
	myKeyboard: entity work.io_ps2_keyboard
		port map (
			clk => clk32,
			kbd_clk => kbd_clk,
			kbd_dat => kbd_dat,
			interrupt => newScanCode,
			scanCode => theScanCode
		);

	myKeyboardMatrix: entity work.fpga64_keyboard_matrix
		port map (
			clk => clk32,
			theScanCode => theScanCode,
			newScanCode => newScanCode,

			ctrl1 => (not ctrl1(4 downto 0)),
			ctrl2 => (not ctrl2(4 downto 0)),
			pai => unsigned(cia1_pao),
			pbi => unsigned(cia1_pbo),
			std_logic_vector(pao) => kbd_pai,
			std_logic_vector(pbo) => kbd_pbi,

			videoKey => videoKey,
			traceKey => open,
			trace2Key => trace2Key,
			reset_key => reset_key,
			restore_key => restore_key_ps2,
			tapPlayStopKey => tap_playstop_key,
			disk_num => disk_num,

			backwardsReadingEnabled => '1'
		);

	ctrl1_fire_o <= cia1_pbo(4);
	ctrl2_fire_o <= cia1_pao(4);
-- -----------------------------------------------------------------------
-- Reset button
-- -----------------------------------------------------------------------
	calcReset: process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = sysCycleDef'high then
				if reset_cnt = resetCycles then
					reset <= '0';
				else
					reset <= '1';
					reset_cnt <= reset_cnt + 1;
				end if;
			end if;
			-- on the real bus the C64 stays in reset until the bus runs, the cycle is
			-- aligned to it and the Kawari is locked to the cycle
			if reset_n = '0' or (ext_bus = '1' and (ext_run = '0' or ext_aligned = '0' or kaw_locked = '0')) then
				reset_cnt <= 0;
			end if;
		end if;
	end process;
	
	-- Video modes
	-- PAL/NTSC is measured from the real C64's clock; the video key no longer flips it
	ntscMode <= ntscInitMode;
	process(clk32)
	begin
		if rising_edge(clk32) then
			if videoKey = '1' then
				ntscModeInvert <= not ntscModeInvert;
			end if;
		end if;
	end process;

	iec_data_o <= not cia2_pao(5);
	iec_clk_o <= not cia2_pao(4);
	iec_atn_o <= not cia2_pao(3);
	-- Kawari DMA VMEM->DRAM: the VIC writes its data bus to RAM in its own cycle
	-- (always RAM, also where the VIC would read the char ROM)
	vicWr <= '1' when kaw_vwe = '1' and cpuHasBus = '0' and
	                  (sysCycle = CYCLE_VIC0 or sysCycle = CYCLE_VIC1 or sysCycle = CYCLE_VIC2) else '0';
	ramDataOut <= "00" & unsigned(cia2_pao)(5 downto 3) & "000" when sysCycle >= CYCLE_IEC0 and sysCycle <= CYCLE_IEC3 else
	              vicData when vicWr = '1' else
	-- A 6510 write to $0000/$0001 goes into its on-chip port and the CPU does not
	-- drive the data bus, but RAM is still written with what the bus holds from
	-- phi1: the VIC-II's last fetch (as VICE zero_store(); issue #1). REU DMA
	-- writes to $00/$01 keep their own byte.
	              lastVicDi when busAddr(15 downto 1) = 0 and dma_n = '1' else busDo;
	ramAddr <= systemAddr;
	ramWe <= '0' when sysCycle = CYCLE_IEC2 or sysCycle = CYCLE_IEC3 or vicWr = '1' else not systemWe;
	ramCE <= '0' when ((sysCycle = CYCLE_VIC0 or sysCycle = CYCLE_VIC1 or sysCycle = CYCLE_VIC2 or
	                  sysCycle = CYCLE_CPUC or sysCycle = CYCLE_CPUD or sysCycle = CYCLE_CPUE or
	                  turbo_slot = '1') and
	                  cs_ram = '1') or vicWr = '1' else '1';

	romAddr <= "00" & busAddr(14) & busAddr(12 downto 0);
	romCE <= '0' when (sysCycle = CYCLE_VIC0 or sysCycle = CYCLE_VIC1 or sysCycle = CYCLE_VIC2 or
	                  sysCycle = CYCLE_CPUC or sysCycle = CYCLE_CPUD or sysCycle = CYCLE_CPUE or
	                  turbo_slot = '1') and
	                  cs_rom = '1' else '1';

	process(clk32)
	begin
		if rising_edge(clk32) then
			if sysCycle = CYCLE_VIC3 then
				lastVicDi <= vicDi;
			end if;
		end if;
	end process;

--serialBus and SID
	serialBus: process(clk32, sysCycle, cs_sid, cs_ioE, cs_ioF, cs_romL, cs_romH)
	begin
		ces <= "1111";
		if sysCycle = CYCLE_IEC0
		or sysCycle = CYCLE_IEC1
		or sysCycle = CYCLE_IEC2
		or sysCycle = CYCLE_IEC3 then
			ces <= "1011";--iec port
		end if;
		if cs_sid = '1' then
			ces <= "0011"; --SID 1
		end if;
		if cs_romL = '1' then
			ces <= "0000";
		end if;
		if cs_romH = '1' then
			ces <= "0100";
		end if;
		if sysCycle /= CYCLE_CPU0
		and sysCycle /= CYCLE_CPU1
		and sysCycle /= CYCLE_CPUF then
			if cs_ioE = '1' then
				ces <= "0101";
			end if;
			if cs_ioF = '1' then
				ces <= "0001";
			end if;
		end if;
		if rising_edge(clk32) then
			if sysCycle = CYCLE_IEC1 then
				cia2_pai(7) <= iec_data_i and not cia2_pao(5);
				cia2_pai(6) <= iec_clk_i and not cia2_pao(4);
			end if;	
		end if;
	end process;

	process(clk32)
	begin
		if rising_edge(clk32) then
			if trace2Key = '1' then
				debuggerOn <= not debuggerOn;
			end if;
		end if;
	end process;

	cia2_pai(5 downto 3) <= cia2_pao(5 downto 3);
	cia2_pai(2) <= pa2_in;
	cia2_pai(1 downto 0) <= cia2_pao(1 downto 0);
	pa2_out <= cia2_pao(2);
	cia2_pbi <= pb_in;
	pb_out <= cia2_pbo;

-- -----------------------------------------------------------------------
-- VIC bank to address lines
-- -----------------------------------------------------------------------
-- The glue logic on a C64C will generate a glitch during 10 <-> 01
-- generating 00 (in other words, bank 3) for one cycle.
--
-- When using the data direction register to change a single bit 0->1
-- (in other words, decreasing the video bank number by 1 or 2),
-- the bank change is delayed by one cycle. This effect is unstable.
	process(clk32)
	begin
		if rising_edge(clk32) then
			if phi0_cpu = '0' and enableVic = '1' then
				vicAddr1514 <= not cia2_pao(1 downto 0);
			end if;
		end if;
	end process;

	-- emulate only the first glitch (enough for Undead from Emulamer)
	vicAddr(15 downto 14) <= "11" when ((vicAddr1514 xor not cia2_pao(1 downto 0)) = "11") and (cia2_pao(0) /= cia2_pao(1)) else not unsigned(cia2_pao(1 downto 0));

-- -----------------------------------------------------------------------
-- Interrupt lines
-- -----------------------------------------------------------------------
	-- on the real bus the shadow CIAs' interrupts are ignored: the real /IRQ and /NMI
	-- lines carry CIA 1, CIA 2 and the Restore key
	irqLoc <= irq_cia1 and irq_vic and irq_n when ext_bus = '0' else ext_irq_s(1) and irq_vic and irq_n;
	nmiLoc <= irq_cia2 and nmi_n when ext_bus = '0' else ext_nmi_s(1) and nmi_n;
	freeze_key <= restore_key;

	-- External C64 keyboard: scan the real matrix against CIA1 like the C64 does.
	restore_key <= restore_key_ps2 or not ext_restore_n;
	process(clk32)
	begin
		if rising_edge(clk32) then
			ext_keys_r <= ext_keys;
		end if;
	end process;

	process(ext_keys_r, cia1_pao, cia1_pbo)
		variable pa, pb : std_logic_vector(7 downto 0);
	begin
		pa := (others => '1');
		pb := (others => '1');
		for r in 0 to 7 loop
			for c in 0 to 7 loop
				if ext_keys_r(r*8 + c) = '0' then
					if cia1_pao(c) = '0' then pb(r) := '0'; end if;
					if cia1_pbo(r) = '0' then pa(c) := '0'; end if;
				end if;
			end loop;
		end loop;
		ext_pa <= pa;
		ext_pb <= pb;
	end process;

	cia1_pai <= kbd_pai and ext_pa;
	cia1_pbi <= kbd_pbi and ext_pb;

-- -----------------------------------------------------------------------
-- Dummy silence audio output
-- -----------------------------------------------------------------------
	still <= X"4000";

-- -----------------------------------------------------------------------
-- Cartridge port lines LCA
-- -----------------------------------------------------------------------
	romL <= cs_romL;
	romH <= cs_romH;
	IOE <= cs_ioE;
	IOF <= cs_ioF;
	UMAXromH <= cs_UMAXromH;
	CPU_hasbus <= cpuHasBus;
end architecture;
