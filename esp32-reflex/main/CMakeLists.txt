# Pi link transport (Kconfig.projbuild): USB-C by default, or UART0 on J9.
if(CONFIG_REFLEX_TRANSPORT_UART)
    set(link_src "uart_link.cpp")
else()
    set(link_src "usb_link.cpp")
endif()

idf_component_register(
    SRCS "app_main.cpp"
         "motor.cpp"
         "i2c_bus.cpp"
         "expander.cpp"
         "encoder.cpp"
         "imu.cpp"
         "protocol.cpp"
         "config.cpp"
         "${link_src}"
         "usb_rx.cpp"
         "telemetry.cpp"
         "control.cpp"
         "safety.cpp"
         "range_ultrasonic.cpp"
    INCLUDE_DIRS "."
)
