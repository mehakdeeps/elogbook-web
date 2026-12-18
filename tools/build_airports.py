"""Builds assets/airports.csv (icao,name,lat,lon,country,iata) from the OurAirports
public-domain dataset: https://davidmegginson.github.io/ourairports-data/airports.csv
Usage: python3 tools/build_airports.py <ourairports airports.csv> <output assets/airports.csv>
"""
import csv, os, sys

src, dst = sys.argv[1], sys.argv[2]
keep = {'large_airport', 'medium_airport', 'small_airport', 'heliport'}
seen, n = set(), 0
with open(src, newline='', encoding='utf-8') as f, open(dst + '.tmp', 'w', newline='', encoding='utf-8') as o:
    w = csv.writer(o)
    w.writerow(['icao', 'name', 'lat', 'lon', 'country', 'iata'])
    for r in csv.DictReader(f):
        if r.get('type') not in keep:
            continue
        code = (r.get('gps_code') or r.get('ident') or '').strip().upper()
        if len(code) != 4 or not code.isalnum() or code in seen:
            continue
        seen.add(code)
        w.writerow([code, (r.get('name') or '').replace('\n', ' '), r.get('latitude_deg', ''),
                    r.get('longitude_deg', ''), r.get('iso_country', ''), r.get('iata_code', '')])
        n += 1
os.replace(dst + '.tmp', dst)
print(n, 'airports written to', dst)
