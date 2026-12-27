"""로컬 HTTP 서버로 일시 장애와 권한 거절을 구분한다."""
import json
import os
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer


class Receiver(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert self.path == "/repos/test/gitops/actions/workflows/sample.yml/dispatches"
        assert body == {"ref": "main", "inputs": {"release": "42"}}
        status = responses.pop(0)
        self.send_response(status)
        self.end_headers()
        if status == 200:
            self.wfile.write(b'{"workflow_run_id":99}')


with HTTPServer(("127.0.0.1", 0), Receiver) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, GITHUB_API_URL=f"http://127.0.0.1:{server.server_port}",
               GITHUB_REPOSITORY_OWNER="test", GITHUB_REF="refs/heads/main",
               GITHUB_EVENT_NAME="workflow_run", GH_TOKEN="test", WORKFLOW="sample.yml", RELEASE="42")
    for responses, success in [([503, 200], True), ([403, 200], False), ([503, 503, 503], False)]:
        result = subprocess.run(["bash", "actions/dispatch-gitops/dispatch.sh"], env=env,
                                capture_output=True, timeout=15)
        assert (result.returncode == 0) == success, result.stderr
        assert responses in ([], [200])
        if success:
            assert b"99" in result.stdout
    server.shutdown()
