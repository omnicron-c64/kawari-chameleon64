-- tb_usb_disk.vhd: usb_disk + the c64_mist sector splitter + a track buffer
-- model + an SDRAM model with the IO-controller slot timing.
-- Run: ghdl -a --std=08 usb_disk.vhd tb_usb_disk.vhd; ghdl -r --std=08 tb_usb_disk --stop-time=200ms
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_usb_disk is end entity;

architecture sim of tb_usb_disk is
	signal clk32, clk_c64 : std_logic := '0';
	signal done : boolean := false;

	-- registers
	signal reg_we : std_logic := '0';
	signal reg_waddr, reg_raddr : std_logic_vector(3 downto 0) := x"0";
	signal reg_wd, reg_rd : std_logic_vector(7 downto 0);

	-- SDRAM model
	signal mist_cycle, mc_d : std_logic := '0';
	signal mem_ce, mem_we, mem_pend, mem_free : std_logic;
	signal mem_addr : std_logic_vector(23 downto 0);
	signal mem_wd, mem_rdata : std_logic_vector(7 downto 0) := x"EE";
	type mem_t is array(0 to 2**20-1) of integer range 0 to 255;
	shared variable mem : mem_t;
	signal slot_cnt : unsigned(4 downto 0) := (others => '0');
	signal hold : integer := 0;
	signal busy_other : std_logic := '0';   -- another slot user (TAP/dbg) now and then

	-- drive side
	signal osd_change, spl_idle, own, mounted, g64, ds, ro, change, ack, bwr : std_logic;
	signal baddr : std_logic_vector(8 downto 0);
	signal bdout, bdin : std_logic_vector(7 downto 0);

	-- splitter (copied from c64_mist.vhd)
	signal drv_rd, drv_wr, drv_ack : std_logic := '0';
	signal drv_lba : std_logic_vector(31 downto 0) := (others => '0');
	signal drv_cnt : std_logic_vector(7 downto 0) := (others => '0');
	signal spl_busy, spl_wr, spl_up_rd, spl_up_wr, spl_ack_d : std_logic := '0';
	signal spl_idx, spl_total : unsigned(7 downto 0) := (others => '0');
	signal spl_base : unsigned(31 downto 0) := (others => '0');
	signal sd_lba0 : std_logic_vector(31 downto 0);
	signal drv_buff_addr : std_logic_vector(16 downto 0);

	-- track buffer model (mist_sd_card: written on sd_ack & sd_buff_wr, registered read)
	type tb_t is array(0 to 8191) of std_logic_vector(7 downto 0);
	signal tbuf : tb_t := (others => x"00");
	signal tbuf_do : std_logic_vector(7 downto 0) := x"00";
	signal tb_load : boolean := false;
	signal tb_load_v : integer := 0;
	signal changes : integer := 0;
	signal spl_rst : boolean := false;

	function pat(a : integer) return integer is
	begin
		return (a * 7 + a / 256 + 3) mod 256;
	end function;
begin
	clk32   <= not clk32 after 15.625 ns when not done;
	clk_c64 <= not clk_c64 after 15.87 ns when not done;

	dut : entity work.usb_disk
	port map (
		clk_c64 => clk_c64, reg_we => reg_we, reg_waddr => reg_waddr, reg_raddr => reg_raddr,
		reg_wd => reg_wd, reg_rd => reg_rd,
		mist_cycle => mist_cycle, mem_free => mem_free, mem_pend => mem_pend, mem_ce => mem_ce,
		mem_we => mem_we, mem_addr => mem_addr, mem_wd => mem_wd, mem_rdata => mem_rdata,
		clk32 => clk32, osd_change => osd_change, spl_idle => spl_idle,
		req_rd => spl_up_rd, req_wr => spl_up_wr, req_lba => sd_lba0,
		own => own, mounted => mounted, g64 => g64, ds => ds, readonly => ro, change => change,
		ack => ack, buff_addr => baddr, buff_dout => bdout, buff_wr => bwr, buff_din => bdin);

	-- slots: mist_cycle high for 2 clocks twice per 32 (like ces = "1011" and idle0)
	process(clk_c64)
		variable v : integer;
	begin
		if rising_edge(clk_c64) then
			slot_cnt <= slot_cnt + 1;
			if slot_cnt = 10 or slot_cnt = 11 or slot_cnt = 26 or slot_cnt = 27 then
				mist_cycle <= '1';
			else
				mist_cycle <= '0';
			end if;
			mc_d <= mist_cycle;
			-- another user takes some slots
			busy_other <= '1' when slot_cnt(4 downto 3) = "11" and slot_cnt(0) = '0' and (to_integer(slot_cnt) mod 3 = 0) else '0';
			-- SDRAM: access on the second clock of the slot, data valid for 2 clocks only
			if hold > 0 then
				hold <= hold - 1;
			else
				mem_rdata <= x"EE";
			end if;
			if mem_ce = '1' and mist_cycle = '1' and mc_d = '1' then
				assert mem_addr(23 downto 20) = "1000" report "address outside the image window" severity failure;
				v := to_integer(unsigned(mem_addr(19 downto 0)));
				if mem_we = '1' then
					mem(v) := to_integer(unsigned(mem_wd));
				end if;
				mem_rdata <= std_logic_vector(to_unsigned(mem(v), 8));
				hold <= 1;
			end if;
		end if;
	end process;
	mem_free <= not busy_other;

	-- splitter, as in c64_mist.vhd
	sd_lba0 <= std_logic_vector(spl_base + resize(spl_idx, 32));
	drv_buff_addr <= std_logic_vector(unsigned(std_logic_vector'("00000000" & baddr)) + shift_left(resize(spl_idx, 17), 9));
	spl_idle <= not spl_busy;
	process(clk32)
	begin
		if rising_edge(clk32) then
			spl_ack_d <= ack;
			if spl_rst then
				spl_busy <= '0'; spl_up_rd <= '0'; spl_up_wr <= '0'; drv_ack <= '0';
			elsif spl_busy = '0' then
				drv_ack <= '0';
				if drv_rd = '1' or drv_wr = '1' then
					spl_busy <= '1';
					spl_wr   <= drv_wr and not drv_rd;
					spl_base <= unsigned(drv_lba);
					spl_idx  <= (others => '0');
					if unsigned(drv_cnt) = 0 then spl_total <= to_unsigned(1, 8);
					else spl_total <= unsigned(drv_cnt); end if;
					spl_up_rd <= drv_rd;
					spl_up_wr <= drv_wr and not drv_rd;
				end if;
			else
				if ack = '1' then
					spl_up_rd <= '0'; spl_up_wr <= '0'; drv_ack <= '1';
				end if;
				if spl_ack_d = '1' and ack = '0' then
					if spl_idx + 1 < spl_total then
						spl_idx <= spl_idx + 1;
						spl_up_rd <= not spl_wr;
						spl_up_wr <= spl_wr;
					else
						spl_busy <= '0'; drv_ack <= '0';
					end if;
				end if;
			end if;
		end if;
	end process;

	-- track buffer
	process(clk32)
		variable a : integer;
	begin
		if rising_edge(clk32) then
			a := to_integer(unsigned(drv_buff_addr(12 downto 0)));
			if drv_ack = '1' and bwr = '1' then
				tbuf(a) <= bdout;
			end if;
			tbuf_do <= tbuf(a);
			if tb_load then          -- the "drive" changes the buffer before a write test
				for i in 0 to 8191 loop
					tbuf(i) <= std_logic_vector(to_unsigned((i * 13 + tb_load_v) mod 256, 8));
				end loop;
			end if;
			if change = '1' then changes <= changes + 1; end if;
		end if;
	end process;
	bdin <= tbuf_do;

	-- stimulus
	process
		variable errs : integer := 0;
		variable b : integer;

		procedure wr(a : integer; d : integer) is
		begin
			wait until rising_edge(clk_c64);
			reg_waddr <= std_logic_vector(to_unsigned(a, 4));
			reg_wd <= std_logic_vector(to_unsigned(d, 8));
			reg_we <= '1';
			wait until rising_edge(clk_c64);
			reg_we <= '0';
		end procedure;

		impure function rd(a : integer) return std_logic_vector is
		begin
			return reg_rd;
		end function;

		procedure status(expect : std_logic_vector(7 downto 0); mask : std_logic_vector(7 downto 0); msg : string) is
		begin
			reg_raddr <= x"0";
			for i in 1 to 40 loop wait until rising_edge(clk_c64); end loop;
			if (reg_rd and mask) /= (expect and mask) then
				report msg & ": status " & to_hstring(reg_rd) & " expected " & to_hstring(expect) severity error;
				errs := errs + 1;
			else
				report msg & ": status " & to_hstring(reg_rd) & " ok";
			end if;
		end procedure;

		procedure xfer(lba, cnt : integer; write : boolean) is
			variable t0 : time;
		begin
			wait until rising_edge(clk32);
			t0 := now;
			drv_lba <= std_logic_vector(to_unsigned(lba, 32));
			drv_cnt <= std_logic_vector(to_unsigned(cnt, 8));
			if write then drv_wr <= '1'; else drv_rd <= '1'; end if;
			wait until rising_edge(clk32) and drv_ack = '1';
			drv_rd <= '0'; drv_wr <= '0';
			wait until rising_edge(clk32) and spl_busy = '0';
			report "  " & integer'image(cnt) & " block(s) at LBA " & integer'image(lba) &
			       " took " & time'image(now - t0);
		end procedure;

		procedure check_read(lba, cnt : integer; msg : string) is
			variable e : integer := 0;
		begin
			xfer(lba, cnt, false);
			for i in 0 to cnt * 512 - 1 loop
				if to_integer(unsigned(tbuf(i))) /= pat(lba * 512 + i) then
					if e < 4 then
						report msg & ": byte " & integer'image(i) & " = " & integer'image(to_integer(unsigned(tbuf(i)))) &
						       " expected " & integer'image(pat(lba * 512 + i)) severity error;
					end if;
					e := e + 1;
				end if;
			end loop;
			if e = 0 then report msg & ": " & integer'image(cnt * 512) & " bytes ok";
			else errs := errs + 1; end if;
		end procedure;
	begin
		for i in 0 to 2**20 - 1 loop mem(i) := pat(i); end loop;
		osd_change <= '0';
		wait for 1 us;

		-- 1) not owned: requests must be ignored
		status(x"80", x"C1", "power-on");

		-- 2) mount a D64 (flags 0, size 174848 = $02AB00)
		wr(1, 0); wr(2, 16#00#); wr(3, 16#AB#); wr(4, 16#02#);
		wr(0, 1);
		status(x"C1", x"C3", "mounted");
		assert changes > 0 report "no change pulse on mount" severity error;
		reg_raddr <= x"F"; wait for 200 ns;
		report "version " & to_hstring(reg_rd);

		-- 3) reads like mist_sd_card: track 18 (sectors 357..375 -> LBA 178, 10 blocks),
		--    track 1 (LBA 0, 11 blocks), track 35 (LBA 333), track 40 of a 40-track image (LBA 375)
		check_read(178, 10, "track 18");
		check_read(0, 11, "track 1");
		check_read(333, 9, "track 35");
		check_read(375, 9, "track 40");
		check_read(1365, 1, "last block of a D71-size window");

		-- 4) write back track 18 from a changed buffer
		tb_load_v <= 77; tb_load <= true; wait until rising_edge(clk32); tb_load <= false;
		wait until rising_edge(clk32);
		xfer(178, 10, true);
		b := 0;
		for i in 0 to 10 * 512 - 1 loop
			if mem(178 * 512 + i) /= (i * 13 + 77) mod 256 then b := b + 1; end if;
		end loop;
		if b = 0 then report "write track 18: 5120 bytes ok"; else
			report "write track 18: " & integer'image(b) & " bad bytes" severity error; errs := errs + 1; end if;
		assert mem(178 * 512 - 1) = pat(178 * 512 - 1) and mem(188 * 512) = pat(188 * 512)
			report "write touched bytes outside the blocks" severity error;
		status(x"C3", x"C3", "modified after write");
		reg_raddr <= x"7"; wait for 200 ns;
		report "blocks served " & integer'image(to_integer(unsigned(reg_rd)));

		-- 5) clear modified, read-only + G64 flags on remount
		wr(0, 3);
		status(x"C1", x"C3", "modified cleared");
		wr(1, 5); wr(0, 1);
		status(x"E9", x"EB", "remount G64 read-only");

		-- 6) eject: still owned, not mounted; requests are not answered
		wr(0, 2);
		status(x"C0", x"C1", "ejected");
		wait until rising_edge(clk32);
		drv_lba <= std_logic_vector(to_unsigned(0, 32)); drv_cnt <= x"01"; drv_rd <= '1';
		wait for 50 us;
		if drv_ack = '1' then report "ejected drive answered a request" severity error; errs := errs + 1;
		else report "ejected: request not answered (ok)"; end if;
		drv_rd <= '0';
		-- the stuck request would be answered by user_io after an OSD mount; clear the splitter here
		spl_rst <= true; wait for 1 us; spl_rst <= false; wait for 1 us;

		-- 7) mount again, then an OSD mount hands the drive back
		wr(1, 0); wr(0, 1);
		status(x"C1", x"C1", "mounted again");
		wait until rising_edge(clk32);
		osd_change <= '1'; wait until rising_edge(clk32); osd_change <= '0';
		status(x"80", x"C1", "after OSD mount");

		if errs = 0 then report "ALL TESTS PASSED"; else report integer'image(errs) & " FAILURES" severity error; end if;
		done <= true;
		wait;
	end process;
end architecture;
