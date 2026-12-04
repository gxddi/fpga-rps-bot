#ifndef TRANSMIT_UART_H
#define TRANSMIT_UART_H

#include "types.h" // Bytes

/*
 * Open at 115200 baud, 8 data bits, no parity, 1 stop bit, no flow control.
 * NULL selects /dev/ttyUSB0. Returns a descriptor, or -1 with errno.
 */
int open_uart(const char *usb_path);

/*
 * Send the buffer without adding headers or interpreting data.
 * Returns 0 on success, or -1 with errno.
 */
int transmit_uart(int serial, const Bytes *bytes);

#endif
