import uart
import gpio

RX-PIN ::= 15
TX-PIN ::= 16
BAUD-RATE ::= 256_000

main:
  print "---------------------------------------"
  print "Starting Raw Capture at $BAUD-RATE Baud"
  print "Pins: RX=$RX-PIN, TX=$TX-PIN"
  print "---------------------------------------"

  rx := gpio.Pin RX-PIN
  tx := gpio.Pin TX-PIN

  port := uart.Port
      --rx=rx
      --tx=tx
      --baud-rate=BAUD-RATE
      --large-buffers=true

  print "Listening for data..."
  print "Look for Headers: F4 F3 F2 F1 (Data) or FD FC FB FA (Config)"
  print "---------------------------------------"

  bytes-total := 0
  while true:
    data := port.in.read
    if data and data.size > 0:
      bytes-total += data.size
      hex-str := ""
      data.do: hex-str += "$(%02x it) "
      print "[$bytes-total] Read $(data.size) bytes: $hex-str"
    
    // Very short sleep to allow the system to breathe
    sleep --ms=1
