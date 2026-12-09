#include "sd_card.h"
#include "v4io.h"

static unsigned char sector[512];

static void hex_digit(unsigned int x)
{
    x &= 15u;
    pc((char)(x < 10u ? '0' + x : 'A' + x - 10u));
}

static void hex_byte(unsigned int x)
{
    hex_digit(x >> 4);
    hex_digit(x);
}

static void newline(void)
{
    pc(CR);
}

/* Read-only diagnostic app; returns to the UART shell. */
int main(void)
{
    int rc, row, col;
    ps("SD: initializing..."); newline();
    rc = sd_init();
    if (rc != 0) {
        ps("SD init failed, code "); pdec((unsigned int)(-rc)); newline();
        return rc;
    }
    ps("SD ready, addressing: ");
    ps(sd_is_block_addressed() ? "SDHC block" : "SDSC byte");
    newline();
    rc = sd_read_sector(0u, sector);
    if (rc != 0) {
        ps("Read LBA 0 failed, code "); pdec((unsigned int)(-rc)); newline();
        return rc;
    }
    ps("LBA 0, first 64 bytes:"); newline();
    for (row = 0; row < 4; ++row) {
        for (col = 0; col < 16; ++col) {
            hex_byte(sector[row * 16 + col]);
            pc(' ');
        }
        newline();
    }
    ps("sector signature: ");
    hex_byte(sector[510]); hex_byte(sector[511]); newline();
    return 0;
}
