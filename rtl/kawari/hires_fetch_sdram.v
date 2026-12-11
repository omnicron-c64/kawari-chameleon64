`timescale 1ns / 1ps

`include "common.vh"

// Chameleon c64cart: hires fetch from video RAM in SDRAM (replaces
// hires_addressgen when VRAM_SDRAM is defined).
//
// The video RAM is read through the second SDRAM access of a slot (see
// sdram.v). The data of a half phi cycle is fetched during the half cycle
// before it, with the counters (vc, fvc) predicted the way hires_matrix will
// move them, and handed over at the same phase starts as hires_addressgen
// ([4] colour / first byte, [8] pixels / second byte).
//
// Slots (tick = fpga64 cycle tick, 4 ticks per slot, phi low on ticks 0-15):
//   low half : op A in slot 1, op B in slot 2, op C in slot 3
//   high half: op A in slot 5, op B in slot 6, op C in slot 7
// op A: colour (text, 16k colour bitmap) or first byte (32k bitmaps)
// op B: character pointer (text)
// op C: character pixels (address from op A and op B data), or bitmap byte
// A slot's address must be valid from its tick 2; its data is valid on
// vram_q from tick 5 (op B data is used by op C directly from vram_q).
// Nothing is fetched while the top/bottom border is on (its flag only changes
// on cycle 63, outside the fetch window), which leaves those lines' slots to
// the CPU side (fill, copy, blitter).
//
// ENHANCED SPRITES (upstream 1.20 e4bd4f2, doc/ENHANCED_SPRITES.md)
//
// An enhanced sprite has two extra bitplanes in video RAM, one byte of each
// per sprite data byte:
//    e       : (sprite_enh_base[sprite] + sprite_ptr) & 511
//    plane 1 : e * 128 + mc
//    plane 2 : e * 128 + 64 + mc
// Upstream fetches them from block RAM during the s-access half cycle itself.
// Here they take B slots of the sprite cycles (outside the display window, so
// the display never claims these; refresh is in slot 1 there):
//    s-access  half      plane 1          plane 2
//    HS1       high      slot 5           slot 6
//    LS2       low       slot 7 (before)  slot 2
//    HS3       high      slot 5           slot 6
// The sprite pointer of HS1 arrives at the end of the LP half (tick 16) and
// cycle_type / sprite_cnt / mc are valid from tick 18, so slot 5 (address
// latched on tick 19) is the first slot an HS1 fetch can use. LS2 data must
// be in by tick 16, which slot 3 (data on tick 17) misses and slot 0 (before
// the refresh) cannot be used for, so its plane 1 byte is fetched in slot 7
// of the HS1 phi with mc + 1 (mc goes up by one per s-access).
// sprites.v takes the plane bytes on phi_phase_start_dav (tick 0 for a high
// half, tick 16 for a low one) from sprite_plane1_data / sprite_plane2_data:
// captured on ticks 25 / 29 (HS1, HS3) and 1 / 13 (LS2). A dropped access
// gives 0 (only plane 0 of that byte shows).
module hires_fetch_sdram(
           input clk_dot4x,
           input clk_phi,
           input [15:0] phi_phase_start,
           input [6:0] cycle_num,
           input [4:0] tick,
           input hires_enabled,
           input vborder,        // top/bottom border: nothing fetched is shown
           input [2:0] char_pixel_base,
           input [3:0] matrix_base,
           input [3:0] color_base,
           input [2:0] rc,
           input [10:0] vc,
           input [14:0] fvc,
           input vc_idle,        // hires_matrix will not move vc
           input fvc_run,        // hires_matrix moves fvc
           input char_case,
           input [2:0] hires_mode,
`ifdef ENHANCED_SPRITES
           input [3:0] cycle_type,
           input [2:0] sprite_cnt,
           input [13:0] sprite_s_addr, // {sprite ptr, mc} from addressgen
           input [7:0] sprite_enh, // per sprite enhanced enable
           input [63:0] sprite_enh_base_lo, // per sprite plane base 7:0
           input [7:0] sprite_enh_base_hi, // per sprite plane base bit 8
           output reg [7:0] sprite_plane1_data = 8'd0,
           output reg [7:0] sprite_plane2_data = 8'd0,
`endif
           // video RAM access (display part)
           output reg disp_req,  // the current slot is a display read
           output claim_next,    // on tick 3 of a slot: the next slot will be one
           output [15:0] disp_addr,
           input [7:0] vram_q,
           input vram_ok,        // the slot's access was carried out
           output reg ref_inhibit, // no refresh in this phi (slot 1 is ours)
           output reg [7:0] hires_pixel_data,
           output reg [7:0] hires_color_data
       );

function win(input [6:0] c, input ph);
    win = (c == 7'd14 && ph) || (c > 7'd14 && c < 7'd54) || (c == 7'd54 && !ph);
endfunction
function inc(input [6:0] c);
    inc = (c > 7'd14 && c < 7'd55);
endfunction

// parameters of the half cycle being fetched (decided on tick 3 / 19)
reg pf = 1'b0;               // this half fetches for the next one
reg [2:0] pf_mode;
reg [15:0] addr_a, addr_b, addr_c;
reg [2:0] pf_cpb, pf_rc;
reg pf_case;
reg [1:0] op = 2'd0;         // op of the current slot: 1 = A, 2 = B, 3 = C
reg [7:0] st_color = 8'd0, st_pixel = 8'd0;
reg [7:0] col_a = 8'd0;

wire [6:0] nh_c  = clk_phi ? cycle_num + 7'd1 : cycle_num;   // next half
wire       nh_ph = ~clk_phi;
wire [10:0] vc_n  = vc  + {10'd0, inc(nh_c) && !vc_idle};
wire [14:0] fvc_n = fvc + ((inc(nh_c) && fvc_run) ? 15'd2 : 15'd0);

`ifdef ENHANCED_SPRITES
// ---------------------------------------------------------------- sprites
reg [8:0] base_cur;
always @*
    case (sprite_cnt)
    3'd0: base_cur = {sprite_enh_base_hi[0], sprite_enh_base_lo[7:0]};
    3'd1: base_cur = {sprite_enh_base_hi[1], sprite_enh_base_lo[15:8]};
    3'd2: base_cur = {sprite_enh_base_hi[2], sprite_enh_base_lo[23:16]};
    3'd3: base_cur = {sprite_enh_base_hi[3], sprite_enh_base_lo[31:24]};
    3'd4: base_cur = {sprite_enh_base_hi[4], sprite_enh_base_lo[39:32]};
    3'd5: base_cur = {sprite_enh_base_hi[5], sprite_enh_base_lo[47:40]};
    3'd6: base_cur = {sprite_enh_base_hi[6], sprite_enh_base_lo[55:48]};
    default: base_cur = {sprite_enh_base_hi[7], sprite_enh_base_lo[63:56]};
    endcase
wire [8:0] blk_now = base_cur + {1'b0, sprite_s_addr[13:6]};
// on tick 19: this high half is an enhanced sprite's HS1 / HS3
wire s_now  = sprite_enh[sprite_cnt] &&
              (cycle_type == `VIC_HS1 || cycle_type == `VIC_HS3);
reg       s_hs = 1'b0;     // this phi's high half fetches (latched on tick 19)
reg       s_hs1 = 1'b0;    // ... and it is HS1, so LS2 follows (slot 7, slot 2)
reg [8:0] s_blk = 9'd0;
reg [5:0] s_mc = 6'd0;
reg [2:0] sop = 3'd0;      // sprite op of the current slot
reg [15:0] spr_addr = 16'd0;
wire [5:0] s_mc1 = s_mc + 6'd1;
wire [2:0] sop_next =
    (tick == 5'd19 && s_now) ? 3'd1 :      // slot 5: plane 1
    (tick == 5'd23 && s_hs)  ? 3'd2 :      // slot 6: plane 2
    (tick == 5'd27 && s_hs1) ? 3'd3 :      // slot 7: LS2 plane 1
    (tick == 5'd7  && s_hs1) ? 3'd4 :      // slot 2: LS2 plane 2
    3'd0;
`endif

// op C of text mode uses the character pointer straight from vram_q
assign disp_addr =
`ifdef ENHANCED_SPRITES
                   (sop != 3'd0) ? spr_addr :
`endif
                   (op == 2'd1) ? addr_a :
                   (op == 2'd2) ? addr_b :
                   (pf_mode == 3'b000) ?
                       {1'b0, pf_cpb, pf_case | col_a[`HIRES_ALTC_BIT], vram_q, pf_rc} :
                       addr_c;

wire [2:0] nslot = tick[4:2] + 3'd1;   // slot starting after this tick (on tick 3)

// display claim for the slot starting after this tick (used on tick 3 of a
// slot; pf is updated on the same tick for slots 1 and 5, so those use the
// new value directly)
wire [1:0] op_next =
    (nslot == 3'd1 || nslot == 3'd5) ?
        ((hires_enabled && !vborder && win(nh_c, nh_ph) && hires_mode != 3'b100 &&
          (nslot == 3'd5 || ref_inhibit)) ? 2'd1 : 2'd0) :
    (nslot == 3'd2 || nslot == 3'd6) ? ((pf && pf_mode == 3'b000) ? 2'd2 : 2'd0) :
    (nslot == 3'd3 || nslot == 3'd7) ? (pf ? 2'd3 : 2'd0) : 2'd0;
`ifdef ENHANCED_SPRITES
assign claim_next = (op_next != 2'd0) || (sop_next != 3'd0);
`else
assign claim_next = (op_next != 2'd0);
`endif

always @(posedge clk_dot4x) begin
    // refresh decision for the next phi (its slot 1 carries op A); made on
    // tick 27 so the scheduler knows it when it plans slot 0
    if (tick == 5'd27)
        ref_inhibit <= hires_enabled && !vborder && win(cycle_num + 7'd1, 1'b1) &&
                       hires_mode != 3'b100;

    if (tick == 5'd3 || tick == 5'd19) begin
        pf <= hires_enabled && !vborder && win(nh_c, nh_ph);
        pf_mode <= hires_mode;
        pf_cpb <= char_pixel_base;
        pf_rc <= rc;
        pf_case <= char_case;
        case (hires_mode)
        3'b000, 3'b001: addr_a <= {1'b0, color_base, vc_n};
        default:        addr_a <= {matrix_base[0], fvc_n};
        endcase
        addr_b <= {1'b0, matrix_base, vc_n};
        case (hires_mode)
        3'b001, 3'b100: addr_c <= {matrix_base[1:0], fvc_n[14:1]};
        default:        addr_c <= {matrix_base[0], fvc_n | 15'd1};
        endcase
    end

    // display claim for the slot starting after this tick
    if (tick[1:0] == 2'd3) begin
        disp_req <= claim_next;
        op <= op_next;
    end

`ifdef ENHANCED_SPRITES
    // enhanced sprite plane fetches (the display never claims these slots;
    // it wins if it ever did)
    if (tick[1:0] == 2'd3) begin
        sop <= (op_next == 2'd0) ? sop_next : 3'd0;
        case (sop_next)
        3'd1: spr_addr <= {blk_now, 1'b0, sprite_s_addr[5:0]};
        3'd2: spr_addr <= {s_blk, 1'b1, s_mc};
        3'd3: spr_addr <= {s_blk, 1'b0, s_mc1};
        default: spr_addr <= {s_blk, 1'b1, s_mc1};
        endcase
    end
    if (tick == 5'd19) begin
        s_hs <= s_now;
        s_hs1 <= s_now && cycle_type == `VIC_HS1;
        s_blk <= blk_now;
        s_mc <= sprite_s_addr[5:0];
    end
    // results (slot starting on tick T: data on vram_q at T+5)
    if (tick == 5'd25 && s_hs)
        sprite_plane1_data <= vram_ok ? vram_q : 8'd0;
    if (tick == 5'd29 && s_hs)
        sprite_plane2_data <= vram_ok ? vram_q : 8'd0;
    if (tick == 5'd1 && s_hs1)
        sprite_plane1_data <= vram_ok ? vram_q : 8'd0;
    if (tick == 5'd13 && s_hs1)
        sprite_plane2_data <= vram_ok ? vram_q : 8'd0;
`endif

    // results (data of a slot starting on tick T is on vram_q from T+5)
    if (pf && vram_ok) begin
        if (tick == 5'd9 || tick == 5'd25)        // op A of slot 1 / 5
            col_a <= vram_q;
        if (tick == 5'd17 || tick == 5'd1)        // op C of slot 3 / 7
            st_pixel <= vram_q;
    end
    if (tick == 5'd10 || tick == 5'd26)
        st_color <= col_a;

    // hand over at the usual phase starts
    if (win(cycle_num, clk_phi)) begin
        if (phi_phase_start[4])
            hires_color_data <= st_color;
        if (phi_phase_start[8])
            hires_pixel_data <= st_pixel;
    end
end

endmodule
