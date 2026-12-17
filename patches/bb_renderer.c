#include "bb_renderer.h"
#include "bb_hash.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const uint8_t k_palette[64][4] = {
    {84,84,84,255},{0,30,116,255},{8,16,144,255},{48,0,136,255},
    {68,0,100,255},{92,0,48,255},{84,4,0,255},{60,24,0,255},
    {32,42,0,255},{8,58,0,255},{0,64,0,255},{0,60,0,255},
    {0,50,60,255},{0,0,0,255},{0,0,0,255},{0,0,0,255},
    {152,150,152,255},{8,76,196,255},{48,50,236,255},{92,30,228,255},
    {136,20,176,255},{160,20,100,255},{152,34,32,255},{120,60,0,255},
    {84,90,0,255},{40,114,0,255},{8,124,0,255},{0,118,40,255},
    {0,102,120,255},{0,0,0,255},{0,0,0,255},{0,0,0,255},
    {236,238,236,255},{76,154,236,255},{120,124,236,255},{176,98,236,255},
    {228,84,236,255},{236,88,180,255},{236,106,100,255},{212,136,32,255},
    {160,170,0,255},{116,196,0,255},{76,208,32,255},{56,204,108,255},
    {56,180,204,255},{60,60,60,255},{0,0,0,255},{0,0,0,255},
    {236,238,236,255},{168,204,236,255},{188,188,236,255},{212,178,236,255},
    {236,174,236,255},{236,174,212,255},{236,180,176,255},{228,196,144,255},
    {204,210,120,255},{180,222,120,255},{168,226,144,255},{152,226,180,255},
    {160,214,228,255},{160,162,160,255},{0,0,0,255},{0,0,0,255}
};

typedef struct BBFastFrameCtx {
    const uint8_t *chr_banks[2];
    const uint8_t *nt[4];
    uint8_t palette_nes[32];
    uint32_t palette_rgba[32];
    unsigned scroll_x;
    unsigned scroll_y;
    uint8_t bg_chr_idx;
    uint8_t spr_chr_idx;
    uint8_t spr_height;
    uint8_t show_bg;
    uint8_t show_sprites;
    uint8_t bg_left_col;
    uint8_t spr_left_col;
} BBFastFrameCtx;

static void init_frame_ctx(const BBRuntime *rt, BBFastFrameCtx *ctx) {
    const BBPpuState *p = &rt->ppu;
    uint8_t mirroring = (uint8_t)(rt->mmc1.control & 3u);
    uint8_t gray_mask = (p->mask & 0x01u) ? 0x30u : 0x3Fu;
    unsigned i;

    if (rt->rom && rt->rom->chr && rt->rom->chr_size >= 0x1000u) {
        size_t b0 = (size_t)bb_mmc1_map_chr_4k(&rt->mmc1, 0x0000u) * 0x1000u;
        size_t b1 = (size_t)bb_mmc1_map_chr_4k(&rt->mmc1, 0x1000u) * 0x1000u;
        ctx->chr_banks[0] = (b0 + 0x1000u <= rt->rom->chr_size) ? (rt->rom->chr + b0) : NULL;
        ctx->chr_banks[1] = (b1 + 0x1000u <= rt->rom->chr_size) ? (rt->rom->chr + b1) : NULL;
    } else {
        ctx->chr_banks[0] = NULL;
        ctx->chr_banks[1] = NULL;
    }

    if (mirroring == 0u) {
        ctx->nt[0] = &p->vram[0x2000u]; ctx->nt[1] = &p->vram[0x2000u];
        ctx->nt[2] = &p->vram[0x2000u]; ctx->nt[3] = &p->vram[0x2000u];
    } else if (mirroring == 1u) {
        ctx->nt[0] = &p->vram[0x2400u]; ctx->nt[1] = &p->vram[0x2400u];
        ctx->nt[2] = &p->vram[0x2400u]; ctx->nt[3] = &p->vram[0x2400u];
    } else if (mirroring == 2u) {
        ctx->nt[0] = &p->vram[0x2000u]; ctx->nt[1] = &p->vram[0x2400u];
        ctx->nt[2] = &p->vram[0x2000u]; ctx->nt[3] = &p->vram[0x2400u];
    } else {
        ctx->nt[0] = &p->vram[0x2000u]; ctx->nt[1] = &p->vram[0x2000u];
        ctx->nt[2] = &p->vram[0x2400u]; ctx->nt[3] = &p->vram[0x2400u];
    }

    for (i = 0u; i < 32u; i++) {
        unsigned idx = (i & 0x13u) == 0x10u ? (i & 0x0Fu) : i;
        uint8_t nes = (uint8_t)(p->vram[0x3F00u + idx] & gray_mask);
        uint32_t rgba_word;
        ctx->palette_nes[i] = nes;
        memcpy(&rgba_word, k_palette[nes], 4u);
        ctx->palette_rgba[i] = rgba_word;
    }

    {
        unsigned coarse_x = p->temp_addr & 31u;
        unsigned coarse_y = (p->temp_addr >> 5) & 31u;
        unsigned base_nt = (p->temp_addr >> 10) & 3u;
        unsigned fine_y = (p->temp_addr >> 12) & 7u;
        ctx->scroll_x = (base_nt & 1u) * 256u + coarse_x * 8u + p->fine_x;
        ctx->scroll_y = ((base_nt >> 1) & 1u) * 240u + (coarse_y % 30u) * 8u + fine_y;
    }

    ctx->bg_chr_idx = (p->ctrl & 0x10u) ? 1u : 0u;
    ctx->spr_chr_idx = (p->ctrl & 0x08u) ? 1u : 0u;
    ctx->spr_height = (p->ctrl & 0x20u) ? 16u : 8u;
    ctx->show_bg = (p->mask & 0x08u) ? 1u : 0u;
    ctx->show_sprites = (p->mask & 0x10u) ? 1u : 0u;
    ctx->bg_left_col = (p->mask & 0x02u) ? 1u : 0u;
    ctx->spr_left_col = (p->mask & 0x04u) ? 1u : 0u;
}

static void render_scanline_slots(const BBRuntime *rt,
                                  const BBFastFrameCtx *ctx,
                                  unsigned y,
                                  uint8_t *slot_row) {
    const BBPpuState *p = &rt->ppu;
    uint8_t bg_opaque[256];
    uint8_t sprite_claimed[256];

    if (ctx->show_bg) {
        unsigned global_y = y + ctx->scroll_y;
        unsigned table_y;
        unsigned local_y;
        unsigned tile_y;
        unsigned row;
        unsigned attr_row;
        unsigned attr_y_shift;
        const uint8_t *bg_chr = ctx->chr_banks[ctx->bg_chr_idx];
        unsigned x = 0u;

        if (global_y >= 480u) global_y -= 480u;
        if (global_y >= 240u) {
            table_y = 2u;
            local_y = global_y - 240u;
        } else {
            table_y = 0u;
            local_y = global_y;
        }

        tile_y = local_y >> 3;
        row = local_y & 7u;
        attr_row = (tile_y >> 2) * 8u;
        attr_y_shift = (tile_y & 2u) ? 4u : 0u;

        while (x < 256u) {
            unsigned global_x = (x + ctx->scroll_x) & 511u;
            unsigned table = table_y + (global_x >> 8);
            unsigned local_x = global_x & 255u;
            unsigned tile_x = local_x >> 3;
            unsigned fine_x = local_x & 7u;
            const uint8_t *nt = ctx->nt[table];
            uint8_t tile = nt[tile_y * 32u + tile_x];
            uint8_t attr = nt[0x3C0u + attr_row + (tile_x >> 2)];
            unsigned pal_base = ((attr >> (attr_y_shift + ((tile_x & 2u) ? 2u : 0u))) & 3u) * 4u;
            uint8_t p0 = bg_chr ? bg_chr[(unsigned)tile * 16u + row] : 0u;
            uint8_t p1 = bg_chr ? bg_chr[(unsigned)tile * 16u + row + 8u] : 0u;
            unsigned count = 8u - fine_x;
            unsigned k;

            if (x + count > 256u) count = 256u - x;

            for (k = 0u; k < count; k++) {
                unsigned bit = 7u - (fine_x + k);
                unsigned val = ((p0 >> bit) & 1u) | (((p1 >> bit) & 1u) << 1);
                unsigned px = x + k;
                if (val && (px >= 8u || ctx->bg_left_col)) {
                    slot_row[px] = (uint8_t)(pal_base + val);
                    bg_opaque[px] = 1u;
                } else {
                    slot_row[px] = 0u;
                    bg_opaque[px] = 0u;
                }
            }
            x += count;
        }
    } else {
        memset(slot_row, 0, 256u);
        memset(bg_opaque, 0, 256u);
    }

    if (!ctx->show_sprites) return;

    memset(sprite_claimed, 0, 256u);

    {
        unsigned spr_h = ctx->spr_height;
        int i;
        for (i = 0; i < 64; i++) {
            const uint8_t *s = &p->oam[(size_t)i * 4u];
            unsigned sy = (unsigned)s[0] + 1u;
            unsigned sx;
            unsigned row;
            uint8_t tile;
            uint8_t attr;
            const uint8_t *chr;
            uint16_t pat_off;
            uint8_t p0;
            uint8_t p1;
            unsigned behind;
            unsigned spr_pal;
            unsigned hflip;
            unsigned col;
            unsigned min_col;

            if (y < sy || y >= sy + spr_h) continue;
            sx = s[3];
            row = y - sy;
            tile = s[1];
            attr = s[2];

            if (attr & 0x80u) row = spr_h - 1u - row;

            if (spr_h == 16u) {
                chr = ctx->chr_banks[tile & 1u];
                tile &= 0xFEu;
                if (row >= 8u) { tile++; row -= 8u; }
                pat_off = (uint16_t)((unsigned)tile * 16u + row);
            } else {
                chr = ctx->chr_banks[ctx->spr_chr_idx];
                pat_off = (uint16_t)((unsigned)tile * 16u + row);
            }

            p0 = chr ? chr[pat_off] : 0u;
            p1 = chr ? chr[pat_off + 8u] : 0u;
            if ((p0 | p1) == 0u) continue;

            behind = (attr & 0x20u) != 0u;
            spr_pal = 0x10u + (attr & 3u) * 4u;
            hflip = (attr & 0x40u) != 0u;
            min_col = (!ctx->spr_left_col && sx < 8u) ? (8u - sx) : 0u;

            for (col = min_col; col < 8u; col++) {
                unsigned px = sx + col;
                unsigned bit;
                unsigned val;
                if (px >= 256u) break;
                if (sprite_claimed[px]) continue;
                bit = hflip ? col : (7u - col);
                val = ((p0 >> bit) & 1u) | (((p1 >> bit) & 1u) << 1);
                if (!val) continue;
                sprite_claimed[px] = 1u;
                if (!behind || !bg_opaque[px]) {
                    slot_row[px] = (uint8_t)(spr_pal + val);
                }
            }
        }
    }
}

int bb_render_palette_indices(const BBRuntime *rt, uint8_t *indices, size_t stride) {
    BBFastFrameCtx ctx;
    uint8_t slot_row[256];
    unsigned y, x;
    if (!rt || !indices || stride < BB_FRAME_WIDTH) return 0;
    init_frame_ctx(rt, &ctx);
    for (y = 0u; y < BB_FRAME_HEIGHT; y++) {
        uint8_t *dst = indices + (size_t)y * stride;
        render_scanline_slots(rt, &ctx, y, slot_row);
        for (x = 0u; x < 256u; x++) {
            dst[x] = ctx.palette_nes[slot_row[x]];
        }
    }
    return 1;
}

int bb_render_rgba(const BBRuntime *rt, uint8_t *rgba, size_t stride) {
    BBFastFrameCtx ctx;
    uint8_t slot_row[256];
    unsigned y, x;
    if (!rt || !rgba || stride < BB_FRAME_WIDTH * 4u) return 0;
    init_frame_ctx(rt, &ctx);
    for (y = 0u; y < BB_FRAME_HEIGHT; y++) {
        uint8_t *dst = rgba + (size_t)y * stride;
        render_scanline_slots(rt, &ctx, y, slot_row);
        for (x = 0u; x < 256u; x++) {
            memcpy(dst + (size_t)x * 4u, &ctx.palette_rgba[slot_row[x]], 4u);
        }
    }
    return 1;
}

int bb_analyze_palette_frame(const uint8_t *indices, size_t stride, BBFrameInfo *info) {
    uint8_t flat[BB_FRAME_PIXELS];
    uint8_t digest[32];
    uint8_t seen[64] = {0};
    unsigned x, y;
    if (!indices || !info || stride < BB_FRAME_WIDTH) return 0;
    memset(info, 0, sizeof(*info));
    info->backdrop_index = indices[0] & 0x3Fu;
    for (y = 0; y < BB_FRAME_HEIGHT; y++) for (x = 0; x < BB_FRAME_WIDTH; x++) {
        uint8_t v = indices[(size_t)y * stride + x] & 0x3Fu;
        flat[(size_t)y * BB_FRAME_WIDTH + x] = v;
        seen[v] = 1u;
        if (v != info->backdrop_index) info->non_backdrop_pixels++;
    }
    for (x = 0; x < 64u; x++) if (seen[x]) info->distinct_palette_indices++;
    info->crc32 = bb_crc32(flat, sizeof(flat));
    bb_sha256(flat, sizeof(flat), digest);
    bb_hex(digest, sizeof(digest), info->sha256);
    return 1;
}

static void put16(uint8_t *p, uint16_t value) { p[0] = (uint8_t)value; p[1] = (uint8_t)(value >> 8); }
static void put32(uint8_t *p, uint32_t value) { p[0]=(uint8_t)value; p[1]=(uint8_t)(value>>8); p[2]=(uint8_t)(value>>16); p[3]=(uint8_t)(value>>24); }

int bb_write_bmp(const char *path, const uint8_t *rgba, uint32_t width, uint32_t height, uint32_t stride) {
    FILE *f;
    uint8_t header[54], *rowbuf;
    uint32_t y, x, row = width * 4u, total = 54u + row * height;
    if (!path || !rgba || !width || !height || stride < row) return 0;
    f = fopen(path, "wb");
    if (!f) return 0;
    memset(header, 0, sizeof(header)); header[0]='B'; header[1]='M';
    put32(header+2,total); put32(header+10,54u); put32(header+14,40u); put32(header+18,width); put32(header+22,height);
    put16(header+26,1u); put16(header+28,32u); put32(header+34,row*height);
    if (fwrite(header,1,sizeof(header),f)!=sizeof(header)) { fclose(f); return 0; }
    rowbuf = (uint8_t *)malloc(row); if (!rowbuf) { fclose(f); return 0; }
    for (y=0;y<height;y++) {
        const uint8_t *src=rgba+(size_t)(height-1u-y)*stride;
        for (x=0;x<width;x++) { rowbuf[x*4u]=src[x*4u+2u]; rowbuf[x*4u+1u]=src[x*4u+1u]; rowbuf[x*4u+2u]=src[x*4u]; rowbuf[x*4u+3u]=255u; }
        if (fwrite(rowbuf,1,row,f)!=row) { free(rowbuf); fclose(f); return 0; }
    }
    free(rowbuf);
    return fclose(f)==0;
}
