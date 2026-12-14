library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity tb_g64 is generic (FREQ : integer := 3; RAWF : integer := 3); end;
architecture sim of tb_g64 is
  signal clk : std_logic := '0';
  signal din : std_logic_vector(7 downto 0);
  signal sync_n, byte_n, we : std_logic;
  signal addr : std_logic_vector(12 downto 0);
  signal ram_do, ram_di : std_logic_vector(7 downto 0) := x"00";
  signal len : std_logic_vector(15 downto 0);
  type mem_t is array(0 to 8191) of std_logic_vector(7 downto 0);
  signal mem : mem_t := (others => x"00");
  signal loaded : boolean := false;
  signal mnt : std_logic := '0';
begin
  clk <= not clk after 15.625 ns;
  mnt <= '1' after 1 us;
  dut : entity work.gcr_floppy port map (clk32 => clk, c1541_logic_din => din, c1541_logic_dout => x"55",
    mode => '1', mtr => '1', freq => std_logic_vector(to_unsigned(FREQ, 2)), sync_n => sync_n, byte_n => byte_n,
    track_num => "000001", id1 => x"41", id2 => x"42", raw_freq => std_logic_vector(to_unsigned(RAWF, 2)),
    mounted => mnt, raw => '1', raw_track_len => len, ram_addr => addr, ram_do => ram_do, ram_di => ram_di,
    ram_we => we, ram_ready => '1', dbg_sector => open);
  process(clk) begin if rising_edge(clk) then ram_do <= mem(to_integer(unsigned(addr))); end if; end process;
  load : process
    file f : text open read_mode is "track.hex"; variable l : line; variable v : std_logic_vector(7 downto 0);
    variable i : integer := 0; variable m : mem_t := (others => x"00");
  begin
    while not endfile(f) loop readline(f, l); hread(l, v); m(i) := v; i := i + 1; end loop;
    mem <= m; len <= m(1) & m(0); loaded <= true; wait;
  end process;
  log : process
    file o : text open write_mode is "bytes.txt"; variable l : line;
  begin
    loop
      wait until falling_edge(byte_n) or falling_edge(sync_n);
      if sync_n = '0' then write(l, string'("S")); writeline(o, l);
        wait until sync_n = '1';
      else
        wait for 2 us;                 -- the CPU reads the port a few cycles later
        hwrite(l, din); writeline(o, l);
      end if;
    end loop;
  end process;
end;
