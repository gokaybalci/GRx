"""Write a Feather source (AltStore source format) for a built IGG IPA.

usage: python3 -I tools/make_source.py IPA DOWNLOAD_URL OUT.json [--icon ICON_URL]

DOWNLOAD_URL is where you host the IPA. Keep it somewhere only you can reach (your own server under
an unguessable path, or a private bucket link): anyone with the source can download the IPA.
Feather checks the source for a newer version and offers the update.
"""
import argparse
import datetime
import json
import os
import plistlib
import re
import subprocess


def read_control_version(path):
    with open(path) as f:
        m = re.search(r'^Version:\s*(\S+)', f.read(), re.M)
    return m.group(1) if m else '0'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ipa')
    ap.add_argument('url')
    ap.add_argument('out')
    ap.add_argument('--icon', default='')
    args = ap.parse_args()

    info = plistlib.loads(subprocess.run(['unzip', '-p', args.ipa, 'Payload/*.app/Info.plist'],
                                         check=True, capture_output=True).stdout)
    igg = read_control_version(os.path.join(os.path.dirname(__file__), '..', 'control'))
    ig = info['CFBundleShortVersionString']
    source = {
        'name': 'IGG',
        'identifier': 'com.gokaybalci.igg.source',
        'apps': [{
            'name': 'Instagram (IGG)',
            'bundleIdentifier': info['CFBundleIdentifier'],
            'developerName': 'gokaybalci',
            'localizedDescription': 'Instagram with the IGG tweak.',
            'iconURL': args.icon,
            'versions': [{
                # Feather compares this string: Instagram version + IGG version, so either bump updates.
                'version': f'{ig}-igg{igg}',
                'date': datetime.date.today().isoformat(),
                'size': os.path.getsize(args.ipa),
                'downloadURL': args.url,
                'localizedDescription': f'Instagram {ig}, IGG {igg}',
                'minOSVersion': info.get('MinimumOSVersion', '15.0'),
            }],
        }],
    }
    with open(args.out, 'w') as f:
        json.dump(source, f, indent=2)
    print('wrote', args.out)


if __name__ == '__main__':
    main()
