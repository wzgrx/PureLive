"""Read selected bundled reactions for Studio's offline preview."""
import json
from pathlib import Path


def reactions(client_assets: Path) -> dict[str, bytes]:
    groups = {
        'douyu': {'[点赞]': 'like', '[调皮]': 'playful'},
        'kuaishou': {'[赞]': 'thumb', '[鼓掌]': 'applause'},
    }
    result = {}
    for site, labels in groups.items():
        pack = client_assets / 'chat' / (site + '.pack')
        mapping = pack.with_suffix('.json')
        if not pack.is_file() or not mapping.is_file():
            continue
        index = json.loads(mapping.read_text(encoding='utf-8'))
        size = pack.stat().st_size
        with pack.open('rb') as source:
            for label, name in labels.items():
                offset, count = index[label]
                if not 0 < count <= 262144 or not 0 <= offset <= size-count:
                    raise ValueError(f'Invalid range for {label}')
                source.seek(offset)
                data = source.read(count)
                if len(data) != count or data[:4] != b'RIFF' or data[8:12] != b'WEBP':
                    raise ValueError(f'Invalid image for {label}')
                result['reaction_'+name+'.webp'] = data
    return result
