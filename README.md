# Asynchronous FIFO

An asynchronous FIFO in Verilog for passing data safely between two independent clock domains. The pointers cross domains in Gray code through two-flip-flop synchronizers.

Default size is 8 bits wide and 16 deep, set by parameters. This repo contains the design (RTL) only.

![Block diagram](docs/block_diagram.png)

## Architecture

![Architecture](docs/architecture.png)

| Module | What it does |
|---|---|
| `reset_sync` | Asserts reset immediately, releases it in step with the local clock. One per domain |
| `fifo_memory` | Storage array. Writes on `wr_clk`, read data is combinational |
| `wrptr_full` | Binary and Gray write pointers |
| `rdptr_empty` | Binary and Gray read pointers |
| `sync_2ff` | Two-flip-flop synchronizer for the Gray pointers. One per direction |
| `full_overflow` | Registered `full` flag, plus `overflow` |
| `empty_underflow` | Registered `empty` flag, plus `underflow` |
| `fifo_dut` | Top level |

## How it works

- **Gray code:** only one bit changes per increment, so a pointer sampled mid-change gives either the old or the new value, never a wrong one.
- **Extra pointer bit:** pointers are one bit wider than the address. The FIFO is full when the addresses match but the extra bits differ, and empty when all bits match.
- **Flags:** `full` and `empty` look ahead to the next local pointer, so they assert on the same clock edge as the last write or read.
- **Flag release:** the other domain's pointer arrives through the synchronizer, so `full` and `empty` clear a few clocks late. This is safe: it can only delay an access, not cause a bad one.
- **Protection:** writes when full and reads when empty are ignored, and raise `overflow` or `underflow`.

## Parameters

| Parameter | Default | Description |
|---|---|---|
| `DATA_WIDTH` | 8 | Word width |
| `ADDR_WIDTH` | 4 | Address width. Depth is 2^`ADDR_WIDTH` |
| `PTR_W` | `ADDR_WIDTH + 1` | Pointer width. Leave at the default |

## Ports

| Signal | Direction | Width | Description |
|---|---|---|---|
| `rst_n` | input | 1 | Asynchronous reset, active low |
| `wr_clk` | input | 1 | Write clock |
| `wr_en` | input | 1 | Write request |
| `wr_data` | input | `DATA_WIDTH` | Write data |
| `full` | output | 1 | No space left |
| `overflow` | output | 1 | Write requested while full |
| `rd_clk` | input | 1 | Read clock |
| `rd_en` | input | 1 | Read request |
| `rd_data` | output | `DATA_WIDTH` | Next word, valid whenever `empty` is low |
| `empty` | output | 1 | Nothing to read |
| `underflow` | output | 1 | Read requested while empty |

## Author

Sanidya Benarjee Yajjala
