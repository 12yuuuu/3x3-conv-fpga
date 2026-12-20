/*
 * GenAI use: I wrote the first version of this design myself. Claude Opus 5.5
 * wrote the later versions, including this file, after I confirmed each
 * change, and I checked each of them. I code-reviewed the complete file and
 * wrote all comments myself (with wording suggested by Claude), except the
 * original comments from the provided source file.
 */

// This module implements 2D covolution between a 3x3 filter and a 512-pixel-wide image of any height.
// It is assumed that the input image is padded with zeros such that the input and output images have
// the same size. The filter coefficients are symmetric in the x-direction (i.e. f[0][0] = f[0][2], 
// f[1][0] = f[1][2], f[2][0] = f[2][2] for any filter f) and their values are limited to integers
// (but can still be positive of negative). The input image is grayscale with 8-bit pixel values ranging
// from 0 (black) to 255 (white).
module lab2 (
    input  clk,             // Operating clock
    input  reset,           // Active-high reset signal (reset when set to 1)
    input  [71:0] i_f,      // Nine 8-bit signed convolution filter coefficients in row-major format (i.e. i_f[7:0] is f[0][0], i_f[15:8] is f[0][1], etc.)
    input  i_valid,         // Set to 1 if input pixel is valid
    input  i_ready,         // Set to 1 if consumer block is ready to receive a new pixel
    input  [7:0] i_x,       // Input pixel value (8-bit unsigned value between 0 and 255)
    output o_valid,         // Set to 1 if output pixel is valid
    output o_ready,         // Set to 1 if this block is ready to receive a new pixel
    output [7:0] o_y        // Output pixel value (8-bit unsigned value between 0 and 255)
);

localparam FILTER_SIZE = 3; // Convolution filter dimension (i.e. 3x3)
localparam PIXEL_DATAW = 8; // Bit width of image pixels and filter coefficients (i.e. 8 bits)

// The following code is intended to show you an example of how to use paramaters and
// for loops in SytemVerilog. It also arrages the input filter coefficients for you
// into a nicely-arranged and easy-to-use 2D array of registers. However, you can ignore
// this code and not use it if you wish to.

logic signed [PIXEL_DATAW-1:0] r_f [FILTER_SIZE-1:0][FILTER_SIZE-1:0]; // 2D array of registers for filter coefficients
integer col, row; // variables to use in the for loop
always_ff @ (posedge clk) begin
    // If reset signal is high, set all the filter coefficient registers to zeros
    // We're using a synchronous reset, which is recommended style for recent FPGA architectures
    if(reset)begin
        for(row = 0; row < FILTER_SIZE; row = row + 1) begin
            for(col = 0; col < FILTER_SIZE; col = col + 1) begin
                r_f[row][col] <= 0;
            end
        end
    // Otherwise, register the input filter coefficients into the 2D array signal
    end else begin
        for(row = 0; row < FILTER_SIZE; row = row + 1) begin
            for(col = 0; col < FILTER_SIZE; col = col + 1) begin
                // Rearrange the 72-bit input into a 3x3 array of 8-bit filter coefficients.
                // signal[a +: b] is equivalent to signal[a+b-1 : a]. You can try to plug in
                // values for col and row from 0 to 2, to understand how it operates.
                // For example at row=0 and col=0: r_f[0][0] = i_f[0+:8] = i_f[7:0]
                //             at row=0 and col=1: r_f[0][1] = i_f[8+:8] = i_f[15:8]
                r_f[row][col] <= i_f[(row * FILTER_SIZE * PIXEL_DATAW)+(col * PIXEL_DATAW) +: PIXEL_DATAW];
            end
        end
    end
end

/*
 * All filters in the provided testbench (identity, edge, sharpen) are symmetric
 * in x AND in y, and the handout asks for an engine that works with "any of the
 * 3x3 convolution filters in the provided testbench".
 * So this design assumes filters symmetric in x and y.
 */

// Image size
localparam IMAGE_WIDTH    = 512;                         // Pixels in one row of the input image
localparam PAD_SIZE       = FILTER_SIZE / 2;             // Zero pixels added on each side of the image (for 3x3 filter: PAD_SIZE = 1)
localparam PADDED_WIDTH   = IMAGE_WIDTH + 2 * PAD_SIZE;  // Pixels in one row as it arrives, with padding (514)
localparam COL_COUNT_BITS = $clog2(PADDED_WIDTH);        // Bits for the column counter (counts 0 to 513 -> 10 bits)

// Bit widths: each one is just wide enough for the largest possible value
// a, b, c, d: -128 to 127; pixels: 0 to 255
// DSP result = 2a*(C/2-256) + b*(E-256) + c*(M-256) + d*P : -162,688 to 163,457 -> 19 bits
// Offset K   = 256*(2a+b+c) + a*C[0]                      : -131,200 to 130,175 -> 19 bits
// Conv sum   = sum of 9 coefficient x pixel products      : -293,760 to 291,465 -> 20 bits
localparam DSP_SUM_BITS   = 19;
localparam OFFSET_BITS    = 19;
localparam CONV_SUM_BITS  = 20;
 
// Pipeline timing
localparam DSP_LATENCY    = 4;                           // Clock cycles in DSP block -> input + pipeline1 + pipeline2 + output
localparam OUTPUT_STAGE   = DSP_LATENCY + 3;             // Output register is Stage 7 -> pre-add 1 + DSP 4 + add 1 + clip 1

// Handshake
logic in_fire;    // 1 = an input pixel is accepted this cycle
logic pipe_en;    // 1 = every pipeline stage moves one step forward this cycle
 
assign o_ready = i_ready;               // We can take a new pixel only if the next block can take one
assign pipe_en = i_ready;               // The pipeline moves only if the next block can take a pixel
assign in_fire = i_valid & o_ready;     // A pixel is accepted when the previous block sends a valid one and we are ready

// Position of the pixel being accepted inside the padded image
logic [COL_COUNT_BITS-1:0] col_cnt;    // Column C of the incoming pixel -> 0 to 513, then back to 0
logic [1:0]                row_cnt;    // Row R of the incoming pixel -> 0, 1, 2, then stays at 2
logic                      win_ok;     // The pixel being accepted completes a valid 3x3 window
 
// Follow the position of the incoming pixel (pixels arrive row by row, left to right)
always_ff @(posedge clk) begin
    if (reset) begin
        // Start at the first pixel: row 0, column 0
        col_cnt <= '0;
        row_cnt <= '0;
    end else if (in_fire) begin                     // Count only when a pixel is accepted
        if (col_cnt == PADDED_WIDTH - 1) begin      // Last pixel of the row (column 513)
            col_cnt <= '0;                          // Go back to column 0
            if (row_cnt != 2'd2) row_cnt <= row_cnt + 2'd1;    // Go to the next row -> 0, 1, 2, stop at 2
        end else begin
            col_cnt <= col_cnt + 1'b1;              // Otherwise move to the next column
        end
    end
end

// 3x3 window is full (ready to calculate) -> 2 rows above and 2 pixels on the left
assign win_ok = (row_cnt == 2'd2) && (col_cnt >= 2);

// Line buffers: remember the last two rows (no reset needed)
// The garbage values go into windows with win_ok = 0, which are thrown away (valid = 0)
logic [PIXEL_DATAW-1:0] line_buf_a [0:PADDED_WIDTH-1];    // The whole row above
logic [PIXEL_DATAW-1:0] line_buf_b [0:PADDED_WIDTH-1];    // The whole row two rows above
logic [PIXEL_DATAW-1:0] row_above;                        // One pixel (R-1, C)
logic [PIXEL_DATAW-1:0] two_rows_above;                   // One pixel (R-2, C)

// Combinational: always changes as soon as the buffer shifts
assign row_above      = line_buf_a[PADDED_WIDTH-1];
assign two_rows_above = line_buf_b[PADDED_WIDTH-1];
 
// Shift both line buffers by one cell for every accepted pixel
always_ff @(posedge clk) begin
    if (in_fire) begin                  // Shift only when a pixel is accepted
        line_buf_a[0] <= i_x;           // New pixel enters buffer a
        line_buf_b[0] <= row_above;     // Pixel from buffer a to buffer b
        for (int i = 1; i < PADDED_WIDTH; i++) begin
            // Every other cell moves one step (to the right)
            line_buf_a[i] <= line_buf_a[i-1];
            line_buf_b[i] <= line_buf_b[i-1];
        end
    end
end
 
// 3x3 window: row 0 is the top, column 0 is the left
logic [PIXEL_DATAW-1:0] window [0:FILTER_SIZE-1][0:FILTER_SIZE-1];

always_ff @(posedge clk) begin
    if (in_fire) begin                                      // when a pixel is accepted
        for (int r = 0; r < FILTER_SIZE; r++) begin         // Shift every row left by one column
            for (int c = 0; c < FILTER_SIZE - 1; c++) begin
                window[r][c] <= window[r][c+1];
            end
        end
        window[0][FILTER_SIZE-1] <= two_rows_above;         // New column enters on the right
        window[1][FILTER_SIZE-1] <= row_above;
        window[2][FILTER_SIZE-1] <= i_x;
    end
end

// Make 8-bit values 9-bit signed, because every DSP input is 9-bit signed
function automatic logic signed [8:0] sext9(input logic signed [7:0] value);    // signed coefficient -> 9-bit signed
    return value;    // 8-bit signed to 9-bit signed
endfunction

function automatic logic signed [8:0] zext9(input logic [7:0] value);           // unsigned pixel -> 9-bit signed (always >= 0)
    return {1'b0, value};   // add a 0 in front
endfunction
 
// Split i_f into a 3x3 array of 8-bit signed coefficients (wiring only)
logic signed [PIXEL_DATAW-1:0] coef [FILTER_SIZE-1:0][FILTER_SIZE-1:0];

// coef[r][c] = 8 bits starting at bit (r*3 + c)*8
// i_f is constant for one image, so it is read directly and r_f is unused
always_comb begin
    for (int r = 0; r < FILTER_SIZE; r++) begin
        for (int c = 0; c < FILTER_SIZE; c++) begin
            coef[r][c] = i_f[(r * FILTER_SIZE + c) * PIXEL_DATAW +: PIXEL_DATAW];
        end
    end
end

// The four distinct coefficients of a filter symmetric in x and y
logic signed [PIXEL_DATAW-1:0] coef_a, coef_b, coef_c, coef_d;

assign coef_a = coef[0][0];    // Corners:        coef[0][0] = coef[0][2] = coef[2][0] = coef[2][2]
assign coef_b = coef[0][1];    // Top / bottom:   coef[0][1] = coef[2][1]
assign coef_c = coef[1][0];    // Left / right:   coef[1][0] = coef[1][2]
assign coef_d = coef[1][1];    // Centre:         coef[1][1]
 
// Check that the filter is symmetric left-right and top-bottom (this design only works for such filters)
// translate_off/on: Quartus skips this check, it runs only in QuestaSim
// synthesis translate_off
always_ff @(posedge clk) begin
    if (!reset && in_fire) begin
        for (int k = 0; k < FILTER_SIZE; k++) begin
            if (coef[k][2] !== coef[k][0])
                $error("lab2 version K: filter not symmetric in x (coef[%0d][2] != coef[%0d][0])", k, k);
            if (coef[2][k] !== coef[0][k])
                $error("lab2 version K: filter not symmetric in y (coef[2][%0d] != coef[0][%0d])", k, k);
        end
    end
end
// synthesis translate_on
 
// valid_s[k] = 1 -> stage k holds a real result (o_valid = valid_s[7])
// fire_s0 = 1 -> a new pixel was accepted, so v_prev1/v_prev2 may shift
logic [OUTPUT_STAGE:0] valid_s;
logic                  fire_s0;
 
always_ff @(posedge clk) begin
    if (reset) begin
        valid_s <= '0;
        fire_s0 <= 1'b0;
    end else if (pipe_en) begin
        // When pixel accepted and window real -> 1 enters stage 0, other bits move one stage on
        valid_s <= {valid_s[OUTPUT_STAGE-1:0], in_fire & win_ok};
        // Remember if a pixel was accepted (the window changes one cycle later)
        fire_s0 <= in_fire;
    end
end

/*
 * 3x3 window (column 2 is the newest) and the filter:
 *
 *          col 0  col 1  col 2         filter
 *   row 0   x00    x01    x02          a  b  a
 *   row 1   x10    x11    x12          c  d  c
 *   row 2   x20    x21    x22          a  b  a
 *
 *   C = x00 + x02 + x20 + x22   (corners, times a)
 *   E = x01 + x21               (top + bottom middle, times b)
 *   M = x10 + x12               (left + right middle, times c)
 *   P = x11                     (centre, times d)
 *
 *   v = top + bottom of one column:
 *   v_new = x02 + x22,  v_prev1 = x01 + x21,  v_prev2 = x00 + x20
 */
 
// Stage 1 (pre-add): add pixels that share a coefficient (so the DSP needs only 4 multiplies)
// v is computed once for the newest column and reused by the next two windows
logic [8:0]             v_new;             // v of the newest column (x02 + x22)
logic [8:0]             v_prev1, v_prev2;  // v of the column one and two steps older
logic [9:0]             corner_s1;         // C -> 0 to 1020
logic [8:0]             edge_tb_s1;        // E -> 0 to 510 (tb -> top + bottom)
logic [8:0]             edge_lr_s1;        // M -> 0 to 510 (lr -> left + right)
logic [PIXEL_DATAW-1:0] centre_s1;         // P -> 0 to 255
 
// Widen to 9 bits first, the sum can reach 510
assign v_new = {1'b0, window[0][2]} + {1'b0, window[2][2]};

always_ff @(posedge clk) begin
    if (pipe_en) begin      // Move forward only when the next block can take a result, otherwise hold
        corner_s1  <= {2'b00, window[0][2]} + {2'b00, window[2][2]} + {1'b0, v_prev2};
        edge_tb_s1 <= v_prev1;
        edge_lr_s1 <= {1'b0, window[1][0]} + {1'b0, window[1][2]};
        centre_s1  <= window[1][1];
        // Window changed -> move the v history one column
        if (fire_s0) begin
            v_prev1 <= v_new;
            v_prev2 <= v_prev1;
        end
    end
end

// Stage 2 to Stage 5: One DSP, do 4 multiplies and add them up, takes 4 clocks
// Flip the top bit = minus 256
// dsp_sum = 2a*(C/2 - 256) + b*(E - 256) + c*(M - 256) + d*P
logic signed [DSP_SUM_BITS-1:0] dsp_sum;
 
dot4_9x9_ip_pipe #(.RESULT_BITS(DSP_SUM_BITS)) u_dsp (
    .clk(clk), .en(pipe_en),
    .a0({coef_a, 1'b0}),      .b0({~corner_s1[9], corner_s1[8:1]}),    // 2a, C/2 - 256
    .a1(sext9(coef_b)),       .b1({~edge_tb_s1[8], edge_tb_s1[7:0]}),  // b,  E - 256
    .a2(sext9(coef_c)),       .b2({~edge_lr_s1[8], edge_lr_s1[7:0]}),  // c,  M - 256
    .a3(sext9(coef_d)),       .b3(zext9(centre_s1)),                   // d,  P
    .result(dsp_sum)
);
 
// C odd or even: wait 4 clocks with the DSP, then pick k_odd or k_even
logic [DSP_LATENCY:1] corner_lsb;

// Each clock: C's last bit enters, older bits move one step on
always_ff @(posedge clk) begin
    if (pipe_en) corner_lsb <= {corner_lsb[DSP_LATENCY-1:1], corner_s1[0]};
end

// Offset K, added back after the DSP
// Only uses the coefficients, so it is the same for the whole image (changes with filter)
// k_even = 256*(2a + b + c)        when C is even
// k_odd  = 256*(2a + b + c) + a    when C is odd
logic signed [9:0]             k_sum;
logic signed [OFFSET_BITS-1:0] k_even, k_odd;    // The two possible values of the offset K
 
assign k_sum  = (coef_a <<< 1) + coef_b + coef_c;   // 2a + b + c
assign k_even = $signed({k_sum, 8'd0});             // if C is even -> k_sum x 256 (8 zeros at the end)
assign k_odd  = k_even + coef_a;                    // if C is odd -> add one more a

// Stage 6: DSP result + K = the real convolution sum
logic signed [CONV_SUM_BITS-1:0] conv_sum;

// Only move on when the next block can take a pixel, otherwise wait
always_ff @(posedge clk) begin
    if (pipe_en) conv_sum <= dsp_sum + (corner_lsb[DSP_LATENCY] ? k_odd : k_even);
end

// Stage 7: clip to the 8-bit unsigned pixel range
// 0 and 255 have no width, so they are 32-bit signed and negative numbers compare correctly
logic [PIXEL_DATAW-1:0] out_pixel;

always_ff @(posedge clk) begin
    if (pipe_en) begin
        if (conv_sum < 0)        out_pixel <= '0;                          // Negative -> 0 (black)
        else if (conv_sum > 255) out_pixel <= '1;                          // Too large -> 255 (white)
        else                     out_pixel <= conv_sum[PIXEL_DATAW-1:0];   // Already in [0, 255] -> keep
    end
end
 
assign o_y     = out_pixel;                 // Output pixel
assign o_valid = valid_s[OUTPUT_STAGE];     // 1 = o_y is valid
 
endmodule

// dot4_9x9_ip_pipe: one DSP block (IP: dsp_sum4_9x9_p2)
// result = a0*b0 + a1*b1 + a2*b2 + a3*b3, ready 4 clocks later
// IP port names copied from dsp_sum4_9x9_p2_inst.v (made by Quartus from my IP settings)
module dot4_9x9_ip_pipe #(
    parameter RESULT_BITS = 19    // Result width
) (
    input                                 clk,
    input                                 en,               // 1: DSP moves one step, 0: hold (connected to pipe_en)
    input  signed [8:0]                   a0, a1, a2, a3,   // Coefficients
    input  signed [8:0]                   b0, b1, b2, b3,   // Pixel sums
    output logic signed [RESULT_BITS-1:0] result            // a0*b0 + a1*b1 + a2*b2 + a3*b3
);
 
    localparam IP_RESULT_BITS = 37;            // Width of resulta as set in the IP
 
    logic [IP_RESULT_BITS-1:0] dsp_resulta;    // Raw DSP output
 
    dsp_sum4_9x9_p2 u_dsp (
        .ax      (a0),            .ay (b0),      // First multiplier
        .bx      (a1),            .by (b1),      // Second multiplier
        .cx      (a2),            .cy (b2),      // Third multiplier
        .dx      (a3),            .dy (b3),      // Fourth multiplier
        .clk     (clk),
        .ena     ({2'b00, en}),                  // en = 1: DSP moves on, en = 0: DSP waits (ena[1] and ena[2] are unused)
        .resulta (dsp_resulta)
    );

    // Keep the low 19 bits
    assign result = $signed(dsp_resulta[RESULT_BITS-1:0]);
 
endmodule