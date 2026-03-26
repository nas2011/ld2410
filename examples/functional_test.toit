import uart
import gpio
import ..src.ld2410 show Ld2410

RX-PIN ::= 15
TX-PIN ::= 16
BAUD-RATE ::= 256_000

main:
  print "---------------------------------------"
  print "LD2410 Functional Test"
  print "Baud Rate: $BAUD-RATE"
  print "---------------------------------------"

  rx := gpio.Pin RX-PIN
  tx := gpio.Pin TX-PIN

  port := uart.Port
      --rx=rx
      --tx=tx
      --baud-rate=BAUD-RATE
      --large-buffers=true

  // Initialize the sensor with debug logging enabled
  sensor := Ld2410 port

  print "Starting sensor..."
  if not sensor.begin:
    print "Error: Failed to synchronize with LD2410"
    print "Check wiring and ensure the sensor has 5V power."
    port.close
    rx.close
    tx.close
    return

  print "SUCCESS: Sensor connected!"
  
  // Query some basic info
  print "Reading sensor information..."
  print "  Firmware Version: $(sensor.firmware)"
  print "  Protocol Version: $(sensor.version)"
  
  // Check resolution (gate width)
  res := sensor.resolution
  print "  Gate Resolution:  $(res)cm"

  print "---------------------------------------"
  print "Monitoring presence data (Ctrl+C to stop)..."
  print "---------------------------------------"

  last-print := 0
  while true:
    res-code := sensor.check
    
    if res-code == Ld2410.RESPONSE-DATA:
      if sensor.presence-detected:
        msg := "\rDETECTED: "
        if sensor.moving-target-detected:
          msg += "Moving at $(sensor.moving-target-distance)cm ($(sensor.moving-target-signal) signal) "
        if sensor.stationary-target-detected:
          msg += "Stationary at $(sensor.stationary-target-distance)cm ($(sensor.stationary-target-signal) signal)"
        print msg
      else:
        // Throttle "No target" prints to once per second
        now := Time.now.ms-since-epoch
        if now - last-print > 1000:
          print "No target"
          last-print = now
    
    // Minimal sleep to avoid pegging the CPU while waiting for UART data
    sleep --ms=1
