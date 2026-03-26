import uart
import gpio
import ..src.ld2410 show Ld2410

RX-PIN ::= 15
TX-PIN ::= 16
BAUD-RATE ::= 256_000

main:
  print "---------------------------------------"
  print "LD2410 Enhanced Data Troubleshooter"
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

  print "Attempting to enable Engineering Mode..."
  if not sensor.enhanced-mode true:
    print "Error: Failed to enable Engineering Mode"
    return

  print "SUCCESS: Command accepted"
  print "Monitoring frames..."
  print "---------------------------------------"

  last-frame-count := 0
  while true:
    res := sensor.check
    if res == Ld2410.RESPONSE-DATA:
      is-enhanced := sensor.in-enhanced-mode
      
      if sensor.frame-count != last-frame-count:
        last-frame-count = sensor.frame-count
        
        type-str := is-enhanced ? "ENHANCED (0x01)" : "BASIC (0x02)"
        print "[#$last-frame-count] Frame Type: $type-str Status: $(sensor.status)"
        
        if is-enhanced:
          m-signals := sensor.moving-target-signals
          s-signals := sensor.stationary-target-signals
          
          m-str := "  M: "
          s-str := "  S: "
          9.repeat:
            m-str += "$(%3d m-signals.values[it]) "
            s-str += "$(%3d s-signals.values[it]) "
          print m-str
          print s-str
        else:
          print "  (Waiting for Enhanced frame. If this persists, the sensor didn't switch modes.)"
        print "---------------------------------------"

    sleep --ms=50
