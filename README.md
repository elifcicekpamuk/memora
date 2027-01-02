# Memora

A privacy-oriented AI photo gallery that helps you rediscover memories using natural-language search. Mimo is its illustrated companion.

## Try it without installing models

Download the repository ZIP, extract it and open [demo.html](demo.html) beside the assets directory. Try “kedi” or “deniz”. This offline preview filters nine tagged tiles without uploading anything. It does not run AI.

For the Flutter UI, download the memora-web artifact from a successful [CI run](https://github.com/elifcicekpamuk/memora/actions/workflows/ci.yml), extract it and run `python -m http.server 8000 --bind 127.0.0.1` there. Open http://127.0.0.1:8000. Full semantic search needs the backend below.

## Overview

Memora combines Flutter with a local Python backend, Ollama and SQLite:

```text
Photo folder or permission-scoped Android gallery
  -> Qwen2.5-VL (visual descriptions, tags and categories)
  -> BGE-M3 (multilingual caption embeddings)
  -> SQLite (incremental index and favorites)
  -> semantic ranking -> Flutter gallery
```

- Natural-language search, category collections, favorite photos and detail previews.
- Incremental indexing: unchanged photos reuse their cached analysis.
- Windows/Chrome folder scanning and an Android development integration via USB.
- Photos are processed locally by default. The backend binds to loopback, requires a random session token, and does not delete or modify original photos.
- Android sync uses only accessible photo assets; resized previews are sent to the owner's local computer via USB reverse. New or changed assets are synchronized while the app is in the foreground, including on resume. This is **not** a standalone on-device AI or a production network service.

## Setup

Install Python 3.12, Flutter, and Ollama. For Android, install Android Studio and the Android SDK as well.

```powershell
ollama pull qwen2.5vl:3b
ollama pull bge-m3
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt
flutter pub get
```

### Windows / Chrome

```powershell
.\.venv\Scripts\python.exe backend\server.py --folder "$HOME\Pictures" --limit 10
```

Copy the exact Flutter run command printed by the backend into a second terminal. Click **Klasörü tara**. Remove the `--limit` argument to index all supported images in the selected folder.

### Android development preview

Configure the generated Android manifests once:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\setup_android.ps1
flutter doctor --android-licenses
flutter devices
```

Connect an authorized Android phone over USB with USB debugging enabled. Start the backend in dedicated phone mode:

```powershell
.\.venv\Scripts\python.exe backend\server.py --phone
```

In a second terminal, run:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" reverse tcp:8765 tcp:8765
```

If your SDK location differs, use its actual adb path. Run the Flutter command printed by the backend (select the connected Android device). In Memora, tap **Galeriye izin ver / eşitle** and grant the desired access. For a small initial test on Android 14+, select only a few images. Android integration requires real-device verification before release.

## Testing

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s backend -p "test_*.py" -v
flutter analyze --no-fatal-infos
flutter test
```

Backend tests mock the model responses and cover index reuse, similarity ranking, permissions of the local API, phone snapshots and favorites. Real Ollama search was tested with a local Windows photo folder; Android build and physical-device access require separate validation.

## Privacy and limitations

- Indexes, descriptions and resized JPEG copies are stored unencrypted at `~/.memora/` (outside the repository). The phone mode uses `~/.memora/phone/` for one paired device. When the app successfully reconciles the accessible set, it removes out-of-scope snapshots from its computer cache only. Revocation hides the app gallery; old cached copies may remain on the computer until reconciliation or manual cache removal. Stop the backend before removing its phone cache.
- Folder mode supports JPEG, PNG, WEBP, BMP and GIF first frame. Inaccessible/cloud-only files are skipped and reported by stage.
- Search ranks the top 30 results by similarity of text embeddings generated from vision captions; it does not perform identity recognition or direct CLIP image matching. Results can be imperfect.
- Android currently requires USB reverse and the local computer running Ollama. Release networking, iOS permissions, background sync, multi-device accounts and on-device models are not implemented.
- Demo photos and Mimo are generated assets; no personal photos, model files or local indexes should be committed.

See [MEMORA_SETUP.md](MEMORA_SETUP.md) for Turkish setup instructions.

## Measure local retrieval

After model setup run `python backend/evaluate.py`. Nine Turkish queries each have one expected tile in the bundled grid. The JSON reports each rank, the proportion in the top one and top three, median caption-plus-embedding seconds per tile and median query embedding plus ranking milliseconds. Model loading time is included if cold. Record hardware and model versions when comparing runs. This tiny sanity check cannot estimate accuracy on personal galleries. CI uses synthetic vectors to check the evaluator only.

### Ranking cost without model installation

Run `python backend/bench_rank.py` after installing the backend requirements. On a shared AMD EPYC 9V74 host, three passes gave these median times for JSON decoding, dot products and sorting the top 30 results.

| Rows | Median |
| ---: | ---: |
| 100 | 60.3 ms |
| 1,000 | 541.0 ms |
| 10,000 | 6,560.7 ms |

The benchmark repeats 100 deterministic 1,024-dimensional vectors to bound input memory. It excludes photo analysis, model inference and SQLite reads. At 10,000 rows even this isolated step took several seconds. A useful next experiment is to compare packed vectors against repeated JSON decoding.
