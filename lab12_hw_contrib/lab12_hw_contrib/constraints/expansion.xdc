# Nexys A7-100T. The audio PWM pad is open drain in the top-level RTL.
set_property -dict {PACKAGE_PIN A11 IOSTANDARD LVCMOS33} [get_ports aud_pwm]
set_property -dict {PACKAGE_PIN D12 IOSTANDARD LVCMOS33} [get_ports aud_sd]

# Onboard microSD wired in SPI mode: DAT3 = CS, CMD = MOSI, DAT0 = MISO.
set_property -dict {PACKAGE_PIN E2 IOSTANDARD LVCMOS33} [get_ports sd_reset]
set_property -dict {PACKAGE_PIN A1 IOSTANDARD LVCMOS33} [get_ports sd_cd_n]
set_property -dict {PACKAGE_PIN B1 IOSTANDARD LVCMOS33} [get_ports sd_sck]
set_property -dict {PACKAGE_PIN C1 IOSTANDARD LVCMOS33} [get_ports sd_mosi]
set_property -dict {PACKAGE_PIN C2 IOSTANDARD LVCMOS33} [get_ports sd_miso]
set_property -dict {PACKAGE_PIN D2 IOSTANDARD LVCMOS33} [get_ports sd_cs_n]
set_false_path -from [get_ports sd_cd_n]
