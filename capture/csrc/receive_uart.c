#include <errno.h>  // errno, EINTR, EINVAL, EIO
#include <unistd.h> // read()

#include "receive_uart.h" // receive_uart()

/*
 * Read into the supplied buffer until bytes->size bytes have arrived.
 */
int receive_uart(int serial, Bytes *bytes) {
  if (bytes == NULL || (bytes->size > 0 && bytes->data == NULL)) {
    errno = EINVAL;
    return -1;
  }

  // read() may return only part of the requested data; keep filling the buffer.
  size_t received = 0;
  while (received < bytes->size) {
    ssize_t count = read(serial, bytes->data + received, bytes->size - received);
    if (count == -1 && errno == EINTR)
      continue;
    if (count == -1)
      return -1;
    if (count == 0) {
      errno = EIO; // The serial connection closed.
      return -1;
    }
    received += (size_t)count;
  }
  return 0;
}
