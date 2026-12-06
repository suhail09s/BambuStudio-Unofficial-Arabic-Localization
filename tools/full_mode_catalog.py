"""Concise Full Mode captions for fixed, single-line native controls.

Long descriptions/tooltips and the original/Safe Mode catalogs are untouched.
"""
import json
from pathlib import Path

def build_full_catalog(catalog: dict[str, str], labels: dict[str, str]) -> dict[str, str]:
    result = dict(catalog)
    for source, caption in labels.items():
        if not source or source not in catalog or not isinstance(caption, str) or not caption.strip():
            raise ValueError(f'Invalid Full Mode compact caption: {source!r}')
        if any(marker in source + caption for marker in ('\x00', '\x04', '\n', '%')):
            raise ValueError('Compact captions must be plain, singular, single-line labels')
        result[source] = caption
    return result

def read_compact_labels(root: Path) -> dict[str, str]:
    labels = json.loads((root / 'translations/full_mode_compact_labels.json').read_text(encoding='utf-8'))
    if not isinstance(labels, dict) or not labels:
        raise ValueError('Expected a nonempty Full Mode compact caption map')
    return labels
