// Pi link over the module's USB-C (USB-Serial-JTAG).

#include "reflex_link.h"

#include "driver/usb_serial_jtag.h"
#include "esp_err.h"
#include "freertos/FreeRTOS.h"

void reflex_link_init()
{
    usb_serial_jtag_driver_config_t cfg = {};
    cfg.rx_buffer_size = 512;
    cfg.tx_buffer_size = 512;
    ESP_ERROR_CHECK(usb_serial_jtag_driver_install(&cfg));
}

bool reflex_link_write(const uint8_t* data, size_t len)
{
    return usb_serial_jtag_write_bytes(data, len, 0) == static_cast<int>(len);
}

int reflex_link_read(uint8_t* buf, size_t max_len, uint32_t timeout_ms)
{
    return usb_serial_jtag_read_bytes(buf, static_cast<uint32_t>(max_len), pdMS_TO_TICKS(timeout_ms));
}
