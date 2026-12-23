#!/usr/bin/env python3
"""Import users from a PSA Aufgabe 8 CSV file into OpenLDAP and generate X.509 S/MIME certs."""

import argparse
import base64
import csv
import os
import re
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

BASE_DN = "dc=team09,dc=psa,dc=cit,dc=tum,dc=de"
PEOPLE_DN = f"ou=people,{BASE_DN}"
MAIL_DOMAIN = "team09.psa.cit.tum.de"
LDAP_URI = "ldapi:///"
START_UID = 20000
USERS_GID = 100
LOGIN_SHELL = "/run/current-system/sw/bin/bash"

UMLAUT_MAP = str.maketrans({
    "ä": "ae", "ö": "oe", "ü": "ue", "ß": "ss",
    "Ä": "Ae", "Ö": "Oe", "Ü": "Ue",
})


def run(cmd, input_data=None):
    res = subprocess.run(cmd, input=input_data, capture_output=True)
    if res.returncode != 0:
        raise RuntimeError(f"Command failed ({' '.join(cmd)}): {res.stderr.decode(errors='replace').strip()}")
    return res.stdout


def ascii_slug(text):
    text = text.translate(UMLAUT_MAP).lower()
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
    return re.sub(r"[^a-z0-9]", "", text)


def ldif_attr(name, value):
    if not value:
        return ""
    if all(32 <= ord(c) < 127 for c in value) and not value[0] in (" ", ":", "<"):
        return f"{name}: {value}\n"
    encoded = base64.b64encode(value.encode("utf-8")).decode("ascii")
    return f"{name}:: {encoded}\n"


def get_existing_ldap_state():
    out = run([
        "ldapsearch", "-Y", "EXTERNAL", "-H", LDAP_URI, "-Q", "-LLL",
        "-b", PEOPLE_DN, "(objectClass=posixAccount)", "uid", "uidNumber",
    ]).decode("utf-8", errors="replace")
    uids = set()
    max_uid = START_UID - 1
    for line in out.splitlines():
        if line.startswith("uid: "):
            uids.add(line.split(": ", 1)[1].strip())
        elif line.startswith("uidNumber: "):
            max_uid = max(max_uid, int(line.split(": ", 1)[1].strip()))
    return uids, max_uid + 1


def ensure_ca(cert_dir):
    cert_dir.mkdir(parents=True, exist_ok=True)
    ca_key = cert_dir / "ca.key"
    ca_crt = cert_dir / "ca.crt"
    if not ca_key.exists() or not ca_crt.exists():
        run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650",
            "-subj", "/CN=PSA Team 09 User CA/O=PSA Team 09/C=DE",
            "-keyout", str(ca_key), "-out", str(ca_crt),
        ])
        os.chmod(ca_key, 0o600)
    return ca_key, ca_crt


def generate_user_cert(cert_dir, ca_key, ca_crt, uid, cn, mail):
    key_path = cert_dir / f"{uid}.key"
    crt_path = cert_dir / f"{uid}.crt"
    if not key_path.exists() or not crt_path.exists():
        with tempfile.TemporaryDirectory() as tmp:
            csr_path = Path(tmp) / f"{uid}.csr"
            ext_path = Path(tmp) / f"{uid}.ext"
            ext_path.write_text(
                "basicConstraints=CA:FALSE\n"
                "keyUsage=digitalSignature,nonRepudiation,keyEncipherment\n"
                "extendedKeyUsage=emailProtection\n"
                f"subjectAltName=email:{mail}\n"
            )
            run([
                "openssl", "req", "-newkey", "rsa:2048", "-nodes",
                "-subj", f"/CN={cn}/emailAddress={mail}/O=PSA Team 09/C=DE",
                "-keyout", str(key_path), "-out", str(csr_path),
            ])
            os.chmod(key_path, 0o600)
            run([
                "openssl", "x509", "-req", "-in", str(csr_path),
                "-CA", str(ca_crt), "-CAkey", str(ca_key), "-CAcreateserial",
                "-out", str(crt_path), "-days", "365", "-extfile", str(ext_path),
            ])
    return run(["openssl", "x509", "-in", str(crt_path), "-outform", "DER"])


def read_csv_rows(csv_path):
    raw = csv_path.read_bytes()
    for encoding in ("utf-8-sig", "latin-1"):
        try:
            text = raw.decode(encoding)
            break
        except UnicodeDecodeError:
            continue
    sample = text[:2048]
    try:
        dialect = csv.Sniffer().sniff(sample, delimiters=",;")
    except csv.Error:
        dialect = csv.excel
    reader = csv.DictReader(text.splitlines(), dialect=dialect)
    rows = []
    for row in reader:
        norm = {ascii_slug(k or ""): (v or "").strip() for k, v in row.items()}
        if norm.get("name") or norm.get("vorname"):
            rows.append(norm)
    return rows


def main():
    parser = argparse.ArgumentParser(description="Import CSV users into OpenLDAP with X.509 certs.")
    parser.add_argument("csv_file", type=Path, help="Path to the CSV file from /opt/psa/data/Aufgabe_8/")
    parser.add_argument("--default-password", default="psa-team09", help="Initial password for imported users")
    parser.add_argument("--cert-dir", type=Path, default=Path("/var/lib/psa-ldap/user-certs"), help="Directory for CA and user certificates")
    args = parser.parse_args()

    existing_uids, next_uid_num = get_existing_ldap_state()
    ca_key, ca_crt = ensure_ca(args.cert_dir)
    rows = read_csv_rows(args.csv_file)

    added = 0
    skipped = 0
    for row in rows:
        sn = row.get("name", "")
        given = row.get("vorname", "")
        cn = f"{given} {sn}".strip()
        base_uid = (ascii_slug(given)[:1] + ascii_slug(sn)) or f"user{next_uid_num}"

        uid = base_uid
        suffix = 2
        while uid in existing_uids:
            # Skip if this exact Matrikelnummer/user is already imported on re-run?
            # Generate unique uid for distinct people with the same name.
            uid = f"{base_uid}{suffix}"
            suffix += 1

        # Re-run safety: skip if an entry with the same cn and employeeNumber already exists.
        matrikel = row.get("matrikelnummer", "")
        if matrikel:
            check = run([
                "ldapsearch", "-Y", "EXTERNAL", "-H", LDAP_URI, "-Q", "-LLL",
                "-b", PEOPLE_DN, f"(employeeNumber={matrikel})", "dn",
            ]).decode("utf-8", errors="replace").strip()
            if check:
                skipped += 1
                continue

        mail = f"{uid}@{MAIL_DOMAIN}"
        cert_der = generate_user_cert(args.cert_dir, ca_key, ca_crt, uid, cn, mail)
        cert_b64 = base64.b64encode(cert_der).decode("ascii")

        extra_parts = [
            f"Geschlecht: {row['geschlecht']}" if row.get("geschlecht") else "",
            f"Geburtsdatum: {row['geburtsdatum']}" if row.get("geburtsdatum") else "",
            f"Geburtsort: {row['geburtsort']}" if row.get("geburtsort") else "",
            f"Nationalitaet: {row.get('nationalitaet') or row.get('nationalitt', '')}"
            if (row.get("nationalitaet") or row.get("nationalitt")) else "",
        ]
        description = "; ".join(p for p in extra_parts if p)

        dn = f"uid={uid},{PEOPLE_DN}"
        ldif = (
            f"dn: {dn}\n"
            "objectClass: inetOrgPerson\n"
            "objectClass: posixAccount\n"
            "objectClass: shadowAccount\n"
            + ldif_attr("uid", uid)
            + ldif_attr("cn", cn)
            + ldif_attr("sn", sn)
            + ldif_attr("givenName", given)
            + ldif_attr("displayName", cn)
            + ldif_attr("mail", mail)
            + f"uidNumber: {next_uid_num}\n"
            + f"gidNumber: {USERS_GID}\n"
            + f"homeDirectory: /home/{uid}\n"
            + f"loginShell: {LOGIN_SHELL}\n"
            + ldif_attr("street", row.get("strasse") or row.get("strae", ""))
            + ldif_attr("postalCode", row.get("plz", ""))
            + ldif_attr("l", row.get("ort", ""))
            + ldif_attr("telephoneNumber", row.get("telefon", ""))
            + ldif_attr("employeeNumber", matrikel)
            + ldif_attr("description", description)
            + f"userCertificate;binary:: {cert_b64}\n"
        )

        run(["ldapadd", "-Y", "EXTERNAL", "-H", LDAP_URI, "-Q"], input_data=ldif.encode("utf-8"))
        run(["ldappasswd", "-Y", "EXTERNAL", "-H", LDAP_URI, "-Q", "-s", args.default_password, dn])

        existing_uids.add(uid)
        next_uid_num += 1
        added += 1

    print(f"Done: added {added} user(s), skipped {skipped} existing user(s).")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"Error: {exc}", file=sys.stderr)
        sys.exit(1)
