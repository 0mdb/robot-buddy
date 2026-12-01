// Pi link over UART0 on J9 (count from the arrow: 1 +5V, 2 GND, 3 TX, 4 RX; the v2
// silkscreen text is reversed). 3.3 V logic, TX<->RX crossed at the host. No flow control.
// The ROM prints its boot banner on this TX at 115200 on every reset; the supervisor
// treats "ESP-ROM:" as an MCU restart. Flash over USB-C with J9 fully unplugged.

#include "pin_map.h"
#include "reflex_link.h"
#include "sdkconfig.h"

#include "driver/gpio.h"
#include "driver/uart.h"
#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

static constexpr uart_port_t PORT = UART_NUM_0;
static constexpr int         RX_RING_BYTES = 1024;
static constexpr int         TX_RING_BYTES = 2048;

// uart_write_bytes() blocks when the TX ring is full, and the driver's free-size figure
// ignores the ring's per-item overhead (about 40 bytes a frame). Capping the queued payload
// far below the ring size means the write never blocks. At 115200 it also bounds how stale
// a queued frame can get (192 bytes = 17 ms).
static constexpr size_t TX_MAX_PENDING = 192;

static SemaphoreHandle_t s_tx_mutex = nullptr;
static StaticSemaphore_t s_tx_mutex_buf;

void reflex_link_init()
{
    s_tx_mutex = xSemaphoreCreateMutexStatic(&s_tx_mutex_buf);

    uart_config_t cfg = {};
    cfg.baud_rate = CONFIG_REFLEX_UART_BAUD;
    cfg.data_bits = UART_DATA_8_BITS;
    cfg.parity = UART_PARITY_DISABLE;
    cfg.stop_bits = UART_STOP_BITS_1;
    cfg.flow_ctrl = UART_HW_FLOWCTRL_DISABLE;
    cfg.source_clk = UART_SCLK_DEFAULT;
    ESP_ERROR_CHECK(uart_driver_install(PORT, RX_RING_BYTES, TX_RING_BYTES, 0, nullptr, 0));
    ESP_ERROR_CHECK(uart_param_config(PORT, &cfg));
    ESP_ERROR_CHECK(uart_set_pin(PORT, PIN_LINK_TX, PIN_LINK_RX, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE));
    // Hold RX idle-high with the cable unplugged so a floating pin doesn't read as noise.
    ESP_ERROR_CHECK(gpio_set_pull_mode(PIN_LINK_RX, GPIO_PULLUP_ONLY));
}

bool reflex_link_write(const uint8_t* data, size_t len)
{
    // telemetry_task and usb_rx_task both write: check and queue as one step.
    if (len == 0 || xSemaphoreTake(s_tx_mutex, 0) != pdTRUE) return false;
    size_t     free_bytes = 0;
    const bool known = uart_get_tx_buffer_free_size(PORT, &free_bytes) == ESP_OK;
    const bool fits = known && free_bytes <= TX_RING_BYTES && (TX_RING_BYTES - free_bytes) + len <= TX_MAX_PENDING;
    const bool ok = fits && uart_write_bytes(PORT, data, len) == static_cast<int>(len);
    xSemaphoreGive(s_tx_mutex);
    return ok;
}

int reflex_link_read(uint8_t* buf, size_t max_len, uint32_t timeout_ms)
{
    // An RX overflow loses bytes; COBS resyncs on the next 0x00 and the CRC rejects the frame.
    return uart_read_bytes(PORT, buf, static_cast<uint32_t>(max_len), pdMS_TO_TICKS(timeout_ms));
}
