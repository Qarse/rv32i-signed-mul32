# Signed 32-bit Multiplication with a 64-bit Result (RV32I)

Pure base-ISA **RV32I** RISC-V assembly implementation of signed 32-bit × 32-bit → 64-bit integer multiplication without using the `M` multiply/divide extension (`mul`, `mulh`, etc.), paired with an instruction-accurate C reference implementation and test suite.

## Overview & Specification

Subroutine `MUL_S32` multiplies two 32-bit signed integers stored in memory and writes the 64-bit product to memory in **little-endian** word order. Only base RV32I instructions are used.

| Register | Meaning |
| :--- | :--- |
| `a0` | Address of operand 1 (signed 32-bit word) |
| `a1` | Address of operand 2 (signed 32-bit word) |
| `a2` | Address of the 64-bit result: low word at `0(a2)`, high word at `4(a2)` |

The `MAIN` loop loads `a0`–`a2` with the addresses of `input_1`, `input_2`, and `output`, calls `MUL_S32`, and halts at `ebreak`. Because `MUL_S32` operates solely through pointer arguments and uses no global test symbols, it can be called repeatedly with different data.

### Result Representation

Although a 64-bit unsigned container cannot represent a negative value in the mathematical sense when inputs are signed, `MUL_S32` stores the exact **64-bit two's complement bit pattern**—identical to what an RV32IM `mul`/`mulh` pair would produce:
- For a non-negative product $P$, the stored value is the ordinary unsigned 64-bit integer $P$.
- For a negative product $P$, the stored bit pattern read as an unsigned 64-bit integer is $2^{64} - |P|$.
- For the default sample inputs (`3000000` × `-4000000`), the stored words are `0x08434000` at `0(a2)` (low) and `0xFFFFF516` at `4(a2)` (high).

## Repository Contents

| File | Description |
| :--- | :--- |
| [`mul_s32.s`](mul_s32.s) | RV32I assembly program (`MAIN` harness + `MUL_S32` leaf subroutine) |
| [`mul_s32_ref.c`](mul_s32_ref.c) | C reference model mirroring RV32I operations and 11-case test suite |
| [`.gitignore`](.gitignore) | Ignores compiled binaries and platform artifacts |

## Algorithm

Since RV32I has no hardware multiply instruction, the product is computed with an unsigned **shift-and-add** loop on operand magnitudes, and the final sign is applied at the end:

1. **Sign determination:**
   $$s = (a \gg 31) \oplus (b \gg 31)$$
   computed with arithmetic right shifts (`srai`) and `xor`. Thus $s \neq 0$ if and only if the operands have opposite signs.
2. **Magnitudes:**
   $u_1 = |a|$ and $u_2 = |b|$ via `bgez` + `sub`. For $a = -2^{31}$ (`INT32_MIN`), two's complement negation leaves `0x80000000`, which interpreted as unsigned 32-bit is the exact magnitude $2^{31}$—no special case is needed.
3. **Shift-and-add loop (`t5:t0` and `t4:t3`):**
   The multiplier $u_2$ (`t1`) is inspected bit by bit from least significant to most significant:
   $$u_1 \cdot u_2 = u_1 b_0 + (u_1 \cdot 2) b_1 + (u_1 \cdot 4) b_2 + \dots$$
   - If the current LSB of `t1` is `1`, the 64-bit multiplicand `t5:t0` is added to the 64-bit accumulator `t4:t3`.
   - Each iteration shifts `t5:t0` left by 1 bit and `t1` right by 1 bit.
   - The loop exits as soon as `t1 == 0`, running at most 32 iterations.
4. **64-bit addition without a hardware carry flag:**
   ```text
   low  = low + addend_low
   carry = (low < addend_low)   # unsigned comparison via sltu
   high = high + addend_high + carry
   ```
5. **64-bit left shift by 1:**
   The MSB leaving `t0` (`srli t6, t0, 31`) is shifted into bit 0 of `t5` after `slli t5, t5, 1`.
6. **Sign correction (64-bit two's complement):**
   If $s \neq 0$, the accumulator is negated as $P = \sim P + 1$. The `+1` propagates into the high word only when the low word wraps to `0`, checked with `sltiu t6, t3, 1`. A zero product stays `0` (`~0 + 1 = 0`, carry out of bit 63 discarded).
7. **Overflow guarantee:**
   The product of two 32-bit signed integers satisfies $|P| \le 2^{62}$, which always fits in 64-bit two's complement without overflow.

### Worked Example (`5 × -3`)
- Sign flag $s \neq 0$ (opposite signs). Magnitudes: $u_1 = 5$ (`101b`), $u_2 = 3$ (`11b`).
- Iteration 1: LSB of `t1` is `1` → add `5` (`result = 5`). Shift: multiplicand becomes `10`, multiplier becomes `1`.
- Iteration 2: LSB of `t1` is `1` → add `10` (`result = 15`). Shift: multiplicand becomes `20`, multiplier becomes `0` → loop exits.
- Negation: `~15 + 1 = 0xFFFFFFFF_FFFFFFF1`, which is `-15` in 64-bit two's complement.

## Flowchart

```mermaid
flowchart TD
    A["START MUL_S32(a0, a1, a2)"] --> B["Load op1, op2 from memory<br/>sign = (op1 >> 31) XOR (op2 >> 31)"]
    B --> C["u1 = |op1| -> multiplicand (t5:t0)<br/>u2 = |op2| -> multiplier (t1)<br/>result t4:t3 = 0, t5 = 0"]
    C --> D{"multiplier t1 == 0 ?"}
    D -- "yes" --> E{"sign != 0 ?"}
    D -- "no" --> F{"multiplier LSB == 1 ?"}
    F -- "yes" --> G["result (t4:t3) += multiplicand (t5:t0)<br/>carry = (t3 < t0); t4 += t5 + carry"]
    F -- "no" --> H["multiplicand (t5:t0) <<= 1<br/>(MSB of t0 -> LSB of t5)<br/>multiplier (t1) >>= 1"]
    G --> H
    H --> D
    E -- "yes" --> I["(t4:t3) = ~(t4:t3) + 1 (64-bit negation)<br/>if low word wrapped to 0: t4 += 1"]
    E -- "no" --> J["Store t3 -> 0(a2), t4 -> 4(a2)"]
    I --> J
    J --> K["RET"]
```

## Development Workflow (C-First Translation)

The implementation was developed in two stages:
1. **RV32I-constrained C prototype (`mul_s32_ref.c`):** Written first using only operations directly available in RV32I (`add`, shifts, unsigned comparisons, bitwise logic) and explicit 32-bit `lo`/`hi` pairs.
2. **Line-by-line assembly translation (`mul_s32.s`):** Each C variable was mapped to a temporary register and translated directly (`bgez` + `sub` for `abs`, `andi` + `beq` for bit tests, `sltu` for carry, `not` + `addi` + `sltiu` for 64-bit negation).

| C Variable | Register | Role |
| :--- | :--- | :--- |
| `a` (`|a|`), `mcand_lo` | `t0` | Low word of multiplicand, shifted left each iteration |
| `b` (`|b|`), `mplier` | `t1` | Multiplier, shifted right each iteration |
| `sign` | `t2` | `0` or `-1` (`0xFFFFFFFF`) from `(a >> 31) ^ (b >> 31)` |
| `lo` / `hi` | `t3` / `t4` | 64-bit result accumulator (`t3` briefly holds `b`'s sign mask before clearing) |
| `mcand_hi` | `t5` | Upper 32 bits of multiplicand (receives bits shifted out of `t0`) |
| `carry`, temporaries | `t6` | Scratch register for LSB test, carry bit, and shifted MSB |

## Register Usage & Calling Convention

`MUL_S32` is a **leaf routine**: it makes no function calls, allocates no stack frame, and modifies only caller-saved temporary registers (`t0`–`t6`). Registers `a0`–`a2`, `sp`, and `s0`–`s11` are preserved.

| Register | Role in `MUL_S32` |
| :--- | :--- |
| `t0` | `|operand 1|` — multiplicand, low 32 bits (shifted left every step) |
| `t1` | `|operand 2|` — multiplier (shifted right every step) |
| `t2` | Sign flag of the result (`0` = non-negative, non-zero = negative) |
| `t3` | Result low word (briefly holds sign mask of operand 2 before clearing) |
| `t4` | Result high word |
| `t5` | Multiplicand high word (bits shifted out of `t0`) |
| `t6` | Scratch: multiplier LSB test, carry bit, saved MSB of multiplicand |

## Testing & Verification

### Running the Assembly in QtRvSim
1. Open [`mul_s32.s`](mul_s32.s) in [QtRvSim](https://github.com/cvut/qtrvsim) configured for **RV32I** (no M extension required).
2. Assemble and run until the `ebreak` instruction.
3. Inspect memory at `output` (`0x1008` for the low word, `0x100C` for the high word).
4. Change the `.word` values of `input_1` and `input_2` to test other cases.

### Running the C Reference Test Suite
```bash
gcc -Wall -Wextra -O2 mul_s32_ref.c -o mul_s32_ref
./mul_s32_ref
```

### Ground Truth & Test Vectors
Expected results were computed independently from the exact decimal product converted to 64-bit hexadecimal (and 64-bit two's complement for negative products). For `3000000 × -4000000`:
- $|P| = 12{,}000{,}000{,}000{,}000 = \text{0x00000AE9\_F7BCC000}$
- Two's complement: $\sim\text{0x00000AE9\_F7BCC000} + 1 = \text{0xFFFFF516\_08434000}$
- Low word at `0(a2)`: `0x08434000`, high word at `4(a2)`: `0xFFFFF516`.

| Operand 1 | Operand 2 | Expected High | Expected Low | Purpose |
| ---: | ---: | :--- | :--- | :--- |
| `3000000` | `-4000000` | `0xFFFFF516` | `0x08434000` | Sample data |
| `0` | `-5` | `0x00000000` | `0x00000000` | Zero with negative sign flag set |
| `1` | `1` | `0x00000000` | `0x00000001` | Smallest positive |
| `-1` | `1` | `0xFFFFFFFF` | `0xFFFFFFFF` | Result `-1` |
| `-1` | `-1` | `0x00000000` | `0x00000001` | Negative × negative = positive |
| `2147483647` | `2147483647` | `0x3FFFFFFF` | `0x00000001` | Largest positive (`INT32_MAX²`) |
| `-2147483648` | `-2147483648` | `0x40000000` | `0x00000000` | Both `INT32_MIN` |
| `-2147483648` | `2147483647` | `0xC0000000` | `0x80000000` | `INT32_MIN` edge |
| `-2147483648` | `-1` | `0x00000000` | `0x80000000` | Magnitude $2^{31}$ |
| `65536` | `65536` | `0x00000001` | `0x00000000` | Carry into high word |
| `123456789` | `-987654321` | `0xFE4ECEEB` | `0x0400AC7B` | Arbitrary values |

## References

- A. Waterman, K. Asanović (eds.): *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA* — RV32I instruction set.
- D. A. Patterson, J. L. Hennessy: *Computer Organization and Design, RISC-V Edition* — multiplication by shifting and adding.
- QtRvSim — RISC-V CPU simulator for education: https://github.com/cvut/qtrvsim
