// ============================================================================
// Синтезируемый контроллер часов с будильником (Verilator-диалект:
// interface + always_ff/always_comb + 2-FF синхронизатор cmd).
// ============================================================================
module clock_core (
    input  logic       clk,
    input  logic [2:0] cmd,
    digits_if.out      bus,
    output logic       buzzer
);
    localparam logic [2:0] C_COUNT        = 3'd0;
    localparam logic [2:0] C_RESET        = 3'd1;
    localparam logic [2:0] C_HOUR         = 3'd2;
    localparam logic [2:0] C_MIN          = 3'd3;
    localparam logic [2:0] C_ALARM_HOUR   = 3'd4;
    localparam logic [2:0] C_ALARM_MIN    = 3'd5;
    localparam logic [2:0] C_ALARM_TOGGLE = 3'd6;
    localparam logic [2:0] C_NOP          = 3'd7;

    // Синхронизатор 2 FF
    logic [2:0] cmd_ff1, cmd_ff2;
    wire  [2:0] cmd_sync = cmd_ff2;

    always_ff @(posedge clk) begin
        cmd_ff1 <= cmd;
        cmd_ff2 <= cmd_ff1;
    end

    clock_digits_t d;
    assign bus.d = d;

    logic [3:0] alarm_h10, alarm_h1;
    logic [3:0] alarm_m10, alarm_m1;
    logic       alarm_en;

    assign buzzer = alarm_en &&
                    (d.h10 == alarm_h10) && (d.h1 == alarm_h1) &&
                    (d.m10 == alarm_m10) && (d.m1 == alarm_m1);

    bcd_if s1(), s10(), m1(), m10(), h1(), h10();

    wire inc_s1   = (cmd_sync == C_COUNT);
    wire inc_s10  = inc_s1 & s1.y.carry;
    wire sec_wrap = (d.s10 == 4'd5) && inc_s10;

    wire inc_m1   = (cmd_sync == C_COUNT) ? (s10.y.carry | sec_wrap)
                                          : (cmd_sync == C_MIN);
    wire inc_m10  = inc_m1 & m1.y.carry;
    wire min_wrap = (d.m10 == 4'd5) && inc_m10;

    wire inc_h1   = (cmd_sync == C_COUNT) ? (m10.y.carry | min_wrap)
                                          : (cmd_sync == C_HOUR);
    wire inc_h10  = inc_h1 & h1.y.carry;

    assign s1.a  = {d.s1,  inc_s1};
    assign s10.a = {d.s10, inc_s10};
    assign m1.a  = {d.m1,  inc_m1};
    assign m10.a = {d.m10, inc_m10};
    assign h1.a  = {d.h1,  inc_h1};
    assign h10.a = {d.h10, inc_h10};

    assign s1.b  = '{4'd0, 1'b0};
    assign s10.b = '{4'd0, 1'b0};
    assign m1.b  = '{4'd0, 1'b0};
    assign m10.b = '{4'd0, 1'b0};
    assign h1.b  = '{4'd0, 1'b0};
    assign h10.b = '{4'd0, 1'b0};

    bcd_alu u_s1  (.bus(s1.add));
    bcd_alu u_s10 (.bus(s10.add));
    bcd_alu u_m1  (.bus(m1.add));
    bcd_alu u_m10 (.bus(m10.add));
    bcd_alu u_h1  (.bus(h1.add));
    bcd_alu u_h10 (.bus(h10.add));

    wire hour_wrap = (d.h10 == 4'd2) && (d.h1 == 4'd3) && inc_h1;

    always_ff @(posedge clk) begin
        if (cmd_sync == C_RESET) begin
            d <= '{default: '0};

            alarm_h10 <= 4'd0;
            alarm_h1  <= 4'd0;
            alarm_m10 <= 4'd0;
            alarm_m1  <= 4'd0;
            alarm_en  <= 1'b0;
        end else begin
            d.s1  <= inc_s1  ? s1.y.digit  : d.s1;
            d.s10 <= sec_wrap ? 4'd0 : (inc_s10 ? s10.y.digit : d.s10);

            d.m1  <= inc_m1  ? m1.y.digit  : d.m1;
            d.m10 <= min_wrap ? 4'd0 : (inc_m10 ? m10.y.digit : d.m10);

            if (hour_wrap) begin
                d.h1  <= 4'd0;
                d.h10 <= 4'd0;
            end else begin
                d.h1  <= inc_h1  ? h1.y.digit  : d.h1;
                d.h10 <= inc_h10 ? h10.y.digit : d.h10;
            end

            if (cmd_sync == C_ALARM_TOGGLE)
                alarm_en <= ~alarm_en;

            if (cmd_sync == C_ALARM_MIN) begin
                if (alarm_m1 == 4'd9) begin
                    alarm_m1  <= 4'd0;
                    alarm_m10 <= (alarm_m10 == 4'd5) ? 4'd0 : alarm_m10 + 4'd1;
                end else begin
                    alarm_m1 <= alarm_m1 + 4'd1;
                end
            end

            if (cmd_sync == C_ALARM_HOUR) begin
                if (alarm_h10 == 4'd2 && alarm_h1 == 4'd3) begin
                    alarm_h10 <= 4'd0;
                    alarm_h1  <= 4'd0;
                end else if (alarm_h1 == 4'd9) begin
                    alarm_h1  <= 4'd0;
                    alarm_h10 <= alarm_h10 + 4'd1;
                end else begin
                    alarm_h1 <= alarm_h1 + 4'd1;
                end
            end
        end
    end
endmodule