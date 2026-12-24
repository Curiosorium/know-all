import os
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from server.app import app, samples


@patch.dict(os.environ, KNOW_ALL_CLOUD="0")
class OfflineTests(unittest.TestCase):
    client = TestClient(app, headers={"x-know-all": "mac"})
    message = "四周要留出血，可能得改完才能送印。"

    def query(self, focus, context=message, level="零背景", domain="设计"):
        return self.client.post("/explain", json={
            "task": "word" if focus else "sentence", "domain": domain,
            "context": context, "focus": focus or context, "level": level,
        })

    def test_print(self):
        for level in ("零背景", "略懂"):
            self.assertIn("裁切", self.query("出血", level=level).json()["text"])
            self.assertIn("印厂", self.query("送印", level=level).json()["text"])
            self.assertIn("可能", self.query(None, level=level).json()["text"])
            self.assertIn("样", self.query("打样", "已经排好了，等印厂打样。", level).json()["text"])
        self.assertNotEqual(self.query("出血").json(), self.query("出血", level="略懂").json())

    def test_boundaries(self):
        self.assertTrue(self.query("四周").json()["needs_context"])
        self.assertTrue(self.query("出血", "出血是什么意思？").json()["needs_context"])
        self.assertEqual(self.query("打样").status_code, 422)
        self.assertEqual(TestClient(app).post("/explain").status_code, 403)

    def test_token(self):
        self.assertIn("凭证", self.query("token", "这个接口要带token", domain="理科").json()["text"])

    def test_all_samples(self):
        for sentence, term, *_ in samples:
            for level in ("零背景", "略懂"):
                for focus in (term, None):
                    response = self.query(focus, sentence + "。", level)
                    self.assertFalse(response.json()["needs_context"])

    def test_conversations(self):
        for domain, message, word, meaning in [
            ("观鸟", "今天在湖边加新了！", "加新", "鸟"),
            ("二次元", "这本小志是无料，喜欢就拿吧。", "无料", "免费"),
            ("设计", "外婆，我的画册明天去打样。", "打样", "印"),
        ]:
            for focus in (word, None):
                self.assertIn(meaning, self.query(focus, message, domain=domain).json()["text"])
        self.assertTrue(self.query("加新", "今天加新菜单。", domain="商科").json()["needs_context"])
