library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
-- G64 write: switch to write mode, write 5 x $FF + 40 bytes at the drive's byte rate,
-- back to read; then the track buffer must hold that sequence exactly.
entity tb_g64w is generic (FREQ : integer := 3; LEN : integer := 7692); end;
architecture sim of tb_g64w is
  signal clk : std_logic := '0';
  signal din, dout : std_logic_vector(7 downto 0) := x"FF";
  signal sync_n, byte_n, we : std_logic;
  signal mode : std_logic := '1';
  signal mnt : std_logic := '0';
  signal addr : std_logic_vector(12 downto 0);
  signal ram_do, ram_di : std_logic_vector(7 downto 0) := x"00";
  type mem_t is array(0 to 8191) of std_logic_vector(7 downto 0);
  signal mem : mem_t := (others => x"55");
  type bytes is array(natural range <>) of std_logic_vector(7 downto 0);
  function pat(i : integer) return std_logic_vector is begin
    if i < 5 then return x"FF"; end if;
    return std_logic_vector(to_unsigned((i * 37 + 11) mod 256, 8) and x"F7");   -- no $FF
  end;
  constant N : integer := 45;
begin
  clk <= not clk after 15.625 ns;
  mnt <= '1' after 1 us;
  dut : entity work.gcr_floppy port map (clk32 => clk, c1541_logic_din => din, c1541_logic_dout => dout,
    mode => mode, mtr => '1', freq => std_logic_vector(to_unsigned(FREQ, 2)), sync_n => sync_n, byte_n => byte_n,
    track_num => "000001", id1 => x"41", id2 => x"42", raw_freq => "11",
    mounted => mnt, raw => '1', raw_track_len => std_logic_vector(to_unsigned(LEN, 16)), ram_addr => addr,
    ram_do => ram_do, ram_di => ram_di, ram_we => we, ram_ready => '1', dbg_sector => open);
  process(clk) begin
    if rising_edge(clk) then
      ram_do <= mem(to_integer(unsigned(addr)));
      if we = '1' then mem(to_integer(unsigned(addr))) <= ram_di; end if;
    end if;
  end process;
  wlog : process(clk)
    variable n : integer := 0;
  begin
    if rising_edge(clk) and we = '1' and n < 12 then
      report "WE addr " & integer'image(to_integer(unsigned(addr))) & " di " & to_hstring(ram_di) & " mode " & std_logic'image(mode);
      n := n + 1;
    end if;
  end process;
  cpu : process
    variable l : line; variable found : integer := -1; variable ok : boolean;
  begin
    wait for 2 ms; wait until falling_edge(byte_n);
    mode <= '0';                                -- like the ROM: switch, then a byte per BYTE READY
    for i in 0 to N - 1 loop
      wait for 2 us;                            -- the CPU writes the port a few cycles after BYTE READY
      dout <= pat(i);
      wait until falling_edge(byte_n);
    end loop;
    wait until falling_edge(byte_n);
    mode <= '1';
    wait for 100 us;
    for a in 2 to LEN + 2 - N loop
      ok := true;
      for i in 1 to N - 1 loop                  -- the first byte time after the switch stores nothing
        if mem(a + i - 1) /= pat(i) then ok := false; exit; end if;
      end loop;
      if ok then found := a; exit; end if;
    end loop;
    report "FREQ=" & integer'image(FREQ) & " LEN=" & integer'image(LEN) & ": written block found at " &
           integer'image(found);
    std.env.finish;
  end process;
end;
