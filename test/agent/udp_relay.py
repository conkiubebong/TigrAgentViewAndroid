"""The PC end of test/support/udp_relay.tg: TCP from the phone to UDP on this host."""

import selectors
import socket
import struct
import sys

port, target = int(sys.argv[1]), int(sys.argv[2])
listener = socket.socket()
listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
listener.bind(("0.0.0.0", port))
listener.listen(1)
while True:
    tcp, _ = listener.accept()
    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
    udp.connect(("127.0.0.1", target))
    select = selectors.DefaultSelector()
    select.register(tcp, selectors.EVENT_READ)
    select.register(udp, selectors.EVENT_READ)
    pending = b""
    alive = True
    uploaded = shown = 0
    while alive:
        for key, _ in select.select(1):
            try:
                if key.fileobj is udp:
                    data = udp.recv(65536)
                    tcp.sendall(struct.pack(">H", len(data)) + data)
                    continue
                data = tcp.recv(65536)
                if not data:
                    alive = False
                    break
                pending += data
                while len(pending) >= 2 and len(pending) >= 2 + struct.unpack(">H", pending[:2])[0]:
                    size = struct.unpack(">H", pending[:2])[0]
                    udp.send(pending[2 : 2 + size])
                    uploaded += size
                    pending = pending[2 + size :]
            except ConnectionError:
                if key.fileobj is tcp:
                    alive = False
        if uploaded != shown:
            print("uploaded", uploaded, flush=True)
            shown = uploaded
    tcp.close()
    udp.close()
