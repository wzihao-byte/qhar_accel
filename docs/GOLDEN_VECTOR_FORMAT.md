# Golden Vector Format

Golden vectors connect the Python INT8 golden model to Verilog testbenches and
reference firmware. The active HWTcnCSI vector set is:

```text
tb/vectors/hw_tcn_csi/
```

Generate it with:

```powershell
.\scripts\run_export_hw_tcn_vectors.ps1
```

## Manifest

The manifest is:

```text
tb/vectors/hw_tcn_csi/manifest.json
```

It records:

- dataset shape: `[90, 250]`;
- number of classes: `7`;
- sample files;
- tensor shapes;
- activation scales;
- weight, bias, and requant file names;
- flatten order;
- source config, checkpoint, and quant directory.

## Text Encoding

All current `.hex` files are signed decimal text, one integer per line. The
extension is kept for HDL convention, but the contents are not two's-complement
hex.

Examples:

```text
12
-7
0
127
```

## Shapes And Order

Activation tensors `[C, T]` are flattened as:

```text
for c in range(C):
  for t in range(T):
    write x[c, t]
```

Weights `[O, I, K]` are flattened as:

```text
for o in range(O):
  for i in range(I):
    for k in range(K):
      write w[o, i, k]
```

Fully connected weights `[O, I]` are flattened as:

```text
for o in range(O):
  for i in range(I):
    write w[o, i]
```

## RTL Input And Output

The AXI input stream sends one signed INT8 value per accepted 32-bit beat using
`TDATA[7:0]`. The expected input frame length is `90 * 250 = 22500` values.

The expected HWTcnCSI output vector is seven signed INT8 logits in class-index
order. The predicted class is the argmax over those seven logits.

Current RTL comparison is bit-exact: no tolerance is allowed for compared INT8
layer boundaries or logits in the relevant testbenches.

## Endianness

Text vectors are scalar decimal values, so file endianness is not applicable.
When values are sent over AXI, INT8 payloads use the low byte of the 32-bit
stream word and INT32 payloads use the full 32-bit stream word as written by
software.
