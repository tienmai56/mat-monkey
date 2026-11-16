#!/usr/bin/env python3
"""Emit an association file only when real signing certificate fingerprints are supplied."""
import argparse
import json
import re
p = argparse.ArgumentParser()
p.add_argument('--package', default='com.tienmai.matmonkey')
p.add_argument('--sha256', action='append', required=True)
args = p.parse_args()
if not re.fullmatch(r'[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+', args.package):
    p.error('Invalid Android package name')
prints = [v.upper() for v in args.sha256]
if not all(re.fullmatch(r'(?:[0-9A-F]{2}:){31}[0-9A-F]{2}', v) for v in prints):
    p.error('Use the colon-separated SHA-256 certificate fingerprint from Play App Signing')
print(json.dumps([{'relation':['delegate_permission/common.handle_all_urls'], 'target':{'namespace':'android_app','package_name':args.package,'sha256_cert_fingerprints':prints}}], indent=2))
