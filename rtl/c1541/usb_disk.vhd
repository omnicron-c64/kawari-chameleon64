-- usb_disk.vhd: a disk image in SDRAM, mounted over USB, serving the drive's
-- 512-byte block requests instead of the IO controller (firmware).
--
-- The PC writes the image to SDRAM byte address 0x800000 (low byte lane) with
-- chaco.py, sets the flags and size, then writes "mount" to $B0. While the USB
-- side owns the drive, block requests from the sector splitter are answered
-- here; user_io never sees them. An OSD mount (img_mounted) hands the drive
-- back to the OSD. Eject leaves the drive empty until the next mount.
--
-- Registers (USB debug window 0x40000000 + $B0..$BF), clk_c64 side:
--   $B0 W: 1 = mount, 2 = eject, 3 = clear the modified flag
--       R: b0 mounted, b1 modified, b2 busy, b3 G64, b4 double sided,
--          b5 read-only, b6 USB owns the drive, b7 = 1 (present)
--   $B1 RW flags: b0 G64, b1 double sided (D71), b2 read-only
--   $B2-$B4 RW image size in bytes (kept for the PC tools)
--   $B5/$B6 R last block (LBA) served, $B7 R blocks served (wraps)
--   $BE R 'U', $BF R version
--
-- Clock domains: the drive side runs on clk32, the SDRAM side on clk_c64.
-- Each byte crosses with a request/acknowledge toggle pair.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity usb_disk is
	generic (
		BASE_HI : std_logic_vector(3 downto 0) := "1000"  -- image at 0x800000, 1 MB window
	);
	port (
		-- clk_c64 side: registers and SDRAM
		clk_c64    : in  std_logic;
		reg_we     : in  std_logic;
		reg_waddr  : in  std_logic_vector(3 downto 0);   -- latched with reg_we
		reg_raddr  : in  std_logic_vector(3 downto 0);   -- read select (combinational)
		reg_wd     : in  std_logic_vector(7 downto 0);
		reg_rd     : out std_logic_vector(7 downto 0);

		mist_cycle : in  std_logic;   -- the IO controller / TAP slot
		mem_free   : in  std_logic;   -- no other user of that slot is starting
		mem_pend   : out std_logic;   -- a byte is waiting: other slot users hold off
		mem_ce     : out std_logic;
		mem_we     : out std_logic;
		mem_addr   : out std_logic_vector(23 downto 0);
		mem_wd     : out std_logic_vector(7 downto 0);
		mem_rdata  : in  std_logic_vector(7 downto 0);

		-- clk32 side: drive (sector splitter)
		clk32      : in  std_logic;
		osd_change : in  std_logic;   -- user_io img_mounted (OSD mount)
		spl_idle   : in  std_logic;   -- splitter has no transfer in progress
		req_rd     : in  std_logic;
		req_wr     : in  std_logic;
		req_lba    : in  std_logic_vector(31 downto 0);
		own        : out std_logic;   -- USB side owns the drive
		mounted    : out std_logic;
		g64        : out std_logic;
		ds         : out std_logic;
		readonly   : out std_logic;
		change     : out std_logic;   -- mount/eject pulse for the drive
		ack        : out std_logic;
		buff_addr  : out std_logic_vector(8 downto 0);
		buff_dout  : out std_logic_vector(7 downto 0);
		buff_wr    : out std_logic;
		buff_din   : in  std_logic_vector(7 downto 0)
	);
end entity;

architecture rtl of usb_disk is
	-- clk_c64 registers
	signal r_flags   : std_logic_vector(2 downto 0) := (others => '0');
	signal r_size    : std_logic_vector(23 downto 0) := (others => '0');
	signal cmd_t     : std_logic := '0';
	signal cmd_code  : std_logic_vector(1 downto 0) := "00";

	-- clk32 state
	type state_t is (S_IDLE, S_RD_REQ, S_RD_WAIT, S_RD_NEXT, S_WR_ADDR, S_WR_W1, S_WR_W2, S_WR_WAIT);
	signal st        : state_t := S_IDLE;
	signal cmd_s     : std_logic_vector(2 downto 0) := "000";
	signal cmd_done  : std_logic := '0';
	signal own_r, mnt_r, g64_r, ds_r, ro_r, dirty_r : std_logic := '0';
	signal chg_cnt   : unsigned(2 downto 0) := (others => '0');
	signal osd_d     : std_logic := '0';
	signal ack_r     : std_logic := '0';
	signal wr_blk    : std_logic := '0';
	signal lba_r     : std_logic_vector(10 downto 0) := (others => '0');
	signal idx       : unsigned(8 downto 0) := (others => '0');
	signal b_addr    : std_logic_vector(8 downto 0) := (others => '0');
	signal b_dout    : std_logic_vector(7 downto 0) := (others => '0');
	signal b_wr      : std_logic := '0';
	signal blocks    : unsigned(7 downto 0) := (others => '0');

	-- byte transfer handshake
	signal mreq_t    : std_logic := '0';                 -- clk32
	signal m_we      : std_logic := '0';                 -- clk32, stable while pending
	signal m_addr    : std_logic_vector(19 downto 0) := (others => '0');
	signal m_wd      : std_logic_vector(7 downto 0) := (others => '0');
	signal mack_s    : std_logic_vector(1 downto 0) := "00";
	signal mreq_s    : std_logic_vector(2 downto 0) := "000"; -- clk_c64
	signal mack_t    : std_logic := '0';                 -- clk_c64
	signal m_rdata   : std_logic_vector(7 downto 0) := (others => '0');
	signal pend, ce_r, res, cap, mc_d : std_logic := '0';

	-- status back to clk_c64
	signal stat_s1, stat_s2 : std_logic_vector(7 downto 0) := (others => '0');
	signal stat32    : std_logic_vector(7 downto 0);
begin
	-------------------------------------------------------------- clk_c64 --
	process(clk_c64)
	begin
		if rising_edge(clk_c64) then
			if reg_we = '1' then
				case reg_waddr is
					when x"0" =>
						if reg_wd(1 downto 0) /= "00" then
							cmd_code <= reg_wd(1 downto 0);
							cmd_t <= not cmd_t;
						end if;
					when x"1" => r_flags <= reg_wd(2 downto 0);
					when x"2" => r_size(7 downto 0)   <= reg_wd;
					when x"3" => r_size(15 downto 8)  <= reg_wd;
					when x"4" => r_size(23 downto 16) <= reg_wd;
					when others => null;
				end case;
			end if;

			-- SDRAM byte access in the IO controller slot (same timing as the TAP reader)
			mreq_s <= mreq_s(1 downto 0) & mreq_t;
			mc_d <= mist_cycle;
			if pend = '0' and ce_r = '0' and mreq_s(2) /= mack_t then
				pend <= '1';
			end if;
			if pend = '1' and ce_r = '0' and mist_cycle = '0' and mc_d = '1' and mem_free = '1' then
				ce_r <= '1';
			end if;
			if ce_r = '1' and res = '0' and mist_cycle = '1' and mc_d = '1' then
				res <= '1';
			end if;
			cap <= '0';
			if res = '1' then
				res <= '0';
				ce_r <= '0';
				cap <= '1';
			end if;
			if cap = '1' then
				m_rdata <= mem_rdata;
				pend <= '0';
				mack_t <= not mack_t;
			end if;

			stat_s1 <= stat32;
			stat_s2 <= stat_s1;
		end if;
	end process;

	mem_pend <= pend;
	mem_ce   <= ce_r;
	mem_we   <= ce_r and m_we;
	mem_addr <= BASE_HI & m_addr;
	mem_wd   <= m_wd;

	with reg_raddr select reg_rd <=
		stat_s2                           when x"0",
		"00000" & r_flags                 when x"1",
		r_size(7 downto 0)                when x"2",
		r_size(15 downto 8)               when x"3",
		r_size(23 downto 16)              when x"4",
		lba_r(7 downto 0)                 when x"5",
		"00000" & lba_r(10 downto 8)      when x"6",
		std_logic_vector(blocks)          when x"7",
		x"55"                             when x"E",
		x"01"                             when x"F",
		x"00"                             when others;

	---------------------------------------------------------------- clk32 --
	stat32 <= '1' & own_r & ro_r & ds_r & g64_r &
	          (ack_r or pend or (cmd_s(2) xor cmd_done)) & dirty_r & mnt_r;

	process(clk32)
	begin
		if rising_edge(clk32) then
			cmd_s  <= cmd_s(1 downto 0) & cmd_t;
			mack_s <= mack_s(0) & mack_t;
			osd_d  <= osd_change;
			b_wr   <= '0';
			if chg_cnt /= 0 then
				chg_cnt <= chg_cnt - 1;
			end if;

			if osd_change = '1' and osd_d = '0' then
				-- an OSD mount takes the drive back
				-- (a transfer in flight finishes unseen: the muxes follow own)
				own_r <= '0';
				mnt_r <= '0';
			end if;

			case st is
				when S_IDLE =>
					if cmd_s(2) /= cmd_done then
						if spl_idle = '1' and ack_r = '0' then
							cmd_done <= cmd_s(2);
							case cmd_code is
								when "01" =>     -- mount
									own_r <= '1'; mnt_r <= '1'; dirty_r <= '0';
									g64_r <= r_flags(0); ds_r <= r_flags(1); ro_r <= r_flags(2);
									chg_cnt <= (others => '1');
								when "10" =>     -- eject
									own_r <= '1'; mnt_r <= '0';
									chg_cnt <= (others => '1');
								when others =>   -- clear modified
									dirty_r <= '0';
							end case;
						end if;
					elsif own_r = '1' and mnt_r = '1' and (req_rd = '1' or req_wr = '1') then
						ack_r  <= '1';
						wr_blk <= req_wr and not req_rd;
						lba_r  <= req_lba(10 downto 0);
						idx    <= (others => '0');
						blocks <= blocks + 1;
						if req_wr = '1' and req_rd = '0' then
							st <= S_WR_ADDR;
						else
							st <= S_RD_REQ;
						end if;
					end if;

				-- read: SDRAM -> track buffer
				when S_RD_REQ =>
					m_we   <= '0';
					m_addr <= lba_r & std_logic_vector(idx);
					mreq_t <= not mreq_t;
					st <= S_RD_WAIT;
				when S_RD_WAIT =>
					if mack_s(1) = mreq_t then
						b_addr <= std_logic_vector(idx);
						b_dout <= m_rdata;
						b_wr   <= '1';
						st <= S_RD_NEXT;
					end if;
				when S_RD_NEXT =>
					if idx = 511 then
						ack_r <= '0';
						st <= S_IDLE;
					else
						idx <= idx + 1;
						st <= S_RD_REQ;
					end if;

				-- write: track buffer -> SDRAM
				when S_WR_ADDR =>
					b_addr <= std_logic_vector(idx);
					st <= S_WR_W1;
				when S_WR_W1 =>
					st <= S_WR_W2;
				when S_WR_W2 =>
					m_we   <= '1';
					m_wd   <= buff_din;
					m_addr <= lba_r & std_logic_vector(idx);
					mreq_t <= not mreq_t;
					st <= S_WR_WAIT;
				when S_WR_WAIT =>
					if mack_s(1) = mreq_t then
						if idx = 511 then
							ack_r   <= '0';
							dirty_r <= '1';
							st <= S_IDLE;
						else
							idx <= idx + 1;
							st <= S_WR_ADDR;
						end if;
					end if;
			end case;
		end if;
	end process;

	own       <= own_r;
	mounted   <= mnt_r;
	g64       <= g64_r;
	ds        <= ds_r;
	readonly  <= ro_r;
	change    <= '1' when chg_cnt(2 downto 1) /= "00" else '0';  -- set a few clocks after own/mounted
	ack       <= ack_r;
	buff_addr <= b_addr;
	buff_dout <= b_dout;
	buff_wr   <= b_wr;
end architecture;
