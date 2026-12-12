`ifndef WAYCACHE_DEFS_VH
`define WAYCACHE_DEFS_VH

`define WC_ADDR_W      14
`define WC_DATA_W      32
`define WC_STRB_W      4
`define WC_OFF_W       2
`define WC_IDX_W       4
`define WC_TAG_W       8
`define WC_NUM_SETS    16
`define WC_NUM_WAYS    2
`define WC_LINE_WORDS  4
`define WC_TOTAL_WORDS 128

// 处理器请求操作编码
`define WC_OP_READ      2'b00
`define WC_OP_WRITE     2'b01
`define WC_OP_INV_ADDR  2'b10
`define WC_OP_FLUSH_ALL 2'b11

// 主控制器状态编码
`define WC_ST_IDLE        4'd0
`define WC_ST_LOOKUP      4'd1
`define WC_ST_WB_LOAD     4'd2
`define WC_ST_WB_REQ      4'd3
`define WC_ST_WB_WAIT     4'd4
`define WC_ST_REFILL_REQ  4'd5
`define WC_ST_REFILL_WAIT 4'd6
`define WC_ST_REFILL_DONE 4'd7
`define WC_ST_MAINT_INV   4'd8
`define WC_ST_FLUSH_SCAN  4'd9
`define WC_ST_FLUSH_NEXT  4'd10
`define WC_ST_ERR_RSP     4'd11

// 下级慢存握手超时默认拍数上限
`define WC_WATCHDOG_LIMIT 16'd64

// 写回忙碌窗口窥探读响应口径
//   堵窥：写回缓冲未排空完成前，窥探读不得交出成品数据字
//   窥中仍交命中：仅凭片上标记比对命中的当拍即交出数据字
`define WC_SNOOP_POLICY_STALL 1'b0
`define WC_SNOOP_POLICY_HIT   1'b1

// 编译期口径选择：由联检脚本依 configs/snoop_policy.cfg 注入
`ifdef WC_SNOOP_POLICY_IS_STALL
`define WC_SNOOP_POLICY_DEFAULT `WC_SNOOP_POLICY_STALL
`elsif WC_SNOOP_POLICY_IS_HIT
`define WC_SNOOP_POLICY_DEFAULT `WC_SNOOP_POLICY_HIT
`else
`define WC_SNOOP_POLICY_DEFAULT `WC_SNOOP_POLICY_STALL
`endif

`endif
