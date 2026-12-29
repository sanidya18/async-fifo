//========= RESET SYNCHRONIZER ============//

module reset_sync #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input clk,
    input async_rst_n,
    output reg sync_rst_n
);
    reg rff1;
    always @(posedge clk or negedge async_rst_n) begin
        if (!async_rst_n) begin
            rff1       <= 0;
            sync_rst_n <= 0;
        end else begin
            rff1       <= 1;
            sync_rst_n <= rff1;
        end
    end
endmodule

//===========================================//

//======= FIFO MEMORY ===========//

module fifo_memory #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input  [DATA_WIDTH-1:0] wr_data,
    output [DATA_WIDTH-1:0] rd_data,

    input [PTR_W-1:0] wrm_ptr,
    input [PTR_W-1:0] rdm_ptr,

    input wr_clk,
    input full,
    input wr_en
);

    reg [DATA_WIDTH-1:0] mem [0:(1<<ADDR_WIDTH)-1];

    assign rd_data = mem[rdm_ptr[ADDR_WIDTH-1:0]];

    always @(posedge wr_clk) begin
        if (wr_en && !full) begin
            mem[wrm_ptr[ADDR_WIDTH-1:0]] <= wr_data;
        end
    end
endmodule

//===================================//

//========== WRPTR - FULL (pointer generation only) ============//

module wrptr_full #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input wr_en,
    input wr_clk,
    input wr_rst,               // active-low, synchronized

    output reg [PTR_W-1:0] wr_ptr_bin, wr_ptr_gray,
    input full
);

    function [PTR_W-1:0] bin2gray(input [PTR_W-1:0] b);
        bin2gray = (b >> 1) ^ b;
    endfunction

    wire [PTR_W-1:0] wr_ptr_bin_next  = wr_ptr_bin + (wr_en & ~full);
    wire [PTR_W-1:0] wr_ptr_gray_next = bin2gray(wr_ptr_bin_next);

    always @(posedge wr_clk or negedge wr_rst) begin
        if (!wr_rst) begin
            wr_ptr_bin  <= 0;
            wr_ptr_gray <= 0;
        end else begin
            wr_ptr_bin  <= wr_ptr_bin_next;
            wr_ptr_gray <= wr_ptr_gray_next;
        end
    end

endmodule

//===================================================//

//============ RDPTR - EMPTY (pointer generation only) ============//

module rdptr_empty #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input rd_en,
    input rd_clk,
    input rd_rst,               // active-low, synchronized

    output reg [PTR_W-1:0] rd_ptr_bin, rd_ptr_gray,
    input empty
);

    function [PTR_W-1:0] bin2gray(input [PTR_W-1:0] b);
        bin2gray = (b >> 1) ^ b;
    endfunction

    wire [PTR_W-1:0] rd_ptr_bin_next  = rd_ptr_bin + (rd_en & ~empty);
    wire [PTR_W-1:0] rd_ptr_gray_next = bin2gray(rd_ptr_bin_next);

    always @(posedge rd_clk or negedge rd_rst) begin
        if (!rd_rst) begin
            rd_ptr_bin  <= 0;
            rd_ptr_gray <= 0;
        end else begin
            rd_ptr_bin  <= rd_ptr_bin_next;
            rd_ptr_gray <= rd_ptr_gray_next;
        end
    end

endmodule

//=====================================================//

//=========== FULL / OVERFLOW ======================//

module full_overflow #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input [PTR_W-1:0] rd_ptr_gsync,   // synced READ gray pointer, in wr_clk domain
    input [PTR_W-1:0] wrt_ptr,        // current write pointer (binary)
    input wr_en, wr_clk, wr_rst,      // wr_rst is active-low, synchronized

    output [PTR_W-1:0] rd_ptr_sync,
    output reg full,
    output overflow
);

    function [PTR_W-1:0] gray2bin(input [PTR_W-1:0] g);
        integer i;
        begin
            gray2bin[PTR_W-1] = g[PTR_W-1];
            for (i = PTR_W-2; i >= 0; i = i-1)
                gray2bin[i] = gray2bin[i+1] ^ g[i];
        end
    endfunction

    assign rd_ptr_sync = gray2bin(rd_ptr_gsync);

    // Look-ahead on the LOCAL pointer only (this is the write domain's own
    // next-state, always known one cycle early) compared against the
    // already-synchronized (and therefore safely "current") read pointer.
    // Both are binary now, so full = same address bits, differing wrap bit.
    wire [PTR_W-1:0] wrt_ptr_next = wrt_ptr + (wr_en & ~full);

    always @(posedge wr_clk or negedge wr_rst) begin
        if (!wr_rst)
            full <= 0;
        else
            full <= (wrt_ptr_next[ADDR_WIDTH-1:0] == rd_ptr_sync[ADDR_WIDTH-1:0]) &&
                    (wrt_ptr_next[ADDR_WIDTH]     != rd_ptr_sync[ADDR_WIDTH]);
    end

    assign overflow = (wr_en && full);

endmodule

//=================================================================//

//========= EMPTY / UNDERFLOW =================================//

module empty_underflow #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input [PTR_W-1:0] wr_ptr_gsync,   // synced WRITE gray pointer, in rd_clk domain
    input [PTR_W-1:0] rdt_ptr,        // current read pointer (binary)
    input rd_en, rd_clk, rd_rst,      // rd_rst is active-low, synchronized

    output [PTR_W-1:0] wr_ptr_sync,
    output reg empty,
    output underflow
);

    function [PTR_W-1:0] gray2bin(input [PTR_W-1:0] g);
        integer i;
        begin
            gray2bin[PTR_W-1] = g[PTR_W-1];
            for (i = PTR_W-2; i >= 0; i = i-1)
                gray2bin[i] = gray2bin[i+1] ^ g[i];
        end
    endfunction

    assign wr_ptr_sync = gray2bin(wr_ptr_gsync);

    // Look-ahead on the LOCAL pointer only, compared against the
    // already-synchronized write pointer. Empty = fully caught up,
    // ALL bits equal including the wrap bit.
    wire [PTR_W-1:0] rdt_ptr_next = rdt_ptr + (rd_en & ~empty);

    always @(posedge rd_clk or negedge rd_rst) begin
        if (!rd_rst)
            empty <= 1;
        else
            empty <= (rdt_ptr_next == wr_ptr_sync);
    end

    assign underflow = (rd_en && empty);

endmodule

//=================================================//

//======= SYNC 2FF =============================//

module sync_2ff #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input clk, rst,                  // rst is active-low, synchronized
    input  [PTR_W-1:0] async_in,
    output [PTR_W-1:0] sync_out
);

    reg [PTR_W-1:0] ff1;
    reg [PTR_W-1:0] ff2;

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            ff1 <= 0;
            ff2 <= 0;
        end else begin
            ff1 <= async_in;
            ff2 <= ff1;
        end
    end

    assign sync_out = ff2;

endmodule

//=================================//

//============== FIFO DUT =============================//
//
// Single asynchronous active-low reset, synchronized independently
// into the write and read clock domains.
// data width = 8, addr width = 4, depth = 16
//
//=========================================//

module fifo_dut #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4,
    parameter PTR_W = ADDR_WIDTH + 1
)(
    input rst_n,

    input                    wr_clk,
    input                    wr_en,
    input  [DATA_WIDTH-1:0]  wr_data,
    output                   full,

    input                    rd_clk,
    input                    rd_en,
    output [DATA_WIDTH-1:0]  rd_data,
    output                   empty,

    output overflow,
    output underflow
);

    wire wr_sync_rst_n, rd_sync_rst_n;
    wire [PTR_W-1:0] wr_ptr, rd_ptr;

    fifo_memory #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) MEM (
        .wr_data(wr_data),
        .rd_data(rd_data),
        .wrm_ptr(wr_ptr),
        .rdm_ptr(rd_ptr),
        .wr_clk(wr_clk),
        .full(full),
        .wr_en(wr_en)
    );

    reset_sync #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) WR_SYNC_RST (.clk(wr_clk), .async_rst_n(rst_n), .sync_rst_n(wr_sync_rst_n));
    reset_sync #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) RD_SYNC_RST (.clk(rd_clk), .async_rst_n(rst_n), .sync_rst_n(rd_sync_rst_n));

    wire [PTR_W-1:0] wr_ptr_g, rd_ptr_g;
    wire [PTR_W-1:0] wr_ptr_sync, rd_ptr_sync;
    wire [PTR_W-1:0] wr_ptr_gsync, rd_ptr_gsync;

    wrptr_full #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) WRITE_DOMAIN (
        .wr_clk(wr_clk), .wr_en(wr_en), .wr_rst(wr_sync_rst_n),
        .wr_ptr_bin(wr_ptr), .full(full), .wr_ptr_gray(wr_ptr_g)
    );

    rdptr_empty #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) READ_DOMAIN (
        .rd_clk(rd_clk), .rd_en(rd_en), .rd_rst(rd_sync_rst_n),
        .rd_ptr_bin(rd_ptr), .empty(empty), .rd_ptr_gray(rd_ptr_g)
    );

    sync_2ff #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) RD_PTR_SYNC (.clk(wr_clk), .rst(wr_sync_rst_n), .async_in(rd_ptr_g), .sync_out(rd_ptr_gsync));
    sync_2ff #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) WR_PTR_SYNC (.clk(rd_clk), .rst(rd_sync_rst_n), .async_in(wr_ptr_g), .sync_out(wr_ptr_gsync));

    full_overflow #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) WRITE_FLAGS (
        .wr_clk(wr_clk), .wr_en(wr_en), .wr_rst(wr_sync_rst_n),
        .wrt_ptr(wr_ptr), .rd_ptr_gsync(rd_ptr_gsync), .rd_ptr_sync(rd_ptr_sync),
        .full(full), .overflow(overflow)
    );

    empty_underflow #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PTR_W(PTR_W)) READ_FLAGS (
        .rd_clk(rd_clk), .rd_en(rd_en), .rd_rst(rd_sync_rst_n),
        .rdt_ptr(rd_ptr), .wr_ptr_gsync(wr_ptr_gsync), .wr_ptr_sync(wr_ptr_sync),
        .empty(empty), .underflow(underflow)
    );

endmodule