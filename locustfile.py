import re
from locust import HttpUser, between, task


class LectureBrainStudent(HttpUser):
    wait_time = between(0.2, 1.0)

    def on_start(self):
        r = self.client.get("/")
        m = re.search(r'name="lb-token" content="([^"]+)"', r.text)
        self.headers = {"X-LB-Token": m.group(1)} if m else {}

    @task(4)
    def poll_status(self):
        self.client.get("/api/status", headers=self.headers)

    @task(3)
    def read_notes(self):
        self.client.get("/api/notes", headers=self.headers)

    @task(2)
    def list_library(self):
        self.client.get("/api/sessions", headers=self.headers)

    @task(1)
    def check_health(self):
        self.client.get("/api/health")