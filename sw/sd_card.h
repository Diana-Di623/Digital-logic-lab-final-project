#ifndef SD_CARD_H
#define SD_CARD_H

/* Raw 512-byte sectors. Return 0 on success, negative error otherwise. */
int sd_init(void);
int sd_read_sector(unsigned int lba, unsigned char *dst);
int sd_write_sector(unsigned int lba, const unsigned char *src);
int sd_is_block_addressed(void);

#endif
