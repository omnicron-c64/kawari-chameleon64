# Turbo Chameleon 64 V2 board + C64 guest timing constraints.
# Board part adapted from DeMiSTify Board/chameleon64v2/constraints.sdc,
# guest part from chameleon64/c64_chameleon64.sdc (V1).

set_time_format -unit ns -decimal_places 3
create_clock -name {clk_50} -period 20 -waveform { 0.000 10.00 } [get_ports {clk50m}]

set hostclk {clocks|altpll_component|auto_generated|pll1|clk[1]}
set supportclk {clocks|altpll_component|auto_generated|pll1|clk[0]}

create_generated_clock -name spiclk -source [get_pins ${hostclk}] -divide_by 4 [get_registers {substitute_mcu:controller|spi_controller:spi|sck}]

# -create_base_clocks: also the C64 dot clock that feeds the guest's dotpll
derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

set_false_path -to [get_ports {ram_clk}]

set_input_delay 0.5 -clock [get_clocks ${supportclk}] [get_ports {ba_in ioef phi2_n ps2iec[*] reset_btn romlh spi_miso ir_data low_d[*]}]
set_input_delay 0.5 -clock [get_clocks ${hostclk}] [get_ports {usart_cts}]
set_output_delay 0.5 -clock [get_clocks ${hostclk}] [get_ports {mmc_cs rtc_cs spi_clk spi_mosi}]
set_output_delay 0.5 -clock [get_clocks ${supportclk}] [get_ports {game_out irq_out ps2iec_sel rw_out sa15_out sa_oe sa_dir sd_dir sd_oe dma_out exrom_out ser_out_clk ser_out_dat ser_out_rclk}]

set_false_path -to [get_ports {iec_* sigma_l sigma_r low_a[*] low_d[*] usart_rx nmi_out clock_ior clock_iow flash_cs}]
set_false_path -from [get_ports {nmi_in irq_in freeze_btn usart_tx usart_clk usart_rts mmc_cd mmc_wp iec_present reset_in rw_in}]

set c64pll  {guest|c64_mist|pll|altpll_component|auto_generated|pll1}
set drvpll  {guest|c64_mist|pll_2|altpll_component|auto_generated|pll1}
set hostpll {clocks|altpll_component|auto_generated|pll1}

# Controller (host PLL + SPI), C64 and 1541 are unrelated clock domains;
# every crossing between them is synchronised.
set_clock_groups -asynchronous \
	-group [get_clocks [list clk_50 spiclk "${hostpll}|clk[*]"]] \
	-group [get_clocks "${c64pll}|clk[*]"] \
	-group [get_clocks "${drvpll}|clk[0]"]

# SDRAM: SDRAM_CLK is c64 PLL clk[0], the controller runs on clk[2] (same 63 MHz).
set ram_out [get_ports {ram_d[*] ram_a[*] ram_ba[*] ram_ras ram_cas ram_we ram_ldqm ram_udqm}]
set_input_delay  -clock [get_clocks "${c64pll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 6.4 [get_ports {ram_d[*]}]
set_input_delay  -clock [get_clocks "${c64pll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min 3.2 [get_ports {ram_d[*]}]
set_output_delay -clock [get_clocks "${c64pll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -max 1.5 $ram_out
set_output_delay -clock [get_clocks "${c64pll}|clk[0]"] -reference_pin [get_ports {ram_clk}] -min -0.8 $ram_out
set_multicycle_path -from [get_clocks "${c64pll}|clk[0]"] -to [get_clocks "${c64pll}|clk[2]"] -setup 2
set_multicycle_path -from [get_clocks "${c64pll}|clk[0]"] -to [get_clocks "${c64pll}|clk[2]"] -hold 2

# VGA: signals only need to arrive together.
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -setup 2
set_multicycle_path -to [get_ports {red[*] grn[*] blu[*] hsync_n vsync_n}] -hold 1

# JTAG
set_input_delay -clock altera_reserved_tck -clock_fall 3 altera_reserved_tdi
set_input_delay -clock altera_reserved_tck -clock_fall 3 altera_reserved_tms
set_output_delay -clock altera_reserved_tck 3 altera_reserved_tdo

# The docking-station logic samples the dot clock as data (synchronised); the dot
# clock is also the guest PLL's reference clock. Same path as on V1.
set_false_path -from [get_ports {dotclk_n}] -to [get_registers {*myDockingStation|dotclock_n_reg}]

# The docking-station dot-clock detector samples the C64 dot clock asynchronously
# (two registers, edge detect). Quartus times it from the dot clock's derived base
# clock, which the port-based false path above (or in the board file) misses.
foreach clkname {dotclock_n dotclk_n} {
	if {[llength [get_clocks -nowarn $clkname]] > 0} {
		set_false_path -from [get_clocks $clkname] -to [get_registers {*myDockingStation|dotclock_n_reg}]
	}
}
