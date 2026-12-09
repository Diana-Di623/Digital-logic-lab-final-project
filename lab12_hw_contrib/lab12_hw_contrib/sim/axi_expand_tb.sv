`timescale 1ns/1ps
module axi_expand_tb;
    localparam N = 12;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;
    reg req = 0, write_req = 0, retire = 0;
    reg [31:0] addr = 0, write_data = 0;
    reg [3:0] mask = 0;
    wire done;
    wire [1:0] response;
    wire [31:0] data;
    wire [N-1:0] wp, rp, wc, rc;
    reg [N-1:0] wr_ready = 0, rd_ready = 0;
    wire [32*N-1:0] wa, wd, ra, rd;
    wire [4*N-1:0] ws;

    soc_axi_bus #(.DEVICE_COUNT(N)) bus (
        .clk(clk), .rst(rst), .req(req), .req_write(write_req), .retire(retire),
        .req_addr(addr), .req_data(write_data), .req_strb(mask), .done(done),
        .read_data(data), .response(response), .wr_pending(wp), .rd_pending(rp),
        .wr_commit(wc), .rd_commit(rc), .wr_addr(wa), .wr_data(wd), .rd_addr(ra),
        .wr_mask(ws), .wr_complete(wr_ready), .rd_complete(rd_ready), .rd_data(rd),
        .wr_response({2*N{1'b0}}), .rd_response({2*N{1'b0}})
    );

    genvar slot;
    generate for (slot = 0; slot < N; slot = slot + 1) begin : endpoint
        reg [31:0] value = slot;
        integer lane;
        assign rd[32*slot +: 32] = value;
        always @(posedge clk) if (wc[slot]) begin
            for (lane = 0; lane < 4; lane = lane + 1)
                if (ws[4*slot + lane]) value[8*lane +: 8] <= wd[32*slot + 8*lane +: 8];
        end
    end endgenerate

    integer commits = 0;
    always @(posedge clk) if (!rst && (|wc || |rc)) commits = commits + 1;

    task request(input bit wr, input [31:0] address, input integer dest, input [31:0] expected);
        integer before_commit;
        reg [N-1:0] selected;
        begin
            @(negedge clk);
            before_commit = commits;
            selected = dest < 0 ? 0 : (1 << dest);
            req = 1;
            write_req = wr;
            addr = address;
            write_data = 32'hAABB_CCDD;
            mask = 4'b1010;
            if (dest >= 0) begin
                wait ((wr ? wp : rp) != 0);
                repeat (4) @(negedge clk);
                if (done || commits != before_commit || (wr ? wp : rp) !== selected ||
                    (wr ? wa[dest*32 +: 32] : ra[dest*32 +: 32]) !== address)
                    $fatal(1, "Bad routing or backpressure at %h", address);
                if (wr) wr_ready = selected;
                else rd_ready = selected;
            end
            wait (done);
            repeat (4) @(negedge clk);
            if (response !== (dest < 0 ? 2'b11 : 2'b00) ||
                (!wr && data !== expected) || commits != before_commit + (dest >= 0))
                $fatal(1, "Bad completion at %h: resp=%b data=%h", address, response, data);
            retire = 1;
            @(negedge clk);
            retire = 0;
            req = 0;
            wr_ready = 0;
            rd_ready = 0;
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        request(1, 32'h00600000, 7, 0);
        request(1, 32'h00900004, 8, 0);
        request(1, 32'h00B0000C, 9, 0);
        request(1, 32'h00C00000, 10, 0);
        request(1, 32'h00D00000, 11, 0);
        request(0, 32'h00D00000, 11, 32'hAA00CC0B);
        request(0, 32'h00C00000, 10, 32'hAA00CC0A);
        request(0, 32'h00B0000C, 9, 32'hAA00CC09);
        request(0, 32'h00900004, 8, 32'hAA00CC08);
        request(0, 32'h00600000, 7, 32'hAA00CC07);
        request(0, 32'h00A00000, 4, 4);
        request(0, 32'h87FFFFFC, 5, 5);
        request(0, 32'h31000000, 6, 6);
        request(0, 32'h88000000, -1, 0);
        request(1, 32'h00E00000, -1, 0);
        $display("PASS: 12 AXI-Lite slots, two extra pages, independent select/strobes, delayed completion and DECERR");
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "AXI expansion watchdog at %h", addr);
    end
endmodule
