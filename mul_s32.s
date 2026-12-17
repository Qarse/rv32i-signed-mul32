# -------------------------------------------------------------------
# Signed 32-bit Multiplication with a 64-bit Result (RV32I)
# -------------------------------------------------------------------
# Task description:
#   Multiplication of two 32-bit signed integers stored in memory.
#   Uses only base RV32I instructions (no M extension: mul/mulh).
#   The 64-bit two's complement product is stored in little-endian order.
#   Inputs:  a0, a1 = operand addresses; a2 = result address.
#   Output:  64-bit result written to 0(a2) (low) and 4(a2) (high).
# -------------------------------------------------------------------


# Definitions
# -------------------------------------------------------------------

# Data memory initialization
.org 0x00001000
.data

# Sample test data: 3,000,000 * -4,000,000 = -12,000,000,000,000
# Expected output: 0x08434000 (low at 0(a2)), 0xFFFFF516 (high at 4(a2))
input_1:    .word   3000000     # 0x002DC6C0
input_2:    .word   -4000000    # 0xFFC2F700
output:     .space  8


# Code segment
.org 0x00000200
.text

# -------------------------------------------------------------------
# MAIN program
# -------------------------------------------------------------------
# Purpose: Prepare the inputs and call the MUL_S32 subroutine
# -------------------------------------------------------------------

MAIN:

    # Prepare input parameters for the subroutine
    la      a0, input_1
    la      a1, input_2
    la      a2, output

# Infinite loop: Call the subroutine repeatedly
LOOP:
    call    MUL_S32
    ebreak
    j       LOOP


# ===================================================================
#                           SUBROUTINE(S)
# ===================================================================


# -------------------------------------------------------------------
# MUL_S32
# -------------------------------------------------------------------
# Purpose: Multiplication of two 32-bit signed integers
# -------------------------------------------------------------------
# INPUT(S):
#   a0 - Address of operand 1
#   a1 - Address of operand 2
#   a2 - Address of 64-bit result (little endian)
# OUTPUT(S):
#   Result at the given address: low word at 0(a2), high word at 4(a2)
# REGISTER USAGE:
#   t0 - |operand 1| (multiplicand, low 32 bits)
#   t1 - |operand 2| (multiplier)
#   t2 - sign flag (0 = positive result, non-zero = negative)
#   t3 - result low word (temporarily the sign mask of operand 2)
#   t4 - result high word
#   t5 - multiplicand high word
#   t6 - temporary (LSB test, carry, saved MSB)
# -------------------------------------------------------------------

MUL_S32:
    lw      t0, 0(a0)           # load first operand from memory
    lw      t1, 0(a1)           # load second operand from memory
    srai    t2, t0, 31          # extract sign mask of operand 1
    srai    t3, t1, 31          # extract sign mask of operand 2
    xor     t2, t2, t3          # determine result sign flag

    bgez    t0, skip_abs_t0     # skip if operand 1 is non-negative
    sub     t0, zero, t0        # t0 = -t0 (absolute value of operand 1)
skip_abs_t0:

    bgez    t1, skip_abs_t1     # skip if operand 2 is non-negative
    sub     t1, zero, t1        # t1 = -t1 (absolute value of operand 2)
skip_abs_t1:

    li      t3, 0               # init result low word to 0
    li      t4, 0               # init result high word to 0
    li      t5, 0               # init multiplicand high word to 0

mult_loop:
    beq     t1, zero, end_mult  # exit loop if multiplier becomes 0

    andi    t6, t1, 1           # check LSB of multiplier
    beq     t6, zero, shift     # if LSB is 0, skip addition

    # 64-bit addition: result (t4:t3) += multiplicand (t5:t0)
    add     t3, t3, t0          # add low words into result low
    sltu    t6, t3, t0          # detect carry-out from low-word addition
    add     t4, t4, t5          # add high words into result high
    add     t4, t4, t6          # add carry bit to result high

shift:
    srli    t6, t0, 31          # save MSB of multiplicand low
    slli    t0, t0, 1           # shift multiplicand low left by 1
    slli    t5, t5, 1           # shift multiplicand high left by 1
    or      t5, t5, t6          # move saved MSB into multiplicand high LSB
    srli    t1, t1, 1           # shift multiplier right to check next bit
    j       mult_loop           # repeat for the next bit

end_mult:
    beq     t2, zero, store_res # skip negation if result should be positive

    not     t3, t3              # 1's complement of result low
    not     t4, t4              # 1's complement of result high
    addi    t3, t3, 1           # add 1 to low word (2's complement)
    sltiu   t6, t3, 1           # check for carry-out from low word
    add     t4, t4, t6          # add carry to high word

store_res:
    sw      t3, 0(a2)           # store lower 32 bits to memory
    sw      t4, 4(a2)           # store upper 32 bits to memory

    ret                         # return to caller
