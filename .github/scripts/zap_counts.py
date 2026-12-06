"""Reads the ZAP baseline JSON reports in a folder and prints only counts by risk (the Actions logs are public: no URLs,
no finding names). Exits 1 when any High risk finding exists, so the run shows red and the owner decrypts the report."""
import glob, json, sys

counts = {'High': 0, 'Medium': 0, 'Low': 0, 'Informational': 0}
reports = sorted(glob.glob(sys.argv[1] + '/*.json'))
for p in reports:
    for site in json.load(open(p)).get('site', []):
        for a in site.get('alerts', []):
            risk = (a.get('riskdesc') or '').split(' ')[0]
            if risk in counts: counts[risk] += 1
print('reports read: %d' % len(reports))
for k, v in counts.items(): print('%s: %d' % (k, v))
if not reports: print('::warning::no ZAP report was produced')
if counts['High']: print('::error::%d high risk finding(s): decrypt the report (docs/SECURITY_SCAN.md)' % counts['High']); sys.exit(1)
