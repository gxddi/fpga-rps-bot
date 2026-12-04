#ifndef TYPES_H
#define TYPES_H

#include <stddef.h> // size_t

typedef struct Bytes {
  unsigned char *data;
  size_t size;
} Bytes;

typedef struct Camera {
  int descriptor;
  Bytes *buffers;
  unsigned int mapped;
  int streaming;
} Camera;

#endif
