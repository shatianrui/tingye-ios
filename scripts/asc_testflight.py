#!/usr/bin/env python3
"""App Store Connect helpers for the internal TestFlight workflow.

The workflow passes key material through the environment and a private-key
file. This script does not contain certificates, private keys, passwords, or
API key values, and it never prints them.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import plistlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path
from xml.parsers.expat import ExpatError

API_HOST = "https://api.appstoreconnect.apple.com"
FORBIDDEN_PATH_PARTS = (
    "betaAppReviewSubmissions",
    "betaAppReviewDetails",
    "reviewSubmissions",
    "appStoreVersionSubmissions",
    "customerReviews",
)
EXPORT_REQUIRED = {
    "method": "app-store-connect",
    "signingStyle": "automatic",
    "uploadSymbols": True,
    "manageAppVersionAndBuildNumber": False,
}
UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)


class ASCError(Exception):
    """A failure that should stop the workflow. The message is safe to log."""


def redact(text: str) -> str:
    text = re.sub(
        r"-----BEGIN [A-Z0-9 ]+-----.*?-----END [A-Z0-9 ]+-----",
        "[redacted key]",
        text,
        flags=re.S,
    )
    text = re.sub(
        r"eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}",
        "[redacted jwt]",
        text,
    )
    text = re.sub(
        r'"profileContent"\s*:\s*"[^"]*"',
        '"profileContent":"[redacted profile]"',
        text,
    )
    return text


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _der_to_raw_ecdsa(der: bytes) -> bytes:
    """Convert an OpenSSL DER ECDSA signature to the raw R||S form JWT uses."""
    if len(der) < 8 or der[0] != 0x30:
        raise ASCError("Could not sign the App Store Connect token")
    index = 2
    if der[1] & 0x80:
        length_bytes = der[1] & 0x7F
        index = 2 + length_bytes
    if index >= len(der) or der[index] != 0x02:
        raise ASCError("Could not sign the App Store Connect token")
    index += 1
    r_length = der[index]
    index += 1
    r = der[index : index + r_length]
    index += r_length
    if index >= len(der) or der[index] != 0x02:
        raise ASCError("Could not sign the App Store Connect token")
    index += 1
    s_length = der[index]
    index += 1
    s = der[index : index + s_length]

    def component(value: bytes) -> bytes:
        value = value.lstrip(b"\x00") or b"\x00"
        if len(value) > 32:
            raise ASCError("Could not sign the App Store Connect token")
        return value.rjust(32, b"\x00")

    return component(r) + component(s)


def make_asc_jwt(key_path: str, key_id: str, issuer_id: str, now: int | None = None) -> str:
    if not re.fullmatch(r"[A-Za-z0-9]{10}", key_id or ""):
        raise ASCError("APP_STORE_CONNECT_KEY_ID is missing or not a 10-character key id")
    if not UUID_RE.fullmatch(issuer_id or ""):
        raise ASCError("APP_STORE_CONNECT_ISSUER_ID is missing or not a UUID")
    issued = int(time.time() if now is None else now)
    header = _b64url(
        json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}, separators=(",", ":")).encode()
    )
    payload = _b64url(
        json.dumps(
            {
                "iss": issuer_id,
                "iat": issued,
                "exp": issued + 15 * 60,
                "aud": "appstoreconnect-v1",
            },
            separators=(",", ":"),
        ).encode()
    )
    signing_input = f"{header}.{payload}".encode()
    try:
        result = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=signing_input,
            capture_output=True,
            check=False,
        )
    except FileNotFoundError as exc:
        raise ASCError("openssl is required to sign the App Store Connect token") from exc
    if result.returncode != 0 or not result.stdout:
        raise ASCError("Could not sign the App Store Connect token. Check APP_STORE_CONNECT_API_KEY.")
    signature = _b64url(_der_to_raw_ecdsa(result.stdout))
    return f"{header}.{payload}.{signature}"


def read_marketing_version(project_text: str) -> str:
    versions = {item.strip().strip('"') for item in re.findall(r"MARKETING_VERSION = ([^;]+);", project_text)}
    if len(versions) != 1:
        raise ASCError(f"MARKETING_VERSION values disagree: {sorted(versions)}")
    version = versions.pop()
    if not re.fullmatch(r"\d+(?:\.\d+){1,2}", version):
        raise ASCError(f"Unexpected MARKETING_VERSION {version!r}")
    return version


def archive_signing_project(project_text: str, bundle_id: str, identity: str, profile_name: str) -> str:
    """Apply manual signing to the app's Release configuration in the runner's checkout."""
    configurations = re.finditer(
        r"^\t\t[A-F0-9]{24} /\* Release \*/ = \{\n"
        r"\t{3}isa = XCBuildConfiguration;\n\t{3}buildSettings = \{\n"
        r"(?P<settings>(?:\t{4}[^\n]*\n)*)\t{3}\};\n\t{3}name = Release;\n\t{2}\};$",
        project_text,
        re.MULTILINE,
    )
    bundle_setting = rf'^\t{{4}}PRODUCT_BUNDLE_IDENTIFIER = (?:{re.escape(bundle_id)}|"{re.escape(bundle_id)}");$'
    matches = [match for match in configurations if re.search(bundle_setting, match["settings"], re.MULTILINE)]
    if len(matches) != 1:
        raise ASCError("Expected exactly one Release build configuration for the Tingye app bundle id")
    match = matches[0]
    settings = match["settings"]
    automatic = "\t\t\t\tCODE_SIGN_STYLE = Automatic;\n"
    if settings.count(automatic) != 1 or re.search(
        r'^\t{4}"?(?:CODE_SIGN_STYLE["\[]|CODE_SIGN_IDENTITY\b|PROVISIONING_PROFILE(?:_SPECIFIER)?\b)',
        settings,
        re.MULTILINE,
    ):
        raise ASCError("Unexpected signing settings in the Tingye Release build configuration")
    manual = (
        f"\t\t\t\tCODE_SIGN_IDENTITY = {json.dumps(identity, ensure_ascii=False)};\n"
        "\t\t\t\tCODE_SIGN_STYLE = Manual;\n"
        f"\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = {json.dumps(profile_name, ensure_ascii=False)};\n"
    )
    return (
        project_text[:match.start("settings")]
        + settings.replace(automatic, manual)
        + project_text[match.end("settings"):]
    )


def parse_bundle_version(raw: str) -> tuple[int, ...] | None:
    parts = str(raw).strip().split(".")
    if not parts or any(not part.isdigit() for part in parts):
        return None
    return tuple(int(part) for part in parts)


def next_cfbundle_version(versions: list[str], min_used: int) -> int:
    """Return an integer CFBundleVersion above every known build and min_used.

    Apple compares CFBundleVersion component by component. A single integer
    N is greater than every version whose first component is less than N, so
    N is one more than the highest first component we have seen. min_used is
    the highest build already known to exist even if a query page is short
    (Xcode Cloud has used builds through at least 173).
    """
    if min_used < 1:
        raise ASCError("ASC_MIN_USED_BUILD must be a positive integer")
    if not versions:
        raise ASCError("App Store Connect returned no builds; refusing to invent a CFBundleVersion")
    highest = min_used
    for raw in versions:
        parsed = parse_bundle_version(raw)
        if parsed is None:
            raise ASCError(f"Unparseable CFBundleVersion {raw!r}")
        highest = max(highest, parsed[0])
    chosen = highest + 1
    if chosen <= min_used or len(str(chosen)) > 18:
        raise ASCError("Refusing a CFBundleVersion that is not a fresh numeric build")
    return chosen


def prepare_export_options(source: dict, team_id: str) -> dict:
    if not isinstance(source, dict):
        raise ASCError("ExportOptions.plist is not a dictionary")
    if not re.fullmatch(r"[A-Z0-9]{10}", team_id or ""):
        raise ASCError("ASC_TEAM_ID is missing or not a 10-character team id")
    for key, expected in EXPORT_REQUIRED.items():
        if source.get(key) != expected:
            raise ASCError(f"ExportOptions.plist {key} must stay {expected!r}")
    if source.get("teamID") != team_id:
        raise ASCError("ExportOptions.plist teamID does not match ASC_TEAM_ID")
    prepared = dict(source)
    # Export a file first so signing, upload, and TestFlight assignment fail
    # as separate steps. The committed plist keeps destination=upload for
    # local Xcode uploads.
    prepared["destination"] = "export"
    return prepared


def manual_export_options(team_id: str, bundle_id: str, profile_name: str) -> dict:
    """Runtime export plist for a classic App Store profile. Does not read the committed file."""
    if not re.fullmatch(r"[A-Z0-9]{10}", team_id or ""):
        raise ASCError("ASC_TEAM_ID is missing or not a 10-character team id")
    if not bundle_id or bundle_id != bundle_id.strip() or any(char in bundle_id for char in "\n\r"):
        raise ASCError("ASC_BUNDLE_ID is missing")
    if not profile_name or profile_name != profile_name.strip() or any(char in profile_name for char in "\n\r"):
        raise ASCError("Provisioning profile name is missing")
    return {
        "destination": "export",
        "method": "app-store-connect",
        "teamID": team_id,
        "signingStyle": "manual",
        "signingCertificate": "Apple Distribution",
        "provisioningProfiles": {bundle_id: profile_name},
        "uploadSymbols": True,
        "manageAppVersionAndBuildNumber": False,
    }


APPLE_RESOURCE_ID_RE = re.compile(r"^[A-Za-z0-9]{10}$")


def _profile_certificate_ids(profile: dict) -> set[str]:
    certificates = ((profile.get("relationships") or {}).get("certificates") or {}).get("data") or []
    return {item.get("id") for item in certificates if item.get("id")}


def _profile_bundle_resource_id(profile: dict) -> str:
    bundle = ((profile.get("relationships") or {}).get("bundleId") or {}).get("data") or {}
    return bundle.get("id") or ""


def profile_matches(profile: dict, bundle_resource_id: str, certificate_id: str) -> bool:
    attributes = profile.get("attributes") or {}
    if attributes.get("profileState") != "ACTIVE":
        return False
    if attributes.get("profileType") != "IOS_APP_STORE":
        return False
    if _profile_bundle_resource_id(profile) != bundle_resource_id:
        return False
    return certificate_id in _profile_certificate_ids(profile)


def choose_app_store_profile(profiles: list[dict], bundle_resource_id: str, certificate_id: str, preferred_name: str) -> dict | None:
    matches = [profile for profile in profiles if profile_matches(profile, bundle_resource_id, certificate_id)]
    preferred = [profile for profile in matches if (profile.get("attributes") or {}).get("name") == preferred_name]
    if preferred:
        return preferred[0]
    if not matches:
        return None
    return sorted(matches, key=lambda profile: (profile.get("attributes") or {}).get("name") or "")[0]


def install_provisioning_profile(profile: dict, directory: Path) -> Path:
    attributes = profile.get("attributes") or {}
    uuid = attributes.get("uuid") or ""
    if not UUID_RE.fullmatch(uuid):
        raise ASCError("Provisioning profile uuid is missing")
    if attributes.get("profileState") not in {None, "ACTIVE"}:
        raise ASCError(f"Provisioning profile state is {attributes.get('profileState')}")
    encoded = attributes.get("profileContent") or ""
    try:
        raw = base64.b64decode("".join(str(encoded).split()), validate=True)
    except Exception as exc:
        raise ASCError("Provisioning profile content was not valid base64") from exc
    # A .mobileprovision file is a CMS blob. Do not log these bytes.
    if len(raw) < 64 or raw[:1] != b"\x30":
        raise ASCError("Provisioning profile content is not a signed mobileprovision")
    directory.mkdir(parents=True, exist_ok=True)
    os.chmod(directory, 0o755)
    destination = directory / f"{uuid}.mobileprovision"
    destination.write_bytes(raw)
    os.chmod(destination, 0o644)
    return destination


def ensure_app_store_profile(client: ASCClient, directory: Path, name: str, bundle_resource_id: str, certificate_id: str) -> dict:
    if not name or any(char in name for char in "\n\r"):
        raise ASCError("ASC_PROFILE_NAME is missing")
    if not APPLE_RESOURCE_ID_RE.fullmatch(bundle_resource_id or ""):
        raise ASCError("ASC_BUNDLE_RESOURCE_ID is missing or not a bundle id resource id")
    if not APPLE_RESOURCE_ID_RE.fullmatch(certificate_id or ""):
        raise ASCError("ASC_DISTRIBUTION_CERTIFICATE_ID is missing or not a certificate id")
    profiles = client.list_ios_app_store_profiles()
    chosen = choose_app_store_profile(profiles, bundle_resource_id, certificate_id, name)
    if chosen is None:
        same_name = [profile for profile in profiles if (profile.get("attributes") or {}).get("name") == name]
        if same_name:
            state = (same_name[0].get("attributes") or {}).get("profileState")
            raise ASCError(
                f"Provisioning profile {name!r} already exists with state {state} "
                "but does not match this bundle and distribution certificate"
            )
        print(f"Creating App Store profile {name!r}", file=sys.stderr)
        chosen = client.create_app_store_profile(name, bundle_resource_id, certificate_id)
    attributes = chosen.get("attributes") or {}
    if not attributes.get("profileContent"):
        chosen = client.get_profile(chosen["id"])
        attributes = chosen.get("attributes") or {}
    path = install_provisioning_profile(chosen, directory)
    profile_name = attributes.get("name") or name
    uuid = attributes.get("uuid")
    print(
        f"Using provisioning profile {profile_name!r} ({uuid}), {path.stat().st_size} bytes",
        file=sys.stderr,
    )
    return {"name": profile_name, "uuid": uuid}


def verify_ipa_metadata(path: Path, bundle_id: str, marketing: str, build: str) -> None:
    try:
        archive = zipfile.ZipFile(path)
    except zipfile.BadZipFile as exc:
        raise ASCError("Signed IPA is not a zip archive") from exc
    with archive:
        apps = set()
        for name in archive.namelist():
            parts = name.split("/")
            if len(parts) >= 2 and parts[0] == "Payload" and parts[1].endswith(".app"):
                apps.add(parts[1])
        if apps != {"Tingye.app"}:
            raise ASCError(f"IPA payload is {sorted(apps)}, expected Tingye.app")
        info_name = "Payload/Tingye.app/Info.plist"
        profile_name = "Payload/Tingye.app/embedded.mobileprovision"
        names = set(archive.namelist())
        if info_name not in names:
            raise ASCError("IPA is missing Payload/Tingye.app/Info.plist")
        if profile_name not in names:
            raise ASCError("IPA is missing embedded.mobileprovision; refusing an unsigned package")
        info = plistlib.loads(archive.read(info_name))
    if info.get("CFBundleIdentifier") != bundle_id:
        raise ASCError("IPA bundle id does not match the Tingye app")
    if info.get("CFBundleShortVersionString") != marketing:
        raise ASCError(
            f"IPA marketing version is {info.get('CFBundleShortVersionString')!r}, expected {marketing}"
        )
    if str(info.get("CFBundleVersion")) != str(build):
        raise ASCError(f"IPA CFBundleVersion is {info.get('CFBundleVersion')!r}, expected {build}")
    if info.get("ITSAppUsesNonExemptEncryption") is not False:
        raise ASCError("IPA must set ITSAppUsesNonExemptEncryption to false")


def verify_signed_app(app: Path, bundle_id: str, team_id: str, identity: str, profile_uuid: str) -> None:
    verification = subprocess.run(["codesign", "--verify", "--strict", str(app)], capture_output=True, check=False)
    if verification.returncode:
        raise ASCError("Tingye.app failed code signature verification")
    signature = subprocess.run(["codesign", "-dvv", str(app)], capture_output=True, text=True, check=False)
    if signature.returncode:
        raise ASCError("Could not inspect the Tingye.app code signature")
    fields = signature.stderr.splitlines()
    authority = next((field for field in fields if field.startswith("Authority=")), None)
    if authority != f"Authority={identity}":
        raise ASCError("Tingye.app is not signed with the expected Apple Distribution identity")
    if f"TeamIdentifier={team_id}" not in fields or f"Identifier={bundle_id}" not in fields:
        raise ASCError("Tingye.app signature team or bundle id does not match")

    # Keep the decoded provisioning profile in memory and report only check results.
    cms = subprocess.run(
        ["security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")],
        capture_output=True,
        check=False,
    )
    if cms.returncode:
        raise ASCError("Could not decode the Tingye.app embedded provisioning profile")
    try:
        profile = plistlib.loads(cms.stdout)
    except (plistlib.InvalidFileException, ExpatError, ValueError) as exc:
        raise ASCError("Tingye.app embedded provisioning profile is not a valid plist") from exc
    if not isinstance(profile, dict) or not isinstance(profile.get("Entitlements"), dict):
        raise ASCError("Tingye.app embedded provisioning profile is missing entitlements")
    if str(profile.get("UUID", "")).upper() != profile_uuid.upper():
        raise ASCError("Tingye.app embedded provisioning profile UUID does not match the installed profile")
    entitlements = profile["Entitlements"]
    app_identifier = entitlements.get("application-identifier")
    if (
        profile.get("TeamIdentifier") != [team_id]
        or not isinstance(app_identifier, str)
        or app_identifier.partition(".")[2] != bundle_id
    ):
        raise ASCError("Tingye.app embedded provisioning profile team or bundle id does not match")
    if (
        "ProvisionedDevices" in profile
        or "ProvisionsAllDevices" in profile
        or entitlements.get("get-task-allow", False) is not False
    ):
        raise ASCError("Tingye.app embedded provisioning profile is not an App Store profile")


def check_altool_output(text: str, exit_code: int, action: str) -> None:
    cleaned = text.replace("\x00", "")
    start = cleaned.find("<?xml")
    if start == -1:
        start = cleaned.find("<plist")
    errors = []
    success = ""
    if start != -1:
        fragment = cleaned[start:].encode()
        end = fragment.find(b"</plist>")
        if end != -1:
            fragment = fragment[: end + len(b"</plist>")]
        try:
            payload = plistlib.loads(fragment)
        except Exception as exc:
            raise ASCError(f"altool {action} output was not a readable plist ({exc.__class__.__name__})") from exc
        errors = payload.get("product-errors") or []
        success = str(payload.get("success-message") or "")
    elif "No errors uploading" in cleaned or "UPLOAD SUCCEEDED" in cleaned or "No errors validating" in cleaned:
        success = cleaned
    messages = []
    for item in errors:
        if isinstance(item, dict):
            detail = item.get("message") or (item.get("userInfo") or {}).get("NSLocalizedDescription") or item
            messages.append(str(detail))
        else:
            messages.append(str(item))
    if messages:
        raise ASCError(redact(f"altool {action} failed: " + "; ".join(messages))[:4000])
    if exit_code != 0:
        raise ASCError(f"altool {action} exited {exit_code}")
    if not success:
        raise ASCError(f"altool {action} did not report success")
    lowered = success.lower()
    if action == "upload" and "upload" not in lowered and "no errors" not in lowered:
        raise ASCError("altool upload did not report success")
    if action == "validate" and "validat" not in lowered and "no errors" not in lowered:
        raise ASCError("altool validate did not report success")


def _error_summary(payload) -> str:
    if not isinstance(payload, dict):
        return ""
    parts = []
    for item in payload.get("errors") or []:
        if not isinstance(item, dict):
            continue
        bits = [str(item.get("status") or ""), str(item.get("code") or ""), str(item.get("title") or ""), str(item.get("detail") or "")]
        parts.append(" ".join(bit for bit in bits if bit).strip())
    return redact("; ".join(parts))[:2000]


class ASCClient:
    def __init__(self, key_path, key_id, issuer_id, transport=None, sleep=time.sleep, clock=time.monotonic):
        self.key_path = key_path
        self.key_id = key_id
        self.issuer_id = issuer_id
        self.transport = transport or self._urllib_transport
        self.sleep = sleep
        self.clock = clock

    def _token(self) -> str:
        return make_asc_jwt(self.key_path, self.key_id, self.issuer_id)

    def _urllib_transport(self, method, url, headers, body):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
                payload = json.loads(raw.decode()) if raw else None
                return response.status, payload, {}
        except urllib.error.HTTPError as exc:
            raw = exc.read().decode("utf-8", "replace")
            try:
                payload = json.loads(raw) if raw else None
            except json.JSONDecodeError:
                payload = {"errors": [{"detail": raw[:500]}]}
            retry_after = exc.headers.get("Retry-After") if exc.headers else None
            return exc.code, payload, {"Retry-After": retry_after}

    def request(self, method: str, url: str, body=None):
        if url.startswith("/"):
            url = API_HOST + url
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme != "https" or parsed.netloc != "api.appstoreconnect.apple.com":
            raise ASCError("Refusing a request that is not to App Store Connect")
        if any(part in parsed.path for part in FORBIDDEN_PATH_PARTS):
            raise ASCError("Refusing App Store review or external beta submission")
        if not _allowed(method, parsed.path):
            raise ASCError(f"Refusing {method} {parsed.path}")
        delay = 2
        last_error = "App Store Connect request failed"
        for attempt in range(5):
            headers = {
                "Authorization": f"Bearer {self._token()}",
                "Accept": "application/json",
            }
            if body is not None:
                headers["Content-Type"] = "application/json"
            status, payload, response_headers = self.transport(method, url, headers, body)
            if status == 429 or status >= 500:
                last_error = f"App Store Connect returned HTTP {status}"
                if attempt == 4:
                    break
                retry_after = response_headers.get("Retry-After")
                try:
                    wait = min(int(retry_after), 60) if retry_after else delay
                except (TypeError, ValueError):
                    wait = delay
                self.sleep(wait)
                delay = min(delay * 2, 60)
                continue
            if status >= 400:
                summary = _error_summary(payload)
                detail = f": {summary}" if summary else ""
                raise ASCError(f"App Store Connect {method} {parsed.path} failed with HTTP {status}{detail}")
            if payload is None:
                payload = {}
            return status, payload
        raise ASCError(last_error)

    def list_build_versions(self, app_id: str) -> list[str]:
        if not re.fullmatch(r"\d{6,12}", app_id or ""):
            raise ASCError("ASC_APP_ID is missing or not an App Store Connect app id")
        versions = []
        # Ask for expired and unexpired builds separately. A build number that
        # has already been uploaded still cannot be reused after it expires.
        for expired in ("false", "true"):
            query = urllib.parse.urlencode(
                {
                    "filter[app]": app_id,
                    "filter[expired]": expired,
                    "fields[builds]": "version",
                    "limit": "200",
                }
            )
            url = f"/v1/builds?{query}"
            while url:
                _status, payload = self.request("GET", url, None)
                for item in payload.get("data") or []:
                    version = (item.get("attributes") or {}).get("version")
                    if version is None:
                        raise ASCError("App Store Connect returned a build without a version")
                    versions.append(str(version))
                nxt = (payload.get("links") or {}).get("next")
                if nxt and nxt.startswith("/"):
                    nxt = API_HOST + nxt
                url = nxt
        return versions

    def builds_with_version(self, app_id: str, build_number: str):
        query = urllib.parse.urlencode(
            {
                "filter[app]": app_id,
                "filter[version]": str(build_number),
                "include": "preReleaseVersion",
                "fields[builds]": "version,processingState,uploadedDate,usesNonExemptEncryption",
                "fields[preReleaseVersions]": "version",
                "limit": "20",
            }
        )
        _status, payload = self.request("GET", f"/v1/builds?{query}", None)
        return payload.get("data") or [], payload.get("included") or []

    def get_build(self, build_id: str):
        if not build_id:
            raise ASCError("Missing App Store Connect build id")
        query = urllib.parse.urlencode(
            {"fields[builds]": "version,processingState,uploadedDate,usesNonExemptEncryption"}
        )
        _status, payload = self.request("GET", f"/v1/builds/{urllib.parse.quote(build_id)}?{query}", None)
        data = payload.get("data") if isinstance(payload, dict) else None
        if not isinstance(data, dict):
            raise ASCError("App Store Connect did not return the build")
        return data

    def get_beta_group(self, group_id: str):
        if not UUID_RE.fullmatch(group_id or ""):
            raise ASCError("ASC_GROUP_ID is missing or not a UUID")
        query = urllib.parse.urlencode({"fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds"})
        _status, payload = self.request("GET", f"/v1/betaGroups/{group_id}?{query}", None)
        data = payload.get("data") if isinstance(payload, dict) else None
        if not isinstance(data, dict):
            raise ASCError("App Store Connect did not return the TestFlight group")
        return data

    def patch_encryption(self, build_id: str):
        body = {
            "data": {
                "type": "builds",
                "id": build_id,
                "attributes": {"usesNonExemptEncryption": False},
            }
        }
        return self.request("PATCH", f"/v1/builds/{urllib.parse.quote(build_id)}", body)

    def add_build_to_group(self, group_id: str, build_id: str):
        body = {"data": [{"type": "builds", "id": build_id}]}
        return self.request("POST", f"/v1/betaGroups/{group_id}/relationships/builds", body)

    def list_ios_app_store_profiles(self) -> list[dict]:
        profiles = []
        query = urllib.parse.urlencode(
            {
                "filter[profileType]": "IOS_APP_STORE",
                "include": "bundleId,certificates",
                "limit": "200",
            }
        )
        url = f"/v1/profiles?{query}"
        while url:
            _status, payload = self.request("GET", url, None)
            profiles.extend(payload.get("data") or [])
            nxt = (payload.get("links") or {}).get("next")
            if nxt and nxt.startswith("/"):
                nxt = API_HOST + nxt
            url = nxt
        return profiles

    def get_profile(self, profile_id: str) -> dict:
        if not profile_id or "/" in profile_id:
            raise ASCError("Provisioning profile id is missing")
        _status, payload = self.request("GET", f"/v1/profiles/{urllib.parse.quote(profile_id)}", None)
        data = payload.get("data") if isinstance(payload, dict) else None
        if not isinstance(data, dict):
            raise ASCError("App Store Connect did not return the provisioning profile")
        return data

    def create_app_store_profile(self, name: str, bundle_resource_id: str, certificate_id: str) -> dict:
        body = {
            "data": {
                "type": "profiles",
                "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": bundle_resource_id}},
                    "certificates": {"data": [{"type": "certificates", "id": certificate_id}]},
                },
            }
        }
        _status, payload = self.request("POST", "/v1/profiles", body)
        data = payload.get("data") if isinstance(payload, dict) else None
        if not isinstance(data, dict):
            raise ASCError("App Store Connect did not return the created provisioning profile")
        return data

    def beta_group_ids(self, build_id: str) -> list[str]:
        url = f"/v1/builds/{urllib.parse.quote(build_id)}/relationships/betaGroups?limit=200"
        found = []
        while url:
            _status, payload = self.request("GET", url, None)
            for item in payload.get("data") or []:
                if item.get("type") == "betaGroups" and item.get("id"):
                    found.append(item["id"])
            nxt = (payload.get("links") or {}).get("next")
            if nxt and nxt.startswith("/"):
                nxt = API_HOST + nxt
            url = nxt
        return found


def _allowed(method: str, path: str) -> bool:
    if method == "GET" and path in {"/v1/builds", "/v1/profiles", "/v1/certificates", "/v1/bundleIds"}:
        return True
    if method == "GET" and (
        path.startswith("/v1/builds/")
        or path.startswith("/v1/betaGroups/")
        or path.startswith("/v1/profiles/")
        or path.startswith("/v1/certificates/")
        or path.startswith("/v1/bundleIds/")
    ):
        return True
    if method == "PATCH" and re.fullmatch(r"/v1/builds/[^/]+", path):
        return True
    if method == "POST" and path == "/v1/profiles":
        return True
    if method == "POST" and re.fullmatch(r"/v1/betaGroups/[^/]+/relationships/builds", path):
        return True
    return False


def assert_internal_group(group: dict, group_id: str, group_name: str) -> None:
    if group.get("id") != group_id:
        raise ASCError("TestFlight group id did not match the requested internal group")
    attributes = group.get("attributes") or {}
    if attributes.get("name") != group_name:
        actual = attributes.get("name")
        raise ASCError(f"Refusing to distribute: group name is {actual!r}, expected {group_name!r}")
    if attributes.get("isInternalGroup") is not True:
        raise ASCError("Refusing to distribute: the group is not an internal TestFlight group")


def _matching_builds(builds, included, marketing: str):
    pre_versions = {
        item.get("id"): (item.get("attributes") or {}).get("version")
        for item in included
        if item.get("type") == "preReleaseVersions"
    }
    matched = []
    unknown_trains = []
    other_trains = []
    for build in builds:
        relationship = ((build.get("relationships") or {}).get("preReleaseVersion") or {}).get("data") or {}
        train = pre_versions.get(relationship.get("id"))
        if train == marketing:
            matched.append(build)
        elif train:
            other_trains.append((train, build))
        else:
            unknown_trains.append(build)
    return matched, unknown_trains, other_trains


def assert_build_unused(client: ASCClient, app_id: str, marketing: str, build_number: str) -> None:
    builds, _included = client.builds_with_version(app_id, build_number)
    if builds:
        raise ASCError(
            f"CFBundleVersion {build_number} already exists on App Store Connect; refusing to upload a duplicate"
        )


def ensure_encryption_flag(client: ASCClient, build: dict) -> None:
    attributes = build.get("attributes") or {}
    current = attributes.get("usesNonExemptEncryption", None)
    if current is True:
        raise ASCError("Build declares non-exempt encryption; refusing to change export compliance")
    if current is False:
        return
    build_id = build["id"]
    try:
        client.patch_encryption(build_id)
    except ASCError:
        refreshed = client.get_build(build_id)
        if (refreshed.get("attributes") or {}).get("usesNonExemptEncryption") is False:
            return
        raise
    refreshed = client.get_build(build_id)
    if (refreshed.get("attributes") or {}).get("usesNonExemptEncryption") is not False:
        raise ASCError("Build encryption compliance is still unset after declaring no non-exempt encryption")


def wait_for_valid_build(client: ASCClient, app_id: str, marketing: str, build_number: str, timeout: float, interval: float):
    deadline = client.clock() + timeout
    while True:
        builds, included = client.builds_with_version(app_id, build_number)
        matched, unknown, other = _matching_builds(builds, included, marketing)
        if other and not matched:
            train = other[0][0]
            raise ASCError(f"CFBundleVersion {build_number} is already used by marketing version {train}")
        candidates = matched or unknown
        if candidates:
            candidates.sort(key=lambda item: (item.get("attributes") or {}).get("uploadedDate") or "")
            chosen = candidates[-1]
            state = (chosen.get("attributes") or {}).get("processingState")
            train_note = " (marketing train unavailable: missing preReleaseVersion)" if not matched else ""
            print(f"Build {build_number} processingState={state}{train_note}", file=sys.stderr)
            if state in {"FAILED", "INVALID"}:
                raise ASCError(f"App Store Connect rejected build {build_number} ({state})")
            if state == "VALID":
                return chosen
        else:
            print(f"Build {build_number} is not listed yet", file=sys.stderr)
        if client.clock() >= deadline:
            raise ASCError(f"Timed out waiting for build {build_number} to finish processing")
        client.sleep(interval)


def assign_internal_group(client: ASCClient, app_id: str, marketing: str, build_number: str, group_id: str, group_name: str, timeout: float, interval: float) -> str:
    group = client.get_beta_group(group_id)
    assert_internal_group(group, group_id, group_name)
    build = wait_for_valid_build(client, app_id, marketing, build_number, timeout, interval)
    ensure_encryption_flag(client, build)
    build_id = build["id"]
    automatic_access_message = (
        f"Internal group {group_name} automatically receives all builds. "
        f"CFBundleVersion {build_number} ({marketing}) is VALID and already available to {group_name}."
    )
    if group["attributes"].get("hasAccessToAllBuilds") is True:
        print(automatic_access_message, file=sys.stderr)
        return build_id

    try:
        client.add_build_to_group(group_id, build_id)
    except ASCError as exc:
        error_context, _, detail = str(exc).partition(": ")
        detail = detail.lower()
        if error_context.endswith(" HTTP 422") and (
            "cannot add internal group to a build" in detail
            or "cannot be assigned to this internal group" in detail
        ):
            print(f"App Store Connect returned HTTP 422. {automatic_access_message}", file=sys.stderr)
            return build_id
        # A repeat add can conflict once the relationship exists. Membership
        # is checked below either way; a conflict without membership fails.
        if not error_context.endswith(" HTTP 409"):
            raise
        print("Build relationship returned HTTP 409; checking membership", file=sys.stderr)
    members = client.beta_group_ids(build_id)
    if group_id not in members:
        raise ASCError(f"Build {build_number} was not added to internal group {group_name}")
    print(
        f"Added CFBundleVersion {build_number} ({marketing}) to internal group {group_name}",
        file=sys.stderr,
    )
    return build_id


def _env(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise ASCError(f"Missing {name}")
    return value


def _client_from_env() -> ASCClient:
    return ASCClient(_env("ASC_API_KEY_PATH"), _env("ASC_KEY_ID"), _env("ASC_ISSUER_ID"))


def _write_github_file(env_name: str, pairs: dict) -> None:
    path = os.environ.get(env_name)
    if not path:
        return
    with open(path, "a", encoding="utf-8") as handle:
        for key, value in pairs.items():
            if any(char in str(value) for char in "\n\r"):
                raise ASCError(f"Refusing to export {key} because it contains a newline")
            handle.write(f"{key}={value}\n")


def _write_github_output(pairs: dict) -> None:
    _write_github_file("GITHUB_OUTPUT", pairs)


def command_print_marketing_version(_args) -> None:
    text = Path("Tingye.xcodeproj/project.pbxproj").read_text()
    version = read_marketing_version(text)
    print(version)
    _write_github_output({"marketing_version": version})


def command_configure_archive_signing(args) -> None:
    project = Path(args.project)
    project.write_text(archive_signing_project(
        project.read_text(), _env("ASC_BUNDLE_ID"), _env("TINGYE_DISTRIBUTION_IDENTITY"), _env("TINGYE_PROFILE_NAME")
    ))


def command_prepare_export_options(args) -> None:
    source = plistlib.loads(Path(args.src).read_bytes())
    prepared = prepare_export_options(source, _env("ASC_TEAM_ID"))
    destination = Path(args.dst)
    destination.write_bytes(plistlib.dumps(prepared, fmt=plistlib.FMT_XML))
    print(
        "Export options: destination={destination} method={method} teamID={team} signingStyle={style} uploadSymbols={symbols} manageAppVersionAndBuildNumber={manage}".format(
            destination=prepared["destination"],
            method=prepared["method"],
            team=prepared["teamID"],
            style=prepared["signingStyle"],
            symbols=prepared["uploadSymbols"],
            manage=prepared["manageAppVersionAndBuildNumber"],
        ),
        file=sys.stderr,
    )


def command_write_manual_export_options(args) -> None:
    prepared = manual_export_options(_env("ASC_TEAM_ID"), _env("ASC_BUNDLE_ID"), _env("TINGYE_PROFILE_NAME"))
    Path(args.dst).write_bytes(plistlib.dumps(prepared, fmt=plistlib.FMT_XML))
    print(
        "Manual export options: destination=export method=app-store-connect "
        f"teamID={prepared['teamID']} signingStyle=manual profile={_env('TINGYE_PROFILE_NAME')!r}",
        file=sys.stderr,
    )


def command_ensure_app_store_profile(_args) -> None:
    directory = Path(
        os.environ.get("ASC_PROVISIONING_PROFILES_DIR")
        or (Path.home() / "Library/MobileDevice/Provisioning Profiles")
    )
    result = ensure_app_store_profile(
        _client_from_env(),
        directory,
        _env("ASC_PROFILE_NAME"),
        _env("ASC_BUNDLE_RESOURCE_ID"),
        _env("ASC_DISTRIBUTION_CERTIFICATE_ID"),
    )
    _write_github_output({"profile_name": result["name"], "profile_uuid": result["uuid"]})
    _write_github_file(
        "GITHUB_ENV",
        {"TINGYE_PROFILE_NAME": result["name"], "TINGYE_PROFILE_UUID": result["uuid"]},
    )
    print(result["name"])


def command_next_build_number(_args) -> None:
    client = _client_from_env()
    min_used = int(_env("ASC_MIN_USED_BUILD"))
    versions = client.list_build_versions(_env("ASC_APP_ID"))
    chosen = next_cfbundle_version(versions, min_used)
    print(f"Saw {len(versions)} App Store Connect builds; selected CFBundleVersion {chosen}", file=sys.stderr)
    print(chosen)
    _write_github_output({"build_number": str(chosen)})


def command_assert_build_unused(_args) -> None:
    client = _client_from_env()
    assert_build_unused(client, _env("ASC_APP_ID"), _env("TINGYE_MARKETING_VERSION"), _env("TINGYE_BUILD_NUMBER"))
    print(f"CFBundleVersion {_env('TINGYE_BUILD_NUMBER')} is unused", file=sys.stderr)


def command_verify_ipa(args) -> None:
    verify_ipa_metadata(
        Path(args.ipa),
        _env("ASC_BUNDLE_ID"),
        _env("TINGYE_MARKETING_VERSION"),
        _env("TINGYE_BUILD_NUMBER"),
    )
    print("IPA metadata matches the selected version", file=sys.stderr)


def command_verify_signed_app(args) -> None:
    verify_signed_app(
        Path(args.app), _env("ASC_BUNDLE_ID"), _env("ASC_TEAM_ID"),
        _env("TINGYE_DISTRIBUTION_IDENTITY"), _env("TINGYE_PROFILE_UUID"),
    )
    print("Tingye.app signature and App Store profile match the expected distribution settings", file=sys.stderr)


def command_check_altool(args) -> None:
    text = Path(args.log).read_text(errors="replace")
    check_altool_output(text, int(args.exit_code), args.action)
    print(f"altool {args.action} succeeded", file=sys.stderr)


def command_assign_internal_group(_args) -> None:
    client = _client_from_env()
    timeout = float(os.environ.get("ASC_POLL_TIMEOUT_SECONDS", "10800"))
    interval = float(os.environ.get("ASC_POLL_INTERVAL_SECONDS", "30"))
    build_id = assign_internal_group(
        client,
        _env("ASC_APP_ID"),
        _env("TINGYE_MARKETING_VERSION"),
        _env("TINGYE_BUILD_NUMBER"),
        _env("ASC_GROUP_ID"),
        _env("ASC_GROUP_NAME"),
        timeout,
        interval,
    )
    _write_github_output({"build_id": build_id})


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Internal TestFlight helpers for Tingye CI")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("print-marketing-version")
    configure = commands.add_parser("configure-archive-signing")
    configure.add_argument("--project", required=True)
    prepare = commands.add_parser("prepare-export-options")
    prepare.add_argument("--src", required=True)
    prepare.add_argument("--dst", required=True)
    manual = commands.add_parser("write-manual-export-options")
    manual.add_argument("--dst", required=True)
    commands.add_parser("ensure-app-store-profile")
    commands.add_parser("next-build-number")
    commands.add_parser("assert-build-unused")
    verify = commands.add_parser("verify-ipa")
    verify.add_argument("--ipa", required=True)
    verify_app = commands.add_parser("verify-signed-app")
    verify_app.add_argument("--app", required=True)
    check = commands.add_parser("check-altool")
    check.add_argument("--action", required=True, choices=("validate", "upload"))
    check.add_argument("--exit-code", required=True)
    check.add_argument("--log", required=True)
    commands.add_parser("assign-internal-group")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    handlers = {
        "print-marketing-version": command_print_marketing_version,
        "configure-archive-signing": command_configure_archive_signing,
        "prepare-export-options": command_prepare_export_options,
        "write-manual-export-options": command_write_manual_export_options,
        "ensure-app-store-profile": command_ensure_app_store_profile,
        "next-build-number": command_next_build_number,
        "assert-build-unused": command_assert_build_unused,
        "verify-ipa": command_verify_ipa,
        "verify-signed-app": command_verify_signed_app,
        "check-altool": command_check_altool,
        "assign-internal-group": command_assign_internal_group,
    }
    try:
        handlers[args.command](args)
    except ASCError as exc:
        print(redact(str(exc)), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
