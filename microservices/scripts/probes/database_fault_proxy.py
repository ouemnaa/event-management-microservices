"""Disposable loopback TCP proxy. A private marker interrupts only probe connections."""
import pathlib
import select
import socket
import sys
import threading

port, target_host, target_port, directory = int(sys.argv[1]), sys.argv[2], int(sys.argv[3]), pathlib.Path(sys.argv[4])
active, lock = set(), threading.Lock()

def forward(client):
    upstream = None
    try:
        if (directory / 'outage').exists():
            return
        upstream = socket.create_connection((target_host, target_port), timeout=2)
        with lock:
            active.update((client, upstream))
        while not (directory / 'outage').exists():
            readable, _, _ = select.select((client, upstream), (), (), .1)
            for source in readable:
                data = source.recv(65536)
                if not data:
                    return
                (upstream if source is client else client).sendall(data)
    except (OSError, ValueError):
        pass
    finally:
        for connection in (client, upstream):
            if connection is not None:
                with lock:
                    active.discard(connection)
                connection.close()

with socket.socket() as listener:
    listener.bind(('127.0.0.1', port))
    listener.listen()
    listener.settimeout(.1)
    (directory / 'proxy-ready').write_text('ready')
    while not (directory / 'proxy-stop').exists():
        try:
            client, _ = listener.accept()
            threading.Thread(target=forward, args=(client,), daemon=True).start()
        except socket.timeout:
            pass
