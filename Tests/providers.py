"""Exercise both API formats via a loopback-only fixture, without News or API keys."""
import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        assert self.path == "/v1/models"
        assert self.headers["Authorization"] == "Bearer fixture"
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"data":[{"id":"beta"},{"id":"alpha"}]}')

    def do_POST(self):
        assert self.headers["Authorization"] == "Bearer fixture"
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if request["model"] == "disconnected":
            self.send_response(200)
            self.send_header("Content-Length", "1024")
            self.end_headers()
            self.wfile.write(b'{"choices":')
            self.close_connection = True
            return
        if request["model"] in ("limited", "unavailable", "large"):
            self.send_response({"limited": 429, "unavailable": 503, "large": 413}[request["model"]])
            self.send_header("Retry-After", "7")
            self.end_headers()
            return
        if request["model"] == "rejected":
            self.send_error(401)
            return
        rows = [{"id": 0, "zh": "城市"}, {"id": 1, "zh": "车站"}]
        if request["model"] == "reordered":
            rows.reverse()
        text = json.dumps({"translations": rows})
        if self.path == "/v1/chat/completions":
            source = request["messages"][1]["content"]
            reply = {"choices": [{"message": {"content": text}, "finish_reason": "stop"}]}
        else:
            assert self.path == "/v1/responses" and request["store"] is False
            source = request["input"]
            part = {"type": "output_text", "text": text}
            reply = {"status": "completed", "output": [{"type": "message", "content": [part]}]}
        assert json.loads(source)["blocks"][1]["source"] == "A station"
        if request["model"] == "tuned":
            assert "context" not in json.loads(source)
            assert "temperature" not in request and request["service_tier"] == "priority"
            if self.path == "/v1/chat/completions":
                assert request["reasoning_effort"] == "high" and "reasoning" not in request
            else:
                assert request["reasoning"] == {"effort": "high"} and "reasoning_effort" not in request
        else:
            assert not {"reasoning", "reasoning_effort", "service_tier"}.intersection(request)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(reply).encode())


with HTTPServer(("127.0.0.1", 0), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run([".build/providers", f"http://127.0.0.1:{server.server_port}/v1"], check=True)
