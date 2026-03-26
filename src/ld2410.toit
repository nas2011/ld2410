// Copyright (C) 2026 Nick Sexson
// Based on MyLD2410 library - Copyright (C) 2024 Iavor Veltchev.
// Use of this source code is governed by a MIT-style license that can be
// found in the LICENSE file.

import uart
import gpio
import log

/**
Toit library for the LD2410 presence sensor, including HLK-LD2410B and HLK-LD2410C.
This library provides a high-level interface for presence detection, Engineering Mode
data, and sensor configuration via UART.

Ported from the C++ library: http://github.com/iavorvel/MyLD2410
*/

/**
The status of the auxiliary light control.
*/
class LightControl:
  static NOT-SET                ::= -1
  static NO-LIGHT-CONTROL       ::= 0
  static LIGHT-BELOW-THRESHOLD  ::= 1
  static LIGHT-ABOVE-THRESHOLD  ::= 2

/**
The auxiliary output control status.
*/
class OutputControl:
  static NOT-SET      ::= -1
  static DEFAULT-LOW  ::= 0
  static DEFAULT-HIGH ::= 1

/**
The status of the auto-thresholds routine.
*/
class AutoStatus:
  static NOT-SET          ::= -1
  static NOT-IN-PROGRESS  ::= 0
  static IN-PROGRESS      ::= 1
  static COMPLETED        ::= 2

/**
A wrapper for a $ByteArray that stores gate values.
This class is used for both real-time signal strengths and configuration thresholds.
*/
class ValuesArray:
  /** The raw gate values. */
  values /ByteArray
  /** The number of active gates (0-8). */
  n /int := 0

  /**
  Constructor for $ValuesArray.
  Initializes a 9-byte array filled with zeros.
  */
  constructor:
    values = ByteArray 9
    values.fill 0

  /**
  Sets the number of active gates.
  $n must be between 0 and 8.
  */
  set-n n/int:
    this.n = (n <= 8) ? n : 8

  /**
  Copies values from $other.
  */
  copy-from other/ValuesArray:
    n = other.n
    values.replace 0 other.values 0 (n + 1)

  /**
  Iterates over the active gate values.
  Calls the given $block for each value.
  */
  for-each [block]:
    (n + 1).repeat:
      block.call values[it]

/**
Internal storage for sensor data.
Holds detection status, distances, signal strengths, and enhanced gate data.
*/
class SensorData:
  /** Detection status (0-4). */
  status /int := 0xFF
  /** Timestamp of the last valid data frame. */
  timestamp /int := 0
  /** Distance to the moving target in cm. */
  m-target-distance /int := 0
  /** Signal strength of the moving target (0-100). */
  m-target-signal /int := 0
  /** Distance to the stationary target in cm. */
  s-target-distance /int := 0
  /** Signal strength of the stationary target (0-100). */
  s-target-signal /int := 0
  /** Primary detected distance in cm. */
  distance /int := 0
  /** Enhanced signal strengths for moving gates 0-8. */
  m-target-signals /ValuesArray ::= ValuesArray
  /** Enhanced signal strengths for stationary gates 0-8. */
  s-target-signals /ValuesArray ::= ValuesArray

/**
Driver for the LD2410 human presence sensor.
Provides methods for real-time presence monitoring and sensor configuration.
*/
class Ld2410:
  /** Standard baud rate for the LD2410. */
  static BAUD-RATE ::= 256_000
  /** Internal UART buffer size. */
  static BUFFER-SIZE ::= 256

  static HEAD-DATA ::= #[0xF4, 0xF3, 0xF2, 0xF1]
  static TAIL-DATA ::= #[0xF8, 0xF7, 0xF6, 0xF5]
  static HEAD-CONFIG ::= #[0xFD, 0xFC, 0xFB, 0xFA]
  static TAIL-CONFIG ::= #[0x04, 0x03, 0x02, 0x01]

  static CONFIG-ENABLE ::= #[4, 0, 0xFF, 0, 1, 0]
  static CONFIG-DISABLE ::= #[2, 0, 0xFE, 0]
  static CMD-MAC ::= #[4, 0, 0xA5, 0, 1, 0]
  static CMD-FIRMWARE ::= #[2, 0, 0xA0, 0]
  static CMD-RES ::= #[2, 0, 0xAB, 0]
  static CMD-RES-COARSE ::= #[4, 0, 0xAA, 0, 0, 0]
  static CMD-RES-FINE ::= #[4, 0, 0xAA, 0, 1, 0]
  static CMD-CHANGE-BAUD ::= #[4, 0, 0xA1, 0, 7, 0]
  static CMD-RESET ::= #[2, 0, 0xA2, 0]
  static CMD-REBOOT ::= #[2, 0, 0xA3, 0]
  static CMD-BT-ON ::= #[4, 0, 0xA4, 0, 1, 0]
  static CMD-BT-OFF ::= #[4, 0, 0xA4, 0, 0, 0]
  static CMD-BT-PASSWD-HEAD ::= #[8, 0, 0xA9, 0]
  static CMD-PARAM ::= #[2, 0, 0x61, 0]
  static CMD-ENG-ON ::= #[2, 0, 0x62, 0]
  static CMD-ENG-OFF ::= #[2, 0, 0x63, 0]
  static CMD-AUX-QUERY ::= #[2, 0, 0xAE, 0]
  static CMD-AUX-CONFIG ::= #[6, 0, 0xAD, 0, 0, 0x80, 0, 0]
  static CMD-AUTO-BEGIN ::= #[4, 0, 0x0B, 0, 0x0A, 0]
  static CMD-AUTO-QUERY ::= #[2, 0, 0x1B, 0]

  /** Returned by $check when a command is rejected or timed out. */
  static RESPONSE-FAIL ::= 0
  /** Returned by $check when a configuration acknowledgement is received. */
  static RESPONSE-ACK ::= 1
  /** Returned by $check when a periodic data frame is processed. */
  static RESPONSE-DATA ::= 2

  /** Human-readable strings for $status values. */
  static STATUS-STRINGS ::= [
    "No target",
    "Moving only",
    "Stationary only",
    "Both moving and stationary",
    "Auto thresholds in progress",
    "Auto thresholds successful",
    "Auto thresholds failed"
  ]

  port_ /uart.Port
  s-data_ /SensorData ::= SensorData
  stationary-thresholds_ /ValuesArray ::= ValuesArray
  moving-thresholds_ /ValuesArray ::= ValuesArray
  
  max-range_ /int := 0
  no-one-window_ /int := 0
  light-level_ /int := 0
  out-level_ /int := 0
  light-threshold_ /int := 0
  light-control_ /int := LightControl.NOT-SET
  output-control_ /int := OutputControl.NOT-SET
  auto-status_ /int := AutoStatus.NOT-SET
  version_ /int := 0
  buffer-size_ /int := 0
  data-frames_ /int := 0
  mac_ /ByteArray? := null
  firmware_ /string := ""
  firmware-major_ /int := 0
  firmware-minor_ /int := 0
  fine-res_ /int := -1
  is-enhanced_ /bool := false
  is-config_ /bool := false
  debug_ /bool := false

  head-buf_ /ByteArray ::= ByteArray 4
  head-buf-idx_ /int := 0
  in-buf_ /ByteArray := ByteArray BUFFER-SIZE
  in-buf-len_ /int := 0

  /**
  Constructor for $Ld2410.
  Takes an initialized $port. Use --debug to enable verbose UART logging.
  */
  constructor port/uart.Port --debug/bool=false:
    port_ = port
    debug_ = debug

  /**
  Established communication with the sensor.
  Attempts to synchronize with existing data frames or enters configuration mode to verify presence.
  Returns true if the sensor is detected and responsive.
  */
  begin -> bool:
    is-config_ = false
    // Flush the input buffer quickly.
    received-count := 0
    catch: with-timeout (Duration --ms=50):
      while true:
        byte := null
        catch: byte = with-timeout (Duration --ms=0): port_.in.read-byte
        if byte == null: break
        received-count++
    
    if debug_: log.debug "Flushed $received-count bytes"

    // 1. Check if the sensor is already sending data.
    give-up := Time.now + (Duration --ms=1000)
    data-checks := 0
    while Time.now < give-up:
      res := check
      if res == RESPONSE-DATA:
        if debug_: log.debug "Sensor already sending data"
        return true
      data-checks++
      sleep --ms=10

    // 2. If no data, try to enter config mode to verify presence.
    if debug_: log.debug "No data detected after $data-checks checks, trying CONFIG-ENABLE"
    if config-mode true:
      if debug_: log.debug "Sensor responded to CONFIG-ENABLE"
      config-mode false
      return true
    
    // 3. One last try for data.
    give-up = Time.now + (Duration --ms=500)
    while Time.now < give-up:
      if check == RESPONSE-DATA: return true
      sleep --ms=10

    return false

  /**
  Shuts down the sensor driver state.
  */
  end:
    is-config_ = false
    is-enhanced_ = false

  /**
  Enables verbose logging of UART frames and internal state changes.
  */
  debug-on:
    debug_ = true
  
  /**
  Disables verbose logging.
  */
  debug-off:
    debug_ = false

  /**
  Processes incoming UART bytes.
  This method should be called frequently in a loop.
  
  Returns $RESPONSE-DATA if a target detection frame was processed.
  Returns $RESPONSE-ACK if a configuration command response was processed.
  Returns $RESPONSE-FAIL if no valid frame was completed in this call.
  */
  check -> int:
    // Read available data byte-by-byte. 
    // Toit's UART input is buffered, so this is efficient.
    while true:
      byte-val := null
      // Use a 0ms timeout to non-blockingly check for available bytes.
      catch: byte-val = with-timeout (Duration --ms=0): port_.in.read-byte
      if byte-val == null: return RESPONSE-FAIL

      head-buf_[head-buf-idx_] = byte-val
      head-buf-idx_ = (head-buf-idx_ + 1) % 4
      
      if head-ends-with_ HEAD-CONFIG:
        if debug_: log.debug "Found HEAD-CONFIG"
        if process-ack_: return RESPONSE-ACK
      else if head-ends-with_ HEAD-DATA:
        if process-data_: return RESPONSE-DATA
    
    return RESPONSE-FAIL

  head-ends-with_ other/ByteArray -> bool:
    idx := head-buf-idx_
    4.repeat:
      idx = (idx - 1 + 4) % 4
      if head-buf_[idx] != other[3 - it]: return false
    return true

  buffer-ends-with_ buf/ByteArray len/int other/ByteArray -> bool:
    if len < other.size: return false
    other.size.repeat:
      if buf[len - 1 - it] != other[other.size - 1 - it]: return false
    return true

  write-command_ command/ByteArray:
    len := command[0] | (command[1] << 8)
    size := len + 2
    
    full-frame := ByteArray 4 + size + 4
    full-frame.replace 0 HEAD-CONFIG
    full-frame.replace 4 command 0 size
    full-frame.replace 4 + size TAIL-CONFIG
    
    if debug_: log.debug "Writing command: $full-frame"
    port_.out.write full-frame

  send-command_ command/ByteArray -> bool:
    write-command_ command
    
    give-up := Time.now + (Duration --s=2)
    while Time.now < give-up:
      res := check
      if res == RESPONSE-ACK: return true
      sleep --ms=10
    return false

  read-frame_ -> bool:
    // This is called immediately after a header is found.
    // The next 2 bytes are ALWAYS the frame size (Little Endian).
    catch --trace:
      size-bytes := with-timeout (Duration --ms=100): port_.in.read-bytes 2
      frame-size := size-bytes[0] | (size-bytes[1] << 8)
      
      if frame-size <= 0 or frame-size > BUFFER-SIZE: 
        if debug_: log.debug "Invalid frame size: $frame-size"
        return false
      
      // Read the rest of the frame (payload + 4-byte tail).
      total-to-read := frame-size + 4
      in-buf_ = with-timeout (Duration --ms=200): port_.in.read-bytes total-to-read
      in-buf-len_ = total-to-read
      return true
    
    if debug_: log.debug "Timeout or error reading frame"
    return false

  process-ack_ -> bool:
    if not read-frame_: return false
    if not buffer-ends-with_ in-buf_ in-buf-len_ TAIL-CONFIG:
      if debug_: log.debug "Invalid TAIL-CONFIG"
      return false
    
    command := in-buf_[0] | (in-buf_[1] << 8)
    // Only check status if the frame has enough data (command + status = 4 bytes)
    if (in-buf-len_ - 4) >= 4:
      status := in-buf_[2] | (in-buf_[3] << 8)
      if status != 0 and command != 0x1FF:
        if debug_: log.debug "Command $(hex command) failed with status: $status"
        return false
    
    if debug_: log.debug "Processing ACK for command: $(hex command)"
    
    if command == 0x1FF: // Entered config mode
      is-config_ = true
      version_ = in-buf_[4] | (in-buf_[5] << 8)
      buffer-size_ = in-buf_[6] | (in-buf_[7] << 8)
    else if command == 0x1FE: // Exited config mode
      is-config_ = false
    else if command == 0x1A5: // MAC
      mac_ = in-buf_.copy 4 10
    else if command == 0x1A0: // Firmware
      firmware-major_ = in-buf_[7]
      firmware-minor_ = in-buf_[6]
      firmware_ = "$(hex in-buf_[7]) . $(hex in-buf_[6]) . $(hex in-buf_[11])$(hex in-buf_[10])$(hex in-buf_[9])$(hex in-buf_[8])"
    else if command == 0x1AB: // Query Resolution
      fine-res_ = in-buf_[4]
    else if command == 0x1AE: // Query auxiliary control parameters
      light-control_ = in-buf_[4]
      light-threshold_ = in-buf_[5]
      output-control_ = in-buf_[6]
    else if command == 0x11B:
      auto-status_ = in-buf_[4]
    else if command == 0x1A3: // Reboot
      is-enhanced_ = false
      is-config_ = false
    else if command == 0x161: // Query parameters
      max-range_ = in-buf_[5]
      moving-thresholds_.set-n in-buf_[6]
      stationary-thresholds_.set-n in-buf_[7]
      moving-thresholds_.values.replace 0 in-buf_ 8 (moving-thresholds_.n + 1)
      stationary-thresholds_.values.replace 0 in-buf_ 17 (stationary-thresholds_.n + 1)
      no-one-window_ = in-buf_[26] | (in-buf_[27] << 8)
    else if command == 0x162:
      is-enhanced_ = true
    else if command == 0x163:
      is-enhanced_ = false
    
    return true

  process-data_ -> bool:
    if not read-frame_: return false
    if not buffer-ends-with_ in-buf_ in-buf-len_ TAIL-DATA:
      if debug_: log.debug "Invalid TAIL-DATA"
      return false
    
    now := Time.now.ms-since-epoch
    
    if (in-buf_[0] == 1 or in-buf_[0] == 2) and in-buf_[1] == 0xAA:
      data-frames_++
      s-data_.timestamp = now
      s-data_.status = in-buf_[2] & 7
      s-data_.m-target-distance = in-buf_[3] | (in-buf_[4] << 8)
      s-data_.m-target-signal = in-buf_[5]
      s-data_.s-target-distance = in-buf_[6] | (in-buf_[7] << 8)
      s-data_.s-target-signal = in-buf_[8]
      s-data_.distance = in-buf_[9] | (in-buf_[10] << 8)

      if debug_: log.debug "Data frame: status=$(s-data_.status) dist=$(s-data_.distance)"
      
      if in-buf_[0] == 1: // Enhanced mode
        is-enhanced_ = true
        s-data_.m-target-signals.set-n in-buf_[11]
        s-data_.s-target-signals.set-n in-buf_[12]
        idx := 13
        count-m := s-data_.m-target-signals.n + 1
        s-data_.m-target-signals.values.replace 0 in-buf_ idx (idx + count-m)
        idx += count-m
        
        count-s := s-data_.s-target-signals.n + 1
        s-data_.s-target-signals.values.replace 0 in-buf_ idx (idx + count-s)
        idx += count-s
        
        light-level_ = in-buf_[idx]
        idx++
        out-level_ = in-buf_[idx]
      else: // Basic mode
        is-enhanced_ = false
        s-data_.m-target-signals.set-n 0
        s-data_.s-target-signals.set-n 0
        light-level_ = 0
        out-level_ = 0
      return true
    
    if debug_: log.debug "Invalid data frame header: $(hex in-buf_[0]) $(hex in-buf_[1])"
    return false

  /**
  Helper to convert an integer to a hexadecimal string.
  */
  hex val/int -> string:
    return val.to-string --radix=16

  /** Whether the sensor is currently in configuration mode. */
  in-config-mode -> bool: return is-config_
  /** Whether the sensor is currently sending Basic data frames. */
  in-basic-mode -> bool: return not is-enhanced_
  /** Whether the sensor is currently sending Enhanced data frames. */
  in-enhanced-mode -> bool: return is-enhanced_
  
  /**
  Returns the current detection status (0-4).
  Returns 0xFF if no valid data has been received within the last 500ms.
  */
  status -> int:
    return is-data-valid ? s-data_.status : 0xFF
  
  /**
  Returns a human-readable string for the current detection status.
  */
  status-string -> string:
    if s-data_.status >= 0 and s-data_.status < STATUS-STRINGS.size:
      return STATUS-STRINGS[s-data_.status]
    return "Unknown"

  /** Returns the timestamp (ms since epoch) of the last valid data frame. */
  timestamp -> int: return s-data_.timestamp
  /** Returns the total number of data frames processed since $begin. */
  frame-count -> int: return data-frames_
  
  /**
  Returns true if a valid data frame has been received within the last 500ms.
  */
  is-data-valid -> bool:
    return Time.now.ms-since-epoch < s-data_.timestamp + 500

  /** Returns true if any target (moving or stationary) is currently detected. */
  presence-detected -> bool:
    return is-data-valid and s-data_.status > 0 and s-data_.status < 4
  
  /** Returns true if a stationary target is currently detected. */
  stationary-target-detected -> bool:
    return is-data-valid and (s-data_.status == 2 or s-data_.status == 3)
  
  /** Returns the distance to the stationary target in cm. */
  stationary-target-distance -> int: return s-data_.s-target-distance
  /** Returns the signal strength of the stationary target (0-100). */
  stationary-target-signal -> int: return s-data_.s-target-signal
  /** Returns the real-time gate signal strengths for stationary targets. */
  stationary-target-signals -> ValuesArray: return s-data_.s-target-signals
  
  /** Returns true if a moving target is currently detected. */
  moving-target-detected -> bool:
    return is-data-valid and (s-data_.status == 1 or s-data_.status == 3)
  
  /** Returns the distance to the moving target in cm. */
  moving-target-distance -> int: return s-data_.m-target-distance
  /** Returns the signal strength of the moving target (0-100). */
  moving-target-signal -> int: return s-data_.m-target-signal
  /** Returns the real-time gate signal strengths for moving targets. */
  moving-target-signals -> ValuesArray: return s-data_.m-target-signals
  
  /** Returns the primary detected distance in cm. */
  detected-distance -> int: return s-data_.distance

  /**
  Returns the Bluetooth MAC address of the sensor as a $ByteArray.
  */
  mac -> ByteArray:
    if not mac_: request-mac
    m := mac_
    if not m: return #[]
    return m

  /**
  Returns the Bluetooth MAC address as a formatted string (e.g., "AA:BB:CC:DD:EE:FF").
  */
  mac-string -> string:
    if not mac_: request-mac
    m := mac_
    if not m: return ""
    res := []
    m.do: res.add (hex it)
    return res.join ":"

  /** Returns the firmware version string. */
  firmware -> string:
    if firmware_ == "": request-firmware
    return firmware_

  /** Returns the firmware major version. */
  firmware-major -> int:
    if firmware-major_ == 0: request-firmware
    return firmware-major_

  /** Returns the firmware minor version. */
  firmware-minor -> int:
    if firmware-major_ == 0: request-firmware
    return firmware-minor_

  /** Returns the protocol version number. */
  version -> int:
    if version_ == 0:
      config-mode true
      config-mode false
    return version_

  /** Returns the raw $SensorData structure. */
  sensor-data -> SensorData: return s-data_

  /** Returns the moving target detection thresholds for gates 0-8. */
  moving-thresholds -> ValuesArray:
    if max-range_ == 0: request-parameters
    return moving-thresholds_

  /** Returns the stationary target detection thresholds for gates 0-8. */
  stationary-thresholds -> ValuesArray:
    if max-range_ == 0: request-parameters
    return stationary-thresholds_

  /** Returns the maximum detection range in gates (0-8). */
  range -> int:
    if max-range_ == 0: request-parameters
    return max-range_

  /** Returns the maximum detection range in cm. */
  range-cm -> int:
    return (range + 1) * resolution

  /** Returns the "no-one" timeout window in seconds. */
  no-one-window -> int:
    if max-range_ == 0: request-parameters
    return no-one-window_

  /**
  Enables or disables configuration mode.
  Configuration mode is required for all `set-` and `request-` commands.
  */
  config-mode enable/bool=true -> bool:
    if enable and not is-config_:
      return send-command_ CONFIG-ENABLE
    if not enable and is-config_:
      return send-command_ CONFIG-DISABLE
    return true

  /**
  Enables or disables Engineering (Enhanced) Mode.
  Enhanced mode provides per-gate signal strengths and light sensor data.
  */
  enhanced-mode enable/bool=true -> bool:
    if is-config_:
      return send-command_ (enable ? CMD-ENG-ON : CMD-ENG-OFF)
    return config-mode true and send-command_ (enable ? CMD-ENG-ON : CMD-ENG-OFF) and config-mode false

  /**
  Requests current auxiliary (light/output) configuration from the sensor.
  */
  request-aux-config -> bool:
    if is-config_: return send-command_ CMD-AUX-QUERY
    return config-mode true and send-command_ CMD-AUX-QUERY and config-mode false

  /**
  Starts the automatic threshold calibration routine.
  $timeout specifies how long (in seconds) the routine should run.
  */
  auto-thresholds timeout/int=10 -> bool:
    cmd := CMD-AUTO-BEGIN.copy
    if timeout != 0: cmd[4] = timeout
    if is-config_: return send-command_ cmd
    return config-mode true and send-command_ cmd and config-mode false

  /**
  Returns the current status of the auto-thresholds routine.
  See $AutoStatus for possible values.
  */
  auto-status -> int:
    res := false
    if is-config_:
      res = send-command_ CMD-AUTO-QUERY
    else:
      res = config-mode true and send-command_ CMD-AUTO-QUERY and config-mode false
    return res ? auto-status_ : AutoStatus.NOT-SET

  /** Requests the Bluetooth MAC address from the sensor. */
  request-mac -> bool:
    if is-config_: return send-command_ CMD-MAC
    return config-mode true and send-command_ CMD-MAC and config-mode false

  /** Requests the firmware version from the sensor. */
  request-firmware -> bool:
    if is-config_: return send-command_ CMD-FIRMWARE
    return config-mode true and send-command_ CMD-FIRMWARE and config-mode false

  /** Requests the current gate resolution from the sensor. */
  request-resolution -> bool:
    if is-config_: return send-command_ CMD-RES
    return config-mode true and send-command_ CMD-RES and config-mode false

  /**
  Sets the gate resolution.
  If $fine is true, resolution is 20cm. If false, resolution is 75cm.
  */
  set-resolution fine/bool=false -> bool:
    if is-config_:
      if send-command_ (fine ? CMD-RES-FINE : CMD-RES-COARSE):
        return send-command_ CMD-RES
      return false
    return config-mode true and send-command_ (fine ? CMD-RES-FINE : CMD-RES-COARSE) and send-command_ CMD-RES and config-mode false

  /**
  Requests all detection parameters (ranges, thresholds, timeout) from the sensor.
  */
  request-parameters -> bool:
    if is-config_: return send-command_ CMD-PARAM
    return config-mode true and send-command_ CMD-PARAM and config-mode false

  /**
  Sets the detection thresholds for a specific $gate.
  $gate must be between 0 and 8.
  Thresholds must be between 0 and 100.
  */
  set-gate-parameters gate/int moving-threshold/int stationary-threshold/int -> bool:
    moving-threshold = moving-threshold < 0 ? 0 : (moving-threshold > 100 ? 100 : moving-threshold)
    stationary-threshold = stationary-threshold < 0 ? 0 : (stationary-threshold > 100 ? 100 : stationary-threshold)
    
    cmd := ByteArray 22
    cmd.replace 0 #[0x14, 0, 0x64, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0]
    
    if gate > 8:
      cmd[6] = 0xFF
      cmd[7] = 0xFF
    else:
      cmd[6] = gate
      cmd[7] = 0
    
    cmd[12] = moving-threshold
    cmd[18] = stationary-threshold
    
    if is-config_:
      return (send-command_ cmd) and (send-command_ CMD-PARAM)
    return config-mode true and (send-command_ cmd) and (send-command_ CMD-PARAM) and config-mode false

  /** Sets the moving detection threshold for a specific $gate. */
  set-moving-threshold gate/int moving-threshold/int -> bool:
    if gate > 8: return false
    if stationary-thresholds_.n == 0: request-parameters
    return set-gate-parameters gate moving-threshold stationary-thresholds_.values[gate]

  /** Sets the stationary detection threshold for a specific $gate. */
  set-stationary-threshold gate/int stationary-threshold/int -> bool:
    if gate > 8: return false
    if moving-thresholds_.n == 0: request-parameters
    return set-gate-parameters gate moving-thresholds_.values[gate] stationary-threshold

  /**
  Sets the maximum detection range and "no-one" timeout.
  $moving-gate and $static-gate specify the maximum gate (0-8) to consider.
  $no-one-window is the timeout in seconds.
  */
  set-max-gate moving-gate/int static-gate/int no-one-window/int -> bool:
    moving-gate = moving-gate < 0 ? 0 : (moving-gate > 8 ? 8 : moving-gate)
    static-gate = static-gate < 0 ? 0 : (static-gate > 8 ? 8 : static-gate)
    
    cmd := ByteArray 22
    cmd.replace 0 #[0x14, 0, 0x60, 0, 0, 0, 8, 0, 0, 0, 1, 0, 8, 0, 0, 0, 2, 0, 5, 0, 0, 0]
    
    cmd[6] = moving-gate
    cmd[12] = static-gate
    cmd[18] = no-one-window
    
    if is-config_:
      if send-command_ cmd: return send-command_ CMD-PARAM
      return false
    return config-mode true and (send-command_ cmd) and (send-command_ CMD-PARAM) and config-mode false

  /**
  Saves a complete set of thresholds and range parameters to the sensor.
  */
  set-all-gate-parameters moving-thresholds/ValuesArray stationary-thresholds/ValuesArray no-one-window/int=5 -> bool:
    if not is-config_: config-mode true
    if not is-config_: return false
    
    success := true
    9.repeat:
      if not set-gate-parameters it moving-thresholds.values[it] stationary-thresholds.values[it]:
        success = false
      sleep --ms=20
    
    if not success:
      config-mode false
      return false
      
    return (set-max-gate moving-thresholds.n stationary-thresholds.n no-one-window) and config-mode false

  /** Sets the "no-one" timeout window in seconds. */
  set-no-one-window no-one-window/int -> bool:
    if max-range_ == 0: request-parameters
    if no-one-window_ == no-one-window: return true
    return set-max-gate moving-thresholds_.n stationary-thresholds_.n no-one-window

  /** Sets the maximum gate for moving detection. */
  set-max-moving-gate moving-gate/int -> bool:
    if max-range_ == 0: request-parameters
    if moving-thresholds_.n == moving-gate: return true
    no-one-window := no-one-window_ == 0 ? 5 : no-one-window_
    return set-max-gate moving-gate stationary-thresholds_.n no-one-window

  /** Sets the maximum gate for stationary detection. */
  set-max-stationary-gate stationary-gate/int -> bool:
    if max-range_ == 0: request-parameters
    if stationary-thresholds_.n == stationary-gate: return true
    no-one-window := no-one-window_ == 0 ? 5 : no-one-window_
    return set-max-gate moving-thresholds_.n stationary-gate no-one-window

  /** Factory resets the sensor. */
  request-reset -> bool:
    if is-config_:
      return (send-command_ CMD-RESET) and (send-command_ CMD-PARAM) and (send-command_ CMD-RES)
    return config-mode true and (send-command_ CMD-RESET) and (send-command_ CMD-PARAM) and (send-command_ CMD-RES) and config-mode false

  /** Reboots the sensor. */
  request-reboot -> bool:
    if is-config_: return send-command_ CMD-REBOOT
    return config-mode true and send-command_ CMD-REBOOT

  /** Enables Bluetooth. */
  request-bt-on -> bool:
    if is-config_: return send-command_ CMD-BT-ON
    return config-mode true and send-command_ CMD-BT-ON and config-mode false

  /** Disables Bluetooth. */
  request-bt-off -> bool:
    if is-config_: return send-command_ CMD-BT-OFF
    return config-mode true and send-command_ CMD-BT-OFF and config-mode false

  /** Sets the Bluetooth password. */
  set-bt-password passwd/string -> bool:
    cmd := ByteArray 10
    cmd.replace 0 CMD-BT-PASSWD-HEAD
    6.repeat:
      if it < passwd.size:
        cmd[4 + it] = passwd[it]
      else:
        cmd[4 + it] = ' '
    
    if is-config_: return send-command_ cmd
    return config-mode true and send-command_ cmd and config-mode false

  /** Resets the Bluetooth password to the default "HiLink". */
  reset-bt-password -> bool:
    cmd := ByteArray 10
    cmd.replace 0 CMD-BT-PASSWD-HEAD
    cmd.replace 4 "HiLink".to-byte-array
    if is-config_: return send-command_ cmd
    return config-mode true and send-command_ cmd and config-mode false

  /** Sets the UART baud rate. */
  set-baud baud/int -> bool:
    if not 1 <= baud <= 8: return false
    cmd := CMD-CHANGE-BAUD.copy
    cmd[4] = baud
    if is-config_: return (send-command_ cmd) and request-reboot
    return config-mode true and (send-command_ cmd) and request-reboot

  /** Returns the current gate resolution in cm (20 or 75). */
  resolution -> int:
    if fine-res_ >= 0:
      return fine-res_ == 1 ? 20 : 75
    if is-config_:
      if send-command_ CMD-RES: return resolution
    else:
      if config-mode true and send-command_ CMD-RES and config-mode false:
        return resolution
    return 0

  /**
  Returns the current light level (0-255).
  NOTE: This is only available in Enhanced Mode.
  */
  light-level -> int: return light-level_

  /** Returns the current light control setting. */
  light-control -> int:
    if light-control_ == LightControl.NOT-SET: request-aux-config
    return light-control_

  /** Returns the current light threshold. */
  light-threshold -> int:
    if light-control_ == LightControl.NOT-SET: request-aux-config
    return light-threshold_

  /** Returns the current auxiliary output control setting. */
  output-control -> int:
    if output-control_ == LightControl.NOT-SET: request-aux-config
    return output-control_

  /**
  Configures the auxiliary (illumination-based) control parameters.
  $light-control specifies when to trigger (see $LightControl).
  $light-threshold is the intensity value (0-255).
  $output-control specifies the default state (see $OutputControl).
  */
  set-aux-control light-control/int light-threshold/int output-control/int -> bool:
    cmd := CMD-AUX-CONFIG.copy
    cmd[4] = light-control
    cmd[5] = light-threshold
    cmd[6] = output-control
    if is-config_: return (send-command_ cmd) and request-aux-config
    return config-mode true and (send-command_ cmd) and request-aux-config and config-mode false

  /** Resets auxiliary control to factory defaults. */
  reset-aux-control -> bool:
    if is-config_: return (send-command_ CMD-AUX-CONFIG) and request-aux-config
    return config-mode true and (send-command_ CMD-AUX-CONFIG) and request-aux-config and config-mode false

  /** Returns the current output level (0 or 1). */
  out-level -> int: return out-level_
