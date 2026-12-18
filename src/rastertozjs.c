/*
 * rastertozjs - CUPS filter for the HP LaserJet Professional P1606dn on macOS.
 *
 * macOS's own filters turn any print job into CUPS raster pages (8-bit gray).
 * This filter dithers each page to 1-bit PBM, pads it to the full sheet and
 * pipes the pages into foo2zjs, which produces the ZjStream data the printer
 * understands. Two-sided printing is passed to foo2zjs (-d1/-d2/-d3).
 *
 * Usage (called by CUPS): rastertozjs job user title copies options [file]
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the Free
 * Software Foundation; either version 2 of the License, or (at your option)
 * any later version. See the LICENSE file.
 */
#include <cups/cups.h>
#include <cups/raster.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

/*
 * Paper position correction, in millimetres. Printers place the page slightly
 * differently; measure yours with tools/measurement-sheet.ps and pass the
 * values to install.sh (--shift-up / --shift-right), which sets these at
 * build time. Positive SHIFT_RIGHT_MM moves output right, positive
 * SHIFT_UP_MM moves it up. Default: no correction.
 */
#ifndef SHIFT_RIGHT_MM
#define SHIFT_RIGHT_MM 0.0
#endif
#ifndef SHIFT_UP_MM
#define SHIFT_UP_MM 0.0
#endif

#ifndef FOO2ZJS
#define FOO2ZJS "/Library/Printers/foo2zjs/bin/foo2zjs"
#endif

static const unsigned char bayer8[8][8] = {
    { 0, 32,  8, 40,  2, 34, 10, 42}, {48, 16, 56, 24, 50, 18, 58, 26},
    {12, 44,  4, 36, 14, 46,  6, 38}, {60, 28, 52, 20, 62, 30, 54, 22},
    { 3, 35, 11, 43,  1, 33,  9, 41}, {51, 19, 59, 27, 49, 17, 57, 25},
    {15, 47,  7, 39, 13, 45,  5, 37}, {63, 31, 55, 23, 61, 29, 53, 21}};

/* foo2zjs paper code from the page size in points */
static int paper_code(unsigned w, unsigned h)
{
    struct { unsigned w, h; int code; } sizes[] = {
        {612, 792, 1}, {612, 1008, 5}, {522, 756, 7},
        {595, 842, 9}, {420, 595, 11}, {516, 729, 13}};
    for (size_t i = 0; i < sizeof sizes / sizeof sizes[0]; i++)
        if (abs((int)w - (int)sizes[i].w) <= 2 && abs((int)h - (int)sizes[i].h) <= 2)
            return sizes[i].code;
    return 1;
}

int main(int argc, char *argv[])
{
    int fd = 0;
    if (argc < 6 || argc > 7) {
        fputs("Usage: rastertozjs job user title copies options [file]\n", stderr);
        return 1;
    }
    if (argc == 7 && (fd = open(argv[6], O_RDONLY)) < 0) {
        perror("ERROR: Unable to open raster file");
        return 1;
    }

    cups_raster_t *ras = cupsRasterOpen(fd, CUPS_RASTER_READ);
    cups_page_header2_t hdr;
    if (!cupsRasterReadHeader2(ras, &hdr)) {
        fputs("ERROR: No pages in job\n", stderr);
        return 1;
    }

    /* Start foo2zjs using the first page's size and resolution. */
    char res[32], geom[32], paper[16];
    snprintf(res, sizeof res, "%ux%u", hdr.HWResolution[0], hdr.HWResolution[1]);
    snprintf(geom, sizeof geom, "%ux%u", hdr.PageSize[0] * hdr.HWResolution[0] / 72,
             hdr.PageSize[1] * hdr.HWResolution[1] / 72);
    snprintf(paper, sizeof paper, "%d", paper_code(hdr.PageSize[0], hdr.PageSize[1]));

    /* Two-sided printing: foo2zjs -d1 off, -d2 long edge, -d3 short edge */
    char duplex[4];
    snprintf(duplex, sizeof duplex, "%d", !hdr.Duplex ? 1 : hdr.Tumble ? 3 : 2);
    fprintf(stderr, "DEBUG: rastertozjs res=%s geom=%s paper=%s duplex=%s\n",
            res, geom, paper, duplex);

    int pipefd[2];
    if (pipe(pipefd) < 0) { perror("ERROR: pipe"); return 1; }
    pid_t pid = fork();
    if (pid == 0) {
        dup2(pipefd[0], 0);
        close(pipefd[0]); close(pipefd[1]);
        execl(FOO2ZJS, "foo2zjs", "-r", res, "-g", geom, "-p", paper,
              "-d", duplex, "-z2", "-P", "-L0", (char *)NULL);
        perror("ERROR: Unable to run foo2zjs");
        _exit(1);
    }
    close(pipefd[0]);
    signal(SIGPIPE, SIG_IGN);
    FILE *out = fdopen(pipefd[1], "w");

    int page = 0;
    do {
        page++;
        fprintf(stderr, "INFO: Printing page %d\n", page);
        fprintf(stderr, "PAGE: %d 1\n", page);

        /* The raster covers only the printable area: pad it back to the
         * full sheet so foo2zjs places it correctly on the paper. */
        unsigned w = hdr.cupsWidth, h = hdr.cupsHeight;
        int full_w = hdr.PageSize[0] * hdr.HWResolution[0] / 72;
        int full_h = hdr.PageSize[1] * hdr.HWResolution[1] / 72;
        int left = hdr.Margins[0] * hdr.HWResolution[0] / 72;
        int top = hdr.ImagingBoundingBox[3] ?
            (hdr.PageSize[1] - hdr.ImagingBoundingBox[3]) * hdr.HWResolution[1] / 72 : 0;
        /* Apply the position correction (mm -> printer dots). */
        left += (int)(SHIFT_RIGHT_MM / 25.4 * hdr.HWResolution[0] + 0.5);
        top  -= (int)(SHIFT_UP_MM / 25.4 * hdr.HWResolution[1] + 0.5);
        unsigned bpl = hdr.cupsBytesPerLine;
        unsigned pbm_bpl = (full_w + 7) / 8;
        unsigned char *line = malloc(bpl), *bits = malloc(pbm_bpl);
        int invert = (hdr.cupsColorSpace == CUPS_CSPACE_K);  /* K: 0 = white */

        fprintf(out, "P4\n%d %d\n", full_w, full_h);
        int out_y = 0;
        memset(bits, 0, pbm_bpl);
        for (; out_y < top && out_y < full_h; out_y++)
            fwrite(bits, 1, pbm_bpl, out);
        for (unsigned y = 0; y < h; y++) {
            /* Every raster row must be read, even ones shifted off the sheet. */
            if (cupsRasterReadPixels(ras, line, bpl) < 1)
                memset(line, invert ? 0 : 255, bpl);
            int row = top + (int)y;
            if (row < 0 || row >= full_h)
                continue;
            memset(bits, 0, pbm_bpl);
            for (unsigned x = 0; x < w; x++) {
                int px = left + (int)x;
                if (px < 0 || px >= full_w)
                    continue;
                int black;
                if (hdr.cupsBitsPerColor == 1) {
                    int bit = (line[x >> 3] >> (7 - (x & 7))) & 1;
                    black = invert ? bit : !bit;
                } else {
                    int v = invert ? 255 - line[x] : line[x];   /* 0 = black */
                    black = v < bayer8[y & 7][x & 7] * 4 + 2;
                }
                if (black) bits[px >> 3] |= 0x80 >> (px & 7);
            }
            fwrite(bits, 1, pbm_bpl, out);
            out_y = row + 1;
        }
        memset(bits, 0, pbm_bpl);
        for (; out_y < full_h; out_y++)
            fwrite(bits, 1, pbm_bpl, out);
        free(line); free(bits);
    } while (cupsRasterReadHeader2(ras, &hdr));

    fclose(out);
    cupsRasterClose(ras);
    if (fd) close(fd);

    int status;
    waitpid(pid, &status, 0);
    if (!WIFEXITED(status) || WEXITSTATUS(status)) {
        fputs("ERROR: foo2zjs failed\n", stderr);
        return 1;
    }
    fprintf(stderr, "INFO: Done, %d page(s)\n", page);
    return 0;
}
