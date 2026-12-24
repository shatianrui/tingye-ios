#!/usr/bin/env python3
"""Measure the actual exported IPA/app and every bundled font; never estimates savings."""
import argparse, json, pathlib, zipfile

FONT_SUFFIXES = {".ttf", ".otf", ".ttc", ".woff", ".woff2"}


def file_record(path):
    return {"path": str(path), "bytes": path.stat().st_size}


def inspect_ipa(path):
    with zipfile.ZipFile(path) as archive:
        entries = [i for i in archive.infolist() if not i.is_dir()]
        fonts = [{"path": i.filename, "bytes": i.file_size, "compressedBytes": i.compress_size}
                 for i in entries if pathlib.PurePosixPath(i.filename).suffix.lower() in FONT_SUFFIXES]
        return {"ipaBytes": path.stat().st_size,
                "uncompressedPayloadBytes": sum(i.file_size for i in entries),
                "fonts": sorted(fonts, key=lambda row: row["path"])}


def inspect_app(path):
    files = [p for p in path.rglob("*") if p.is_file()]
    return {"appBytes": sum(p.stat().st_size for p in files),
            "fonts": [file_record(p) for p in files if p.suffix.lower() in FONT_SUFFIXES]}


def thinning_reports(export_dir):
    if not export_dir or not export_dir.exists():
        return []
    return [file_record(p) for p in export_dir.rglob("*") if p.is_file()
            and "thinning" in p.name.lower()]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", type=pathlib.Path)
    parser.add_argument("--app", type=pathlib.Path)
    parser.add_argument("--export-dir", type=pathlib.Path)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()
    if not args.ipa and not args.app:
        parser.error("at least --ipa or --app is required")
    report = {"measurement": "actual files; no inferred download or installation savings"}
    if args.ipa:
        if not args.ipa.is_file():
            parser.error(f"IPA not found: {args.ipa}")
        report["ipa"] = inspect_ipa(args.ipa)
    if args.app:
        if not args.app.is_dir():
            parser.error(f"app not found: {args.app}")
        report["app"] = inspect_app(args.app)
    report["appThinningReports"] = thinning_reports(args.export_dir)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    lines = ["# Bundle size report", "", "Actual exported files; not an estimate of download/install savings.", ""]
    if "ipa" in report:
        lines.append(f"- Complete IPA: **{report['ipa']['ipaBytes']:,} bytes**")
    if "app" in report:
        lines.append(f"- Uncompressed app contents: **{report['app']['appBytes']:,} bytes**")
    lines += ["", "| Font | Uncompressed bytes | IPA compressed bytes |", "| --- | ---: | ---: |"]
    fonts = report.get("ipa", report.get("app", {})).get("fonts", [])
    for font in fonts:
        lines.append(f"| {font['path']} | {font['bytes']:,} | {font.get('compressedBytes', 'n/a')} |")
    lines.append("")
    if report["appThinningReports"]:
        lines.append("App Thinning reports retained beside this report:")
        lines += [f"- {row['path']} ({row['bytes']:,} bytes)" for row in report["appThinningReports"]]
    else:
        lines.append("No App Thinning report was emitted by this export configuration.")
    args.output.with_suffix(".md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
