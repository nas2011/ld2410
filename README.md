# Toit LD2410 Library

A Toit library for the HLK-LD2410 human presence sensor (versions B and C). This library provides feature parity with the popular C++ implementations, supporting basic detection, Engineering Mode (gate-level signal strengths), and full sensor configuration.

## Features

- **Presence Detection**: Moving and stationary target distance and signal strength.
- **Engineering Mode**: Real-time signal strength for all 9 detection gates (0-8).
- **Full Configuration**: 
  - Set detection thresholds per gate.
  - Configure max detection distance.
  - Adjust "no-one" timeout window.
  - Change gate resolution (20cm or 75cm).
  - Bluetooth control and password management.
  - Light sensor integration (for B/C models).

## Hardware Setup

**CRITICAL**: The LD2410 sensor **MUST** be powered with **5V**. While it can communicate via 3.3V UART, powering the sensor with 3.3V results in unstable readings and garbled data frames.

### ESP32 Wiring (Recommended)
- **VCC**: 5V
- **GND**: GND
- **TX (Sensor)**: GPIO 15 (Rx)
- **RX (Sensor)**: GPIO 16 (Tx)

## Usage

### Basic Detection

```toit
import uart
import gpio
import ld2410 show Ld2410

main:
  rx := gpio.Pin 15
  tx := gpio.Pin 16

  port := uart.Port
      --rx=rx
      --tx=tx
      --baud-rate=Ld2410.BAUD-RATE

  sensor := Ld2410 port

  if not sensor.begin:
    print "Failed to connect to sensor"
    return

  while true:
    if sensor.check == Ld2410.RESPONSE-DATA:
      if sensor.presence-detected:
        print "Target detected at $(sensor.detected-distance)cm"
        if sensor.moving-target-detected:
          print "  Moving target at $(sensor.moving-target-distance)cm (signal: $(sensor.moving-target-signal))"
        if sensor.stationary-target-detected:
          print "  Stationary target at $(sensor.stationary-target-distance)cm (signal: $(sensor.stationary-target-signal))"
      else:
        print "No target"
    sleep --ms=100
```

### Engineering Mode (Gate Signal Strengths)

Enable Engineering Mode to see the signal strength for each of the 9 gates.

```toit
main:
  // ... setup sensor ...
  sensor.begin

  // Enable Engineering Mode
  sensor.enhanced-mode true

  while true:
    if sensor.check == Ld2410.RESPONSE-DATA:
      print "Moving Gate Signals: "
      sensor.moving-target-signals.for-each:
        print "  $it"
      
      print "Stationary Gate Signals: "
      sensor.stationary-target-signals.for-each:
        print "  $it"
    sleep --ms=500
```

### Configuration

#### Gate Thresholds
You can set moving and stationary thresholds (0-100) for specific gates.

```toit
  // Set moving threshold for gate 3 to 50
  sensor.set-moving-threshold 3 50

  // Set stationary threshold for gate 5 to 40
  sensor.set-stationary-threshold 5 40
```

#### Max Range and Timeout
```toit
  // Set max moving gate to 8 and stationary gate to 8
  // Set "no-one" window to 10 seconds
  sensor.set-max-gate 8 8 10
```

#### Illumination Control (B/C Models)
```toit
  // Get current light level (0-255)
  print "Light Level: $(sensor.light-level)"

  // Set auxiliary control:
  // - Light control: LIGHT-BELOW-THRESHOLD (1)
  // - Light threshold: 100
  // - Output control: DEFAULT-LOW (0)
  sensor.set-aux-control ld2410.LightControl.LIGHT-BELOW-THRESHOLD 100 ld2410.OutputControl.DEFAULT-LOW
```

#### System Info
```toit
  print "Firmware: $(sensor.firmware)"
  print "MAC: $(sensor.mac-string)"
```

### Other Features
- `sensor.request-reset`: Factory reset the sensor.
- `sensor.request-reboot`: Reboot the sensor.
- `sensor.set-bt-password "123456"`: Change Bluetooth password.
- `sensor.request-bt-off`: Disable Bluetooth.

## Advanced: Auto-Thresholding
Available on firmware >= 2.44.

```toit
  sensor.auto-thresholds 10 // 10 second timeout to leave the room
  
  while true:
    status := sensor.auto-status
    if status == ld2410.AutoStatus.COMPLETED:
      print "Auto-thresholding finished!"
      break
    sleep --s=1
```

## Credits
This library is an AI assisted Toit port of the [MyLD2410 C++ Library](https://github.com/iavorvel/MyLD2410).

## API Reference

### Core Methods
- `constructor port/uart.Port --debug/bool=false`: Initialize the sensor.
- `begin -> bool`: Establish communication and sync with the sensor.
- `check -> int`: Process incoming UART bytes. Returns `RESPONSE-DATA`, `RESPONSE-ACK`, or `RESPONSE-FAIL`.
- `debug-on` / `debug-off`: Toggle verbose logging.

### Data Accessors (Target Info)
- `presence-detected -> bool`: True if any target is detected.
- `moving-target-detected -> bool`: True if moving target detected.
- `stationary-target-detected -> bool`: True if stationary target detected.
- `detected-distance -> int`: Distance to the primary target in cm.
- `moving-target-distance -> int`: Distance to moving target in cm.
- `stationary-target-distance -> int`: Distance to stationary target in cm.
- `moving-target-signal -> int`: Signal strength of moving target (0-100).
- `stationary-target-signal -> int`: Signal strength of stationary target (0-100).
- `status-string -> string`: Human-readable status (e.g., "Moving only").

### Engineering Mode (Enhanced Data)
- `enhanced-mode enable/bool -> bool`: Toggle Engineering Mode.
- `moving-target-signals -> ValuesArray`: Real-time signal strengths for moving gates 0-8.
- `stationary-target-signals -> ValuesArray`: Real-time signal strengths for stationary gates 0-8.

### Illumination (B/C Models)
- `light-level -> int`: Current light intensity (requires Engineering Mode).
- `light-control -> int`: Current light control setting.
- `light-threshold -> int`: Configured light threshold.
- `out-level -> int`: Current auxiliary output level (0/1).
- `set-aux-control light-control light-threshold output-control -> bool`: Configure light-based triggers.

### Configuration
- `set-gate-parameters gate moving-threshold stationary-threshold -> bool`: Set thresholds for a specific gate.
- `set-max-gate moving-gate stationary-gate no-one-window -> bool`: Set max range and timeout.
- `set-resolution fine/bool -> bool`: Set gate resolution (True for 20cm, False for 75cm).
- `request-parameters -> bool`: Pull current config from the sensor.
- `request-reset -> bool`: Factory reset.
- `request-reboot -> bool`: Restart the sensor.

### System Info
- `firmware -> string`: Get firmware version string.
- `mac-string -> string`: Get Bluetooth MAC address.
- `version -> int`: Get protocol version.
