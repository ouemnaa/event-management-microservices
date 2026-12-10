"""Convert fresh Vitest JSON output to Sonar's generic execution format."""
from pathlib import Path
import json
import sys
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
frontend = root / 'frontend'
text = Path(sys.argv[1]).read_text(encoding='utf-16' if Path(sys.argv[1]).read_bytes().startswith(b'\xff\xfe') else 'utf-8-sig')
start = text.find('{"numTotalTestSuites"')
if start < 0:
    raise ValueError('No fresh Vitest JSON result in test output')
report, _ = json.JSONDecoder().raw_decode(text[start:])
if not report.get('success'):
    raise ValueError('Frontend tests failed')
document = ET.Element('testExecutions', version='1')
count = 0
for suite in report['testResults']:
    generated = Path(suite['name'])
    source_map = Path(str(generated) + '.map')
    candidates = []
    if source_map.exists():
        for source in json.loads(source_map.read_text(encoding="utf-8"))['sources']:
            normalized = source.replace('\\', '/')
            if normalized.endswith('.spec.ts'):
                candidates.extend(p for p in (frontend / 'src').rglob('*.spec.ts') if normalized.endswith(p.relative_to(frontend).as_posix()))
    if not candidates:
        expected = generated.name.removeprefix('spec-').removesuffix('.js') + '.ts'
        candidates = list((frontend / 'src').rglob(expected))
    candidates = list(set(candidates))
    if len(candidates) != 1:
        raise ValueError('Ambiguous or missing original test source: ' + str(generated))
    file = ET.SubElement(document, 'file', path=candidates[0].resolve().as_posix())
    for test in suite['assertionResults']:
        case = ET.SubElement(file, 'testCase', name=test['fullName'], duration=str(max(0, round(test.get('duration') or 0))))
        if test['status'] == 'failed':
            ET.SubElement(case, 'failure', message='Vitest assertion failed').text = '\n'.join(test.get('failureMessages', []))
        elif test['status'] != 'passed':
            ET.SubElement(case, 'skipped', message=test['status'])
        count += 1
if count != report['numTotalTests']:
    raise ValueError('Converted test count does not match fresh execution')
ET.ElementTree(document).write(frontend / 'coverage/sonar-tests.xml', encoding='utf-8', xml_declaration=True)
print(f'Converted {count} actual frontend test results.')
