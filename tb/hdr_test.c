/* Firmware's-eye check of the generated header (M4).
 * Builds register values the way a driver would and compares them to values
 * worked out by hand from the spec. */
#include <stdio.h>
#include <stdint.h>
#include "demo_regs.h"

static int errors = 0;
static int checks = 0;

#define CHECK(name, got, exp) do { \
    checks++; \
    if ((uint32_t)(got) != (uint32_t)(exp)) { \
        printf("[FAIL] %s: got 0x%X expected 0x%X\n", name, (unsigned)(got), (unsigned)(exp)); \
        errors++; \
    } else { \
        printf("[PASS] %s = 0x%X\n", name, (unsigned)(got)); \
    } \
} while (0)

int main(void) {
    /* offsets */
    CHECK("CTRL offset",    DEMO_REGS_CTRL_OFFSET,    0x00);
    CHECK("STATUS offset",  DEMO_REGS_STATUS_OFFSET,  0x04);
    CHECK("SCRATCH offset", DEMO_REGS_SCRATCH_OFFSET, 0x08);
    CHECK("INTR offset",    DEMO_REGS_INTR_OFFSET,    0x0C);

    /* build a CTRL value: enable = 1, mode = 5 (binary 101 in bits 3:1) -> 1011 = 0xB */
    uint32_t ctrl = DEMO_REGS_CTRL_ENABLE_MASK
                  | ((5u << DEMO_REGS_CTRL_MODE_LSB) & DEMO_REGS_CTRL_MODE_MASK);
    CHECK("CTRL value", ctrl, 0xB);

    /* read the error code out of a STATUS value of 0xA1 (err_code = 0xA, busy = 1) */
    uint32_t status = 0xA1;
    CHECK("STATUS err_code", (status & DEMO_REGS_STATUS_ERR_CODE_MASK) >> DEMO_REGS_STATUS_ERR_CODE_LSB, 0xA);
    CHECK("STATUS busy",     (status & DEMO_REGS_STATUS_BUSY_MASK)     >> DEMO_REGS_STATUS_BUSY_LSB,     0x1);

    /* to clear only one INTR bit, firmware writes just that bit's mask */
    CHECK("INTR clear done", DEMO_REGS_INTR_DONE_MASK, 0x1);
    CHECK("INTR clear err",  DEMO_REGS_INTR_ERR_MASK,  0x2);

    /* reset value */
    CHECK("SCRATCH reset", DEMO_REGS_SCRATCH_VAL_RESET, 0xDEADBEEF);

    printf("%d/%d checks passed\n", checks - errors, checks);
    return errors ? 1 : 0;
}
