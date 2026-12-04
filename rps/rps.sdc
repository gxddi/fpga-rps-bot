create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]
derive_clock_uncertainty

# Buttons and UART arrive asynchronously; their first registers synchronize them.
set_false_path -from [get_ports {KEY[*] GPIO_0[0]}]
