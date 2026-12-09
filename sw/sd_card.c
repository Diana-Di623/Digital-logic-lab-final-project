#include "sd_card.h"
#include "v4io.h"

/* 25 MHz timer; unsigned subtraction handles rollover. */
#define SD_TIMEOUT_BYTE 250000u
#define SD_TIMEOUT_TOKEN 25000000u
#define SD_TIMEOUT_INIT 50000000u

static int block_addressed;
static int initialized;

static int expired(unsigned int start, unsigned int limit)
{
    return (unsigned int)(TIMER - start) >= limit;
}

static int transfer(unsigned char out)
{
    unsigned int start = TIMER;
    SD_DATA = out;
    /* A posted MMIO write takes a clock to enter the byte engine. */
    while ((SD_STATUS & 1u) == 0u) {
        if (expired(start, SD_TIMEOUT_BYTE)) return -1;
    }
    while ((SD_STATUS & 1u) != 0u) {
        if (expired(start, SD_TIMEOUT_BYTE)) return -1;
    }
    return (int)(SD_DATA & 255u);
}

static void deselect(void)
{
    SD_CTRL = 0u;
    (void)transfer(0xffu); /* extra eight clocks after CS rises */
}

/* CS must already be asserted. Response is R1, with up to 8 dummy bytes. */
static int command(unsigned char cmd, unsigned int arg, unsigned char crc)
{
    int r, i;
    /* At least eight idle clocks separate successive command frames. */
    if (transfer(0xffu) < 0) return -1;
    if (transfer((unsigned char)(0x40u | cmd)) < 0) return -1;
    if (transfer((unsigned char)(arg >> 24)) < 0) return -1;
    if (transfer((unsigned char)(arg >> 16)) < 0) return -1;
    if (transfer((unsigned char)(arg >> 8)) < 0) return -1;
    if (transfer((unsigned char)arg) < 0) return -1;
    if (transfer(crc) < 0) return -1;
    for (i = 0; i < 10; ++i) {
        r = transfer(0xffu);
        if (r < 0 || (r & 0x80) == 0) return r;
    }
    return -2;
}

int sd_is_block_addressed(void)
{
    return initialized && block_addressed;
}

int sd_init(void)
{
    int r, i, v;
    unsigned int start;
    initialized = 0;
    block_addressed = 0;
    SD_CTRL = 0u;
    SD_DIV = 31u; /* 25 MHz / 2 / 32 = 390.625 kHz */
    start = TIMER;
    while (!expired(start, 50000u)) {} /* 2 ms power-up margin */
    for (i = 0; i < 10; ++i) if (transfer(0xffu) < 0) return -1;

    start = TIMER;
    do {
        SD_CTRL = 1u;
        r = command(0u, 0u, 0x95u);
        deselect();
        if (r == 1) break;
    } while (!expired(start, SD_TIMEOUT_INIT));
    if (r != 1) return -2;

    SD_CTRL = 1u;
    r = command(8u, 0x1aau, 0x87u);
    if (r != 1) { deselect(); return -3; } /* SD v2+ / SDHC */
    for (i = 0; i < 4; ++i) {
        v = transfer(0xffu);
        if (v < 0) { deselect(); return -1; }
        if (i == 2 && v != 1) { deselect(); return -3; }
        if (i == 3 && v != 0xaa) { deselect(); return -3; }
    }
    deselect();

    start = TIMER;
    do {
        SD_CTRL = 1u;
        r = command(55u, 0u, 0x01u);
        if (r < 0 || r > 1) { deselect(); return -4; }
        r = command(41u, 0x40000000u, 0x01u); /* ACMD41 HCS */
        deselect();
        if (r == 0) break;
        if (r < 0 || r > 1) return -4;
    } while (!expired(start, SD_TIMEOUT_INIT));
    if (r != 0) return -5;

    SD_CTRL = 1u;
    r = command(58u, 0u, 0x01u);
    if (r != 0) { deselect(); return -6; }
    v = transfer(0xffu);
    if (v < 0 || (v & 0x80) == 0) { deselect(); return -6; }
    block_addressed = (v & 0x40) != 0;
    for (i = 0; i < 3; ++i) if (transfer(0xffu) < 0) { deselect(); return -1; }
    deselect();

    if (!block_addressed) {
        SD_CTRL = 1u;
        r = command(16u, 512u, 0x01u); /* byte-addressed SDSC */
        deselect();
        if (r != 0) return -7;
    }
    SD_DIV = 1u; /* 6.25 MHz data transfer, conservative for wiring */
    initialized = 1;
    return 0;
}

static int sector_arg(unsigned int lba, unsigned int *arg)
{
    if (!initialized) return -8;
    if (!block_addressed && lba > 0x007fffffu) return -9;
    *arg = block_addressed ? lba : (lba << 9);
    return 0;
}

int sd_read_sector(unsigned int lba, unsigned char *dst)
{
    unsigned int arg, start;
    int r, i;
    if (!dst || sector_arg(lba, &arg) != 0) return -8;
    SD_CTRL = 1u;
    r = command(17u, arg, 0x01u);
    if (r != 0) { deselect(); return -10; }
    start = TIMER;
    do {
        r = transfer(0xffu);
        if (r == 0xfe) break;
        if (r < 0 || (r != 0xff && r != 0x00)) { deselect(); return -11; }
    } while (!expired(start, SD_TIMEOUT_TOKEN));
    if (r != 0xfe) { deselect(); return -12; }
    for (i = 0; i < 512; ++i) {
        r = transfer(0xffu);
        if (r < 0) { deselect(); return -1; }
        dst[i] = (unsigned char)r;
    }
    if (transfer(0xffu) < 0 || transfer(0xffu) < 0) { deselect(); return -1; }
    deselect();
    return 0;
}

int sd_write_sector(unsigned int lba, const unsigned char *src)
{
    unsigned int arg, start;
    int r, i;
    if (!src || sector_arg(lba, &arg) != 0) return -8;
    SD_CTRL = 1u;
    r = command(24u, arg, 0x01u);
    if (r != 0) { deselect(); return -13; }
    if (transfer(0xffu) < 0 || transfer(0xfeu) < 0) { deselect(); return -1; }
    for (i = 0; i < 512; ++i) {
        if (transfer(src[i]) < 0) { deselect(); return -1; }
    }
    if (transfer(0xffu) < 0 || transfer(0xffu) < 0) { deselect(); return -1; }
    r = transfer(0xffu);
    if (r < 0 || (r & 0x1f) != 0x05) { deselect(); return -14; }
    start = TIMER;
    do {
        r = transfer(0xffu);
        if (r == 0xff) { deselect(); return 0; }
        if (r < 0) { deselect(); return -1; }
    } while (!expired(start, SD_TIMEOUT_TOKEN));
    deselect();
    return -15;
}
