// Simulation-only testbench (not for Yosys).
// Compile AFTER rover_platform.sv (it uses its `define macros):
//   iverilog -g2012 -o sim rover_platform.sv tb_rover_platform.sv && vvp sim
//   verilator --binary --timing --top-module tb_bay rover_platform.sv tb_rover_platform.sv
`timescale 1ns/1ps

module tb_bay;

  reg clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  // manual command source and heartbeat source, muxed onto the bus
  reg        m_valid = 0;  reg [3:0] m_node = 0, m_op = 0;  reg [7:0] m_arg = 0;
  reg        hb_valid = 0;
  wire       cmd_valid = m_valid | hb_valid;
  wire [3:0] cmd_node  = m_valid ? m_node : 4'd0;
  wire [3:0] cmd_op    = m_valid ? m_op   : `OP_HEARTBEAT;
  wire [7:0] cmd_arg   = m_valid ? m_arg  : 8'd0;

  reg pg_data = 0, pg_srclk = 0, pg_rclk = 0, pg_oe_n = 1;
  reg [1:0] present = 2'b11;

  reg  [1:0] latch_closed = 2'b11;
  reg signed [15:0] t0 = 16'sd250, t1 = 16'sd250;
  wire [31:0] air_temp = {t1, t0};
  reg  [1:0] nfc = 2'b00;

  wire [1:0] lock_pulse, close_motor, peltier_en, cold_ready, cc_alive, tag, fault;
  wire [5:0] led, door_state;
  wire [3:0] mode;

  bay_two_a1 #(
    .PULSE_CYC(5), .OPEN_TMO(60), .CLOSE_TMO(60), .WD_CYC(300),
    .STABLE_CYC(20), .TICK_DIV(10), .FB_CYC(80)
  ) dut (
    .clk(clk), .rst_n(rst_n),
    .cmd_valid(cmd_valid), .cmd_node(cmd_node), .cmd_op(cmd_op), .cmd_arg(cmd_arg),
    .pg_data(pg_data), .pg_srclk(pg_srclk), .pg_rclk(pg_rclk), .pg_oe_n(pg_oe_n),
    .present(present),
    .latch_closed(latch_closed), .air_temp(air_temp), .nfc_tag_present(nfc),
    .lock_pulse(lock_pulse), .close_motor(close_motor), .peltier_en(peltier_en),
    .led_rgb(led), .door_state(door_state), .mode(mode),
    .cold_ready(cold_ready), .cc_alive(cc_alive), .tag_present(tag), .fault(fault)
  );

  wire [2:0] ds0 = door_state[2:0];
  wire [2:0] ds1 = door_state[5:3];

  // ---- plant: door latch + air temperature ----
  integer close_cnt0 = 0, close_cnt1 = 0, tdiv = 0;

  always @(posedge clk) begin
    if (lock_pulse[0]) latch_closed[0] <= 1'b0;      // spring opens door
    if (lock_pulse[1]) latch_closed[1] <= 1'b0;

    if (close_motor[0]) begin
      close_cnt0 <= close_cnt0 + 1;
      if (close_cnt0 == 8) latch_closed[0] <= 1'b1;
    end else close_cnt0 <= 0;
    if (close_motor[1]) begin
      close_cnt1 <= close_cnt1 + 1;
      if (close_cnt1 == 8) latch_closed[1] <= 1'b1;
    end else close_cnt1 <= 0;

    tdiv <= tdiv + 1;
    if (tdiv % 4 == 0) begin
      t0 <= t0 + (peltier_en[0] ? -16'sd10 : 16'sd1);
      t1 <= t1 + (peltier_en[1] ? -16'sd10 : 16'sd1);
    end
  end

  // ---- CC helpers ----
  task send(input [3:0] node, input [3:0] op, input [7:0] arg);
    begin
      @(negedge clk);
      m_valid = 1; m_node = node; m_op = op; m_arg = arg;
      @(negedge clk);
      m_valid = 0;
    end
  endtask

  // 74HC595 chain: shift 16 bits (bit 15 first), latch with RCLK
  task set_slots(input [15:0] val);
    integer b;
    begin
      for (b = 15; b >= 0; b = b - 1) begin
        pg_data = val[b];
        #1 pg_srclk = 1; #1 pg_srclk = 0;
      end
      #1 pg_rclk = 1; #1 pg_rclk = 0;
    end
  endtask

  reg hb_en = 0;
  always begin
    repeat (100) @(negedge clk);
    if (hb_en) begin hb_valid = 1; @(negedge clk); hb_valid = 0; end
  end

  task check(input cond, input [255:0] msg);
    begin
      if (!cond) $display("FAIL: %0s", msg);
      else       $display("ok:   %0s", msg);
    end
  endtask

  initial begin
    repeat (4) @(posedge clk);
    rst_n = 1;
    repeat (2) @(posedge clk);
    check(ds0 == `ST_LOCKED && ds1 == `ST_LOCKED, "both locked after reset");

    pg_oe_n = 0;
    set_slots(16'h0003);
    hb_en = 1;
    send(4'd1, `OP_SET_COLOUR, 8'b001);
    send(4'd2, `OP_SET_COLOUR, 8'b110);
    send(4'd0, `OP_SET_MODE,   {6'd0, `MODE_PRECOOL});

    wait (cold_ready == 2'b11);
    check(1, "both lockers cold-ready");

    send(4'd1, `OP_UNLOCK, 8'd0);
    wait (ds0 == `ST_OPEN);
    check(ds1 == `ST_LOCKED, "locker 2 stayed locked");
    repeat (2) @(posedge clk);
    check(!peltier_en[0], "peltier off while door open");

    send(4'd1, `OP_CLOSE, 8'd0);
    wait (ds0 == `ST_LOCKED);
    check(latch_closed[0], "locker 1 closed and locked");

    send(4'd1, `OP_FB_OK, 8'd0);

    // fail-secure: silence -> watchdog expires -> first UNLOCK is ignored
    hb_en = 0;
    wait (cc_alive == 2'b00);
    send(4'd2, `OP_UNLOCK, 8'd0);
    repeat (3) @(posedge clk);
    check(ds1 == `ST_LOCKED, "UNLOCK ignored after CC outage");

    // hot swap: PRESENT drops -> slot power cut
    present[1] = 1'b0;
    #1;
    check(!dut.slot_pwr[1], "slot 2 power cut when PRESENT drops");

    $display("done");
    $finish;
  end

  initial begin
    #5_000_000;
    $display("timeout");
    $finish;
  end
endmodule
