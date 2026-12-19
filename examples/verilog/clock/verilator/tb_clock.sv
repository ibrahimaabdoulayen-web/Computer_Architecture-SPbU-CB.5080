// ============================================================================
// Testbench = "железный пульт" для Verilator-версии.
// ============================================================================
`timescale 1ns/1ps

module tb_clock;
    localparam logic [2:0] LC_COUNT        = 3'd0;
    localparam logic [2:0] LC_RESET        = 3'd1;
    localparam logic [2:0] LC_HOUR         = 3'd2;
    localparam logic [2:0] LC_MIN          = 3'd3;
    localparam logic [2:0] LC_ALARM_HOUR   = 3'd4;
    localparam logic [2:0] LC_ALARM_MIN    = 3'd5;
    localparam logic [2:0] LC_ALARM_TOGGLE = 3'd6;
    localparam logic [2:0] LC_NOP          = 3'd7;

    logic       clk = 1'b0;
    logic [2:0] cmd = LC_NOP;
    logic       buzzer;

    digits_if digits_bus();
    clock_core dut (
        .clk(clk),
        .cmd(cmd),
        .bus(digits_bus),
        .buzzer(buzzer)
    );

    seg7_if e_h10(), e_h1(), e_m10(), e_m1(), e_s10(), e_s1();

    assign e_h10.p = {digits_bus.d.h10, 1'b0};
    assign e_h1.p  = {digits_bus.d.h1,  1'b0};
    assign e_m10.p = {digits_bus.d.m10, 1'b0};
    assign e_m1.p  = {digits_bus.d.m1,  1'b0};
    assign e_s10.p = {digits_bus.d.s10, 1'b0};
    assign e_s1.p  = {digits_bus.d.s1,  1'b0};

    seg7_enc enc_h10(.bus(e_h10));
    seg7_enc enc_h1 (.bus(e_h1));
    seg7_enc enc_m10(.bus(e_m10));
    seg7_enc enc_m1 (.bus(e_m1));
    seg7_enc enc_s10(.bus(e_s10));
    seg7_enc enc_s1 (.bus(e_s1));

    int cmd_fd = 0;
    int frame_fd;
    int n;
    int plus_ret;
    int vcd_en = 0;
    logic [2047:0] cmd_path;
    logic [2047:0] disp_path;
    logic [2047:0] line;
    logic [63:0]   key;

    task automatic write_frame;
        begin
            frame_fd = $fopen(disp_path, "w");
            if (frame_fd != 0) begin
                $fdisplay(frame_fd, "S %02h %02h %02h %02h %02h %02h B %0d",
                          e_h10.q.seg, e_h1.q.seg, e_m10.q.seg,
                          e_m1.q.seg,  e_s10.q.seg, e_s1.q.seg, buzzer);
                $fclose(frame_fd);
            end
        end
    endtask

    task automatic step(input logic [2:0] op);
        begin
            cmd = op;
            #1 clk = 1'b1;
            #1 clk = 1'b0;

            cmd = LC_NOP;
            #1 clk = 1'b1;
            #1 clk = 1'b0;

            #1 clk = 1'b1;
            #1 clk = 1'b0;

            #1 write_frame();
        end
    endtask

    initial begin
        cmd_path  = "cmd.fifo";
        disp_path = "disp.fifo";
        plus_ret = $value$plusargs("CMD=%s", cmd_path);
        plus_ret = $value$plusargs("DISP=%s", disp_path);

        cmd_fd = $fopen(cmd_path, "r+");
        if (cmd_fd == 0) begin
            $display("tb: cannot open cmd FIFO");
            $finish;
        end

        plus_ret = $value$plusargs("VCD=%d", vcd_en);
        if (plus_ret != 0) begin
            $dumpfile("clock.vcd");
            $dumpvars(0, tb_clock);
        end
    end

    initial begin
        forever begin
            line = "                                                        ";
            n = $fgets(line, cmd_fd);
            if (n <= 0) begin
                #1;
                continue;
            end
            n = $sscanf(line, "%s", key);
            if (n < 1)
                continue;

            case (key)
                "T": step(LC_COUNT);
                "R": step(LC_RESET);
                "H": step(LC_HOUR);
                "M": step(LC_MIN);
                "U": step(LC_ALARM_HOUR);
                "N": step(LC_ALARM_MIN);
                "A": step(LC_ALARM_TOGGLE);
                "Q": begin
                         $fclose(cmd_fd);
                         $finish;
                     end
                default: $display("tb: unknown command [%0s]", key);
            endcase
        end
    end
endmodule