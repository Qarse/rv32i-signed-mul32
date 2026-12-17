#include <stdint.h>
#include <stdio.h>

/**
 * RV32I-equivalent C reference implementation of MUL_S32.
 * Mirrors the register operations and shift-and-add algorithm in mul_s32.s.
 */
void MUL_S32(const int32_t *op1_ptr, const int32_t *op2_ptr, uint32_t *res) {
    int32_t a = *op1_ptr, b = *op2_ptr;                         /* lw t0, lw t1 */
    uint32_t sign = (uint32_t)((a >> 31) ^ (b >> 31));          /* t2: 0 or 0xFFFFFFFF */
    uint32_t mcand_lo = (a < 0) ? 0u - (uint32_t)a : (uint32_t)a; /* t0 = |a| */
    uint32_t mplier   = (b < 0) ? 0u - (uint32_t)b : (uint32_t)b; /* t1 = |b| */
    uint32_t mcand_hi = 0, lo = 0, hi = 0;                      /* t5, t3, t4 */

    while (mplier != 0) {                                       /* mult_loop */
        if (mplier & 1u) {                                      /* current bit set? */
            lo += mcand_lo;                                     /* low word addition */
            uint32_t carry = (lo < mcand_lo);                   /* sltu t6, t3, t0 */
            hi += mcand_hi + carry;                             /* high word + carry */
        }
        mcand_hi = (mcand_hi << 1) | (mcand_lo >> 31);          /* shift 64-bit multiplicand */
        mcand_lo <<= 1;
        mplier >>= 1;                                           /* next multiplier bit */
    }
    if (sign != 0) {                                            /* end_mult: negate 64-bit */
        lo = ~lo;
        hi = ~hi;
        lo += 1u;
        hi += (lo == 0u);                                       /* sltiu t6, t3, 1 */
    }
    res[0] = lo;                                                /* sw t3, 0(a2) */
    res[1] = hi;                                                /* sw t4, 4(a2) */
}

typedef struct {
    int32_t op1;
    int32_t op2;
    uint32_t exp_hi;
    uint32_t exp_lo;
    const char *purpose;
} TestCase;

int main(void) {
    const TestCase tests[] = {
        { 3000000,       -4000000,      0xFFFFF516u, 0x08434000u, "sample data" },
        { 0,             -5,            0x00000000u, 0x00000000u, "zero, negative flag set" },
        { 1,             1,             0x00000000u, 0x00000001u, "smallest positive" },
        { -1,            1,             0xFFFFFFFFu, 0xFFFFFFFFu, "result -1" },
        { -1,            -1,            0x00000000u, 0x00000001u, "neg x neg = pos" },
        { 2147483647,    2147483647,    0x3FFFFFFFu, 0x00000001u, "largest positive" },
        { INT32_MIN,     INT32_MIN,     0x40000000u, 0x00000000u, "both INT_MIN" },
        { INT32_MIN,     2147483647,    0xC0000000u, 0x80000000u, "INT_MIN edge" },
        { INT32_MIN,     -1,            0x00000000u, 0x80000000u, "magnitude 2^31" },
        { 65536,         65536,         0x00000001u, 0x00000000u, "carry into high word" },
        { 123456789,     -987654321,    0xFE4ECEEBu, 0x0400AC7Bu, "arbitrary values" }
    };

    const size_t n = sizeof(tests) / sizeof(tests[0]);
    size_t passed = 0;

    for (size_t i = 0; i < n; ++i) {
        uint32_t res[2] = {0, 0};
        MUL_S32(&tests[i].op1, &tests[i].op2, res);

        uint64_t exact = (uint64_t)((int64_t)tests[i].op1 * (int64_t)tests[i].op2);
        uint32_t exact_lo = (uint32_t)(exact & 0xFFFFFFFFu);
        uint32_t exact_hi = (uint32_t)(exact >> 32);

        int ok = (res[0] == tests[i].exp_lo) &&
                 (res[1] == tests[i].exp_hi) &&
                 (res[0] == exact_lo) &&
                 (res[1] == exact_hi);

        if (ok) {
            ++passed;
            printf("[PASS] %11d * %11d -> hi=0x%08X lo=0x%08X (%s)\n",
                   tests[i].op1, tests[i].op2, res[1], res[0], tests[i].purpose);
        } else {
            printf("[FAIL] %11d * %11d -> got hi=0x%08X lo=0x%08X, expected hi=0x%08X lo=0x%08X (%s)\n",
                   tests[i].op1, tests[i].op2, res[1], res[0],
                   tests[i].exp_hi, tests[i].exp_lo, tests[i].purpose);
        }
    }

    printf("\nSummary: %zu/%zu tests passed.\n", passed, n);
    return (passed == n) ? 0 : 1;
}
