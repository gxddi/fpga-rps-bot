#ifndef RECEIVE_UART_H
#define RECEIVE_UART_H

#include "types.h" // Bytes

/*
 * Fill the buffer, blocking until bytes->size bytes have arrived.
 * Caller supplies the buffer. Returns 0 on success, or -1 with errno.
 */
int receive_uart(int serial, Bytes *bytes);

#endif
