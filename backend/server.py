"""Memora: local-only photo indexing and caption-based semantic search."""
from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import io
import json
import math
import os
import secrets
import sqlite3
import threading
import urllib.error
import urllib.request
from datetime import datetime
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from PIL import Image, ImageOps

VISION = "qwen2.5vl:3b"
EMBED = "bge-m3"
OLLAMA = "http://127.0.0.1:11434"
EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"}
CATEGORIES = ["Seyahat", "Günlük yaşam", "Hayvanlar", "Arkadaşlar", "Doğa", "Sinema", "Stil", "Diğer"]
SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string"},
        "caption": {"type": "string"},
        "tags": {"type": "array", "items": {"type": "string"}},
        "category": {"type": "string", "enum": CATEGORIES},
    },
    "required": ["title", "caption", "tags", "category"],
}

def ollama(endpoint: str, payload=None, timeout=180):
    data = None if payload is None else json.dumps(payload).encode()
    req = urllib.request.Request(OLLAMA + endpoint, data=data, headers={"Content-Type": "application/json"})
    # Never use an external HTTP proxy for local photos.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as response:
        return json.load(response)

def models_ready():
    try:
        models = {m.get("name", "") for m in ollama("/api/tags", timeout=4).get("models", [])}
        return {"ready": VISION in models and (EMBED in models or EMBED + ":latest" in models),
                "vision": VISION, "embedding": EMBED, "ollama_online": True}
    except Exception:
        return {"ready": False, "vision": VISION, "embedding": EMBED, "ollama_online": False}

def image_data(path: Path, max_size=1024):
    with Image.open(path) as raw:
        date = None
        try:
            exif = raw.getexif()
            value = exif.get(36867) or exif.get_ifd(34665).get(36867) or exif.get(306)
            if value:
                date = datetime.strptime(str(value), "%Y:%m:%d %H:%M:%S").isoformat()
        except (ValueError, TypeError, KeyError, AttributeError, OSError):
            pass
        img = ImageOps.exif_transpose(raw).convert("RGB")
        img.thumbnail((max_size, max_size))
        buf = io.BytesIO()
        img.save(buf, "JPEG", quality=85)
        try:
            fallback = datetime.fromtimestamp(path.stat().st_mtime).isoformat()
        except (OSError, OverflowError, ValueError):
            fallback = datetime.now().isoformat()
        return buf.getvalue(), date or fallback

def analyze(jpeg):
    prompt = ("Bu fotoğrafta GERÇEKTEN görülenleri Türkçe açıkla. "
              "Nesneleri, ortamı, renkleri, kıyafetleri, etkinlikleri ve açıkça görünen metni belirt. "
              "Kişileri isimlendirme, görünmeyen olayı veya yeri uydurma; belirsizse bunu söyle. "
              "Kısa başlık, 2-4 cümle açıklama, 5-15 kısa etiket ve en uygun kategoriyi ver. "
              "Kategori şunlardan biri: " + ", ".join(CATEGORIES))
    response = ollama("/api/chat", {
        "model": VISION, "stream": False, "format": SCHEMA,
        "messages": [{"role": "user", "content": prompt, "images": [base64.b64encode(jpeg).decode()]}],
        "options": {"temperature": 0.1, "num_predict": 500},
        "keep_alive": "2m",
    })
    result = json.loads(response["message"]["content"])
    if not isinstance(result.get("caption"), str) or not result["caption"].strip():
        raise ValueError("Model did not produce a caption")
    tags = result.get("tags")
    if not isinstance(tags, list):
        tags = []
    return {
        "title": str(result.get("title") or "Fotoğraf")[:200],
        "caption": result["caption"][:3000],
        "tags": [t[:100] for t in tags if isinstance(t, str) and t.strip()][:20],
        "category": result.get("category") if result.get("category") in CATEGORIES else "Diğer",
    }

def embed(text):
    result = ollama("/api/embed", {"model": EMBED, "input": text, "keep_alive": "2m"})
    vector = result["embeddings"][0]
    return normalize(vector)

def normalize(vector):
    if not vector or not all(isinstance(x, (int, float)) and math.isfinite(x) for x in vector):
        raise ValueError("Invalid embedding")
    length = math.sqrt(sum(x*x for x in vector))
    if length == 0:
        raise ValueError("Zero embedding")
    return [x/length for x in vector]

def rank(query, rows, limit=30):
    scored = []
    for row in rows:
        v = json.loads(row["embedding"])
        if len(v) != len(query):
            continue
        score = sum(a*b for a,b in zip(query, v))
        scored.append((score, row))
    scored.sort(key=lambda x: x[0], reverse=True)
    return scored[:limit]

class Index:
    def __init__(self, folder: Path, cache: Path, limit=0, phone=False):
        self.folder = folder.resolve(strict=True)
        if not self.folder.is_dir():
            raise ValueError("Folder must be a directory")
        self.cache = cache
        cache.mkdir(parents=True, exist_ok=True)
        self.db = cache / "index.sqlite3"
        self.limit = limit
        self.phone = phone
        self.phone_lock = threading.Lock()
        self.revision = 0
        self.lock = threading.Lock()
        self.model_lock = threading.Lock()
        self.state = {"scanning": False, "total": 0, "done": 0, "failed": 0, "cached": 0, "error": ""}
        with self.connect() as con:
            con.execute("""CREATE TABLE IF NOT EXISTS photos (
              id TEXT PRIMARY KEY, path TEXT NOT NULL, stamp TEXT NOT NULL,
              title TEXT NOT NULL, caption TEXT NOT NULL, tags TEXT NOT NULL,
              category TEXT NOT NULL, date TEXT NOT NULL, embedding TEXT NOT NULL,
              model TEXT NOT NULL, preview BLOB NOT NULL
            )""")
            con.execute("CREATE TABLE IF NOT EXISTS phone_assets (asset_id TEXT PRIMARY KEY, stamp TEXT NOT NULL, path TEXT UNIQUE NOT NULL, date TEXT NOT NULL)")
            con.execute("CREATE TABLE IF NOT EXISTS favorites (id TEXT PRIMARY KEY)")

    @contextmanager
    def connect(self):
        con = sqlite3.connect(self.db, timeout=15)
        con.row_factory = sqlite3.Row
        try:
            with con:
                yield con
        finally:
            con.close()

    def safe_file(self, path):
        try:
            # Resolve symlinks and Windows junctions, and restrict to explicitly selected folder.
            resolved = Path(path).resolve(strict=True)
            return resolved.is_relative_to(self.folder) and resolved.is_file() and resolved.suffix.lower() in EXTENSIONS
        except (OSError, RuntimeError):
            return False

    def files(self):
        found = []
        for directory, dirs, files in os.walk(self.folder, followlinks=False):
            dirs[:] = [d for d in dirs if not (Path(directory)/d).is_symlink() and not (Path(directory)/d).is_junction() and (Path(directory)/d).resolve().is_relative_to(self.folder)]
            for filename in files:
                p = Path(directory)/filename
                if self.safe_file(p):
                    found.append(p.resolve())
        found = sorted(set(found), key=lambda p: str(p).lower())
        return found[:self.limit] if self.limit else found

    def public(self, row):
        return {"id": row["id"], "title": row["title"], "caption": row["caption"], "tags": json.loads(row["tags"]),
                "category": row["category"], "date": row["date"], "filename": Path(row["path"]).name,
                "favorite":bool(row["favorite"]), "source_id":row["source_id"]}

    def rows(self):
        # Old/deleted photos are not returned, even before the next scan.
        with self.connect() as con:
            rows = con.execute("SELECT p.id,p.path,p.stamp,p.title,p.caption,p.tags,p.category,p.date,p.embedding, (f.id IS NOT NULL) AS favorite, a.asset_id AS source_id FROM photos p LEFT JOIN favorites f ON f.id=p.id LEFT JOIN phone_assets a ON a.path=p.path WHERE p.model=? ORDER BY p.date DESC", (VISION+"|"+EMBED,)).fetchall()
        return [r for r in rows if self.current(r)]

    def current(self, row):
        if not self.safe_file(row["path"]):
            return False
        try:
            stat=Path(row["path"]).stat()
            return row["stamp"]==f"{stat.st_size}:{stat.st_mtime_ns}"
        except OSError:
            return False

    def preview(self, photo_id):
        with self.connect() as con:
            row = con.execute("SELECT path,stamp,preview FROM photos WHERE id=?", (photo_id,)).fetchone()
        return row["preview"] if row and self.current(row) else None

    def status(self):
        with self.lock:
            state = dict(self.state)
        with self.connect() as con:
            rows=con.execute("SELECT path,stamp FROM photos WHERE model=?", (VISION+"|"+EMBED,)).fetchall()
        return {**state, "indexed": sum(self.current(r) for r in rows), "folder": self.folder.name, "phone":self.phone, "revision":self.revision}

    def scan(self):
        signature = VISION+"|"+EMBED
        try:
            files = self.files()
            with self.lock:
                self.state["total"] = len(files)
            for p in files:
                failed = cached = False
                stage = "file metadata"
                try:
                    if not self.safe_file(p):
                        raise ValueError("Photo not accessible")
                    stat = p.stat()
                    stamp = f"{stat.st_size}:{stat.st_mtime_ns}"
                    photo_id = hashlib.sha256(str(p).encode()).hexdigest()[:32]
                    with self.connect() as con:
                        row = con.execute("SELECT stamp,model FROM photos WHERE id=?", (photo_id,)).fetchone()
                    if row and row["stamp"] == stamp and row["model"] == signature:
                        cached = True
                    else:
                        stage = "file read"
                        jpeg,date = image_data(p)
                        if self.phone:
                            with self.connect() as con:
                                asset = con.execute("SELECT date FROM phone_assets WHERE path=?", (str(p),)).fetchone()
                            if asset:
                                date = asset["date"]
                        with self.model_lock:
                            stage = "vision"
                            data = analyze(jpeg)
                            stage = "embedding"
                            # Caption-based semantic retrieval, not CLIP/image embeddings.
                            vector = embed(" ".join([data["title"], data["caption"], " ".join(data["tags"]), data["category"], date[:10]]))
                        if not self.safe_file(p) or p.stat().st_mtime_ns != stat.st_mtime_ns:
                            raise ValueError("File changed during indexing")
                        stage = "database"
                        with self.connect() as con:
                            con.execute("INSERT OR REPLACE INTO photos VALUES(?,?,?,?,?,?,?,?,?,?,?)", (
                                photo_id,str(p),stamp,data["title"],data["caption"],json.dumps(data["tags"],ensure_ascii=False),
                                data["category"],date,json.dumps(vector),signature,jpeg))
                        with self.lock:
                            self.revision += 1
                except Exception as exc:
                    failed = True
                    # Do not print private photo names or captions.
                    with self.lock:
                        self.state["error"] = f"{stage}: {type(exc).__name__}"
                    print(f"Indexing failure at {stage}: {type(exc).__name__}, errno={getattr(exc, 'errno', None)}", flush=True)
                finally:
                    with self.lock:
                        self.state["done"] += 1
                        self.state["failed"] += int(failed)
                        self.state["cached"] += int(cached)
            if not self.limit:
                # Prune only after a full scan; never delete original files.
                with self.connect() as con:
                    active={str(p) for p in files}
                    for row in con.execute("SELECT id,path FROM photos").fetchall():
                        if row["path"] not in active and not self.safe_file(row["path"]):
                            con.execute("DELETE FROM photos WHERE id=?",(row["id"],))
        except Exception as exc:
            with self.lock:
                self.state["error"] = f"Scan failed: {type(exc).__name__}"
        finally:
            with self.lock:
                self.state["scanning"]=False
                self.revision += 1

    def start(self):
        with self.lock:
            if self.state["scanning"]:
                return False
            self.state = {"scanning": True, "total": 0, "done": 0, "failed": 0, "cached": 0, "error": ""}
        threading.Thread(target=self.scan,daemon=True).start()
        return True

    def favorite(self, photo_id, value):
        with self.connect() as con:
            if not con.execute("SELECT 1 FROM photos WHERE id=?", (photo_id,)).fetchone():
                return False
            if value:
                con.execute("INSERT OR IGNORE INTO favorites VALUES (?)", (photo_id,))
            else:
                con.execute("DELETE FROM favorites WHERE id=?", (photo_id,))
        with self.lock:
            self.revision += 1
        return True

    def phone_known(self):
        if not self.phone:
            raise ValueError("Phone mode required")
        with self.connect() as con:
            rows=con.execute("SELECT asset_id,stamp,path FROM phone_assets").fetchall()
        return {r["asset_id"]:r["stamp"] for r in rows if self.safe_file(r["path"])}

    def phone_upload(self, body):
        if not self.phone or self.status()["scanning"]:
            raise ValueError("Phone mode must be idle")
        asset_id,stamp,date = body["id"],body["stamp"],body["date"]
        if not all(isinstance(x,str) and 0<len(x)<=200 for x in (asset_id,stamp,date)):
            raise ValueError("Invalid asset metadata")
        date=datetime.fromisoformat(date).isoformat()
        raw=base64.b64decode(body["image"],validate=True)
        if not raw or len(raw)>5*1024*1024:
            raise ValueError("Invalid image size")
        with Image.open(io.BytesIO(raw)) as image:
            if image.width*image.height>16_000_000:
                raise ValueError("Image too large")
            image=ImageOps.exif_transpose(image).convert("RGB")
            image.thumbnail((1024,1024))
            buf=io.BytesIO()
            image.save(buf,"JPEG",quality=88)
        dest=self.folder/(hashlib.sha256(asset_id.encode()).hexdigest()+".jpg")
        with self.phone_lock:
            with self.connect() as con:
                existing=con.execute("SELECT stamp,path FROM phone_assets WHERE asset_id=?",(asset_id,)).fetchone()
                if existing and existing["stamp"]==stamp and self.safe_file(existing["path"]):
                    return
                tmp=dest.with_suffix(".tmp")
                tmp.write_bytes(buf.getvalue())
                tmp.replace(dest)
                con.execute("INSERT OR REPLACE INTO phone_assets VALUES(?,?,?,?)",(asset_id,stamp,str(dest),date))
        with self.lock:
            self.revision += 1

    def phone_reconcile(self, ids):
        # Deleting only app-managed snapshots, never source photos on the device.
        if not self.phone or self.status()["scanning"] or not isinstance(ids,list) or not all(isinstance(x,str) and len(x)<=200 for x in ids):
            raise ValueError("Invalid reconciliation")
        allowed=set(ids)
        deleted=0
        with self.phone_lock:
            with self.connect() as con:
                for row in con.execute("SELECT asset_id,path FROM phone_assets").fetchall():
                    if row["asset_id"] in allowed:
                        continue
                    p=Path(row["path"])
                    if p.parent != self.folder or p.name!=hashlib.sha256(row["asset_id"].encode()).hexdigest()+".jpg":
                        raise ValueError("Invalid cache path")
                    p.unlink(missing_ok=True)
                    con.execute("DELETE FROM favorites WHERE id IN (SELECT id FROM photos WHERE path=?)",(str(p),))
                    con.execute("DELETE FROM photos WHERE path=?",(str(p),))
                    con.execute("DELETE FROM phone_assets WHERE asset_id=?",(row["asset_id"],))
                    deleted+=1
        with self.lock:
            self.revision += 1
        return deleted

    def search(self, query):
        rows=self.rows()
        if not rows:
            return []
        with self.model_lock:
            v = embed(query)
        return [{"id": row["id"], "score": round(score,4)} for score,row in rank(v,rows)]

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def is_origin_allowed(self):
        origin = self.headers.get("Origin")
        return origin is None or origin in self.server.origins

    def authorized(self):
        if not self.is_origin_allowed():
            return False
        token = self.headers.get("X-Memora-Token") or parse_qs(urlsplit(self.path).query).get("token", [""])[0]
        return hmac.compare_digest(token.encode(), self.server.token.encode())

    def response(self, code, data, mime="application/json"):
        payload = json.dumps(data,ensure_ascii=False).encode() if mime=="application/json" else data
        self.send_response(code)
        origin = self.headers.get("Origin")
        if origin in self.server.origins:
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Vary","Origin")
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(payload)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(payload)

    def do_OPTIONS(self):
        if not self.is_origin_allowed():
            self.response(403,{"error":"Origin rejected"})
            return
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin",self.headers.get("Origin","http://localhost:7357"))
        self.send_header("Access-Control-Allow-Methods","GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers","Content-Type, X-Memora-Token")
        self.send_header("Content-Length","0")
        self.end_headers()

    def do_GET(self):
        if not self.authorized():
            return self.response(403,{"error":"Unauthorized"})
        path=urlsplit(self.path).path
        try:
            index=self.server.index
            if path=="/status":
                return self.response(200,{**index.status(),**models_ready()})
            if path=="/phone/assets":
                return self.response(200,{"assets":index.phone_known()})
            if path=="/photos":
                return self.response(200,{"photos":[index.public(r) for r in index.rows()]})
            if path.startswith("/preview/"):
                preview=index.preview(path.removeprefix("/preview/"))
                return self.response(200,preview,"image/jpeg") if preview else self.response(404,{"error":"Photo not found"})
            return self.response(404,{"error":"Not found"})
        except Exception:
            return self.response(500,{"error":"Local index error"})

    def do_POST(self):
        if not self.authorized():
            return self.response(403,{"error":"Unauthorized"})
        path=urlsplit(self.path).path
        try:
            length=int(self.headers.get("Content-Length","0"))
            limit=8*1024*1024 if path in ("/phone/upload","/phone/reconcile") else 16384
            if length<0 or length>limit or self.headers.get_content_type()!="application/json":
                return self.response(400,{"error":"Invalid request"})
            body=json.loads(self.rfile.read(length) or b"{}")
            index=self.server.index
            if path=="/scan":
                if not models_ready()["ready"]:
                    return self.response(503,{"error":"Ollama models not ready"})
                with self.server.mutations:
                    return self.response(202,{"started":index.start()})
            if path=="/favorite":
                if not isinstance(body.get("id"),str) or not isinstance(body.get("favorite"),bool):
                    return self.response(400,{"error":"Invalid favorite"})
                return self.response(200,{"ok":True}) if index.favorite(body["id"],body["favorite"]) else self.response(404,{"error":"Photo not found"})
            if path in ("/phone/upload","/phone/reconcile"):
                if not index.phone:
                    return self.response(409,{"error":"Start backend with --phone"})
                with self.server.mutations:
                    if index.status()["scanning"]:
                        return self.response(409,{"error":"Wait for indexing to finish"})
                    if path=="/phone/upload":
                        index.phone_upload(body)
                        return self.response(200,{"ok":True})
                    return self.response(200,{"deleted":index.phone_reconcile(body.get("ids"))})
            if path=="/search":
                q=body.get("query","").strip()
                if not q or len(q)>1000:
                    return self.response(400,{"error":"Enter a query of 1-1000 characters"})
                if index.status()["scanning"]:
                    return self.response(409,{"error":"Wait for indexing to finish"})
                return self.response(200,{"results":index.search(q)})
            return self.response(404,{"error":"Not found"})
        except Exception:
            return self.response(503,{"error":"Local AI failed. Check Ollama and try again."})

def main():
    global VISION, EMBED
    parser=argparse.ArgumentParser()
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--folder",type=Path)
    mode.add_argument("--phone",action="store_true",help="Receive authorized Android photo previews over USB reverse")
    parser.add_argument("--limit",type=int,default=0,help="0 = all images; use 20 for first test")
    parser.add_argument("--vision",default=VISION)
    parser.add_argument("--embedding",default=EMBED)
    args=parser.parse_args()
    if args.limit<0:
        parser.error("--limit must be nonnegative")
    VISION,EMBED=args.vision,args.embedding
    if args.phone:
        cache=Path.home()/".memora"/"phone"
        folder=cache/"snapshots"
        folder.mkdir(parents=True,exist_ok=True)
    else:
        folder=args.folder.resolve(strict=True)
        cache=Path.home()/".memora"/hashlib.sha256(str(folder).encode()).hexdigest()[:16]
    index=Index(folder,cache,args.limit,phone=args.phone)
    server=ThreadingHTTPServer(("127.0.0.1",8765),Handler)
    server.index=index
    server.mutations=threading.Lock()
    server.token=secrets.token_urlsafe(24)
    server.origins={"http://localhost:7357","http://127.0.0.1:7357"}
    print("Memora local backend: http://127.0.0.1:8765",flush=True)
    print("Run Flutter from the project root in another terminal:",flush=True)
    if args.phone:
        print("Connect USB and run: adb reverse tcp:8765 tcp:8765",flush=True)
        print(f"flutter run --dart-define=MEMORA_TOKEN={server.token}",flush=True)
    else:
        print(f"flutter run -d chrome --web-hostname localhost --web-port 7357 --dart-define=MEMORA_TOKEN={server.token}",flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()

if __name__=="__main__":
    main()
