import uart
import gpio
import ..src.ld2410 show Ld2410

RX-PIN ::= 15
TX-PIN ::= 16

BAUD-RATE ::= 256_000

main:
  print "---------------------------------------"
  print "LD2410 Comprehensive Feature Test"
  print "---------------------------------------"

  rx := gpio.Pin RX-PIN
  tx := gpio.Pin TX-PIN

  port := uart.Port
      --rx=rx
      --tx=tx
      --baud-rate=BAUD-RATE
      --large-buffers=true

  sensor := Ld2410 port

  print "Initializing sensor..."
  if not sensor.begin:
    print "Error: Failed to connect"
    return

  print "\n--- SYSTEM INFO ---"
  print "Firmware:  $(sensor.firmware)"
  print "Protocol:  $(sensor.version)"
  print "MAC:       $(sensor.mac-string)"
  
  print "\n--- CONFIGURATION ---"
  print "Resolution: $(sensor.resolution)cm"
  
  print "Requesting current parameters..."
  if sensor.request-parameters:
    print "Range (gates): $(sensor.range)"
    print "No-one window: $(sensor.no-one-window)s"
    
    m-thresholds := sensor.moving-thresholds
    s-thresholds := sensor.stationary-thresholds
    
    m-str := "Moving Thresholds:     "
    s-str := "Stationary Thresholds: "
    9.repeat:
      m-str += "$(%3d m-thresholds.values[it]) "
      s-str += "$(%3d s-thresholds.values[it]) "
    print m-str
    print s-str
  else:
    print "Error: Failed to request parameters"

  print "\n--- TESTING COMMANDS ---"
  print "Entering Engineering Mode..."
  if sensor.enhanced-mode true:
    print "SUCCESS: Engineering mode enabled"

    print "\n--- LIGHT SENSOR TEST (5 seconds) ---"
    5.repeat:
      // Process any waiting frames to update the light level
      while sensor.check == Ld2410.RESPONSE-DATA:
        // Just consuming frames to update internal state
        null
      print "Light Level: $(sensor.light-level)"
      sleep --ms=1000

    sensor.enhanced-mode false
    print "SUCCESS: Engineering mode disabled"
  else:
    print "FAIL: Could not toggle engineering mode"

  print "\n--- REAL-TIME DATA (10 frames) ---"

  frames-seen := 0
  while frames-seen < 10:
    if sensor.check == Ld2410.RESPONSE-DATA:
      frames-seen++
      status := sensor.status-string
      dist := sensor.detected-distance
      print "[Frame $frames-seen] $status at $(dist)cm"
    sleep --ms=10

  print "Changing BT Password"
  sensor.set-bt-password "abcdef"
  print "password changed"

  print "\n---------------------------------------"
  print "Test Complete"
  print "---------------------------------------"
  
  port.close
  rx.close
  tx.close
