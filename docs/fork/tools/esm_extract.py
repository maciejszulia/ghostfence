# Extract exterior cells (grid, region, name) and weapon weights from a Morrowind ESM into JSON.
import json, struct, sys
def recs(d):
    i = 0
    while i < len(d):
        t = d[i:i+4].decode('latin1'); sz = struct.unpack('<I', d[i+4:i+8])[0]
        body = d[i+16:i+16+sz]; i += 16 + sz; subs = []; j = 0
        while j < len(body):
            n = body[j:j+4].decode('latin1'); s = struct.unpack('<I', body[j+4:j+8])[0]
            subs.append((n, body[j+8:j+8+s])); j += 8 + s
        yield t, subs
z = lambda b: b.split(b'\0')[0].decode('latin1')
cells, weapons, regions = [], {}, {}
for t, subs in recs(open(sys.argv[1], 'rb').read()):
    if t == 'CELL':
        name = z(subs[0][1]); data = next(b for n, b in subs if n == 'DATA')
        fl, gx, gy = struct.unpack('<Iii', data[:12])
        if fl & 1: continue
        rg = next((z(b) for n, b in subs if n == 'RGNN'), None)
        cells.append({'name': name, 'gx': gx, 'gy': gy, 'region': rg})
    elif t == 'WEAP':
        d = dict(subs)
        if 'WPDT' in d:
            w, val, typ = struct.unpack('<fiH', d['WPDT'][:10])
            weapons[z(d['NAME'])] = {'name': z(d.get('FNAM', b'')), 'weight': round(w, 2), 'type': typ}
    elif t == 'REGN':
        d = dict(subs); regions[z(d['NAME'])] = z(d.get('FNAM', b''))
json.dump({'cells': cells, 'weapons': weapons, 'regions': regions}, open(sys.argv[2], 'w'))
print(len(cells), len(weapons), len(regions))
