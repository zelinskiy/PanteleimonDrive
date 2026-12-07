// ============================================================================
// Rover BAY with two A1 lockers - flat, Yosys-friendly version
// No packages, no enums on ports, no unpacked array ports.
//
// Command bus (instead of DroneCAN framing): cmd_valid / cmd_node / cmd_op / cmd_arg
//   node 0 = broadcast; node IDs are static (slot+1).
// Packed per-locker vectors (locker i):
//   air_temp[16*i +: 16]  (signed, 0.1 degC)    led_rgb[3*i +: 3]
//   door_state[3*i +: 3]                        mode[2*i +: 2]
// ============================================================================

// ---- command opcodes ----
`define OP_NOP        4'h0
`define OP_HEARTBEAT  4'h1
`define OP_UNLOCK     4'h2   // token already validated by CC/server
`define OP_CLOSE      4'h3
`define OP_SET_COLOUR 4'h4   // arg[2:0] = {r,g,b}
`define OP_SET_MODE   4'h5   // arg[1:0] = mode
`define OP_FB_OK      4'h6
`define OP_FB_WRONG   4'h7
`define OP_IDENTIFY   4'h8

// ---- thermal modes ----
`define MODE_SAFE     2'd0
`define MODE_PRECOOL  2'd1
`define MODE_HOLD     2'd2

// ---- door states ----
`define ST_LOCKED     3'd0
`define ST_PULSE      3'd1
`define ST_UNLOCKED   3'd2
`define ST_OPEN       3'd3
`define ST_CLOSING    3'd4
`define ST_FAULT      3'd5


// ----------------------------------------------------------------------------
// One locker module (type A1, cooled)
// ----------------------------------------------------------------------------
module locker_module #(
  parameter [3:0] NODE_ID    = 4'd1,
  parameter       COOLED     = 1,
  parameter       PULSE_CYC  = 50,
  parameter       OPEN_TMO   = 5000,
  parameter       CLOSE_TMO  = 5000,
  parameter       WD_CYC     = 20000,
  parameter       STABLE_CYC = 2000,
  parameter       TICK_DIV   = 125000,
  parameter       FB_CYC     = 4000000,
  // temperatures in 0.1 degC
  parameter signed [15:0] BAND_LO  = 16'sd20,
  parameter signed [15:0] BAND_HI  = 16'sd80,
  parameter signed [15:0] HOLD_ON  = 16'sd70,
  parameter signed [15:0] HOLD_OFF = 16'sd50,
  parameter signed [15:0] PRE_ON   = 16'sd70,
  parameter signed [15:0] PRE_OFF  = 16'sd40
)(
  input  wire               clk,
  input  wire               rst_n,

  input  wire               cmd_valid,
  input  wire [3:0]         cmd_node,
  input  wire [3:0]         cmd_op,
  input  wire [7:0]         cmd_arg,

  input  wire               latch_closed,   // 1 = closed AND locked
  input  wire signed [15:0] air_temp,
  input  wire               nfc_tag_present,

  output wire               lock_pulse,
  output wire               close_motor,
  output reg                peltier_en,
  output wire [2:0]         led_rgb,

  output reg  [2:0]         door_state,
  output reg  [1:0]         mode,
  output reg                cold_ready,
  output wire               cc_alive,
  output wire               tag_present_o,
  output wire               fault
);

  // ---------------- command decode ----------------
  wire addressed = cmd_valid && (cmd_node == NODE_ID || cmd_node == 4'd0);

  wire rq_unlock = addressed && (cmd_op == `OP_UNLOCK);
  wire rq_close  = addressed && (cmd_op == `OP_CLOSE);
  wire rq_fb_ok  = addressed && (cmd_op == `OP_FB_OK);
  wire rq_fb_bad = addressed && (cmd_op == `OP_FB_WRONG);
  wire rq_ident  = addressed && (cmd_op == `OP_IDENTIFY);

  // ---------------- bus-silence watchdog ----------------
  integer wd_cnt;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n)           wd_cnt <= 0;
    else if (addressed)   wd_cnt <= WD_CYC;
    else if (wd_cnt != 0) wd_cnt <= wd_cnt - 1;
  end
  assign cc_alive = (wd_cnt != 0);

  // ---------------- door FSM ----------------
  integer cnt;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      door_state <= `ST_LOCKED;
      cnt        <= 0;
    end else begin
      case (door_state)
        `ST_LOCKED: begin
          if (!latch_closed)
            door_state <= `ST_FAULT;                 // forced open / tamper
          else if (rq_unlock && cc_alive) begin      // fail-secure gate
            cnt        <= PULSE_CYC;
            door_state <= `ST_PULSE;
          end
        end

        `ST_PULSE: begin
          if (cnt == 0) begin
            cnt        <= OPEN_TMO;
            door_state <= `ST_UNLOCKED;
          end else cnt <= cnt - 1;
        end

        `ST_UNLOCKED: begin
          if (!latch_closed)
            door_state <= `ST_OPEN;
          else if (cnt == 0)
            door_state <= `ST_LOCKED;                // nobody opened: magnet relocks
          else cnt <= cnt - 1;
        end

        `ST_OPEN: begin
          if (rq_close) begin
            cnt        <= CLOSE_TMO;
            door_state <= `ST_CLOSING;
          end
        end

        `ST_CLOSING: begin
          if (latch_closed)
            door_state <= `ST_LOCKED;
          else if (cnt == 0)
            door_state <= `ST_FAULT;
          else cnt <= cnt - 1;
        end

        `ST_FAULT: begin
          if (latch_closed)
            door_state <= `ST_LOCKED;
          else if (rq_close) begin
            cnt        <= CLOSE_TMO;
            door_state <= `ST_CLOSING;
          end
        end

        default: door_state <= `ST_FAULT;
      endcase
    end
  end

  assign lock_pulse  = (door_state == `ST_PULSE);
  assign close_motor = (door_state == `ST_CLOSING);
  assign fault       = (door_state == `ST_FAULT);

  // ---------------- mode + colour ----------------
  reg [2:0] colour;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mode   <= `MODE_SAFE;
      colour <= 3'b111;
    end else if (addressed) begin
      if (cmd_op == `OP_SET_COLOUR) colour <= cmd_arg[2:0];
      if (cmd_op == `OP_SET_MODE && cmd_arg[1:0] <= 2'd2)
        mode <= cmd_arg[1:0];
    end
  end

  // ---------------- thermal control (autonomous) ----------------
  wire signed [15:0] t_on  = (mode == `MODE_PRECOOL) ? PRE_ON  : HOLD_ON;
  wire signed [15:0] t_off = (mode == `MODE_PRECOOL) ? PRE_OFF : HOLD_OFF;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) peltier_en <= 1'b0;
    else if (!COOLED || mode == `MODE_SAFE || !latch_closed)
      peltier_en <= 1'b0;
    else if (air_temp >= t_on)  peltier_en <= 1'b1;
    else if (air_temp <= t_off) peltier_en <= 1'b0;
  end

  integer stable_cnt;
  wire in_band = (air_temp >= BAND_LO) && (air_temp <= BAND_HI);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      stable_cnt <= 0;
      cold_ready <= 1'b0;
    end else if (!COOLED || mode == `MODE_SAFE || !in_band || !latch_closed) begin
      stable_cnt <= 0;
      cold_ready <= 1'b0;
    end else if (stable_cnt >= STABLE_CYC) begin
      cold_ready <= 1'b1;
    end else stable_cnt <= stable_cnt + 1;
  end

  assign tag_present_o = nfc_tag_present;

  // ---------------- LED: colour + blink pattern ----------------
  localparam [15:0] PAT_SOLID  = 16'hFFFF;
  localparam [15:0] PAT_SLOW   = 16'hFF00;
  localparam [15:0] PAT_FAST   = 16'hAAAA;
  localparam [15:0] PAT_DOUBLE = 16'hA0A0;

  localparam [1:0] FB_NONE = 2'd0, FB_OK = 2'd1, FB_BAD = 2'd2, FB_IDENT = 2'd3;

  integer     tick_cnt;
  reg [3:0]   phase;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tick_cnt <= 0;
      phase    <= 4'd0;
    end else if (tick_cnt == TICK_DIV-1) begin
      tick_cnt <= 0;
      phase    <= phase + 4'd1;
    end else tick_cnt <= tick_cnt + 1;
  end

  reg [1:0] fb;
  integer   fb_cnt;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fb     <= FB_NONE;
      fb_cnt <= 0;
    end else if (rq_fb_ok)  begin fb <= FB_OK;    fb_cnt <= FB_CYC; end
    else if (rq_fb_bad)     begin fb <= FB_BAD;   fb_cnt <= FB_CYC; end
    else if (rq_ident)      begin fb <= FB_IDENT; fb_cnt <= FB_CYC; end
    else if (fb_cnt != 0)   fb_cnt <= fb_cnt - 1;
    else                    fb <= FB_NONE;
  end

  reg [15:0] pat;
  reg [2:0]  col;

  always @* begin
    // priority: feedback > fault > door active > normal
    if (fb == FB_OK)         begin col = 3'b010; pat = PAT_DOUBLE; end
    else if (fb == FB_BAD)   begin col = 3'b100; pat = PAT_FAST;   end
    else if (fb == FB_IDENT) begin col = 3'b111; pat = PAT_FAST;   end
    else if (fault)          begin col = 3'b100; pat = PAT_SLOW;   end
    else if (door_state == `ST_OPEN    || door_state == `ST_UNLOCKED ||
             door_state == `ST_PULSE   || door_state == `ST_CLOSING)
                             begin col = colour; pat = PAT_SLOW;   end
    else                     begin col = colour; pat = PAT_SOLID;  end
  end

  assign led_rgb = pat[phase] ? col : 3'b000;

endmodule


// ----------------------------------------------------------------------------
// 2x 74HC595 chain + PRESENT strap gating.
// OE high -> outputs high-Z -> eFuse enable pull-ups -> modules stay powered.
// ----------------------------------------------------------------------------
module bay_power_gate (
  input  wire        data,
  input  wire        srclk,
  input  wire        rclk,
  input  wire        oe_n,
  input  wire [15:0] present,
  output wire [15:0] slot_pwr
);
  reg [15:0] sr = 16'd0;
  reg [15:0] q  = 16'd0;

  always @(posedge srclk) sr <= {sr[14:0], data};
  always @(posedge rclk)  q  <= sr;

  wire [15:0] en = oe_n ? 16'hFFFF : q;
  assign slot_pwr = en & present;
endmodule


// ----------------------------------------------------------------------------
// Bay with two A1 lockers (slots 0 and 1)
// ----------------------------------------------------------------------------
module bay_two_a1 #(
  parameter PULSE_CYC  = 50,
  parameter OPEN_TMO   = 5000,
  parameter CLOSE_TMO  = 5000,
  parameter WD_CYC     = 20000,
  parameter STABLE_CYC = 2000,
  parameter TICK_DIV   = 125000,
  parameter FB_CYC     = 4000000
)(
  input  wire        clk,
  input  wire        rst_n,

  // CC command bus
  input  wire        cmd_valid,
  input  wire [3:0]  cmd_node,
  input  wire [3:0]  cmd_op,
  input  wire [7:0]  cmd_arg,

  // CC power-gating GPIO
  input  wire        pg_data,
  input  wire        pg_srclk,
  input  wire        pg_rclk,
  input  wire        pg_oe_n,

  // hot-swap PRESENT straps
  input  wire [1:0]  present,

  // sensors (packed per locker)
  input  wire [1:0]  latch_closed,
  input  wire [31:0] air_temp,          // 2 x signed 16 bit
  input  wire [1:0]  nfc_tag_present,

  // actuators
  output wire [1:0]  lock_pulse,
  output wire [1:0]  close_motor,
  output wire [1:0]  peltier_en,
  output wire [5:0]  led_rgb,

  // status
  output wire [5:0]  door_state,
  output wire [3:0]  mode,
  output wire [1:0]  cold_ready,
  output wire [1:0]  cc_alive,
  output wire [1:0]  tag_present,
  output wire [1:0]  fault
);

  wire [15:0] slot_pwr;

  bay_power_gate u_pg (
    .data(pg_data), .srclk(pg_srclk), .rclk(pg_rclk), .oe_n(pg_oe_n),
    .present({14'd0, present}), .slot_pwr(slot_pwr)
  );

  genvar i;
  generate
    for (i = 0; i < 2; i = i + 1) begin : g_lock
      wire mod_rst_n = rst_n & slot_pwr[i];

      locker_module #(
        .NODE_ID   (i + 1),
        .COOLED    (1),
        .PULSE_CYC (PULSE_CYC),
        .OPEN_TMO  (OPEN_TMO),
        .CLOSE_TMO (CLOSE_TMO),
        .WD_CYC    (WD_CYC),
        .STABLE_CYC(STABLE_CYC),
        .TICK_DIV  (TICK_DIV),
        .FB_CYC    (FB_CYC)
      ) u_locker (
        .clk            (clk),
        .rst_n          (mod_rst_n),
        .cmd_valid      (cmd_valid),
        .cmd_node       (cmd_node),
        .cmd_op         (cmd_op),
        .cmd_arg        (cmd_arg),
        .latch_closed   (latch_closed[i]),
        .air_temp       (air_temp[16*i +: 16]),
        .nfc_tag_present(nfc_tag_present[i]),
        .lock_pulse     (lock_pulse[i]),
        .close_motor    (close_motor[i]),
        .peltier_en     (peltier_en[i]),
        .led_rgb        (led_rgb[3*i +: 3]),
        .door_state     (door_state[3*i +: 3]),
        .mode           (mode[2*i +: 2]),
        .cold_ready     (cold_ready[i]),
        .cc_alive       (cc_alive[i]),
        .tag_present_o  (tag_present[i]),
        .fault          (fault[i])
      );
    end
  endgenerate

endmodule
