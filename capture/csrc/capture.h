#ifndef CAPTURE_H
#define CAPTURE_H

#include "types.h" // Bytes

#define IMAGE_WIDTH 64
#define IMAGE_HEIGHT 64
#define IMAGE_SIZE (IMAGE_WIDTH * IMAGE_HEIGHT)

/*
 * Detect a supported webcam and capture a 64x64 grayscale image.
 * Returns 0 on success, -1 with errno on failure. Caller frees image->data.
 */
int capture(Bytes *image);

#endif
