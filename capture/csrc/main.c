#include <stdio.h>  // printf(), perror(), fflush()
#include <stdlib.h> // free()
#include <unistd.h> // close()

#include "capture.h"       // capture(): webcam -> 64x64 grayscale bytes
#include "receive_uart.h"  // receive_uart(): read bytes from the serial port
#include "transmit_uart.h" // open_uart(), transmit_uart()

/*
 * Wait for an FPGA capture request, then send a webcam picture.
 */
int main(void) {

  // Open the USB adapter
  const char *usb_path = "/dev/ttyUSB0";
  int serial = open_uart(usb_path);
  if (serial == -1) {
    perror("open UART");
    return 1;
  }
  printf("Waiting for FPGA capture requests on %s (115200 baud)...\n",
         usb_path);
  fflush(stdout);

  // Wait for the FPGA to send 'S'
  unsigned char request_byte;
  Bytes request = {&request_byte, 1};
  unsigned char header_data[] = {0xA5, 0x5A};
  Bytes header = {header_data, sizeof(header_data)};
  while (receive_uart(serial, &request) == 0) {
    if (request_byte != 'S')
      continue;

    // Capture a picture
    Bytes image;
    if (capture(&image) == -1) {
      perror("capture webcam (requires V4L2 streaming YUYV)");
      continue; // The FPGA times out; a later key press can try again.
    }

    // Send the header, then the pixels
    if (transmit_uart(serial, &header) == -1 ||
        transmit_uart(serial, &image) == -1) {
      perror("transmit image");
      free(image.data);
      close(serial);
      return 1;
    }
    free(image.data);
    printf("Sent %d grayscale pixels.\n", IMAGE_SIZE);
    fflush(stdout);
  }

  perror("receive capture request");
  close(serial);
  return 1;
}
