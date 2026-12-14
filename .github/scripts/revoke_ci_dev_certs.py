"""Revokes the Apple Development certificates that Xcode created on earlier CI runs.

Each GitHub Mac is a fresh machine, so the private key of the development certificate Xcode
made last time is gone. Xcode then refuses to make a new one ("Revoke certificate: Your account
already has an Apple Development signing certificate for this machine…"). Only certificates
created through the API ("Created via API") are revoked; certificates made in Xcode on a real
Mac or in the developer portal are left alone. Distribution signing uses Apple's cloud-managed
certificate and isn't affected.

Environment: ASC_KEY_ID, ASC_ISSUER_ID, KEY_PATH (the .p8 file).
"""
import json
import os
import sys
import time
import urllib.request

import jwt  # PyJWT

API = "https://api.appstoreconnect.apple.com/v1"


def token():
    with open(os.environ["KEY_PATH"]) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, auth):
    req = urllib.request.Request(API + path, method=method, headers={"Authorization": f"Bearer {auth}"})
    with urllib.request.urlopen(req) as resp:
        body = resp.read()
        return json.loads(body) if body else {}


def main():
    auth = token()
    data = call("GET", "/certificates?filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT&limit=200", auth)
    certs = data.get("data", [])
    revoked = 0
    for cert in certs:
        attrs = cert.get("attributes", {})
        label = f"{attrs.get('name')} / {attrs.get('displayName')} ({attrs.get('certificateType')})"
        if "Created via API" in f"{attrs.get('name')} {attrs.get('displayName')}":
            call("DELETE", f"/certificates/{cert['id']}", auth)
            print(f"Revoked: {label}")
            revoked += 1
        else:
            print(f"Kept:    {label}")
    print(f"{revoked} CI development certificate(s) revoked.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # Never block the upload on this clean-up step.
        print(f"::warning::Couldn't clean up old CI certificates: {error}")
        sys.exit(0)
