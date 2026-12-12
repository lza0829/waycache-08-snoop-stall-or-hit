`timescale 1ns/1ps
`include "waycache_defs.vh"

// 双核隔墙页：两条独立窥探会话并行读取，须各记各账
//
// 甲乙两通道各自拥有独立的窥探读通道与忙碌指示灯。甲乙同拍发起窥探读，
// 甲处于写回忙碌窗口、乙处于空闲；样本结论必须互不串改：
//   堵窥口径：甲窗口内不交字、乙立即交字
//   窥中仍交命中口径：甲乙同拍都交字
module tb_snoop_dual;
    localparam POLICY = `WC_SNOOP_POLICY_DEFAULT;
`ifdef WC_SNOOP_POLICY_IS_HIT
    localparam POLICY_NAME = "snoop_hit";
`else
    localparam POLICY_NAME = "snoop_stall";
`endif

    reg clk;
    reg rst_n;

    reg a_req_valid, b_req_valid;
    wire a_req_ready, b_req_ready;
    reg [1:0] a_req_op, b_req_op;
    reg [13:0] a_req_addr, b_req_addr;
    reg [31:0] a_req_wdata, b_req_wdata;
    reg [3:0]  a_req_wstrb, b_req_wstrb;
    wire a_rsp_valid, b_rsp_valid;
    wire [31:0] a_rsp_rdata, b_rsp_rdata;
    wire a_rsp_hit, b_rsp_hit, a_rsp_err, b_rsp_err;

    wire a_mem_req_valid, a_mem_req_write, b_mem_req_valid, b_mem_req_write;
    wire [13:0] a_mem_req_addr, b_mem_req_addr;
    wire [31:0] a_mem_req_wdata, b_mem_req_wdata;
    reg a_mem_req_ready, a_mem_rsp_valid, b_mem_req_ready, b_mem_rsp_valid;
    reg [31:0] a_mem_rsp_rdata, b_mem_rsp_rdata;
    wire [15:0] a_cnt_miss, a_cnt_wb, b_cnt_miss, b_cnt_wb;

    reg                   a_sn_valid, b_sn_valid;
    wire                  a_sn_ready, b_sn_ready;
    reg  [13:0]           a_sn_addr, b_sn_addr;
    wire                  a_sn_hit, b_sn_hit;
    wire                  a_sn_delivered, b_sn_delivered;
    wire [31:0]           a_sn_rdata, b_sn_rdata;
    wire                  a_wb_busy, b_wb_busy;
    wire                  a_sn_block_lamp, b_sn_block_lamp;

    reg [31:0] mem_a [0:1023];
    reg [31:0] mem_b [0:1023];
    integer i;
    integer errors;
    integer a_win_deliver;
    integer b_win_deliver;
    integer held_cycles;

    localparam [13:0] A_A0 = 14'h0008; // 组 2 标记 0
    localparam [13:0] A_A1 = 14'h0048; // 组 2 标记 1
    localparam [13:0] A_A2 = 14'h0088; // 组 2 标记 2
    localparam [13:0] B_B0 = 14'h0010; // 组 4 标记 0

    dual_bank_guard #(.SNOOP_POLICY(POLICY)) dut (
        .clk              (clk),
        .rst_n            (rst_n),
        .a_req_valid      (a_req_valid),
        .a_req_ready      (a_req_ready),
        .a_req_op         (a_req_op),
        .a_req_addr       (a_req_addr),
        .a_req_wdata      (a_req_wdata),
        .a_req_wstrb      (a_req_wstrb),
        .a_rsp_valid      (a_rsp_valid),
        .a_rsp_rdata      (a_rsp_rdata),
        .a_rsp_hit        (a_rsp_hit),
        .a_rsp_err        (a_rsp_err),
        .a_mem_req_valid  (a_mem_req_valid),
        .a_mem_req_write  (a_mem_req_write),
        .a_mem_req_addr   (a_mem_req_addr),
        .a_mem_req_wdata  (a_mem_req_wdata),
        .a_mem_req_ready  (a_mem_req_ready),
        .a_mem_rsp_valid  (a_mem_rsp_valid),
        .a_mem_rsp_rdata  (a_mem_rsp_rdata),
        .a_mem_rsp_err    (1'b0),
        .a_cnt_miss       (a_cnt_miss),
        .a_cnt_wb         (a_cnt_wb),
        .a_sn_valid       (a_sn_valid),
        .a_sn_ready       (a_sn_ready),
        .a_sn_addr        (a_sn_addr),
        .a_sn_hit         (a_sn_hit),
        .a_sn_delivered   (a_sn_delivered),
        .a_sn_rdata       (a_sn_rdata),
        .a_wb_busy        (a_wb_busy),
        .a_sn_block_lamp  (a_sn_block_lamp),
        .b_req_valid      (b_req_valid),
        .b_req_ready      (b_req_ready),
        .b_req_op         (b_req_op),
        .b_req_addr       (b_req_addr),
        .b_req_wdata      (b_req_wdata),
        .b_req_wstrb      (b_req_wstrb),
        .b_rsp_valid      (b_rsp_valid),
        .b_rsp_rdata      (b_rsp_rdata),
        .b_rsp_hit        (b_rsp_hit),
        .b_rsp_err        (b_rsp_err),
        .b_mem_req_valid  (b_mem_req_valid),
        .b_mem_req_write  (b_mem_req_write),
        .b_mem_req_addr   (b_mem_req_addr),
        .b_mem_req_wdata  (b_mem_req_wdata),
        .b_mem_req_ready  (b_mem_req_ready),
        .b_mem_rsp_valid  (b_mem_rsp_valid),
        .b_mem_rsp_rdata  (b_mem_rsp_rdata),
        .b_mem_rsp_err    (1'b0),
        .b_cnt_miss       (b_cnt_miss),
        .b_cnt_wb         (b_cnt_wb),
        .b_sn_valid       (b_sn_valid),
        .b_sn_ready       (b_sn_ready),
        .b_sn_addr        (b_sn_addr),
        .b_sn_hit         (b_sn_hit),
        .b_sn_delivered   (b_sn_delivered),
        .b_sn_rdata       (b_sn_rdata),
        .b_wb_busy        (b_wb_busy),
        .b_sn_block_lamp  (b_sn_block_lamp)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 独立 2 拍响应慢存甲与乙
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_mem_req_ready <= 1'b1;
            a_mem_rsp_valid <= 1'b0;
            a_mem_rsp_rdata <= 32'd0;
            b_mem_req_ready <= 1'b1;
            b_mem_rsp_valid <= 1'b0;
            b_mem_rsp_rdata <= 32'd0;
        end else begin
            a_mem_rsp_valid <= 1'b0;
            if (a_mem_req_valid && a_mem_req_ready) begin
                a_mem_req_ready <= 1'b0;
                a_mem_rsp_valid <= 1'b1;
                if (a_mem_req_write) mem_a[a_mem_req_addr[9:0]] <= a_mem_req_wdata;
                else a_mem_rsp_rdata <= mem_a[a_mem_req_addr[9:0]];
                a_mem_req_ready <= 1'b1;
            end
            b_mem_rsp_valid <= 1'b0;
            if (b_mem_req_valid && b_mem_req_ready) begin
                b_mem_req_ready <= 1'b0;
                b_mem_rsp_valid <= 1'b1;
                if (b_mem_req_write) mem_b[b_mem_req_addr[9:0]] <= b_mem_req_wdata;
                else b_mem_rsp_rdata <= mem_b[b_mem_req_addr[9:0]];
                b_mem_req_ready <= 1'b1;
            end
        end
    end

    // 甲通道写回进行中，乙通道空闲：窗口开启后甲乙同拍窥探
    initial begin
        errors = 0;
        a_win_deliver = 0;
        b_win_deliver = 0;
        held_cycles = 0;
        a_req_valid = 1'b0; b_req_valid = 1'b0;
        a_req_op = 2'd0; b_req_op = 2'd0;
        a_req_addr = 14'd0; b_req_addr = 14'd0;
        a_req_wdata = 32'd0; b_req_wdata = 32'd0;
        a_req_wstrb = 4'b1111; b_req_wstrb = 4'b1111;
        a_sn_valid = 1'b0; b_sn_valid = 1'b0;
        a_sn_addr = 14'd0; b_sn_addr = 14'd0;
        for (i = 0; i < 1024; i = i + 1) begin
            mem_a[i] = 32'hA500_0000 | i;
            mem_b[i] = 32'hB500_0000 | i;
        end

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 让甲的写回窗口在后台推进，同时保持乙空闲
        a_req_valid = 1'b1; a_req_op = `WC_OP_READ; a_req_addr = A_A0; a_req_wdata = 32'd0; a_req_wstrb = 4'b1111;
        @(negedge clk); a_req_valid = 1'b0;
        while (!a_rsp_valid) @(posedge clk);
        a_req_valid = 1'b1; a_req_op = `WC_OP_WRITE; a_req_addr = A_A0; a_req_wdata = 32'hA1A1_0008; a_req_wstrb = 4'b1111;
        @(negedge clk); a_req_valid = 1'b0;
        while (!a_rsp_valid) @(posedge clk);
        a_req_valid = 1'b1; a_req_op = `WC_OP_READ; a_req_addr = A_A1; a_req_wdata = 32'd0; a_req_wstrb = 4'b1111;
        @(negedge clk); a_req_valid = 1'b0;
        while (!a_rsp_valid) @(posedge clk);

        b_req_valid = 1'b1; b_req_op = `WC_OP_WRITE; b_req_addr = B_B0; b_req_wdata = 32'hB2B2_0010; b_req_wstrb = 4'b1111;
        @(negedge clk); b_req_valid = 1'b0;
        while (!b_rsp_valid) @(posedge clk);
        b_req_valid = 1'b1; b_req_op = `WC_OP_READ; b_req_addr = B_B0; b_req_wdata = 32'd0; b_req_wstrb = 4'b1111;
        @(negedge clk); b_req_valid = 1'b0;
        while (!b_rsp_valid) @(posedge clk);

        // 甲发起淘汰读，写回窗口开启
        fork
            begin
                a_req_valid = 1'b1; a_req_op = `WC_OP_READ; a_req_addr = A_A2; a_req_wdata = 32'd0; a_req_wstrb = 4'b1111;
                @(negedge clk); a_req_valid = 1'b0;
                while (!a_rsp_valid) @(posedge clk);
            end
            begin
                @(posedge a_wb_busy);
                @(negedge clk);
                // 狼烟已起：甲乙同拍窥探，甲撞忙碌窗口、乙走常规空闲路径
                a_sn_addr  = A_A0;
                b_sn_addr  = B_B0;
                a_sn_valid = 1'b1;
                b_sn_valid = 1'b1;
                #1;
                if (!a_wb_busy) begin
                    $display("FAIL_ALPHA_NOT_BUSY policy=%0s", POLICY_NAME);
                    errors = errors + 1;
                end
                if (b_wb_busy) begin
                    $display("FAIL_BETA_UNEXPECTED_BUSY policy=%0s", POLICY_NAME);
                    errors = errors + 1;
                end
                if (!a_sn_hit || !b_sn_hit) begin
                    $display("FAIL_DUAL_HIT a_hit=%0d b_hit=%0d", a_sn_hit, b_sn_hit);
                    errors = errors + 1;
                end
                // 乙侧空闲样本必须交字且数据正确
                if (b_sn_delivered !== 1'b1) begin
                    $display("FAIL_BETA_DELIVER policy=%0s delivered=%0d", POLICY_NAME, b_sn_delivered);
                    errors = errors + 1;
                end
                if (b_sn_rdata !== 32'hB2B2_0010) begin
                    $display("FAIL_BETA_DATA policy=%0s got=0x%08x exp=0x%08x", POLICY_NAME, b_sn_rdata, 32'hB2B2_0010);
                    errors = errors + 1;
                end
                if (a_sn_delivered === 1'b1 && a_sn_rdata !== 32'hA1A1_0008) begin
                    $display("FAIL_ALPHA_DATA policy=%0s got=0x%08x exp=0x%08x", POLICY_NAME, a_sn_rdata, 32'hA1A1_0008);
                    errors = errors + 1;
                end
                if (POLICY == `WC_SNOOP_POLICY_STALL) begin
                    if (a_sn_delivered !== 1'b0) begin
                        $display("FAIL_ALPHA_EARLY policy=%0s delivered=%0d", POLICY_NAME, a_sn_delivered);
                        errors = errors + 1;
                    end
                end else begin
                    if (a_sn_delivered !== 1'b1) begin
                        $display("FAIL_ALPHA_HELD policy=%0s delivered=%0d", POLICY_NAME, a_sn_delivered);
                        errors = errors + 1;
                    end
                end
                $display("DUAL_SNOOP policy=%0s a_busy=%0d a_hit=%0d a_delivered=%0d a_lamp=%0d a_data=0x%08x b_busy=%0d b_hit=%0d b_delivered=%0d b_lamp=%0d b_data=0x%08x",
                         POLICY_NAME, a_wb_busy, a_sn_hit, a_sn_delivered, a_sn_block_lamp, a_sn_rdata,
                         b_wb_busy, b_sn_hit, b_sn_delivered, b_sn_block_lamp, b_sn_rdata);
                // 窗口期内持续取证：乙不得因甲的忙碌而受牵连
                held_cycles = 0;
                while (a_wb_busy && held_cycles < 200) begin
                    @(negedge clk);
                    if (a_wb_busy) begin
                        if (a_sn_block_lamp !== ((POLICY == `WC_SNOOP_POLICY_STALL) ? 1'b1 : 1'b0)) begin
                            $display("FAIL_ALPHA_LAMP_HELD cyc=%0d lamp=%0d", held_cycles, a_sn_block_lamp);
                            errors = errors + 1;
                        end
                        if (a_sn_delivered === 1'b1) begin
                            a_win_deliver = a_win_deliver + 1;
                            if (a_sn_rdata !== 32'hA1A1_0008) begin
                                $display("FAIL_ALPHA_WINDOW_DATA cyc=%0d got=0x%08x", held_cycles, a_sn_rdata);
                                errors = errors + 1;
                            end
                        end
                    end
                    if (b_sn_delivered !== 1'b1) begin
                        $display("FAIL_BETA_HELD cyc=%0d delivered=%0d", held_cycles, b_sn_delivered);
                        errors = errors + 1;
                    end
                    if (b_sn_delivered === 1'b1) b_win_deliver = b_win_deliver + 1;
                    if (b_sn_block_lamp !== 1'b0) begin
                        $display("FAIL_BETA_LAMP cyc=%0d lamp=%0d", held_cycles, b_sn_block_lamp);
                        errors = errors + 1;
                    end
                    held_cycles = held_cycles + 1;
                end
                a_sn_valid = 1'b0;
                b_sn_valid = 1'b0;
            end
        join

        repeat (3) @(negedge clk);

        // 两档口径的窗口期结论必须互斥相反
        if (POLICY == `WC_SNOOP_POLICY_STALL && a_win_deliver != 0) begin
            $display("FAIL_WINDOW_MUTEX stall_delivered=%0d", a_win_deliver);
            errors = errors + 1;
        end
        if (POLICY == `WC_SNOOP_POLICY_HIT && a_win_deliver == 0) begin
            $display("FAIL_WINDOW_MUTEX hit_never_delivered");
            errors = errors + 1;
        end
        if (b_win_deliver == 0) begin
            $display("FAIL_BETA_NEVER_DELIVERED");
            errors = errors + 1;
        end

        $display("SUMMARY policy=%0s a_window_delivered=%0d b_window_delivered=%0d a_wb=%0d b_wb=%0d errors=%0d",
                 POLICY_NAME, a_win_deliver, b_win_deliver, a_cnt_wb, b_cnt_wb, errors);
        if (errors == 0) begin
            $display("SIM_PASS snoop_dual policy=%0s", POLICY_NAME);
        end else begin
            $display("SIM_FAIL snoop_dual policy=%0s errors=%0d", POLICY_NAME, errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
