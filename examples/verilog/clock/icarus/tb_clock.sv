// ============================================================================
// Testbench = "железный пульт": читает команды из cmd.fifo и пишет кадры
// сегментов в disp.fifo. Сам DUT (clock_core) остаётся синтезируемым.
// ============================================================================
`timescale 1ns/1ps

module tb_clock;
    localparam [2:0] LC_COUNT        = 3'd0;
    localparam [2:0] LC_RESET        = 3'd1;
    localparam [2:0] LC_HOUR         = 3'd2;
    localparam [2:0] LC_MIN          = 3'd3;
    localparam [2:0] LC_ALARM_HOUR   = 3'd4;
    localparam [2:0] LC_ALARM_MIN    = 3'd5;
    localparam [2:0] LC_ALARM_TOGGLE = 3'd6;
    localparam [2:0] LC_NOP          = 3'd7;

    reg         clk = 1'b0;
    reg  [2:0]  cmd = LC_NOP;

    clock_digits_t digits;
    wire           buzzer;

    seg7_in_t  si_h10, si_h1, si_m10, si_m1, si_s10, si_s1;
    seg7_out_t so_h10, so_h1, so_m10, so_m1, so_s10, so_s1;

    assign si_h10 = {digits.h10, 1'b0};
    assign si_h1  = {digits.h1,  1'b0};
    assign si_m10 = {digits.m10, 1'b0};
    assign si_m1  = {digits.m1,  1'b0};
    assign si_s10 = {digits.s10, 1'b0};
    assign si_s1  = {digits.s1,  1'b0};

    seg7_enc e_h10 (.p(si_h10), .q(so_h10));
    seg7_enc e_h1  (.p(si_h1),  .q(so_h1));
    seg7_enc e_m10 (.p(si_m10), .q(so_m10));
    seg7_enc e_m1  (.p(si_m1),  .q(so_m1));
    seg7_enc e_s10 (.p(si_s10), .q(so_s10));
    seg7_enc e_s1  (.p(si_s1),  .q(so_s1));

    clock_core dut (
        .clk(clk),
        .cmd(cmd),
        .digits(digits),
        .buzzer(buzzer)
    );

    integer cmd_fd = 0;
    integer frame_fd;
    integer n;
    integer plus_ret;
    integer vcd_en = 0;
    reg [2047:0] cmd_path;
    reg [2047:0] disp_path;
    reg [2047:0] line;
    reg [63:0]   key;

    task write_frame;
        begin
            frame_fd = $fopen(disp_path, "w");
            if (frame_fd != 0) begin
                $fdisplay(frame_fd, "S %02h %02h %02h %02h %02h %02h B %0d",
                          so_h10.seg, so_h1.seg, so_m10.seg,
                          so_m1.seg,  so_s10.seg, so_s1.seg, buzzer);
                $fclose(frame_fd);
            end
        end
    endtask

    // Одна команда = 3 такта:
    //   1) cmd = op      -> cmd_ff1 <= op
    //   2) cmd = LC_NOP  -> cmd_ff2 <= op
    //   3) cmd = LC_NOP  -> DUT видит cmd_sync == op и выполняет действие
    task step(input [2:0] op);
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

    // Обработка одной строки из cmd.fifo.
    // Icarus 13 не принимает continue/break в этом контексте,
    // поэтому только if/case.
    task handle_line(input [2047:0] l);
        integer r;
        begin
            r = $sscanf(l, "%s", key);
            if (r >= 1) begin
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
            if (n > 0) begin
                handle_line(line);
            end else begin
                #1;
            end
        end
    end
endmodule