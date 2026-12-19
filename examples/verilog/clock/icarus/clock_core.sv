// ============================================================================
// Синтезируемый контроллер часов с будильником (Icarus-диалект).
//
// Один тактовый домен, один clk, все действия — по posedge clk.
// cmd — код операции (3 бита), синхронизируется двумя триггерами (2 FF).
//
//   cmd = 000 COUNT        — обычный ход времени
//   cmd = 001 RESET        — 00:00:00, будильник 00:00, выключен
//   cmd = 010 HOUR         — час текущего времени +1
//   cmd = 011 MIN          — минута текущего времени +1
//   cmd = 100 ALARM_HOUR   — час будильника +1
//   cmd = 101 ALARM_MIN    — минута будильника +1
//   cmd = 110 ALARM_TOGGLE — вкл/выкл будильник
//   cmd = 111 NOP          — простой (для тактирования синхронизатора)
// ============================================================================
module clock_core (
    input  logic         clk,
    input  logic [2:0]   cmd,
    output clock_digits_t digits,
    output wire          buzzer
);
    localparam logic [2:0] C_COUNT        = 3'd0;
    localparam logic [2:0] C_RESET        = 3'd1;
    localparam logic [2:0] C_HOUR         = 3'd2;
    localparam logic [2:0] C_MIN          = 3'd3;
    localparam logic [2:0] C_ALARM_HOUR   = 3'd4;
    localparam logic [2:0] C_ALARM_MIN    = 3'd5;
    localparam logic [2:0] C_ALARM_TOGGLE = 3'd6;
    localparam logic [2:0] C_NOP          = 3'd7;

    // ------------------------------------------------------------------------
    // Синхронизатор кнопок: два последовательных триггера (2 FF).
    // Защищает синхронную логику от метастабильности при реальном железе.
    // ------------------------------------------------------------------------
    logic [2:0] cmd_ff1, cmd_ff2;
    wire  [2:0] cmd_sync = cmd_ff2;

    always @(posedge clk) begin
        cmd_ff1 <= cmd;
        cmd_ff2 <= cmd_ff1;
    end

    // ------------------------------------------------------------------------
    // Текущее время: HH:MM:SS (6 BCD-разрядов).
    // ------------------------------------------------------------------------
    clock_digits_t d;
    assign digits = d;

    // ------------------------------------------------------------------------
    // Регистры уставки будильника: HH:MM + флаг включения.
    // ------------------------------------------------------------------------
    logic [3:0] alarm_h10, alarm_h1;
    logic [3:0] alarm_m10, alarm_m1;
    logic       alarm_en;

    // Компаратор текущего времени и уставки будильника.
    // Звенит всю минуту совпадения HH:MM, пока alarm_en = 1.
    assign buzzer = alarm_en &&
                    (d.h10 == alarm_h10) && (d.h1 == alarm_h1) &&
                    (d.m10 == alarm_m10) && (d.m1 == alarm_m1);

    // ------------------------------------------------------------------------
    // Шесть BCD-сумматоров для текущего времени (как в исходной версии).
    // ------------------------------------------------------------------------
    bcd_with_carry a_s1,  b_s1,  q_s1;
    bcd_with_carry a_s10, b_s10, q_s10;
    bcd_with_carry a_m1,  b_m1,  q_m1;
    bcd_with_carry a_m10, b_m10, q_m10;
    bcd_with_carry a_h1,  b_h1,  q_h1;
    bcd_with_carry a_h10, b_h10, q_h10;

    wire inc_s1   = (cmd_sync == C_COUNT);
    wire inc_s10  = inc_s1 & q_s1.carry;
    wire sec_wrap = (d.s10 == 4'd5) && inc_s10;

    wire inc_m1   = (cmd_sync == C_COUNT) ? (q_s10.carry | sec_wrap)
                                          : (cmd_sync == C_MIN);
    wire inc_m10  = inc_m1 & q_m1.carry;
    wire min_wrap = (d.m10 == 4'd5) && inc_m10;

    wire inc_h1   = (cmd_sync == C_COUNT) ? (q_m10.carry | min_wrap)
                                          : (cmd_sync == C_HOUR);
    wire inc_h10  = inc_h1 & q_h1.carry;

    assign a_s1  = {d.s1,  inc_s1};
    assign a_s10 = {d.s10, inc_s10};
    assign a_m1  = {d.m1,  inc_m1};
    assign a_m10 = {d.m10, inc_m10};
    assign a_h1  = {d.h1,  inc_h1};
    assign a_h10 = {d.h10, inc_h10};

    assign b_s1  = {4'd0, 1'b0};
    assign b_s10 = {4'd0, 1'b0};
    assign b_m1  = {4'd0, 1'b0};
    assign b_m10 = {4'd0, 1'b0};
    assign b_h1  = {4'd0, 1'b0};
    assign b_h10 = {4'd0, 1'b0};

    bcd_alu u_s1  (.a(a_s1),  .b(b_s1),  .y(q_s1));
    bcd_alu u_s10 (.a(a_s10), .b(b_s10), .y(q_s10));
    bcd_alu u_m1  (.a(a_m1),  .b(b_m1),  .y(q_m1));
    bcd_alu u_m10 (.a(a_m10), .b(b_m10), .y(q_m10));
    bcd_alu u_h1  (.a(a_h1),  .b(b_h1),  .y(q_h1));
    bcd_alu u_h10 (.a(a_h10), .b(b_h10), .y(q_h10));

    wire hour_wrap = (d.h10 == 4'd2) && (d.h1 == 4'd3) && inc_h1;

    // ------------------------------------------------------------------------
    // Синхронная логика: время + регистры будильника.
    // ------------------------------------------------------------------------
    always @(posedge clk) begin
        if (cmd_sync == C_RESET) begin
            d <= {6{4'd0}};

            alarm_h10 <= 4'd0;
            alarm_h1  <= 4'd0;
            alarm_m10 <= 4'd0;
            alarm_m1  <= 4'd0;
            alarm_en  <= 1'b0;
        end else begin
            // --- текущее время ---
            d.s1  <= inc_s1  ? q_s1.digit  : d.s1;
            d.s10 <= sec_wrap ? 4'd0 : (inc_s10 ? q_s10.digit : d.s10);

            d.m1  <= inc_m1  ? q_m1.digit  : d.m1;
            d.m10 <= min_wrap ? 4'd0 : (inc_m10 ? q_m10.digit : d.m10);

            if (hour_wrap) begin
                d.h1  <= 4'd0;
                d.h10 <= 4'd0;
            end else begin
                d.h1  <= inc_h1  ? q_h1.digit  : d.h1;
                d.h10 <= inc_h10 ? q_h10.digit : d.h10;
            end

            // --- уставка и включение будильника ---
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