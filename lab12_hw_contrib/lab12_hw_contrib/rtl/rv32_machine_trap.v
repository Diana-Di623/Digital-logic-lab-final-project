`timescale 1ns / 1ps
`default_nettype none

// Direct M-mode trap vector, with the team's existing IRQ boot defaults.
module rv32_machine_trap (
    input wire clk, rst, advance, branch_taken, timer_irq,
    input wire [31:0] system_instr, rs1_data, ex_pc, resume_pc,
    output reg [31:0] csr_result,
    output wire redirect,
    output wire [31:0] target
);
    reg mie_global, mpie, mtie;
    reg [31:0] mtvec, mscratch, mepc, mcause;
    wire [11:0] csr_addr = system_instr[31:20];
    wire [1:0] csr_op = system_instr[13:12];
    wire [31:0] operand = system_instr[14] ? {27'd0, system_instr[19:15]} : rs1_data;
    wire csr_write = csr_op == 2'b01 ||
                     (csr_op != 0 && system_instr[19:15] != 0);
    wire [31:0] csr_value = csr_op == 2'b01 ? operand :
                           csr_op == 2'b10 ? csr_result | operand : csr_result & ~operand;

    wire ecall = system_instr == 32'h0000_0073;
    wire ebreak = system_instr == 32'h0010_0073;
    wire mret = system_instr == 32'h3020_0073;
    wire take_irq = advance && !branch_taken && system_instr == 0 && timer_irq &&
                    mie_global && mtie;
    wire take_exception = advance && (ecall || ebreak);
    wire return_from_trap = advance && mret;
    assign redirect = take_exception || take_irq || return_from_trap;
    assign target = return_from_trap ? mepc : mtvec;

    always @(*) begin
        case (csr_addr)
            12'h300: csr_result = {19'd0, 2'b11, 3'd0, mpie, 3'd0, mie_global, 3'd0};
            12'h304: csr_result = {24'd0, mtie, 7'd0};
            12'h305: csr_result = mtvec;
            12'h340: csr_result = mscratch;
            12'h341: csr_result = mepc;
            12'h342: csr_result = mcause;
            12'h344: csr_result = {24'd0, timer_irq, 7'd0};
            default: csr_result = 0;
        endcase
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mie_global <= 1;
            mpie <= 1;
            mtie <= 1;
            mtvec <= 32'h0000_1FC0;
            mscratch <= 0;
            mepc <= 0;
            mcause <= 0;
        end else if (take_exception || take_irq) begin
            mepc <= take_irq ? resume_pc : ex_pc;
            mcause <= take_irq ? 32'h8000_0007 : ebreak ? 32'd3 : 32'd11;
            mpie <= mie_global;
            mie_global <= 0;
        end else if (return_from_trap) begin
            mie_global <= mpie;
            mpie <= 1;
        end else if (advance && csr_write) begin
            case (csr_addr)
                12'h300: begin
                    mie_global <= csr_value[3];
                    mpie <= csr_value[7];
                end
                12'h304: mtie <= csr_value[7];
                12'h305: mtvec <= {csr_value[31:2], 2'b00};
                12'h340: mscratch <= csr_value;
                12'h341: mepc <= {csr_value[31:2], 2'b00};
                12'h342: mcause <= csr_value;
                default: ;
            endcase
        end
    end
endmodule
`default_nettype wire
