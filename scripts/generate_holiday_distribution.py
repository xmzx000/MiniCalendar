#!/usr/bin/env python3
"""Build and sign the public holiday-data directory. The private key never leaves .private/."""

import argparse
import base64
import datetime
import hashlib
import json
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--revision", required=True, type=int)
    parser.add_argument("--date", default=datetime.date.today().isoformat())
    parser.add_argument("--key", type=pathlib.Path,
                        default=ROOT / ".private/holiday-update-ed25519.pem")
    args = parser.parse_args()
    if args.revision < 1:
        raise SystemExit("revision must be positive")
    datetime.date.fromisoformat(args.date)

    source = ROOT / "MiniCalendar/Resources/HolidayData"
    output = ROOT / "HolidayDataDistribution"
    years_output = output / "years"
    years_output.mkdir(parents=True, exist_ok=True)
    datasets = []
    source_names = set()
    for path in sorted(source.glob("*.json")):
        raw = path.read_bytes()
        value = json.loads(raw)
        year = int(value["year"])
        name = f"{year}.json"
        if path.name != name or value.get("schemaVersion") != 1 or value.get("region") != "CN":
            raise SystemExit(f"invalid annual file metadata: {path}")
        source_names.add(name)
        (years_output / name).write_bytes(raw)
        datasets.append({
            "path": f"years/{name}",
            "sha256": hashlib.sha256(raw).hexdigest(),
            "version": value["version"],
            "year": year,
        })
    if not datasets:
        raise SystemExit("no annual data")
    for old in years_output.glob("*.json"):
        if old.name not in source_names:
            old.unlink()

    manifest = {
        "datasets": datasets,
        "generatedAt": args.date,
        "revision": args.revision,
        "schemaVersion": 1,
    }
    manifest_data = json.dumps(manifest, ensure_ascii=False, separators=(",", ":"),
                               sort_keys=True).encode() + b"\n"
    (output / "manifest.json").write_bytes(manifest_data)
    with tempfile.NamedTemporaryFile() as signature:
        subprocess.run([
            "openssl", "pkeyutl", "-sign", "-rawin", "-inkey", str(args.key),
            "-in", str(output / "manifest.json"), "-out", signature.name,
        ], check=True)
        signature.seek(0)
        (output / "manifest.sig").write_text(
            base64.b64encode(signature.read()).decode() + "\n", encoding="ascii"
        )
    (output / "index.html").write_text(
        "<!doctype html><meta charset=utf-8><title>MiniCalendar Holiday Data</title>"
        "<p>MiniCalendar signed holiday data.</p>\n", encoding="utf-8"
    )
    print(f"Signed revision {args.revision}: {', '.join(str(x['year']) for x in datasets)}")


if __name__ == "__main__":
    main()
