library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use work.tb_pkg.all;
entity tb_gcr is generic (NSYNC : integer := 5; SKIP : integer := 0; DLY : integer := 96); end;
architecture sim of tb_gcr is
  signal clk : std_logic := '0';
  signal dout : std_logic_vector(7 downto 0) := x"FF";
  signal din, ram_di : std_logic_vector(7 downto 0);
  signal mode : std_logic := '1';
  signal sync_n, byte_n, ram_we : std_logic;
  signal ram_addr : std_logic_vector(12 downto 0);
  signal done : boolean := false; signal fin : boolean := false;
begin
  clk <= not clk after 15.625 ns when not done;
  dut : entity work.gcr_floppy port map (clk32 => clk, c1541_logic_din => din, c1541_logic_dout => dout,
    mode => mode, mtr => '1', freq => "00", sync_n => sync_n, byte_n => byte_n, track_num => "010010",
    id1 => x"41", id2 => x"42", raw_freq => "00", mounted => '1', raw => '0',
    raw_track_len => x"0000", ram_addr => ram_addr, ram_do => x"00", ram_di => ram_di, ram_we => ram_we,
    ram_ready => '1', dbg_sector => open);
  cpu : process
    variable n : integer;
  begin
    wait for 300 us; wait until rising_edge(clk);
    mode <= '0'; report "write mode";
    n := NSYNC - SKIP;
    while n > 0 loop wait until falling_edge(byte_n); n := n - 1; end loop;   -- sync loop
    for i in GCR'range loop
      wait until falling_edge(byte_n);
      for k in 1 to DLY loop wait until rising_edge(clk); end loop;
      dout <= GCR(i);
    end loop;
    wait until falling_edge(byte_n); wait until falling_edge(byte_n);
    report "stream done"; mode <= '1'; dout <= x"FF";
    wait for 100 us; fin <= true; wait for 1 us; done <= true; wait;
  end process;
  mon : process
    variable cnt, good, idx : integer := 0;
  begin
    loop
      wait until rising_edge(clk);
      if fin then exit; end if;
      if ram_we = '1' then
        idx := to_integer(unsigned(ram_addr(7 downto 0)));
        cnt := cnt + 1;
        if cnt < 6 then report "we addr " & integer'image(to_integer(unsigned(ram_addr))) & " di " & integer'image(to_integer(unsigned(ram_di))) & " exp " & integer'image(to_integer(unsigned(DATA(idx)))) & " d0 " & integer'image(to_integer(unsigned(DATA(0)))) & " d1 " & integer'image(to_integer(unsigned(DATA(1)))); end if;
        if ram_di = DATA(idx) then good := good + 1; end if;
        wait until ram_we = '0';
      end if;
    end loop;
    report "NSYNC=" & integer'image(NSYNC) & " SKIP=" & integer'image(SKIP) & " DLY=" & integer'image(DLY) &
           ": ram writes " & integer'image(cnt) & ", correct " & integer'image(good) severity note;
    wait;
  end process;
end;
