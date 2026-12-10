"""Map Angular's temporary test output source paths back to real TS sources.

Counters and line/branch entries remain unchanged. Raw LCOV is retained.
Only generated bundle records without a repository source are omitted.
"""
from pathlib import Path
import json
import re

frontend = Path(__file__).resolve().parents[2] / 'frontend'
raw = (frontend / 'coverage/lcov.info').read_text()
records, skipped = [], []
for block in raw.split('end_of_record'):
    if not block.strip():
        continue
    match = re.search(r'^SF:(.+)$', block, re.M)
    if not match:
        raise ValueError('Coverage record without source')
    source = match[1].replace('\\', '/')
    candidate = re.sub(r'^dist/test-out/[^/]+/', '', source)
    if not (frontend / candidate).is_file():
        skipped.append({'source': source, 'reason': 'generated test bundle; no repository source'})
        continue
    if not candidate.startswith('src/') or candidate.endswith('.spec.ts'):
        raise ValueError('Unexpected coverage source ' + candidate)
    records.append(block.replace(match[0], 'SF:' + candidate).strip() + '\nend_of_record\n')
if not records:
    raise ValueError('No mapped source coverage')
(frontend / 'coverage/sonar-lcov.info').write_text('\n'.join(records))
(frontend / 'coverage/source-mapping.json').write_text(json.dumps({'mapped': len(records), 'generatedRecords': skipped}, indent=2))
print(f'Mapped {len(records)} real source records; retained raw LCOV and mapping audit.')
