"""Counter-weighted module/aggregate coverage and fresh Surefire evidence."""
from pathlib import Path
import json
import sys
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
modules = ['config-server', 'eureka-server', 'api-gateway', 'events-service', 'participant-service',
           'logistics-service', 'logistics-client', 'feedback-service', 'statistics-service']

def counters(report):
    result = {}
    for node in ET.parse(report).getroot().findall('counter'):
        kind = node.get('type')
        if kind not in ('LINE', 'BRANCH'):
            continue
        covered, missed = int(node.get('covered')), int(node.get('missed'))
        result[kind] = {'covered': covered, 'missed': missed,
                        'percent': round(100 * covered / (covered + missed), 2) if covered + missed else None}
    return result

summary = {'modules': {}, 'tests': {'tests': 0, 'failures': 0, 'errors': 0, 'skipped': 0}}
for module in modules:
    base = root / 'microservices' / module / 'target/quality'
    summary['modules'][module] = counters(base / 'site/jacoco/jacoco.xml')
    reports = list((base / 'surefire-reports').glob('TEST-*.xml'))
    if not reports:
        raise ValueError('Missing test evidence: ' + module)
    for report in reports:
        suite = ET.parse(report).getroot()
        for key in summary['tests']:
            summary['tests'][key] += int(suite.get(key, 0))
summary['aggregate'] = counters(root / 'microservices/coverage-report/target/site/jacoco-aggregate/jacoco.xml')
for kind in ('LINE', 'BRANCH'):
    for count in ('covered', 'missed'):
        total = sum(module.get(kind, {}).get(count, 0) for module in summary['modules'].values())
        if summary['aggregate'][kind][count] != total:
            raise ValueError('Aggregate counters differ from module counters: ' + kind + '/' + count)
if summary['tests']['failures'] or summary['tests']['errors']:
    raise ValueError('Failing test reports')
destination = Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'target/quality-coverage.json'
destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_text(json.dumps(summary, indent=2) + '\n')
print(json.dumps({'tests': summary['tests'], 'aggregate': summary['aggregate']}))
