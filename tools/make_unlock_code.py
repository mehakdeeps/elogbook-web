"""Makes the unlock code for one pilot's Device ID (web app).

Usage:   UNLOCK_SECRET='your-secret' python3 tools/make_unlock_code.py A1B2-C3D4-E5F6
         python3 tools/make_unlock_code.py A1B2-C3D4-E5F6 your-secret

The secret must be the same text as the UNLOCK_SECRET GitHub secret used to build the web app.
Send the printed code (XXXXX-XXXXX) to the pilot after they have paid.
"""
import hashlib, hmac, os, re, sys

ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'  # 32 letters/digits, no I, O, 0, 1


def code_for(device_id: str, secret: str) -> str:
    ident = re.sub(r'[^A-Z0-9]', '', device_id.upper())
    mac = hmac.new(secret.encode('utf-8'), f'elb1:{ident}'.encode('utf-8'), hashlib.sha256).digest()
    s = ''.join(ALPHABET[b % 32] for b in mac[:10])
    return f'{s[:5]}-{s[5:]}'


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    secret = sys.argv[2] if len(sys.argv) > 2 else os.environ.get('UNLOCK_SECRET', '')
    if not secret:
        sys.exit('Give the secret as the 2nd argument or in UNLOCK_SECRET')
    ident = re.sub(r'[^A-Z0-9]', '', sys.argv[1].upper())
    if len(ident) != 12:
        sys.exit('A Device ID has 12 letters/digits, e.g. A1B2-C3D4-E5F6')
    print(code_for(sys.argv[1], secret))
