#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
patch_ipa.py — add LAN/ATS permissions to an IPA's Info.plist and rebuild it.

Usage:
    python patch_ipa.py input.ipa output.ipa

This is REQUIRED for the DLNA tweak: iOS blocks local-network multicast and
plain-HTTP SOAP unless the app declares the corresponding usage descriptions.
"""
import sys, os, zipfile, shutil, plistlib

REQUIRED = {
    "NSLocalNetworkUsageDescription": "用于发现并投屏到局域网内的 DLNA/UPnP 设备",
    "NSBonjourServices": ["_http._tcp.", "_airplay._tcp."],
    "NSAppTransportSecurity": {
        "NSAllowsArbitraryLoads": True,
        "NSAllowsLocalNetworking": True,
    },
}

def patch(input_ipa, output_ipa):
    if not os.path.isfile(input_ipa):
        raise SystemExit(f"input not found: {input_ipa}")

    with zipfile.ZipFile(input_ipa, "r") as zin:
        names = zin.namelist()
        plist_names = [n for n in names if n.startswith("Payload/") and n.endswith(".app/Info.plist")]
        if not plist_names:
            raise SystemExit("no Payload/*.app/Info.plist found in IPA")
        plist_name = plist_names[0]

        info = plistlib.loads(zin.read(plist_name))
        for k, v in REQUIRED.items():
            info[k] = v

        tmp = output_ipa + ".tmp"
        with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
            for item in zin.infolist():
                data = info_bytes = None
                if item.filename == plist_name:
                    data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
                else:
                    data = zin.read(item.filename)
                zout.writestr(item, data)

    if os.path.exists(output_ipa):
        os.remove(output_ipa)
    shutil.move(tmp, output_ipa)
    print(f"[OK] patched {plist_name}")
    print(f"[OK] wrote {output_ipa}")

if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    patch(sys.argv[1], sys.argv[2])
