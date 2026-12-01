#pragma once
// Reflex <-> Pi byte link. One of two implementations is compiled in, chosen by Kconfig:
//   usb_link.cpp   USB-Serial-JTAG on the module's USB-C (default)
//   uart_link.cpp  UART0 on J9 (pin 3 = GPIO43 TX, pin 4 = GPIO44 RX)
// Everything above this API (COBS framing, protocol, telemetry) is transport-agnostic.

#include <cstddef>
#include <cstdint>

// Bring up the link. Call once from app_main before the RX/telemetry tasks start.
void reflex_link_init();

// Queue one complete COBS frame (including its trailing 0x00). Best effort: the frame is
// dropped, never waited for, when the link is backed up. Returns true if it was queued.
bool reflex_link_write(const uint8_t* data, size_t len);

// Read up to max_len bytes, waiting up to timeout_ms. Returns the count (<= 0 if none).
int reflex_link_read(uint8_t* buf, size_t max_len, uint32_t timeout_ms);
