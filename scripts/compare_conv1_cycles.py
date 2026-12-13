"""Compare Conv1 schedules and lane counts at TinyCSIConvNet dimensions. Run from the repo root
with Python 3, Git (full history), iverilog and vvp. No packages or board needed.

Cross-check of the start-to-done counts for 250 positions, 16 filters,
450 terms per dot product, three cycles to read the bias and one to write.
Scalar: 250 * 16 * (3 + 450 * 3 + 1) = 5,416,000.
Pipelined scalar: 250 * 16 * (3 + 450 + 2 + 1) = 1,824,000.
Packed: 250 * (452 + 16 * (3 + 113 + 2 + 1)) = 589,000.
In the four-lane design, 452 cycles fill the window once per position. There are 113 four-lane
groups per filter (two unused lanes at the end) and two pipeline drain cycles.
For any buffered width L, the schedule takes
250 * (452 + 16 * (3 + ceil(450 / L) + 2 + 1)) cycles.
The test measures the RTL directly, independently of these formulas.
"""
from pathlib import Path
from random import Random
import subprocess
import tempfile

SCALAR = "b8dae29a65fc14d6eb4d753a093419b672c756d1"
PIPELINED = "3e0a1e0242d66ca8b9f9b0b1804b4a4369fc1893"

VARIABLE_WIDTH = "7dc4e288367170f5d3df707c5ad6b34bda19e1a0"

# Synchronous memory ports. Each buffered engine gets one word of weights
# per read, with one INT8 value per lane. Pad each filter independently.
BENCH = """`timescale 1ns/1ps
module bench;
    reg clk=0, rst=1, start=0;
    always #5 clk = ~clk;
    reg signed [7:0] x[0:22499], xd;
    reg signed [31:0] b[0:15], bd, golden[0:3999];
    wire [14:0] xa;
    wire [3:0] ba;
    wire [11:0] addr;
    wire signed [31:0] val;
    wire we, done;
`ifdef LANES_PER_WORD
    localparam L = `LANES_PER_WORD;
    localparam WORDS = 16 * ((450 + L - 1) / L);
    reg [8*L-1:0] w[0:WORDS-1], wd;
    wire [$clog2(WORDS)-1:0] wa;
    conv1d_engine_mc_pack4_lb #(
        .C_IN(90),.T_LEN(250),.C_OUT(16),.K(5),.PAD(2),.LANES(L)
    ) dut(
        .weight_pack_rd_addr(wa),.weight_pack_rd_data(wd),
`else
    reg signed [7:0] w[0:7199], wd;
    wire [12:0] wa;
    conv1d_engine_mc #(.C_IN(90),.T_LEN(250),.C_OUT(16),.K(5),.PAD(2)) dut(
        .weight_rd_addr(wa),.weight_rd_data(wd),
`endif
        .clk(clk),.rst(rst),.start(start),.done(done),.busy(),
        .act_rd_addr(xa),.act_rd_data(xd),.bias_rd_addr(ba),.bias_rd_data(bd),
        .out_wr_en(we),.out_wr_addr(addr),.out_wr_data(val));
    always @(posedge clk) begin
        xd <= x[xa]; wd <= w[wa]; bd <= b[ba];
    end
    reg [3999:0] seen=0;
    integer cycles=0, n=0;
    initial begin
        $readmemh("x.hex", x); $readmemh("w.hex", w);
        $readmemh("b.hex", b); $readmemh("gold.hex", golden);
        repeat (3) @(negedge clk);
        rst=0; start=1;
        // Count rising edges after the start edge through the done edge.
        @(negedge clk); start=0;
        while (done !== 1'b1) begin
            @(negedge clk); cycles=cycles+1;
            if (cycles>6000000) $fatal(1, "Timeout");
            if (we) begin
                if (addr>=4000 || seen[addr] !== 0 || val !== golden[addr])
                    $fatal(1, "Bad output at %0d, got %0d, expected %0d",addr,val,golden[addr]);
                seen[addr]=1; n=n+1;
            end
        end
        if (n!=4000 || !(&seen)) $fatal(1, "Missing outputs");
        $display("PASS outputs=%0d cycles=%0d",n,cycles);
        $finish;
    end
endmodule
"""


def write_hex(path, values, bits):
    mask = (1 << bits) - 1
    path.write_text("".join(f"{v & mask:0{bits//4}x}\n" for v in values))


def weight_words(weights, lanes):
    """Place the first weight in the low byte, matching the RTL unpacker."""
    for f in range(16):
        taps = weights[f * 450:(f + 1) * 450] + [0] * (-450 % lanes)
        for i in range(0, len(taps), lanes):
            yield sum((taps[i + j] & 255) << (8 * j) for j in range(lanes))


def compare(root):
    rng = Random(42)
    x = [rng.randrange(-128, 128) for _ in range(90 * 250)]
    w = [rng.randrange(-128, 128) for _ in range(16 * 450)]
    b = [rng.randrange(-65536, 65536) for _ in range(16)]
    gold = [b[f] + sum(x[c * 250 + t + k - 2] * w[f * 450 + c * 5 + k]
                       for c in range(90) for k in range(5) if 0 <= t + k - 2 < 250)
            for f in range(16) for t in range(250)]
    write_hex(root / "x.hex", x, 8)
    write_hex(root / "b.hex", b, 32)
    write_hex(root / "gold.hex", gold, 32)
    (root / "bench.sv").write_text(BENCH)
    # Zero selects a scalar engine without a local window. The pipelined
    # scalar engine is instantiated at Conv1 dimensions as a control.
    # Repeat the four-lane test on both revisions to check equivalence.
    variants = [
        ("scalar", SCALAR, 0),
        ("pipelined_scalar", PIPELINED, 0),
        ("buffered_1", VARIABLE_WIDTH, 1),
        ("buffered_2", VARIABLE_WIDTH, 2),
        ("buffered_4", VARIABLE_WIDTH, 4),
        ("packed4_original", PIPELINED, 4),
    ]
    for label, rev, lanes in variants:
        sources = (["conv1d_engine_mc_pack4_lb.v", "mac4_int8.v"] if lanes
                   else ["conv1d_engine_mc.v"])
        for name in ["fixed_point_pkg.vh", *sources]:
            data = subprocess.check_output(["git", "show", f"{rev}:rtl/{name}"])
            (root / name).write_bytes(data)
        width = lanes or 1
        write_hex(root / "w.hex", weight_words(w, width), width * 8)
        flags = [f"-DLANES_PER_WORD={lanes}"] if lanes else []
        print(rev[:7], label, flush=True)
        subprocess.run(["iverilog", "-g2012", "-s", "bench", *flags, "-o", "sim.vvp",
                        "bench.sv", *sources], cwd=root, check=True)
        subprocess.run(["vvp", "sim.vvp"], cwd=root, check=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        compare(Path(tmp))
