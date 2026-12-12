"""十三页观测工作台视图组装：严格输出结构化字段，杜绝原始数据直出。"""

from __future__ import annotations

from harness import log_parser, runner, synth_report


def _ensure_log(script_name: str, log_name: str, force_run: bool = False) -> tuple[bool, str]:
    existing = runner.read_run_log(log_name)
    if existing and not force_run:
        ok = ("SIM_PASS" in existing) or ("SYNTH_PASS" in existing)
        return ok, existing
    ok, _ = runner.run_script(script_name)
    # 只回读落盘日志：脚本标准输出会混入多档口径的旁证记录，不能当作单档账本。
    return ok, runner.read_run_log(log_name)


def _ensure_policy_log(script_name: str, log_name: str, force_run: bool = False) -> tuple[bool, str]:
    """窥探相关日志必须与当前口径一致，口径切换后重跑，避免旧账冒充新账。"""
    existing = runner.read_run_log(log_name)
    policy = runner.read_snoop_policy()
    fresh = existing and (f"policy={policy}" in existing) and ("SIM_PASS" in existing)
    if fresh and not force_run:
        return True, existing
    ok, _ = runner.run_script(script_name)
    return ok, runner.read_run_log(log_name)


def overview_view() -> dict:
    catalog_path = runner.SCENARIOS_DIR / "trace_catalog.txt"
    traces = [
        ln.strip()
        for ln in catalog_path.read_text(encoding="utf-8").splitlines()
        if ln.strip()
    ]
    profiles = runner.list_profiles()
    basic_log = runner.read_run_log("basic.log")
    synth_log = runner.read_run_log("synth.log")
    synth_info = synth_report.parse_synth_log(synth_log) if synth_log else None

    basic_ok = "SIM_PASS" in basic_log if basic_log else None
    synth_ok = synth_info["passed"] if synth_info else None

    return {
        "title": "缓存概貌",
        "subtitle": "二路组相联片上缓存控制器硬件规格与已装载验证轨迹总览",
        "status": "pass" if (basic_ok is not False and synth_ok is not False) else "fail",
        "metrics": [
            {"label": "缓存组织", "value": "16 组 × 2 路", "tone": "accent"},
            {"label": "单行字宽", "value": "4 字（16 字节）", "tone": "neutral"},
            {"label": "验证轨迹", "value": f"{len(traces)} 套", "tone": "neutral"},
            {"label": "架构方案", "value": f"{len(profiles)} 组", "tone": "neutral"},
            {
                "label": "最近综合",
                "value": "零锁存通过" if synth_ok else ("未运行" if synth_ok is None else "发现异常"),
                "tone": "ok" if synth_ok else ("neutral" if synth_ok is None else "bad"),
            },
        ],
        "highlights": [
            "地址空间采用十四位字地址：高八位作标记，中间四位选组号，低两位定位行内字偏移。",
            "写命中默认采用写回策略并置位脏标志，缺失淘汰脏行时先经四字写回缓冲落盘再回填。",
            "所有仿真激励均配套黄金参考主存，终局冲刷后逐字核对主存真值，并由综合净查把关零锁存器。",
        ],
        "table": {
            "headers": ["编号", "场景轨迹名称", "验证维度"],
            "rows": [
                [
                    f"{i:02d}",
                    name,
                    "查表与掩码" if i <= 6 else ("替换与写回" if i <= 9 else ("突发回填" if i <= 13 else ("维护与守望" if i <= 19 else "隔离与联检"))),
                ]
                for i, name in enumerate(traces, 1)
            ],
        },
        "secondary_table": {
            "headers": ["配置代号", "微架构方案名称", "行为说明"],
            "rows": [
                [p.get("code", p.get("dir", "")), p.get("name", ""), p.get("desc", "")]
                for p in profiles[:12]
            ],
        },
    }


def decode_view(addr_str: str = "0x000D") -> dict:
    cleaned = (addr_str or "0x000D").strip()
    try:
        addr_val = int(cleaned, 16) if cleaned.lower().startswith("0x") else int(cleaned, 10)
    except ValueError:
        addr_val = 0x000D
    addr_val &= 0x3FFF

    word_off = addr_val & 0x3
    set_idx = (addr_val >> 2) & 0xF
    tag_val = (addr_val >> 6) & 0xFF
    line_base = addr_val & 0x3FFC
    byte_addr = addr_val << 2

    sample_rows = runner.read_pipe_table(runner.SCENARIOS_DIR / "address_decode_samples.txt")

    return {
        "title": "地址分段",
        "subtitle": "十四位字地址实时切分为标记、组号与行内字位，并展示典型字节写掩码样本",
        "status": "pass",
        "query_addr": f"0x{addr_val:04X}",
        "metrics": [
            {"label": "输入字地址", "value": f"0x{addr_val:04X}", "tone": "accent"},
            {"label": "高八位标记", "value": f"0x{tag_val:02X}", "tone": "neutral"},
            {"label": "中间四位组号", "value": f"第 {set_idx} 组", "tone": "ok"},
            {"label": "低两位字偏移", "value": f"字位 {word_off}", "tone": "neutral"},
            {"label": "行对齐基址", "value": f"0x{line_base:04X}", "tone": "neutral"},
        ],
        "highlights": [
            f"字地址 0x{addr_val:04X} 对应字节地址 0x{byte_addr:04X}，落入第 {set_idx} 组的路零与路一并行比对标记 0x{tag_val:02X}。",
            f"整行包含 0x{line_base:04X} 至 0x{line_base + 3:04X} 共四个三十二位字，单次缺失回填按字位零到三顺序载入。",
            "四位字节写掩码按位控制三十二位字内的四个字节通道，未选中字节保持原行内容不变。",
        ],
        "table": {
            "headers": ["字地址", "标记", "组号", "行内字位", "操作", "字节掩码", "预期行为", "场景说明"],
            "rows": sample_rows,
        },
    }


def lookup_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_basic.sh", "basic.log", force_run=force_run)
    cases = log_parser.parse_tagged_lines(log, "CASE")
    summary = log_parser.parse_summary(log)

    rows = []
    for idx, c in enumerate(cases, 1):
        op_cn = log_parser.OP_LABELS.get(c.get("op", ""), c.get("op", ""))
        val = c.get("rdata") or c.get("wdata") or "—"
        extra = f"预期 {c['expect']}" if "expect" in c else f"掩码 {c.get('strb', '—')}"
        rows.append(
            [
                str(idx),
                op_cn,
                c.get("addr", ""),
                c.get("tag", ""),
                f"第 {c.get('set', '0')} 组",
                f"字位 {c.get('off', '0')}",
                "命中" if c.get("hit") == "1" else "缺失回填",
                val,
                extra,
            ]
        )

    return {
        "title": "双路命中",
        "subtitle": "冷启填充、同组双路并存、字节掩码局部写命中与终局黄金主存全量核对",
        "status": "pass" if ok else "fail",
        "metrics": [
            {"label": "验证结论", "value": "全部通过" if ok else "存在偏差", "tone": "ok" if ok else "bad"},
            {"label": "读命中次数", "value": summary.get("rd_hit", "0"), "tone": "accent"},
            {"label": "写命中次数", "value": summary.get("wr_hit", "0"), "tone": "neutral"},
            {"label": "缺失回填", "value": summary.get("miss", "0"), "tone": "neutral"},
            {"label": "双路重名告警", "value": summary.get("conflict", "0"), "tone": "ok" if summary.get("conflict", "0") == "0" else "bad"},
        ],
        "highlights": [
            "同组两路装入不同标记后互不淘汰，行内其余三个字偏移随后访问均直接命中。",
            "写命中按四位掩码精准改写局部字节并置脏，终局全片冲刷后慢存与黄金参考主存逐字一致。",
        ],
        "table": {
            "headers": ["序号", "操作", "字地址", "标记", "组号", "字偏移", "查表结果", "字数据", "核对说明"],
            "rows": rows,
        },
    }


def evict_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_evict.sh", "evict.log", force_run=force_run)
    snoop_ok, snoop_log = _ensure_policy_log("run_snoop.sh", "snoop_wb.log", force_run=force_run)
    ops = log_parser.parse_tagged_lines(log, "EVICT_OP")
    beats = log_parser.parse_tagged_lines(log, "WB_BEAT")
    summary = log_parser.parse_summary(log)
    plan_rows = runner.read_pipe_table(runner.SCENARIOS_DIR / "evict_plan.txt")
    policy_cn = runner.snoop_policy_label()

    busy_lamps = [
        s for s in log_parser.parse_tagged_lines(snoop_log, "SNOOP")
        if s.get("busy") == "1" and s.get("hit") == "1"
    ]
    sample_cn = {
        "same_way": "窥探同一路",
        "same_way_after_drain": "排空后放行",
        "same_set_neighbor": "同组邻路",
        "wb_end": "写回刚结束当拍",
        "idle_control": "写回空闲对照",
    }
    lamp_rows = [
        [
            sample_cn.get(s.get("sample", ""), s.get("sample", "")),
            s.get("addr", ""),
            "交字" if s.get("delivered") == "1" else "扣字",
            "映示" if s.get("lamp") == "1" else "熄灭",
        ]
        for s in busy_lamps
    ]

    op_rows = []
    for idx, o in enumerate(ops, 1):
        op_rows.append(
            [
                str(idx),
                log_parser.OP_LABELS.get(o.get("op", ""), o.get("op", "")),
                o.get("addr", ""),
                o.get("tag", ""),
                f"第 {o.get('set', '0')} 组",
                "命中" if o.get("hit") == "1" else "缺失触发替换",
                f"累计 {o.get('wb_cnt', '0')} 行",
            ]
        )

    beat_rows = [
        [str(i), b.get("addr", ""), b.get("tag", ""), f"第 {b.get('set', '0')} 组", f"字位 {b.get('off', '0')}", b.get("data", "")]
        for i, b in enumerate(beats, 1)
    ]

    return {
        "title": "替换写回",
        "subtitle": "同组四标记冲突淘汰最久未用路，区分脏行四字写回与干净行直接覆盖",
        "status": "pass" if ok else "fail",
        "metrics": [
            {"label": "验证结论", "value": "写回与主存一致" if ok else "核对未过", "tone": "ok" if ok else "bad"},
            {"label": "脏行写回次数", "value": summary.get("wb", "0"), "tone": "accent"},
            {"label": "写回总字拍数", "value": summary.get("wb_beats", "0"), "tone": "neutral"},
            {"label": "冲突缺失次数", "value": summary.get("miss", "0"), "tone": "neutral"},
            {"label": "窥探口径", "value": policy_cn, "tone": "ok" if snoop_ok else "bad"},
        ],
        "highlights": [
            "组二写入两个不同标记后再次读取路零，刷新最近使用位使路一成为下一次淘汰目标。",
            "淘汰脏路一时触发连续四拍写回下级慢存；淘汰干净路一时直接跳过写回进入回填。",
            "被写回的标记重新读回后数据仍等于改写后的新值，验证落盘与主存完全一致。",
            f"写回忙碌窗口期内的窥探读按{policy_cn}口径响应，忙碌指示灯与双路命中页实际交字同拍对齐。",
        ],
        "table": {
            "headers": ["序号", "操作", "字地址", "标记", "组号", "查表判定", "写回累计"],
            "rows": op_rows if op_rows else plan_rows,
        },
        "secondary_table": {
            "headers": ["写回拍次", "目标字地址", "原标记", "原组号", "行内字位", "写回数据"],
            "rows": beat_rows,
        },
        "tertiary_table": {
            "headers": ["窗口样本", "窥探地址", "成品字", "忙碌指示灯"],
            "rows": lamp_rows,
        },
    }


def refill_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_refill.sh", "refill.log", force_run=force_run)
    bursts = log_parser.parse_tagged_lines(log, "BURST")
    summary = log_parser.parse_summary(log)
    plan_rows = runner.read_pipe_table(runner.SCENARIOS_DIR / "refill_latency_cases.txt")

    rows = [
        [
            str(i),
            b.get("addr", ""),
            f"字位 {b.get('off', '0')}",
            f"{b.get('lat', '0')} 拍",
            f"{b.get('cycles', '0')} 拍",
            "命中" if b.get("hit") == "1" else "整行回填",
            b.get("rdata", ""),
        ]
        for i, b in enumerate(bursts, 1)
    ]

    return {
        "title": "慢存回填",
        "subtitle": "一拍至十拍可调延迟下级慢存握手与四字突发整行装载验证",
        "status": "pass" if ok else "fail",
        "metrics": [
            {"label": "验证结论", "value": "突发握手稳定" if ok else "握手异常", "tone": "ok" if ok else "bad"},
            {"label": "回填缺失次数", "value": summary.get("miss", "0"), "tone": "accent"},
            {"label": "同行立命次数", "value": summary.get("rd_hit", "0"), "tone": "ok"},
            {"label": "测试延迟档位", "value": "1 / 3 / 6 / 10 拍", "tone": "neutral"},
        ],
        "highlights": [
            "无论首次缺失请求落在行内字位零、一、二还是三，回填引擎均按四字完整装载该缓存行并精准返回目标字。",
            "在高延迟慢存握手期间，控制器保持地址与有效信号稳定直至确认到达，不丢拍、不串字。",
        ],
        "table": {
            "headers": ["序号", "目标地址", "行内字位", "慢存等待", "实测耗时", "结果", "返回数据"],
            "rows": rows,
        },
        "secondary_table": {
            "headers": ["档位名称", "慢存延迟", "首访字位", "测试地址", "校验要点"],
            "rows": plan_rows,
        },
    }


def maint_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_maint.sh", "maint.log", force_run=force_run)
    items = log_parser.parse_tagged_lines(log, "MAINT")
    summary = log_parser.parse_summary(log)

    rows = [
        [
            str(i),
            log_parser.OP_LABELS.get(m.get("op", ""), m.get("op", "")),
            m.get("addr", ""),
            "命中" if m.get("hit") == "1" else "未中/扫描",
            m.get("rdata", ""),
            f"{m.get('wb', '0')} 行",
            f"{m.get('maint', '0')} 次",
        ]
        for i, m in enumerate(items, 1)
    ]

    return {
        "title": "清行冲刷",
        "subtitle": "按地址精准失效清除与全片三十二行顺序扫描脏行落盘验证",
        "status": "pass" if ok else "fail",
        "metrics": [
            {"label": "验证结论", "value": "维护动作准确" if ok else "维护偏差", "tone": "ok" if ok else "bad"},
            {"label": "冲刷写回行数", "value": summary.get("wb", "0"), "tone": "accent"},
            {"label": "维护指令计数", "value": summary.get("maint", "0"), "tone": "neutral"},
            {"label": "重复冲刷冗余", "value": "0 行" if ok else "存在异常", "tone": "ok" if ok else "bad"},
        ],
        "highlights": [
            "按地址失效指令命中后立即清除对应路的有效位与脏位，后续读访问必须重新从慢存回填。",
            "全片冲刷遍历全部十六组共三十二行，只把有效且脏的行写回主存并清脏位，二次连续冲刷零多余写回。",
        ],
        "table": {
            "headers": ["序号", "操作", "字地址", "命中状态", "读回字", "累计写回", "累计维护"],
            "rows": rows,
        },
    }


def watchdog_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_watchdog.sh", "watchdog.log", force_run=force_run)
    events = log_parser.parse_tagged_lines(log, "WATCHDOG")
    summary = log_parser.parse_summary(log)
    mode_map = {"0": "正常慢存", "1": "总线错误应答", "2": "握手卡死超时"}

    rows = [
        [
            str(i),
            mode_map.get(e.get("mode", "0"), "未知"),
            e.get("addr", ""),
            "报错返回" if e.get("rsp_err") == "1" else "正常返回",
            "已锁存" if e.get("sticky") == "1" else "已清除",
            "超时触发" if e.get("timeout") == "1" else "未超时",
            e.get("rdata", ""),
        ]
        for i, e in enumerate(events, 1)
    ]

    return {
        "title": "总线守望",
        "subtitle": "下级慢存异常应答捕获、握手超时自动撤退与清除标志后恢复读写",
        "status": "pass" if ok else "fail",
        "metrics": [
            {"label": "验证结论", "value": "异常保护生效" if ok else "保护未过", "tone": "ok" if ok else "bad"},
            {"label": "累计捕获异常", "value": summary.get("err_count", "0"), "tone": "accent"},
            {"label": "终局粘性标志", "value": "已复位" if summary.get("sticky") == "0" else "置高", "tone": "ok" if summary.get("sticky") == "0" else "bad"},
            {"label": "超时保护上限", "value": "12 拍（测试档）", "tone": "neutral"},
        ],
        "highlights": [
            "当慢存返回总线错误应答时，控制器立刻中止本次回填，拉高应答异常位并锁存粘性故障标志。",
            "当慢存长期不就绪达到守望上限时，控制器自动撤退回空闲态避免死锁，清错复位后即可恢复正常读取。",
        ],
        "table": {
            "headers": ["序号", "注入模式", "目标地址", "应答状态", "粘性标志", "超时标志", "返回字"],
            "rows": rows,
        },
    }


def dual_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_dual.sh", "dual.log", force_run=force_run)
    dual_ok, dual_log = _ensure_policy_log("run_snoop_dual.sh", "snoop_dual.log", force_run=force_run)
    a_events = log_parser.parse_tagged_lines(log, "BANK_A")
    b_events = log_parser.parse_tagged_lines(log, "BANK_B")
    summary = log_parser.parse_summary(log)
    snoop_rows_raw = log_parser.parse_tagged_lines(dual_log, "DUAL_SNOOP")
    policy_cn = runner.snoop_policy_label()

    rows = []
    for idx, e in enumerate(a_events, 1):
        rows.append(["通道甲", str(idx), log_parser.OP_LABELS.get(e.get("op", ""), e.get("op", "")), e.get("addr", ""), "命中" if e.get("hit") == "1" else "缺失", e.get("rdata", "")])
    for idx, e in enumerate(b_events, 1):
        rows.append(["通道乙", str(idx), log_parser.OP_LABELS.get(e.get("op", ""), e.get("op", "")), e.get("addr", ""), "命中" if e.get("hit") == "1" else "缺失", e.get("rdata", "")])

    snoop_rows = []
    for d in snoop_rows_raw:
        snoop_rows.append(
            [
                "通道甲",
                "忙碌" if d.get("a_busy") == "1" else "空闲",
                "命中" if d.get("a_hit") == "1" else "未中",
                "交出成品字" if d.get("a_delivered") == "1" else "扣住未交",
                "映示扣字" if d.get("a_lamp") == "1" else "熄灭",
                d.get("a_data", ""),
            ]
        )
        snoop_rows.append(
            [
                "通道乙",
                "忙碌" if d.get("b_busy") == "1" else "空闲",
                "命中" if d.get("b_hit") == "1" else "未中",
                "交出成品字" if d.get("b_delivered") == "1" else "扣住未交",
                "映示扣字" if d.get("b_lamp") == "1" else "熄灭",
                d.get("b_data", ""),
            ]
        )

    final_ok = ok and dual_ok
    return {
        "title": "双核隔墙",
        "subtitle": "双通道并行访问相同组号与地址，校验标记、数据载荷与写回计数完全隔离",
        "status": "pass" if final_ok else "fail",
        "metrics": [
            {"label": "隔离结论", "value": "双通道零串扰" if ok else "发现串扰", "tone": "ok" if ok else "bad"},
            {"label": "通道甲缺失/写回", "value": f"{summary.get('a_miss', '0')} / {summary.get('a_wb', '0')}", "tone": "accent"},
            {"label": "通道乙缺失/写回", "value": f"{summary.get('b_miss', '0')} / {summary.get('b_wb', '0')}", "tone": "ok"},
            {"label": "邻核窥探会话", "value": "各记各账" if dual_ok else "存在串改", "tone": "ok" if dual_ok else "bad"},
            {"label": "窥探口径", "value": policy_cn, "tone": "neutral"},
        ],
        "highlights": [
            "通道甲与通道乙同时向组四地址 0x0010 写入不同数据，各自独立维护标记与脏位。",
            "通道甲随后连续写入同组新标记触发三路冲突写回，通道乙再次读出 0x0010 依旧直接命中且写回计数为零。",
            "隔墙页上的窥探读私有序列经双线程并行读取确认：甲忙碌扣字不牵累乙，乙空闲放行不映示堵灯。",
        ],
        "table": {
            "headers": ["通道", "步序", "操作", "字地址", "结果", "读出字"],
            "rows": rows,
        },
        "secondary_table": {
            "headers": ["窥探通道", "写回缓冲", "标记比对", "成品字", "忙碌指示灯", "交字结果"],
            "rows": snoop_rows,
        },
    }


def batch_view(force_run: bool = False) -> dict:
    suites = [
        ("基础读写与双路命中", "run_basic.sh", "basic.log"),
        ("冲突替换与脏行写回", "run_evict.sh", "evict.log"),
        ("多周期慢存回填突发", "run_refill.sh", "refill.log"),
        ("按址失效与全片冲刷", "run_maint.sh", "maint.log"),
        ("总线异常与超时守望", "run_watchdog.sh", "watchdog.log"),
        ("双通道并行隔离对照", "run_dual.sh", "dual.log"),
        ("写回忙碌期窥探口径", "run_snoop.sh", "snoop_wb.log"),
        ("邻核独立窥探会话", "run_snoop_dual.sh", "snoop_dual.log"),
    ]
    rows = []
    pass_cnt = 0
    for idx, (label, script, log_name) in enumerate(suites, 1):
        if script in ("run_snoop.sh", "run_snoop_dual.sh"):
            ok, log = _ensure_policy_log(script, log_name, force_run=force_run)
        else:
            ok, log = _ensure_log(script, log_name, force_run=force_run)
        if ok:
            pass_cnt += 1
        s = log_parser.parse_summary(log)
        detail = f"异常 {s.get('errors', '0')} 处" if s else ("通过" if ok else "未通过")
        rows.append([f"{idx:02d}", label, script, "通过" if ok else "未通过", detail])

    all_ok = pass_cnt == len(suites)
    policy_cn = runner.snoop_policy_label()
    return {
        "title": "成批轨检",
        "subtitle": "八套硬件激励成批核验结果汇总，任意单项失手即标红整批结论",
        "status": "pass" if all_ok else "fail",
        "metrics": [
            {"label": "整批结论", "value": "全套通过" if all_ok else "存在未过项", "tone": "ok" if all_ok else "bad"},
            {"label": "通过套数", "value": f"{pass_cnt} / {len(suites)}", "tone": "accent"},
            {"label": "黄金主存核对", "value": "一致" if all_ok else "待复核", "tone": "ok" if all_ok else "bad"},
            {"label": "窥探口径", "value": policy_cn, "tone": "neutral"},
        ],
        "highlights": [
            "成批轨检覆盖冷启查表、冲突写回、可调延迟突发、维护清行、总线守望、双通道隔离及写回忙碌期窥探口径八条主链。",
            "窥探两套激励分别核对四档忙碌窗口样本与邻核独立会话，同一口径贯穿始终。",
            "每次点击重新核验均会在容器内现场重新编译并执行全部八套硬件激励。",
        ],
        "table": {
            "headers": ["编号", "检验套件", "执行脚本", "状态", "摘要"],
            "rows": rows,
        },
    }


def waves_view(force_run: bool = False) -> dict:
    """时序采样页：写回忙碌窗口期窥探时序与基础读写时序合并采样。"""
    snoop_ok, snoop_log = _ensure_policy_log("run_snoop.sh", "snoop_wb.log", force_run=force_run)
    basic_ok, basic_log = _ensure_log("run_basic.sh", "basic.log", force_run=force_run)
    tracks, event_rows = log_parser.parse_wave_tracks(snoop_log, limit=48)
    if not tracks:
        tracks, event_rows = log_parser.parse_wave_tracks(basic_log, limit=48)
    ok = snoop_ok and basic_ok
    policy_cn = runner.snoop_policy_label()

    return {
        "title": "时序采样",
        "subtitle": "写回忙碌窗口期窥探读交字与堵字逐拍阶梯波形，含写回忙碌灯与成品字指示",
        "status": "pass" if (ok and bool(tracks)) else "fail",
        "metrics": [
            {"label": "当前口径", "value": policy_cn, "tone": "accent"},
            {"label": "采样拍数", "value": f"{len(tracks[0]['values']) if tracks else 0} 拍", "tone": "neutral"},
            {"label": "信号轨数", "value": f"{len(tracks)} 条", "tone": "neutral"},
            {"label": "状态跃迁点", "value": f"{len(event_rows)} 处", "tone": "neutral"},
            {"label": "波形来源", "value": "实时仿真采样", "tone": "ok" if ok else "bad"},
        ],
        "highlights": [
            "波形由真实仿真器按时钟上升沿逐拍采样：写回忙碌轨高企期间，堵窥口径下窥探交字轨必须保持低平，窥中仍交命中口径下则同拍拉高。",
            "堵窥扣字轨只映示真正被扣住的窥探读，写回空闲时两档口径都不点亮。",
            "下方状态跃迁明细过滤静止空拍，仅列出状态切换、请求发起、应答返回与慢存总线动作时刻。",
        ],
        "wave_tracks": tracks,
        "table": {
            "headers": ["节拍", "主状态机", "处理器请求", "控制器应答", "命中指示", "慢存总线", "命中路"],
            "rows": event_rows,
        },
    }


def synth_view(force_run: bool = False) -> dict:
    ok, log = _ensure_log("run_synth.sh", "synth.log", force_run=force_run)
    info = synth_report.parse_synth_log(log)
    final_ok = ok and info["passed"]

    return {
        "title": "综合净查",
        "subtitle": "对全部核心硬件模块执行逻辑综合，严格筛查隐含锁存器与组合环路",
        "status": "pass" if final_ok else "fail",
        "metrics": [
            {"label": "综合结论", "value": "零锁存通过" if final_ok else "综合未通过", "tone": "ok" if final_ok else "bad"},
            {"label": "隐含锁存器", "value": f"{info['latch_hits']} 个", "tone": "ok" if info["latch_hits"] == 0 else "bad"},
            {"label": "组合环路", "value": f"{info['loop_hits']} 处", "tone": "ok" if info["loop_hits"] == 0 else "bad"},
            {"label": "综合逻辑单元", "value": str(info["total_cells"]), "tone": "accent"},
            {"label": "触发器/存储块", "value": f"{info['ff_total']} / {info['mem_total']}", "tone": "neutral"},
        ],
        "highlights": [
            "综合流程涵盖层级检查、过程转换、状态机优化、片上存储映射与网表断言检验。",
            "只要出现任何隐含锁存器或组合环路，净查即刻给出未通过判定并阻断联检终评。",
        ],
        "table": {
            "headers": ["逻辑单元类型", "归属类别", "综合数量", "合规性"],
            "rows": info["rows"] if info["rows"] else [["尚未采集网表统计", "—", "0", "待运行"]],
        },
    }


def snoop_view(force_run: bool = False) -> dict:
    """写回忙碌期窥探读响应口径：四档样本四方归拢。"""
    ok, log = _ensure_policy_log("run_snoop.sh", "snoop_wb.log", force_run=force_run)
    other_log = runner.read_run_log("snoop_wb_other.log")
    policy = runner.read_snoop_policy()
    other_policy = "snoop_hit" if policy == "snoop_stall" else "snoop_stall"
    # 对照口径侧账必须恰好是另一档，缺账或残账都现场补齐两档，避免互斥判定空转。
    if (not other_log) or (f"policy={other_policy}" not in other_log) or ("SIM_PASS" not in other_log):
        ok, _ = runner.run_script("run_snoop.sh")
        log = runner.read_run_log("snoop_wb.log")
        other_log = runner.read_run_log("snoop_wb_other.log")
    dual_ok, dual_log = _ensure_policy_log("run_snoop_dual.sh", "snoop_dual.log", force_run=force_run)

    policy_cn = runner.snoop_policy_label(policy)
    samples = log_parser.parse_tagged_lines(log, "SNOOP")
    dual = log_parser.parse_tagged_lines(dual_log, "DUAL_SNOOP")

    name_cn = {
        "same_way": "窥探同一路",
        "same_way_after_drain": "排空后放行",
        "same_set_neighbor": "同组邻路",
        "wb_end": "写回刚结束当拍",
        "idle_control": "写回空闲对照",
    }

    rows = []
    for s in samples:
        delivered = s.get("delivered") == "1"
        busy = s.get("busy") == "1"
        sample = s.get("sample", "")
        golden_delivered = s.get("golden_delivered") == "1"
        if not delivered:
            # 扣字时黄金段同样不得声称交字，数据字无需比较。
            agree = not golden_delivered
        else:
            agree = golden_delivered and s.get("golden_data") == s.get("rdata")
        rows.append(
            [
                name_cn.get(sample, sample),
                s.get("addr", ""),
                "忙碌窗口内" if busy else "窗口外",
                "命中" if s.get("hit") == "1" else "未中",
                "交出成品字" if delivered else "扣住未交",
                "映示扣字" if s.get("lamp") == "1" else "熄灭",
                "一致" if agree else "待复核",
            ]
        )

    cur_win = "0"
    oth_win = "0"
    for line in (log or "").splitlines():
        if line.startswith("SUMMARY") and "delivered_in_window=" in line:
            cur_win = line.split("delivered_in_window=", 1)[1].split()[0]
    for line in (other_log or "").splitlines():
        if line.startswith("SUMMARY") and "delivered_in_window=" in line:
            oth_win = line.split("delivered_in_window=", 1)[1].split()[0]

    dual_rows = []
    for d in dual:
        dual_rows.append(
            [
                "通道甲",
                "忙碌" if d.get("a_busy") == "1" else "空闲",
                "命中" if d.get("a_hit") == "1" else "未中",
                "交出成品字" if d.get("a_delivered") == "1" else "扣住未交",
                "映示扣字" if d.get("a_lamp") == "1" else "熄灭",
                d.get("a_data", ""),
            ]
        )
        dual_rows.append(
            [
                "通道乙",
                "忙碌" if d.get("b_busy") == "1" else "空闲",
                "命中" if d.get("b_hit") == "1" else "未中",
                "交出成品字" if d.get("b_delivered") == "1" else "扣住未交",
                "映示扣字" if d.get("b_lamp") == "1" else "熄灭",
                d.get("b_data", ""),
            ]
        )

    mutual = (cur_win == "0") != (oth_win == "0")
    # 交字档位必须紧跟所选口径：堵窥口径窗口期应零交字，窥中仍交命中口径应逐笔交字。
    expect_win_delivery = policy == "snoop_hit"
    win_consistent = (cur_win != "0") == expect_win_delivery
    all_ok = ok and dual_ok and mutual and win_consistent

    return {
        "title": "窥探口径",
        "subtitle": "写回缓冲忙碌窗口期内窥探读究竟堵窥等待还是窥中仍交命中，四方归拢核对",
        "status": "pass" if all_ok else "fail",
        "metrics": [
            {"label": "当前口径", "value": policy_cn, "tone": "accent"},
            {"label": "窗口期交字", "value": f"{cur_win} 笔", "tone": "ok" if win_consistent else "bad"},
            {"label": "对照口径交字", "value": f"{oth_win} 笔", "tone": "ok" if (oth_win != "0") != expect_win_delivery else "bad"},
            {"label": "两档互斥", "value": "成立" if mutual else "未成立", "tone": "ok" if mutual else "bad"},
            {"label": "邻核会话", "value": "零串改" if dual_ok else "存在串改", "tone": "ok" if dual_ok else "bad"},
        ],
        "highlights": [
            f"当前口径为{policy_cn}：写回忙碌窗口期内是否交出成品数据字由该口径唯一决定。",
            "双路命中页有无交字、忙碌指示灯明灭、黄金主存对读三方必须同拍一致，不得各说各话。",
            "同路与同组邻路两份样本在切换口径后结论互换，空闲对照两档口径均保持绿字放行。",
        ],
        "table": {
            "headers": ["样本档位", "窥探地址", "忙碌窗口", "标记比对", "成品字", "忙碌指示灯", "四方一致"],
            "rows": rows,
        },
        "secondary_table": {
            "headers": ["通道", "写回缓冲", "标记比对", "成品字", "忙碌指示灯", "交字结果"],
            "rows": dual_rows,
        },
    }


def verdict_view(force_run: bool = False) -> dict:
    if force_run:
        all_ok, _ = runner.run_script("run_verify_all.sh")
    else:
        all_ok = None

    batch = batch_view(force_run=False)
    synth = synth_view(force_run=False)
    snoop = snoop_view(force_run=False)
    prof_ok, _ = runner.run_script("check_profiles.sh")

    batch_ok = batch["status"] == "pass"
    synth_ok = synth["status"] == "pass"
    snoop_ok = snoop["status"] == "pass"
    final_ok = batch_ok and synth_ok and snoop_ok and prof_ok and (all_ok is not False)

    policy_cn = runner.snoop_policy_label()
    rows = [
        ["01", "八套黄金主存仿真激励", "覆盖读写、替换、突发回填、维护、守望、双通道隔离与窥探口径", "通过" if batch_ok else "未通过"],
        ["02", "可综合零锁存器净查", "全核心模块层级综合，零隐含锁存器且零组合环路", "通过" if synth_ok else "未通过"],
        ["03", "微架构配置方案完整性", "二十四组架构方案目录与基线配置齐备", "通过" if prof_ok else "未通过"],
        ["04", "窥探口径与时序采样", f"四档忙碌窗口样本按{policy_cn}口径四方归拢，邻核会话零串改", "通过" if snoop_ok else "未通过"],
    ]

    return {
        "title": "联检终评",
        "subtitle": "同步验证波形仿真、黄金主存一致性与综合零锁存三项硬指标，并锁定所选窥探口径",
        "status": "pass" if final_ok else "fail",
        "metrics": [
            {"label": "终评结论", "value": "全项达标" if final_ok else "尚有缺口", "tone": "ok" if final_ok else "bad"},
            {"label": "仿真检验", "value": "8/8 通过" if batch_ok else "未全过", "tone": "ok" if batch_ok else "bad"},
            {"label": "综合净查", "value": "零锁存" if synth_ok else "未通过", "tone": "ok" if synth_ok else "bad"},
            {"label": "窥探口径", "value": policy_cn, "tone": "ok" if snoop_ok else "bad"},
        ],
        "highlights": [
            "联检终评同时要求全部仿真激励通过、黄金主存零误差、逻辑综合零锁存器、配置目录完整且窥探口径自洽，缺一不可。",
            f"当前认定口径为{policy_cn}，时序采样与综合净查两道门禁各自独立过关后才进入终评。",
            "点击上方“一键全量联检”可现场重跑全套仿真与综合流程并刷新所有页面数据。",
        ],
        "table": {
            "headers": ["编号", "验收项目", "检验标准", "终评结论"],
            "rows": rows,
        },
    }
