"""No hardware or administrator privileges needed."""
import importlib.util
from pathlib import Path
import socket

import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("controller", Path(__file__).parent / "files/controller.py")
controller = importlib.util.module_from_spec(spec)
spec.loader.exec_module(controller)


class TestController(unittest.TestCase):
    def test_packets(self):
        for level in (0, 204):
            with patch.object(controller, "device") as device, patch.object(controller.fcntl, "ioctl") as identity:
                identity.return_value = controller.struct.pack("IHH", 3, 0x712, 10)
                write = device.return_value.open.return_value.__enter__.return_value.write
                write.return_value = 5
                controller.send(level)
                self.assertEqual([call.args[0] for call in write.call_args_list],
                                 [bytes([9, 8, 247, v, v ^ 255]) for v in (0, level, level)])
                identity.return_value = bytes(8)
                with self.assertRaises(OSError):
                    controller.send(0)
                self.assertEqual(write.call_count, 3)

    def test_keepalive_and_watchdog(self):
        class End(Exception):
            pass

        class Listener:
            def settimeout(self, seconds):
                pass

            def accept(self):
                try:
                    msg = next(messages)
                except StopIteration:
                    raise End
                a, b = socket.socketpair()
                clients.append(b)
                b.sendall(msg)
                return a, None

        for explicit in (True, False):
            clients = []
            messages = iter([b"zero", b"arbitrary", b"zero"] + ([b"restore"] if explicit else []))
            with patch.object(controller, "send") as send, patch.object(controller.time, "monotonic",
                   side_effect=[0, 1, 2, 3, 4 if explicit else 74]):
                with self.assertRaises(End):
                    controller.serve(Listener())
                self.assertEqual([c.args[0] for c in send.call_args_list], [0, 204])
                self.assertEqual(clients[1].recv(2), b"")
            for c in clients:
                c.close()


if __name__ == "__main__":
    unittest.main()
