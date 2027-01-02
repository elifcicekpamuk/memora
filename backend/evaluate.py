"""Run the local vision and embedding pipeline on the nine bundled tiles."""
import io
import json
from pathlib import Path
from statistics import median
from time import perf_counter

from PIL import Image
from server import analyze, embed, rank, VISION, EMBED

QUERIES = ['tekne ve plaj', 'kahve fincanı', 'uyuyan evcil hayvan',
           'gün batımında arkadaşlar', 'orman yürüyüşü', 'sinema koltukları',
           'vazoda çiçekler', 'galata kulesi', 'bordo kıyafet']


def evaluate(describe=analyze, encode=embed):
    rows, indexing, latency, positions = [], [], [], []
    with Image.open(Path(__file__).resolve().parents[1]/'assets/images/demo_grid.png') as img:
        for i in range(9):
            left, top = i % 3, i // 3
            tile = img.crop((left*img.width//3, top*img.height//3,
                             (left+1)*img.width//3, (top+1)*img.height//3))
            buf = io.BytesIO()
            tile.convert('RGB').save(buf, 'JPEG')
            start = perf_counter()
            data = describe(buf.getvalue())
            vector = encode(' '.join([data['title'], data['caption'], *data['tags'], data['category']]))
            rows.append(dict(id=i, embedding=json.dumps(vector)))
            indexing.append(perf_counter()-start)
    for i, query in enumerate(QUERIES):
        start = perf_counter()
        result = rank(encode(query), rows)
        latency.append(perf_counter()-start)
        positions.append([row['id'] for _, row in result].index(i)+1)
    return dict(vision=VISION, embedding=EMBED, ranks=positions,
                hit_at_1=positions.count(1)/len(positions),
                hit_at_3=sum(p<=3 for p in positions)/len(positions),
                median_index_seconds=median(indexing), median_query_ms=1000*median(latency))


if __name__ == '__main__':
    print(json.dumps(evaluate(), indent=2))
