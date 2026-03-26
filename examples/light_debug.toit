import uart
import gpio
import ..src.ld2410 show Ld2410

RX-PIN ::= 15
TX-PIN ::= 16
BAUD-RATE ::= 256_000

main:
  print "---------------------------------------"
  print "LD2410 Light Sensor Debug"
  print "---------------------------------------"
  print "NOTE: Light level is ONLY sent in Enhanced (Engineering) Mode."

  rx := gpio.Pin RX-PIN
  tx := gpio.Pin TX-PIN

  port := uart.Port
      --rx=rx
      --tx=tx
      --baud-rate=BAUD-RATE
      --large-buffers=true

  sensor := Ld2410 port --debug=true

  print "Initializing sensor..."
  if not sensor.begin:
    print "Error: Failed to connect"
    return

  print "Enabling Enhanced Mode..."
  if not sensor.enhanced-mode true:
    print "Error: Failed to enable Enhanced Mode. Light data will not be available."
    return
  
  print "Enhanced Mode: $(sensor.in-enhanced-mode)"
  print "Waiting for frames (10 seconds)..."

  start := Time.now
  while Time.now < start + (Duration --s=10):
    res := sensor.check
    if res == Ld2410.RESPONSE-DATA:
      print "--- Data Received ---"
      print "Status:      $(sensor.status-string)"
      print "Enhanced:    $(sensor.in-enhanced-mode)"
      print "Light Level: $(sensor.light-level)"
      print "Out Level:   $(sensor.out-level)"
    else if res == Ld2410.RESPONSE-ACK:
      print "--- ACK Received ---"
    
    sleep --ms=100

  print "Cleaning up..."
  sensor.enhanced-mode false
  port.close
  rx.close
  tx.close
  print "Done."
