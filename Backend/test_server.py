import http.client
import json
import os
import tempfile
import threading
import unittest
from unittest.mock import patch
from io import BytesIO
from http.server import ThreadingHTTPServer

os.environ.update(MDL_ACCESS_TOKEN="a" * 32, OPENAI_API_KEY="unit-test")
import server


class ExperienceTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        os.environ["MDL_QUOTA_DB"] = self.temp.name + "/quota.db"
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever)
        self.thread.start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join()
        self.temp.cleanup()

    def send(self, text="Teste", token=server.TOKEN):
        conn = http.client.HTTPConnection("127.0.0.1", self.httpd.server_port)
        conn.request("POST", "/experience", json.dumps({"text": text}), {"Authorization": "Bearer " + token})
        resp = conn.getresponse()
        body=json.load(resp)
        conn.close()
        return resp.status,body

    def test_auth_and_size(self):
        self.assertEqual(self.send(token="invalido")[0],401)
        self.assertEqual(self.send(text="a"*4001)[0],400)

    def test_quota(self):
        for _ in range(20): self.assertTrue(server.reserve())
        self.assertEqual(self.send()[0],429)

    def test_confirmation_payload_and_schema(self):
        payload={"areas":["Propósito"],"records":["Anotar experiência"],"risks":[],"benefits":[]}
        def upstream(obj):
            return BytesIO(json.dumps({"choices":[{"message":{"content":json.dumps(obj)}}]}).encode())
        with patch("urllib.request.urlopen",return_value=upstream(payload)):
            self.assertEqual(self.send(),(200,payload))
        with patch("urllib.request.urlopen",return_value=upstream({"areas":["inválida"]})):
            self.assertEqual(self.send()[0],502)

if __name__=="__main__":
    unittest.main()
