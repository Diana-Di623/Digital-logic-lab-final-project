`timescale 1ns/1ps
module axi_lite_tb;
    reg clk = 0;
    reg rst = 1;
    always #5 clk = !clk;

    reg req = 0, req_write = 0, retire = 0;
    reg [31:0] req_addr = 0, req_data = 0;
    reg [3:0] req_strb = 0;
    wire done;
    wire [31:0] cpu_rdata;
    wire [1:0] cpu_resp;

    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [2:0] awprot, arprot;
    wire [3:0] wstrb;
    wire [1:0] bresp, rresp;
    wire awvalid, awready, wvalid, wready, bvalid, bready;
    wire arvalid, arready, rvalid, rready;
    reg allow_aw = 0, allow_w = 0, allow_b = 0;
    reg allow_ar = 0, allow_r = 0;

    axi_lite_master master (
        .clk(clk), .rst(rst),
        .req(req), .req_write(req_write), .req_addr(req_addr),
        .req_data(req_data), .req_strb(req_strb), .retire(retire),
        .done(done), .read_data(cpu_rdata), .response(cpu_resp),
        .m_awaddr(awaddr), .m_awprot(awprot), .m_awvalid(awvalid), .m_awready(awready && allow_aw),
        .m_wdata(wdata), .m_wstrb(wstrb), .m_wvalid(wvalid), .m_wready(wready && allow_w),
        .m_bresp(bresp), .m_bvalid(bvalid && allow_b), .m_bready(bready),
        .m_araddr(araddr), .m_arprot(arprot), .m_arvalid(arvalid), .m_arready(arready && allow_ar),
        .m_rdata(rdata), .m_rresp(rresp), .m_rvalid(rvalid && allow_r), .m_rready(rready)
    );

    wire [31:0] wr_addr, wr_data, rd_addr;
    wire [3:0] wr_strb;
    wire wr_commit, rd_commit;
    reg [31:0] storage = 32'h01234567;
    integer writes = 0, reads = 0;
    integer lane;

    axi_lite_regs slave (
        .clk(clk), .rst(rst),
        .s_awaddr(awaddr), .s_awprot(awprot), .s_awvalid(awvalid && allow_aw), .s_awready(awready),
        .s_wdata(wdata), .s_wstrb(wstrb), .s_wvalid(wvalid && allow_w), .s_wready(wready),
        .s_bresp(bresp), .s_bvalid(bvalid), .s_bready(bready && allow_b),
        .s_araddr(araddr), .s_arprot(arprot), .s_arvalid(arvalid && allow_ar), .s_arready(arready),
        .s_rdata(rdata), .s_rresp(rresp), .s_rvalid(rvalid), .s_rready(rready && allow_r),
        .wr_addr(wr_addr), .wr_data(wr_data), .wr_strb(wr_strb),
        .wr_commit(wr_commit), .wr_hit(wr_addr == 32'h1000),
        .rd_addr(rd_addr), .rd_commit(rd_commit), .rd_data(storage),
        .rd_hit(rd_addr == 32'h1000)
    );

    always @(posedge clk) begin
        if (wr_commit) begin
            writes <= writes + 1;
            if (wr_addr == 32'h1000) begin
                for (lane = 0; lane < 4; lane = lane + 1)
                    if (wr_strb[lane]) storage[8*lane +: 8] <= wr_data[8*lane +: 8];
            end
        end
        if (rd_commit) reads <= reads + 1;
    end

    task accept_cpu_response;
        retire = 1;
        @(negedge clk);
        retire = 0;
        req = 0;
        if (done) $fatal(1, "response was not retired");
    endtask

    task test_write(input bit data_first, input [31:0] addr, input [31:0] data,
                    input [3:0] mask, input [1:0] expected_resp,
                    input [31:0] expected_storage);
        integer before_count;
        begin
            before_count = writes;
            req = 1;
            req_write = 1;
            req_addr = addr;
            req_data = data;
            req_strb = mask;
            allow_aw = !data_first;
            allow_w = data_first;
            allow_b = 0;
            @(negedge clk);
            req_addr = ~addr;
            req_data = ~data;
            req_strb = ~mask;
            repeat (4) @(negedge clk);
            if (writes != before_count || bvalid || done)
                $fatal(1, "write before both channels arrived");
            if (data_first && (!awvalid || wvalid || awaddr !== addr))
                $fatal(1, "AW did not stay valid and stable");
            if (!data_first && (!wvalid || awvalid || wdata !== data || wstrb !== mask))
                $fatal(1, "W did not stay valid and stable");
            allow_aw = 1;
            allow_w = 1;
            wait (bvalid);
            repeat (4) @(negedge clk);
            if (writes != before_count+1 || done || bresp !== expected_resp ||
                storage !== expected_storage)
                $fatal(1, "write response, strobe, or backpressure error");
            allow_b = 1;
            wait (done);
            repeat (4) @(negedge clk);
            if (!done || writes != before_count+1 || cpu_resp !== expected_resp)
                $fatal(1, "write repeated before CPU retirement");
            accept_cpu_response();
        end
    endtask

    task test_read(input [31:0] addr, input [1:0] expected_resp);
        integer before_count;
        reg [31:0] snapshot;
        begin
            before_count = reads;
            req = 1;
            req_write = 0;
            req_addr = addr;
            allow_ar = 0;
            allow_r = 0;
            repeat (4) @(negedge clk);
            if (!arvalid || araddr !== addr || reads != before_count)
                $fatal(1, "read address did not wait");
            allow_ar = 1;
            snapshot = (expected_resp == 0) ? storage : 32'd0;
            wait (rvalid);
            @(negedge clk);
            storage = ~storage;
            repeat (4) @(negedge clk);
            if (!rvalid || rdata !== snapshot || rresp !== expected_resp || done)
                $fatal(1, "read response changed during backpressure");
            allow_r = 1;
            wait (done);
            repeat (4) @(negedge clk);
            if (reads != before_count+1 || cpu_resp !== expected_resp || cpu_rdata !== snapshot)
                $fatal(1, "CPU read response was not held");
            accept_cpu_response();
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        test_write(0, 32'h1000, 32'hAABBCCDD, 4'b0101, 2'b00, 32'h01BB45DD);
        test_write(1, 32'h1000, 32'h11223344, 4'b1010, 2'b00, 32'h11BB33DD);
        test_write(0, 32'h1004, 32'hDEADBEEF, 4'b1111, 2'b11, 32'h11BB33DD);
        test_read(32'h1000, 2'b00);
        test_read(32'h1004, 2'b11);
        $display("PASS: independent AW/W in both orders, WSTRB, read/write backpressure, DECERR, response retention");
        $finish;
    end
    initial begin
        #10000;
        $fatal(1, "AXI testbench timed out");
    end
endmodule
