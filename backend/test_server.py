import json
import base64
import io
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch
from PIL import Image
import server

class TestIndex(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.folder = self.root / "photos"
        self.folder.mkdir()
        self.photo = self.folder / "cat.jpg"
        Image.new("RGB", (30,30), "orange").save(self.photo)
        self.index = server.Index(self.folder, self.root / "cache")
        self.data = {"title": "Kedi", "caption": "Turuncu kedi", "tags": ["kedi","turuncu"], "category": "Hayvanlar"}
    def tearDown(self):
        self.temp.cleanup()

    def test_index_and_reuse(self):
        with patch.object(server,"analyze",return_value=self.data) as a, patch.object(server,"embed",return_value=[1.,0.]):
            self.index.scan()
            self.assertEqual(len(self.index.rows()),1)
            p=self.index.public(self.index.rows()[0])
            self.assertEqual(p["title"],"Kedi")
            self.assertTrue(self.index.preview(p["id"]).startswith(b"\xff\xd8"))
            self.assertEqual(self.index.search("cat")[0]["id"],p["id"])
            self.index.scan()
            self.assertEqual(a.call_count,1)
            Image.new("RGB",(40,40),"red").save(self.photo)
            self.assertEqual(len(self.index.rows()),0)
            self.index.scan()
            self.assertEqual(a.call_count,2)
            self.photo.unlink()
            self.assertEqual(self.index.rows(),[])

    def test_nested_and_outside(self):
        sub=self.folder/"sub";sub.mkdir()
        Image.new("RGB",(10,10)).save(sub/"x.png")
        other=self.root/"other.png";Image.new("RGB",(10,10)).save(other)
        self.assertFalse(self.index.safe_file(other))
        self.assertEqual(len(self.index.files()),2)

    def test_http_auth(self):
        httpd=server.ThreadingHTTPServer(("127.0.0.1",0),server.Handler)
        httpd.index=self.index;httpd.token="test-token";httpd.origins={"http://localhost:7357"}
        worker=threading.Thread(target=httpd.serve_forever,daemon=True);worker.start()
        url=f"http://127.0.0.1:{httpd.server_port}/photos"
        try:
            with self.assertRaises(urllib.error.HTTPError) as error:
                urllib.request.urlopen(url)
            self.assertEqual(error.exception.code,403)
            request=urllib.request.Request(url,headers={"X-Memora-Token":"test-token","Origin":"http://localhost:7357"})
            with urllib.request.urlopen(request) as r:
                self.assertEqual(json.load(r),{"photos":[]})
                self.assertEqual(r.headers["Access-Control-Allow-Origin"],"http://localhost:7357")
            request=urllib.request.Request(url,headers={"X-Memora-Token":"test-token","Origin":"https://untrusted.example"})
            with self.assertRaises(urllib.error.HTTPError) as error:
                urllib.request.urlopen(request)
            self.assertEqual(error.exception.code,403)
        finally:
            httpd.shutdown();httpd.server_close();worker.join()

    def test_phone_incremental_and_privacy(self):
        folder=self.root/"phone";folder.mkdir()
        index=server.Index(folder,self.root/"phone-cache",phone=True)
        buf=io.BytesIO();Image.new("RGB",(30,20),"green").save(buf,"JPEG")
        body={"id":"asset-1","stamp":"s1","date":"2026-01-02T03:04:05","image":base64.b64encode(buf.getvalue()).decode()}
        index.phone_upload(body)
        self.assertEqual(index.phone_known(),{"asset-1":"s1"})
        with patch.object(server,"analyze",return_value=self.data) as a, patch.object(server,"embed",return_value=[1.,0.]):
            index.scan()
            row=index.public(index.rows()[0])
            self.assertEqual(row["source_id"],"asset-1")
            self.assertEqual(row["date"],body["date"])
            self.assertTrue(index.favorite(row["id"],True))
            self.assertTrue(index.public(index.rows()[0])["favorite"])
            index.phone_upload(body)
            index.scan()
            self.assertEqual(a.call_count,1)
            body["stamp"]="s2"
            index.phone_upload(body)
            index.scan()
            self.assertEqual(a.call_count,2)
            self.assertTrue(index.public(index.rows()[0])["favorite"])
        self.assertEqual(index.phone_reconcile([]),1)
        self.assertEqual(index.rows(),[])
        self.assertEqual(index.phone_known(),{})
        self.assertTrue(self.photo.exists()) # external original unaffected

    def test_phone_disabled_on_folder_mode(self):
        with self.assertRaises(ValueError):
            self.index.phone_reconcile([])

    def test_rank(self):
        rows=[{"embedding":"[0,1]","id":"other"},{"embedding":"[1,0]","id":"match"}]
        self.assertEqual(server.rank([1,0],rows)[0][1]["id"],"match")

if __name__=="__main__":
    unittest.main()
