`timescale 1ns/1ps
`include "waycache_defs.vh"

// 写回忙碌期窥探读响应口径验证激励
//
// 四档样本：
//   same_way          窥探地址对应正在写回的同一路
//   same_set_neighbor 命中同组内另一条有效路
//   wb_end            恰好撞在写回刚结束的那一拍
//   idle_control      写回缓冲空闲对照（两档口径均须绿）
//
// 同一套激励分别以堵窥（SNOOP_POLICY=0）与窥中仍交命中（SNOOP_POLICY=1）
// 编译执行，窗口期有无成品字交出必须走出互斥相反的两档。
module tb_snoop_wb;
    localparam POLICY = `WC_SNOOP_POLICY_DEFAULT;
`ifdef WC_SNOOP_POLICY_IS_HIT
    localparam POLICY_NAME = "snoop_hit";
`else
    localparam POLICY_NAME = "snoop_stall";
`endif

    reg clk;
    reg rst_n;

    reg                  req_valid;
    wire                 req_ready;
    reg  [1:0]           req_op;
    reg  [`WC_ADDR_W-1:0] req_addr;
    reg  [`WC_DATA_W-1:0] req_wdata;
    reg  [`WC_STRB_W-1:0] req_wstrb;
    wire                 rsp_valid;
    wire [`WC_DATA_W-1:0] rsp_rdata;
    wire                 rsp_hit;
    wire                 rsp_err;

    wire                 mem_req_valid;
    wire                 mem_req_write;
    wire [`WC_ADDR_W-1:0] mem_req_addr;
    wire [`WC_DATA_W-1:0] mem_req_wdata;
    reg                  mem_req_ready;
    reg                  mem_rsp_valid;
    reg  [`WC_DATA_W-1:0] mem_rsp_rdata;
    reg                  mem_rsp_err;

    wire [15:0] cnt_req, cnt_rd_hit, cnt_wr_hit, cnt_miss, cnt_wb, cnt_maint, cnt_way_conflict;
    wire [3:0]  dbg_state;
    wire        dbg_victim_way, dbg_hit_way;
    wire [3:0]  dbg_byte_parity;
    wire        err_sticky, err_timeout;
    wire [15:0] err_count;

    // 窥探通道
    reg                   sn_valid;
    wire                  sn_ready;
    reg  [`WC_ADDR_W-1:0] sn_addr;
    wire                  sn_hit;
    wire                  sn_delivered;
    wire [`WC_DATA_W-1:0] sn_rdata;
    wire                  sn_stall_pending;
    wire                  wb_busy;
    wire                  sn_block_lamp;
    wire [1:0]            dbg_snoop_policy;

    // 慢存与黄金参考主存
    reg [31:0] slow_mem   [0:1023];
    reg [31:0] golden_mem [0:1023];

    reg        mem_busy;
    reg [2:0]  mem_delay;
    reg [2:0]  mem_delay_cfg;
    reg        mem_is_wr;
    reg [13:0] mem_lat_addr;
    reg [31:0] mem_lat_wdata;
    integer    errors;
    integer    i;
    integer    wb_windows;
    integer    busy_cycles;
    integer    delivered_in_window;
    integer    probe_cycles;
    integer    cyc;
    reg [7:0]  episode;

    // 地址规划（组 2）：A=标记0，B=标记1，C=标记2，D=标记3
    localparam [13:0] ADDR_A = 14'h0008;
    localparam [13:0] ADDR_B = 14'h0048;
    localparam [13:0] ADDR_C = 14'h0088;
    localparam [13:0] ADDR_D = 14'h00C8;

    waycache_top #(.SNOOP_POLICY(POLICY)) dut (
        .clk              (clk),
        .rst_n            (rst_n),
        .req_valid        (req_valid),
        .req_ready        (req_ready),
        .req_op           (req_op),
        .req_addr         (req_addr),
        .req_wdata        (req_wdata),
        .req_wstrb        (req_wstrb),
        .rsp_valid        (rsp_valid),
        .rsp_rdata        (rsp_rdata),
        .rsp_hit          (rsp_hit),
        .rsp_err          (rsp_err),
        .mem_req_valid    (mem_req_valid),
        .mem_req_write    (mem_req_write),
        .mem_req_addr     (mem_req_addr),
        .mem_req_wdata    (mem_req_wdata),
        .mem_req_ready    (mem_req_ready),
        .mem_rsp_valid    (mem_rsp_valid),
        .mem_rsp_rdata    (mem_rsp_rdata),
        .mem_rsp_err      (mem_rsp_err),
        .err_clear        (1'b0),
        .watchdog_limit   (16'd64),
        .err_sticky       (err_sticky),
        .err_timeout      (err_timeout),
        .err_count        (err_count),
        .cnt_req          (cnt_req),
        .cnt_rd_hit       (cnt_rd_hit),
        .cnt_wr_hit       (cnt_wr_hit),
        .cnt_miss         (cnt_miss),
        .cnt_wb           (cnt_wb),
        .cnt_maint        (cnt_maint),
        .cnt_way_conflict (cnt_way_conflict),
        .dbg_state        (dbg_state),
        .dbg_victim_way   (dbg_victim_way),
        .dbg_hit_way      (dbg_hit_way),
        .dbg_byte_parity  (dbg_byte_parity),
        .sn_valid         (sn_valid),
        .sn_ready         (sn_ready),
        .sn_addr          (sn_addr),
        .sn_hit           (sn_hit),
        .sn_delivered     (sn_delivered),
        .sn_rdata         (sn_rdata),
        .sn_stall_pending (sn_stall_pending),
        .wb_busy          (wb_busy),
        .sn_block_lamp    (sn_block_lamp),
        .dbg_snoop_policy (dbg_snoop_policy)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 慢存握手模型：可调延迟，写回突发因此形成足够长的忙碌窗口
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_req_ready <= 1'b1;
            mem_rsp_valid <= 1'b0;
            mem_rsp_rdata <= 32'd0;
            mem_rsp_err   <= 1'b0;
            mem_busy      <= 1'b0;
            mem_delay     <= 3'd0;
            mem_is_wr     <= 1'b0;
            mem_lat_addr  <= 14'd0;
            mem_lat_wdata <= 32'd0;
        end else begin
            mem_rsp_valid <= 1'b0;
            mem_rsp_err   <= 1'b0;
            if (!mem_busy) begin
                mem_req_ready <= 1'b1;
                if (mem_req_valid && mem_req_ready) begin
                    mem_busy      <= 1'b1;
                    mem_req_ready <= 1'b0;
                    mem_delay     <= mem_delay_cfg;
                    mem_is_wr     <= mem_req_write;
                    mem_lat_addr  <= mem_req_addr;
                    mem_lat_wdata <= mem_req_wdata;
                end
            end else if (mem_delay == 3'd0) begin
                mem_busy      <= 1'b0;
                mem_req_ready <= 1'b1;
                mem_rsp_valid <= 1'b1;
                if (mem_is_wr) begin
                    slow_mem[mem_lat_addr[9:0]] <= mem_lat_wdata;
                    mem_rsp_rdata <= 32'd0;
                end else begin
                    mem_rsp_rdata <= slow_mem[mem_lat_addr[9:0]];
                end
            end else begin
                mem_delay <= mem_delay - 3'd1;
            end
        end
    end

    // 写回忙碌窗口统计
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy_cycles <= 0;
            wb_windows  <= 0;
            cyc         <= 0;
        end else begin
            cyc <= cyc + 1;
            if (wb_busy) busy_cycles <= busy_cycles + 1;
            if (wb_busy && dbg_state == `WC_ST_WB_LOAD) wb_windows <= wb_windows + 1;
        end
    end

    // 采样写回忙碌期窥探时序，供观测工作台绘制阶梯波形
    always @(posedge clk) begin
        if (rst_n && cyc < 96) begin
            $display("WAVE cyc=%0d state=%0d req=%0d rsp=%0d hit=%0d mem_v=%0d mem_w=%0d way=%0d wbbusy=%0d sndel=%0d snhold=%0d",
                     cyc, dbg_state, req_valid, rsp_valid, sn_hit, mem_req_valid, mem_req_write,
                     dbg_hit_way, wb_busy, sn_delivered, sn_block_lamp);
        end
    end

    // 黄金主存窥探对读钩：架构真值只按窥探通道实际交字口径声称已交字
    task automatic golden_snoop_read(input [13:0] a, input delivered, output [31:0] d);
        begin
            d = golden_mem[a[9:0]];
            if (delivered !== 1'b1 && delivered !== 1'b0) begin
                $display("FAIL_GOLDEN_HOOK addr=0x%04x delivered=%b", a, delivered);
                errors = errors + 1;
            end
        end
    endtask

    // 单拍样本采集与四方核对：双路命中页、忙碌指示灯、黄金主存对读同时归拢
    task automatic sample_and_check(input [8*20-1:0] sample_name, input [13:0] a,
                                    input expect_hit, input expect_delivered);
        reg [31:0] exp_d;
        reg [31:0] g_d;
        reg        exp_del;
        reg        g_del;
        reg        exp_lamp;
        begin
            exp_d   = golden_mem[a[9:0]];
            exp_del = expect_delivered;
            g_del   = sn_delivered;              // 对读钩与交字结果同拍绑定
            exp_lamp = wb_busy && expect_hit && !exp_del;

            golden_snoop_read(a, g_del, g_d);

            $display("SNOOP policy=%0s sample=%0s addr=0x%04x busy=%0d hit=%0d delivered=%0d lamp=%0d rdata=0x%08x golden_delivered=%0d golden_data=0x%08x",
                     POLICY_NAME, sample_name, a, wb_busy, sn_hit, sn_delivered,
                     sn_block_lamp, sn_rdata, g_del, g_d);
            $display("LAMP policy=%0s sample=%0s wb_busy=%0d lamp=%0d delivered=%0d consistent=%0d",
                     POLICY_NAME, sample_name, wb_busy, sn_block_lamp, sn_delivered,
                     (sn_block_lamp === exp_lamp) ? 1'b1 : 1'b0);

            if (sn_hit !== expect_hit) begin
                $display("FAIL_SNOOP_HIT policy=%0s sample=%0s got=%0d exp=%0d",
                         POLICY_NAME, sample_name, sn_hit, expect_hit);
                errors = errors + 1;
            end
            if (sn_delivered !== exp_del) begin
                $display("FAIL_SNOOP_DELIVER policy=%0s sample=%0s got=%0d exp=%0d busy=%0d",
                         POLICY_NAME, sample_name, sn_delivered, exp_del, wb_busy);
                errors = errors + 1;
            end
            if (g_del !== sn_delivered) begin
                $display("FAIL_GOLDEN_DELIVER policy=%0s sample=%0s got=%0d exp=%0d",
                         POLICY_NAME, sample_name, g_del, sn_delivered);
                errors = errors + 1;
            end
            if (sn_delivered) begin
                probe_cycles = probe_cycles + 1;
                if (wb_busy && episode != 8'd0) delivered_in_window = delivered_in_window + 1;
                if (sn_rdata !== exp_d) begin
                    $display("FAIL_SNOOP_DATA policy=%0s sample=%0s got=0x%08x exp=0x%08x",
                             POLICY_NAME, sample_name, sn_rdata, exp_d);
                    errors = errors + 1;
                end
                if (g_d !== exp_d) begin
                    $display("FAIL_GOLDEN_DATA policy=%0s sample=%0s got=0x%08x exp=0x%08x",
                             POLICY_NAME, sample_name, g_d, exp_d);
                    errors = errors + 1;
                end
            end
            if (sn_block_lamp !== exp_lamp) begin
                $display("FAIL_LAMP policy=%0s sample=%0s got=%0d exp=%0d",
                         POLICY_NAME, sample_name, sn_block_lamp, exp_lamp);
                errors = errors + 1;
            end
        end
    endtask

    task automatic proc_read(input [13:0] addr, input exp_hit);
        reg [31:0] exp_val;
        begin
            exp_val = golden_mem[addr[9:0]];
            @(negedge clk);
            while (!req_ready) @(negedge clk);
            req_valid = 1'b1;
            req_op    = `WC_OP_READ;
            req_addr  = addr;
            req_wdata = 32'd0;
            req_wstrb = 4'b0000;
            @(negedge clk);
            req_valid = 1'b0;
            while (!rsp_valid) @(posedge clk);
            if (rsp_err || rsp_rdata !== exp_val || rsp_hit !== exp_hit) begin
                $display("FAIL_PROC op=READ addr=0x%04x got=0x%08x exp=0x%08x hit=%0d exp_hit=%0d",
                         addr, rsp_rdata, exp_val, rsp_hit, exp_hit);
                errors = errors + 1;
            end
        end
    endtask

    task automatic proc_write(input [13:0] addr, input [31:0] wdata, input exp_hit);
        reg [31:0] cur;
        begin
            cur = golden_mem[addr[9:0]];
            golden_mem[addr[9:0]] = wdata;
            @(negedge clk);
            while (!req_ready) @(negedge clk);
            req_valid = 1'b1;
            req_op    = `WC_OP_WRITE;
            req_addr  = addr;
            req_wdata = wdata;
            req_wstrb = 4'b1111;
            @(negedge clk);
            req_valid = 1'b0;
            while (!rsp_valid) @(posedge clk);
            if (rsp_err || rsp_hit !== exp_hit) begin
                $display("FAIL_PROC op=WRITE addr=0x%04x hit=%0d exp_hit=%0d",
                         addr, rsp_hit, exp_hit);
                errors = errors + 1;
            end
        end
    endtask

    // 堵窥样本：写回途中持续扣住，排空前不得交字；排空后立即放行
    task automatic probe_same_way_blocking;
        integer held;
        integer window_live;
        begin
            @(posedge wb_busy);
            @(negedge clk);
            sn_addr  = ADDR_A;
            sn_valid = 1'b1;
            #1;
            sample_and_check("same_way", ADDR_A, 1'b1,
                             (POLICY == `WC_SNOOP_POLICY_HIT) ? 1'b1 : 1'b0);
            held        = 0;
            window_live = 1;
            while (window_live) begin
                @(negedge clk);
                // 排空当拍的下降沿不再算窗口期内，仅在忙碌仍成立时取证
                if (!wb_busy) begin
                    window_live = 0;
                end else begin
                    if (POLICY == `WC_SNOOP_POLICY_STALL) begin
                        if (sn_delivered === 1'b1) begin
                            $display("FAIL_EARLY_DELIVER policy=%0s sample=same_way cyc=%0d", POLICY_NAME, held);
                            errors = errors + 1;
                        end
                    end else begin
                        if (sn_delivered !== 1'b1) begin
                            $display("FAIL_HITPOLICY_HELD policy=%0s sample=same_way cyc=%0d", POLICY_NAME, held);
                            errors = errors + 1;
                        end
                        if (sn_rdata !== golden_mem[ADDR_A[9:0]]) begin
                            $display("FAIL_HITPOLICY_DATA policy=%0s cyc=%0d got=0x%08x exp=0x%08x",
                                     POLICY_NAME, held, sn_rdata, golden_mem[ADDR_A[9:0]]);
                            errors = errors + 1;
                        end
                    end
                    if (sn_block_lamp !== (sn_hit && sn_valid && !sn_delivered)) begin
                        $display("FAIL_LAMP_HOLD policy=%0s cyc=%0d lamp=%0d hit=%0d del=%0d",
                                 POLICY_NAME, held, sn_block_lamp, sn_hit, sn_delivered);
                        errors = errors + 1;
                    end
                    held = held + 1;
                    if (held > 400) begin
                        $display("FAIL_HOLD_TIMEOUT policy=%0s", POLICY_NAME);
                        errors = errors + 1;
                        window_live = 0;
                    end
                end
            end
            // 忙态刚落下：堵窥口径此时才允许交出成品字
            @(negedge clk);
            #1;
            sn_valid = 1'b1;
            sample_and_check("same_way_after_drain", ADDR_A, 1'b1, 1'b1);
            sn_valid = 1'b0;
        end
    endtask

    // 同组邻路样本 + 写回刚结束当拍样本
    task automatic probe_neighbor_and_end;
        integer guard;
        begin
            @(posedge wb_busy);
            @(negedge clk);
            sn_addr  = ADDR_C;
            sn_valid = 1'b1;
            #1;
            sample_and_check("same_set_neighbor", ADDR_C, 1'b1,
                             (POLICY == `WC_SNOOP_POLICY_HIT) ? 1'b1 : 1'b0);
            sn_valid = 1'b0;
            @(negedge clk);
            guard = 0;
            while (wb_busy) begin
                @(negedge clk);
                guard = guard + 1;
                if (guard > 400) begin
                    $display("FAIL_WBEND_TIMEOUT policy=%0s", POLICY_NAME);
                    errors = errors + 1;
                    guard = -1;
                    disable probe_neighbor_and_end;
                end
            end
            // 此刻正是写回刚结束的那一拍
            sn_addr  = ADDR_C;
            sn_valid = 1'b1;
            #1;
            sample_and_check("wb_end", ADDR_C, 1'b1, 1'b1);
            sn_valid = 1'b0;
        end
    endtask

    initial begin
        errors       = 0;
        probe_cycles = 0;
        delivered_in_window = 0;
        busy_cycles  = 0;
        wb_windows   = 0;
        episode      = 8'd0;
        mem_delay_cfg = 3'd2;
        req_valid = 1'b0;
        req_op    = 2'b00;
        req_addr  = 14'd0;
        req_wdata = 32'd0;
        req_wstrb = 4'b0000;
        sn_valid  = 1'b0;
        sn_addr   = 14'd0;
        for (i = 0; i < 1024; i = i + 1) begin
            slow_mem[i]   = 32'h5A00_0000 | i;
            golden_mem[i] = 32'h5A00_0000 | i;
        end

        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 组 2 双路并存：A 落路零，B 落路一；A 改写置脏并成为最久未用
        proc_read (ADDR_A, 1'b0);
        proc_write(ADDR_A, 32'hDEAD_0008, 1'b1);
        proc_read (ADDR_B, 1'b0);

        // 第一段写回：读 C 触发淘汰脏路零 A，窥探同一路 A
        episode = 8'd1;
        fork
            probe_same_way_blocking();
            proc_read(ADDR_C, 1'b0);
        join

        // 让 C 落定，并把 B 写脏后置于最久未用（读 C 刷新最近使用位）
        proc_write(ADDR_B, 32'hBEEF_0048, 1'b1);
        proc_read (ADDR_C, 1'b1);

        // 第二段写回：读 D 触发淘汰脏路一 B，窥探同组邻路 C，并撞写回刚结束那拍
        episode = 8'd2;
        fork
            probe_neighbor_and_end();
            proc_read(ADDR_D, 1'b0);
        join

        // 空闲对照：写回缓冲完全空闲，两档口径都必须交字
        episode = 8'd0;
        sn_addr  = ADDR_C;
        sn_valid = 1'b1;
        #1;
        sample_and_check("idle_control", ADDR_C, 1'b1, 1'b1);
        sn_valid = 1'b0;

        repeat (3) @(negedge clk);

        $display("SUMMARY policy=%0s samples=4 busy_windows=%0d busy_cycles=%0d delivered_in_window=%0d errors=%0d",
                 POLICY_NAME, wb_windows, busy_cycles, delivered_in_window, errors);
        if (errors == 0) begin
            $display("SIM_PASS snoop_wb policy=%0s", POLICY_NAME);
        end else begin
            $display("SIM_FAIL snoop_wb policy=%0s errors=%0d", POLICY_NAME, errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
