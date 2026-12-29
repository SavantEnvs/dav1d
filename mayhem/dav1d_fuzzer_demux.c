// The dav1d CLI's input demuxers (tools/input: IVF, Annex B, Section 5), driven through their own entry points
// input_open (format probing by content, as `dav1d -i file` does), input_read and input_close. The demuxers read
// a file by name, so each input is written to a fresh temp file (in $TMPDIR, default /tmp) that is removed again.
#include "config.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <dav1d/data.h>

#include "input/input.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    const char *dir = getenv("TMPDIR");
    char path[4096];
    snprintf(path, sizeof(path), "%s/dav1d-demux-XXXXXX", dir && *dir ? dir : "/tmp");
    int fd = mkstemp(path);
    if (fd < 0) return 0;
    size_t off = 0;
    while (off < size) {
        ssize_t n = write(fd, data + off, size - off);
        if (n <= 0) break;
        off += (size_t) n;
    }
    close(fd);

    DemuxerContext *ctx = NULL;
    unsigned fps[2], timebase[2], num_frames = 0;
    if (input_open(&ctx, NULL, path, fps, &num_frames, timebase) == 0) {
        Dav1dData buf;
        memset(&buf, 0, sizeof(buf));
        int n = 0;
        while (input_read(ctx, &buf) == 0 && n++ < 100000) {
            if (buf.sz) dav1d_data_unref(&buf);
        }
        input_seek(ctx, 0);
        input_close(ctx);
    }
    unlink(path);
    return 0;
}
