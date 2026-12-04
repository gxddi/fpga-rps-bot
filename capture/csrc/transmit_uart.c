#define _DEFAULT_SOURCE

#include <errno.h>   // errno, EINTR, EINVAL, EIO
#include <fcntl.h>   // open(), O_RDWR, O_NOCTTY
#include <termios.h> // Serial settings, baud rate, tcdrain()
#include <unistd.h>  // write(), close()

#include "transmit_uart.h" // open_uart(), transmit_uart()

/*
 * Open the USB adapter at 115200 baud with no parity or flow control.
 */
int open_uart(const char *usb_path) {
  int serial = open(usb_path ? usb_path : "/dev/ttyUSB0", O_RDWR | O_NOCTTY);
  if (serial == -1)
    return -1;

  struct termios settings;
  if (tcgetattr(serial, &settings) == -1) {
    int error = errno;
    close(serial);
    errno = error;
    return -1;
  }

  // Raw mode prevents text conversions from changing binary data.
  cfmakeraw(&settings);
  settings.c_cflag &= ~(CSIZE | PARENB | CSTOPB | CRTSCTS);
  settings.c_cflag |= CS8 | CLOCAL | CREAD;    // 8 bits, no parity, 1 stop bit.
  settings.c_iflag &= ~(IXON | IXOFF | IXANY); // No flow-control characters.
  settings.c_cc[VMIN] = 1;  // read() waits for at least one byte.
  settings.c_cc[VTIME] = 0; // Block without a read timeout.
  if (cfsetispeed(&settings, B115200) == -1 ||
      cfsetospeed(&settings, B115200) == -1 ||
      tcsetattr(serial, TCSANOW, &settings) == -1) {
    int error = errno;
    close(serial);
    errno = error;
    return -1;
  }

  return serial;
}

/*
 * Send the supplied bytes and wait for queued output to finish.
 */
int transmit_uart(int serial, const Bytes *bytes) {

  if (bytes == NULL ||
      (bytes->size > 0 && bytes->data == NULL)) { // If bytes is empty
    errno = EINVAL;
    return -1;
  }

  // write() can accept fewer bytes than requested; send the remainder too.
  size_t sent = 0;
  while (sent < bytes->size) {
    ssize_t count = write(serial, bytes->data + sent, bytes->size - sent);
    if (count == -1 && errno == EINTR)
      continue;
    if (count == -1)
      return -1;
    if (count == 0) {
      errno = EIO;
      return -1;
    }
    sent += (size_t)count;
  }
  int result = tcdrain(serial); // Wait for queued output to finish.
  while (result == -1 && errno == EINTR) {
    result = tcdrain(serial);
  }
  return result;
}
