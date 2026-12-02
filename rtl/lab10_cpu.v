`timescale 1ns / 1ps
`default_nettype none

module pl_regfile(
    input  wire        clk,
    input  wire        we,
    input  wire [4:0]  waddr,
    input  wire [31:0] wdata,
    input  wire [4:0]  raddr1,
    input  wire [4:0]  raddr2,
    output wire [31:0] rdata1,
    output wire [31:0] rdata2
);
    reg [31:0] regs [31:0];
    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1) regs[i] = 32'b0;
    end
    assign rdata1 = (raddr1 == 5'd0) ? 32'b0 : regs[raddr1];
    assign rdata2 = (raddr2 == 5'd0) ? 32'b0 : regs[raddr2];
    always @(posedge clk) begin
        if (we && (waddr != 5'd0)) regs[waddr] <= wdata;
    end
endmodule

module pl_alu(
    input  wire [31:0] A,
    input  wire [31:0] B,
    input  wire [3:0]  ALUctr,
    output reg  [31:0] F,
    output wire        Zero,
    output wire        Less
);
    wire signed [31:0] sa = A;
    wire signed [31:0] sb = B;
    always @(*) begin
        case (ALUctr)
            4'b0000: F = A + B;
            4'b0001: F = A << B[4:0];
            4'b0010: F = (sa < sb) ? 32'd1 : 32'd0;
            4'b0011: F = B;
            4'b0100: F = A ^ B;
            4'b0101: F = A >> B[4:0];
            4'b0110: F = A | B;
            4'b0111: F = A & B;
            4'b1000: F = A - B;
            4'b1010: F = (A < B) ? 32'd1 : 32'd0;
            4'b1101: F = $signed(A) >>> B[4:0];
            default: F = A + B;
        endcase
    end
    assign Zero = (A == B);
    assign Less = (ALUctr == 4'b1010) ? (A < B) : (sa < sb);
endmodule

module pl_decoder(
    input  wire [31:0] instr,
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,
    output wire [2:0]  extop,
    output wire [9:0]  ex_ctrl,
    output wire [3:0]  mem_ctrl,
    output wire [1:0]  wb_ctrl
);
    wire [6:0] opcode = instr[6:0];
    wire [2:0] func3  = instr[14:12];
    wire [6:0] func7  = instr[31:25];

    reg [2:0] extop_r;
    reg [2:0] branch_r;
    reg [3:0] aluctr_r;
    reg [1:0] alubsrc_r;
    reg       aluasrc_r;
    reg [2:0] memop_r;
    reg       memwr_r;
    reg       memtoreg_r;
    reg       regwr_r;

    assign rs1 = instr[19:15];
    assign rs2 = instr[24:20];
    assign rd  = instr[11:7];

    always @(*) begin
        extop_r    = 3'b000;
        branch_r   = 3'b000;
        aluctr_r   = 4'b0000;
        alubsrc_r  = 2'b00;
        aluasrc_r  = 1'b0;
        memop_r    = 3'b000;
        memwr_r    = 1'b0;
        memtoreg_r = 1'b0;
        regwr_r    = 1'b0;
        case (opcode)
            7'b0110111: begin
                extop_r = 3'b001; regwr_r = 1'b1; alubsrc_r = 2'b01; aluctr_r = 4'b0011;
            end
            7'b0010111: begin
                extop_r = 3'b001; regwr_r = 1'b1; aluasrc_r = 1'b1; alubsrc_r = 2'b01;
            end
            7'b1101111: begin
                extop_r = 3'b100; regwr_r = 1'b1; branch_r = 3'b001;
                aluasrc_r = 1'b1; alubsrc_r = 2'b10;
            end
            7'b1100111: begin
                extop_r = 3'b000; regwr_r = 1'b1; branch_r = 3'b010;
                aluasrc_r = 1'b1; alubsrc_r = 2'b10;
            end
            7'b1100011: begin
                extop_r = 3'b011;
                aluctr_r = (func3 == 3'b110 || func3 == 3'b111) ? 4'b1010 : 4'b0010;
                case (func3)
                    3'b000: branch_r = 3'b100;
                    3'b001: branch_r = 3'b101;
                    3'b100: branch_r = 3'b110;
                    3'b101: branch_r = 3'b111;
                    3'b110: branch_r = 3'b110;
                    3'b111: branch_r = 3'b111;
                    default: branch_r = 3'b000;
                endcase
            end
            7'b0000011: begin
                extop_r = 3'b000; regwr_r = 1'b1; memtoreg_r = 1'b1;
                alubsrc_r = 2'b01; memop_r = func3;
            end
            7'b0100011: begin
                extop_r = 3'b010; memwr_r = 1'b1; alubsrc_r = 2'b01; memop_r = func3;
            end
            7'b0010011: begin
                extop_r = 3'b000; regwr_r = 1'b1; alubsrc_r = 2'b01;
                case (func3)
                    3'b000: aluctr_r = 4'b0000;
                    3'b010: aluctr_r = 4'b0010;
                    3'b011: aluctr_r = 4'b1010;
                    3'b100: aluctr_r = 4'b0100;
                    3'b110: aluctr_r = 4'b0110;
                    3'b111: aluctr_r = 4'b0111;
                    3'b001: aluctr_r = 4'b0001;
                    3'b101: aluctr_r = func7[5] ? 4'b1101 : 4'b0101;
                    default: aluctr_r = 4'b0000;
                endcase
            end
            7'b0110011: begin
                regwr_r = 1'b1; alubsrc_r = 2'b00;
                case (func3)
                    3'b000: aluctr_r = func7[5] ? 4'b1000 : 4'b0000;
                    3'b001: aluctr_r = 4'b0001;
                    3'b010: aluctr_r = 4'b0010;
                    3'b011: aluctr_r = 4'b1010;
                    3'b100: aluctr_r = 4'b0100;
                    3'b101: aluctr_r = func7[5] ? 4'b1101 : 4'b0101;
                    3'b110: aluctr_r = 4'b0110;
                    3'b111: aluctr_r = 4'b0111;
                    default: aluctr_r = 4'b0000;
                endcase
            end
            default: begin
                extop_r = 3'b000; branch_r = 3'b000; aluctr_r = 4'b0000;
                alubsrc_r = 2'b00; aluasrc_r = 1'b0; memop_r = 3'b000;
                memwr_r = 1'b0; memtoreg_r = 1'b0; regwr_r = 1'b0;
            end
        endcase
    end

    assign extop    = extop_r;
    assign ex_ctrl  = {branch_r, aluctr_r, alubsrc_r, aluasrc_r};
    assign mem_ctrl = {memop_r, memwr_r};
    assign wb_ctrl  = {memtoreg_r, regwr_r};
endmodule

module pl_imm_gen(
    input  wire [31:0] instr,
    input  wire [2:0]  extop,
    output reg  [31:0] imm
);
    always @(*) begin
        case (extop)
            3'b000: imm = {{20{instr[31]}}, instr[31:20]};
            3'b001: imm = {instr[31:12], 12'b0};
            3'b010: imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            3'b011: imm = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};
            3'b100: imm = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0};
            default: imm = 32'b0;
        endcase
    end
endmodule

module pl_brancher(
    input  wire [2:0] Branch,
    input  wire       Zero,
    input  wire       Less,
    output wire       pcsrc,
    output wire       pcbsrc
);
    assign pcsrc = (Branch == 3'b001) || (Branch == 3'b010) ||
                   (Branch == 3'b100 && Zero) ||
                   (Branch == 3'b101 && !Zero) ||
                   (Branch == 3'b110 && Less) ||
                   (Branch == 3'b111 && !Less);
    assign pcbsrc = (Branch == 3'b010);
endmodule

module rv32ip #(
    parameter IRQ_VECTOR = 32'h0000_1F00
) (
    input  wire        clock,
    input  wire        reset,
    input  wire        ce,
    input  wire        irq,
    output wire [31:0] imemaddr,
    input  wire [31:0] imemdataout,
    output wire        imemclk,
    output wire [31:0] dmemaddr,
    input  wire [31:0] dmemdataout,
    output wire [31:0] dmemdatain,
    output wire        dmemrdclk,
    output wire        dmemwrclk,
    output wire [2:0]  dmemop,
    output wire        dmemwe,
    output wire        dmemre,      // v4: MEM 级是 load（= memtoreg），给 MMIO 用
    output wire        stall_o,     // v4: 停顿拍（纯组合输出，给 MMIO 判"同一拍"）
    output wire        mem_valid,   // v4: MEM 级正在执行有效指令（ce && !stall）
    output wire [31:0] dbgdata
);
    reg  [31:0] pc;
    reg  [31:0] irq_mepc;
    reg         irq_active;
    reg         id_valid;
    wire [31:0] nextpc;
    wire [31:0] imem_instr;

    reg  [31:0] id_pc;
    reg  [31:0] instr;
    wire [31:0] id_imm;
    wire [31:0] id_rs1_data;
    wire [31:0] id_rs2_data;
    wire [4:0]  id_rs1;
    wire [4:0]  id_rs2;
    wire [4:0]  id_rd;
    wire [2:0]  id_extop;
    wire [9:0]  id_ex_ctrl;
    wire [3:0]  id_mem_ctrl;
    wire [1:0]  id_wb_ctrl;

    reg  [31:0] ex_pc;
    reg  [31:0] ex_imm;
    reg  [31:0] ex_rs1_data;
    reg  [31:0] ex_rs2_data;
    reg  [4:0]  ex_rs1;
    reg  [4:0]  ex_rs2;
    reg  [4:0]  ex_rd;
    reg  [9:0]  ex_ctrl;
    reg  [3:0]  ex_mem_ctrl;
    reg  [1:0]  ex_wb_ctrl;

    reg  [31:0] mem_alu_result;
    reg  [31:0] mem_store_data;
    reg  [4:0]  mem_rd;
    reg  [3:0]  mem_ctrl;
    reg  [1:0]  mem_wb_ctrl;

    reg  [31:0] wb_alu_result;
    reg  [31:0] wb_mem_out;
    reg  [4:0]  wb_rd;
    reg  [1:0]  wb_ctrl;

    wire [31:0] wb_wdata;
    wire        wb_we;

    wire [2:0]  ex_branch;
    wire [3:0]  ex_aluctr;
    wire [1:0]  ex_alubsrc;
    wire        ex_aluasrc;

    wire [31:0] alu_a;
    wire [31:0] alu_b;
    wire [31:0] alu_f;
    wire        alu_zero;
    wire        alu_less;

    wire        pcsrc;
    wire        pcbsrc;
    wire [31:0] branch_target;

    wire [1:0]  fwd1;
    wire [1:0]  fwd2;
    wire [31:0] ex_rs1_fwd;
    wire [31:0] ex_rs2_fwd;
    wire [31:0] mem_fwd;
    wire        mem_we;
    wire        load_use;
    wire        ex_is_load;

    assign imem_instr = imemdataout;
    assign nextpc   = pc + 32'd4;
    assign wb_wdata = wb_ctrl[1] ? wb_mem_out : wb_alu_result;

    // v4：ID 级旁路（WB 写回后移一拍，ID 读寄存器需要拿到刚写回的值）
    wire [31:0] id_rs1_fwd = (wb_we && (wb_rd != 5'd0) && (wb_rd == id_rs1))
                             ? wb_wdata : id_rs1_data;
    wire [31:0] id_rs2_fwd = (wb_we && (wb_rd != 5'd0) && (wb_rd == id_rs2))
                             ? wb_wdata : id_rs2_data;
    assign wb_we    = wb_ctrl[0];

    wire stall;   // 提前声明（regfile 实例在下面）

    // 简化中断机制：固定向量 + 单级返回地址，不支持嵌套。
    // mret 使用标准编码 0x30200073，但不实现其它特权 CSR 指令。
    wire mret_id   = id_valid && (instr == 32'h3020_0073);
    wire mret_take = ce && !stall && !pcsrc && irq_active && mret_id;
    wire irq_take  = ce && !stall && !pcsrc && !mret_take && irq && !irq_active;

    assign ex_branch = ex_ctrl[9:7];
    assign ex_aluctr = ex_ctrl[6:3];
    assign ex_alubsrc = ex_ctrl[2:1];
    assign ex_aluasrc = ex_ctrl[0];

    assign mem_we      = mem_wb_ctrl[0];
    assign mem_fwd     = mem_wb_ctrl[1] ? dmemdataout : mem_alu_result;
    assign ex_is_load  = ex_wb_ctrl[1] && !ex_mem_ctrl[0];
    assign load_use    = ex_is_load && (ex_rd != 5'd0) && (ex_rd == id_rs1);

    assign fwd1 = (mem_we && (mem_rd != 5'd0) && (mem_rd == ex_rs1)) ? 2'b01 :
                  (wb_we  && (wb_rd  != 5'd0) && (wb_rd  == ex_rs1)) ? 2'b10 : 2'b00;
    assign fwd2 = (mem_we && (mem_rd != 5'd0) && (mem_rd == ex_rs2)) ? 2'b01 :
                  (wb_we  && (wb_rd  != 5'd0) && (wb_rd  == ex_rs2)) ? 2'b10 : 2'b00;
    assign ex_rs1_fwd = (fwd1 == 2'b01) ? mem_fwd :
                        (fwd1 == 2'b10) ? wb_wdata : ex_rs1_data;
    assign ex_rs2_fwd = (fwd2 == 2'b01) ? mem_fwd :
                        (fwd2 == 2'b10) ? wb_wdata : ex_rs2_data;

    assign alu_a = ex_aluasrc ? ex_pc : ex_rs1_fwd;
    assign alu_b = (ex_alubsrc == 2'b00) ? ex_rs2_fwd :
                   (ex_alubsrc == 2'b01) ? ex_imm : 32'd4;

    assign branch_target = ex_imm + (pcbsrc ? ex_rs1_fwd : ex_pc);

    pl_alu thealu(
        .A(alu_a), .B(alu_b), .ALUctr(ex_aluctr),
        .F(alu_f), .Zero(alu_zero), .Less(alu_less)
    );

    pl_brancher thebrancher(
        .Branch(ex_branch), .Zero(alu_zero), .Less(alu_less),
        .pcsrc(pcsrc), .pcbsrc(pcbsrc)
    );

    pl_decoder thedecoder(
        .instr(instr), .rs1(id_rs1), .rs2(id_rs2), .rd(id_rd),
        .extop(id_extop), .ex_ctrl(id_ex_ctrl),
        .mem_ctrl(id_mem_ctrl), .wb_ctrl(id_wb_ctrl)
    );

    pl_imm_gen theimm(
        .instr(instr), .extop(id_extop), .imm(id_imm)
    );

    pl_regfile myregfile(
        .clk(clock), .we(wb_we && ce && !stall), .waddr(wb_rd), .wdata(wb_wdata),
        .raddr1(id_rs1), .raddr2(id_rs2),
        .rdata1(id_rs1_data), .rdata2(id_rs2_data)
    );

    reg        stall_r;

    always @(posedge clock or posedge reset) begin
        if (reset) stall_r <= 1'b0;
        else if (ce) stall_r <= load_use;
    end

    assign stall = load_use & ~stall_r;
    assign mem_valid = ce && !stall;

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            pc <= 32'b0;
        end else if (irq_take) begin
            pc <= IRQ_VECTOR;
        end else if (ce && !stall) begin
            pc <= mret_take ? irq_mepc : (pcsrc ? branch_target : nextpc);
        end
    end

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            irq_mepc  <= 32'b0;
            irq_active <= 1'b0;
        end else if (irq_take) begin
            // EX/MEM 中更老的指令继续完成；ID 指令被冲刷，返回后重新执行。
            irq_mepc  <= id_valid ? id_pc : pc;
            irq_active <= 1'b1;
        end else if (mret_take) begin
            irq_active <= 1'b0;
        end
    end


    always @(posedge clock or posedge reset) begin
        if (reset) begin
            id_pc    <= 32'b0;
            instr    <= 32'b0;
            id_valid <= 1'b0;
        end else if (ce && !stall) begin
            if (pcsrc || irq_take || mret_take) begin
                id_pc    <= 32'b0;
                instr    <= 32'b0;
                id_valid <= 1'b0;
            end else begin
                id_pc    <= pc;
                instr    <= imem_instr;
                id_valid <= 1'b1;
            end
        end
    end

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            ex_pc       <= 32'b0;
            ex_imm      <= 32'b0;
            ex_rs1_data <= 32'b0;
            ex_rs2_data <= 32'b0;
            ex_rs1      <= 5'b0;
            ex_rs2      <= 5'b0;
            ex_rd       <= 5'b0;
            ex_ctrl     <= 10'b0;
            ex_mem_ctrl <= 4'b0;
            ex_wb_ctrl  <= 2'b0;
        end else if (ce && (pcsrc || irq_take || mret_take)) begin
            ex_pc       <= 32'b0;
            ex_imm      <= 32'b0;
            ex_rs1_data <= 32'b0;
            ex_rs2_data <= 32'b0;
            ex_rs1      <= 5'b0;
            ex_rs2      <= 5'b0;
            ex_rd       <= 5'b0;
            ex_ctrl     <= 10'b0;
            ex_mem_ctrl <= 4'b0;
            ex_wb_ctrl  <= 2'b0;
        end else if (ce && !stall) begin
            ex_pc       <= id_pc;
            ex_imm      <= id_imm;
            ex_rs1_data <= id_rs1_fwd;
            ex_rs2_data <= id_rs2_fwd;
            ex_rs1      <= id_rs1;
            ex_rs2      <= id_rs2;
            ex_rd       <= id_rd;
            ex_ctrl     <= id_valid ? id_ex_ctrl  : 10'b0;
            ex_mem_ctrl <= id_valid ? id_mem_ctrl : 4'b0;
            ex_wb_ctrl  <= id_valid ? id_wb_ctrl  : 2'b0;
        end
    end

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            mem_alu_result <= 32'b0;
            mem_store_data <= 32'b0;
            mem_rd         <= 5'b0;
            mem_ctrl       <= 4'b0;
            mem_wb_ctrl    <= 2'b0;
        // v4 修 bug：stall 时 MEM 级也必须冻结，否则同一条 load/store 会在 MEM
        // 执行两次（MMIO 读两次 / FIFO pop 两次 / 写字符入队两次）
        end else if (ce && !stall) begin
            mem_alu_result <= alu_f;
            mem_store_data <= ex_rs2_fwd;
            mem_rd         <= ex_rd;
            mem_ctrl       <= ex_mem_ctrl;
            mem_wb_ctrl    <= ex_wb_ctrl;
        end
    end

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            wb_alu_result <= 32'b0;
            wb_mem_out    <= 32'b0;
            wb_rd         <= 5'b0;
            wb_ctrl       <= 2'b0;
        end else if (ce && !stall) begin
            wb_alu_result <= mem_alu_result;
            wb_mem_out    <= dmemdataout;
            wb_rd         <= mem_rd;
            wb_ctrl       <= mem_wb_ctrl;
        end
    end

    assign imemaddr  = pc;
    assign imemclk   = clock;
    assign dmemaddr  = mem_alu_result;
    assign dmemdatain = mem_store_data;
    assign dmemrdclk = ~clock;
    assign dmemwrclk = ~clock;
    assign dmemop    = mem_ctrl[3:1];
    assign dmemwe    = mem_ctrl[0];
    assign dmemre    = mem_wb_ctrl[1];   // memtoreg 只在 load 时置位
    assign stall_o   = stall;
    assign dbgdata   = pc;
endmodule

`default_nettype wire
