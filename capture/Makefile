CC ?= cc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Wpedantic
SOURCES = csrc/main.c csrc/capture.c csrc/receive_uart.c csrc/transmit_uart.c
HEADERS = csrc/capture.h csrc/receive_uart.h csrc/transmit_uart.h csrc/types.h

.PHONY: all clean
all: camera_capture

camera_capture: $(SOURCES) $(HEADERS)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) $(SOURCES) $(LDLIBS) -o $@

clean:
	rm -f camera_capture
