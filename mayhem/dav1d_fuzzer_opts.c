// Decode harness whose dav1d settings come from the input: IVF input like upstream's dav1d_fuzzer.c, but bytes
// 28..31 of the 32-byte IVF header (unused by IVF) pick operating_point, all_layers, apply_grain,
// strict_std_compliance, output_invisible_frames, inloop_filters, thread counts and a dav1d_flush() cadence.
// This reaches operating-point/SVC selection, film grain application and flush paths the stock harness never varies.
#include "config.h"

#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include <dav1d/dav1d.h>

static unsigned r32le(const uint8_t *const p) {
    return ((uint32_t)p[3] << 24U) | (p[2] << 16U) | (p[1] << 8U) | p[0];
}

#define FUZZ_MAX_SIZE (4096 * 4096)

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    Dav1dSettings settings = { 0 };
    Dav1dContext *ctx = NULL;
    Dav1dPicture pic;
    const uint8_t *ptr = data;
    int have_seq_hdr = 0;
    int err;

    if (size < 32) return 0; // IVF header size, upstream's dav1d_fuzzer.c does the same
    const uint8_t b0 = data[28], b1 = data[29], b2 = data[30], b3 = data[31];
    ptr += 32;

    dav1d_default_settings(&settings);
    settings.operating_point = b0 & 0x1f;                    // valid range 0..31
    settings.all_layers = b1 & 1;
    settings.apply_grain = (b1 >> 1) & 1;
    settings.strict_std_compliance = (b1 >> 2) & 1;
    settings.output_invisible_frames = (b1 >> 3) & 1;
    settings.inloop_filters = (enum Dav1dInloopFilterType)((b1 >> 4) & 0xf); // bitmask of the 4 filters
    settings.n_threads = (b2 & 3) + 1;
    settings.max_frame_delay = ((b2 >> 2) & 3) + 1;
    settings.frame_size_limit = FUZZ_MAX_SIZE;
    const unsigned flush_every = b3 & 7;                      // 0 = never

    if (dav1d_open(&ctx, &settings) < 0) return 0;

    unsigned n_frames = 0;
    while (ptr <= data + size - 12) {
        Dav1dData buf;
        uint8_t *p;

        size_t frame_size = r32le(ptr);
        ptr += 12;

        if (frame_size > size || ptr > data + size - frame_size)
            break;
        if (!frame_size) continue;

        if (!have_seq_hdr) {
            Dav1dSequenceHeader seq;
            if (dav1d_parse_sequence_header(&seq, ptr, frame_size) != 0) {
                ptr += frame_size;
                continue;
            }
            have_seq_hdr = 1;
        }

        p = dav1d_data_create(&buf, frame_size);
        if (!p) break;
        memcpy(p, ptr, frame_size);
        ptr += frame_size;

        do {
            if ((err = dav1d_send_data(ctx, &buf)) < 0) {
                if (err != DAV1D_ERR(EAGAIN))
                    break;
            }
            memset(&pic, 0, sizeof(pic));
            err = dav1d_get_picture(ctx, &pic);
            if (err == 0)
                dav1d_picture_unref(&pic);
            else if (err != DAV1D_ERR(EAGAIN))
                break;
        } while (buf.sz > 0);

        if (buf.sz > 0)
            dav1d_data_unref(&buf);

        if (flush_every && ++n_frames % flush_every == 0)
            dav1d_flush(ctx);
    }

    // drain
    do {
        memset(&pic, 0, sizeof(pic));
        err = dav1d_get_picture(ctx, &pic);
        if (err == 0)
            dav1d_picture_unref(&pic);
    } while (err == 0);

    dav1d_close(&ctx);
    return 0;
}
