import os
import unittest
from unittest.mock import patch
from fastapi.testclient import TestClient
from server.app import app


class ApiTests(unittest.TestCase):
    client = TestClient(app, headers={"x-know-all": "mac"})
    body = dict(task="sentence", domain="设计", level="零背景", focus="x", context="x")

    @patch.dict(os.environ, KNOW_ALL_CLOUD="0")
    def test_no_offline_answer(self):
        self.assertEqual(self.client.post("/explain", json=self.body).status_code, 503)

    def test_guard(self):
        self.assertEqual(TestClient(app).post("/explain").status_code, 403)
        self.assertEqual(self.client.post("/explain", json=dict(self.body, focus="y")).status_code, 422)
