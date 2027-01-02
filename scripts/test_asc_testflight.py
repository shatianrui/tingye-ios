"""Linux checks for the internal TestFlight helper. No Apple credentials."""

import base64
import importlib.util
import io
import json
import os
import plistlib
import runpy
import subprocess
import tempfile
import unittest
import zipfile
from contextlib import redirect_stderr
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("asc_testflight", Path(__file__).with_name("asc_testflight.py"))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)

ROOT = Path(__file__).resolve().parents[1]
GROUP_ID = "3f8178a2-c46e-4086-a3a5-40af2ec7a78e"
APP_ID = "6808449893"


class Clock:
    def __init__(self):
        self.t = 0.0

    def __call__(self):
        return self.t

    def sleep(self, seconds):
        self.t += seconds


class FakeTransport:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []

    def __call__(self, method, url, headers, body):
        self.calls.append({"method": method, "url": url, "body": body, "authorization": headers.get("Authorization", "")})
        if not self.responses:
            raise AssertionError(f"unexpected {method} {url}")
        status, payload = self.responses.pop(0)
        return status, payload, {}


def client(responses, key_path):
    clock = Clock()
    transport = FakeTransport(responses)
    api = asc.ASCClient(
        key_path,
        "A" * 10,
        "11111111-1111-1111-1111-111111111111",
        transport=transport,
        sleep=clock.sleep,
        clock=clock,
    )
    return api, transport, clock


def _profile(profile_id, name, state, uuid, certificate_id="4GLN8ZD897", bundle_id="6Q65MB2K5A"):
    return {
        "type": "profiles",
        "id": profile_id,
        "attributes": {
            "name": name,
            "profileState": state,
            "profileType": "IOS_APP_STORE",
            "uuid": uuid,
        },
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
            "certificates": {"data": [{"type": "certificates", "id": certificate_id}]},
        },
    }


def ec_key(directory):
    path = Path(directory) / "AuthKey_test.p8"
    subprocess.check_call(
        ["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return path


def der_integer(value):
    encoded = value.to_bytes((value.bit_length() + 8) // 8 or 1, "big")
    if encoded[0] & 0x80:
        encoded = b"\x00" + encoded
    return b"\x02" + bytes([len(encoded)]) + encoded


def raw_to_der(raw):
    r = int.from_bytes(raw[:32], "big")
    s = int.from_bytes(raw[32:], "big")
    body = der_integer(r) + der_integer(s)
    return b"\x30" + bytes([len(body)]) + body


def build_resource(build_id, state, marketing, uploaded="2026-11-30T00:00:00Z", encryption=False):
    return {
        "data": [
            {
                "type": "builds",
                "id": build_id,
                "attributes": {
                    "version": "174",
                    "processingState": state,
                    "uploadedDate": uploaded,
                    "usesNonExemptEncryption": encryption,
                },
                "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "pre-1"}}},
            }
        ],
        "included": [
            {"type": "preReleaseVersions", "id": "pre-1", "attributes": {"version": marketing}}
        ],
    }


class ASCTestFlightTests(unittest.TestCase):
    def test_jwt_is_es256_and_does_not_echo_the_key(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            public = Path(directory) / "public.pem"
            subprocess.check_call(
                ["openssl", "ec", "-in", str(key_path), "-pubout", "-out", str(public)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            token = asc.make_asc_jwt(str(key_path), "ABCD123456", "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", now=1_700_000_000)
            header, payload, signature = token.split(".")
            self.assertEqual(json.loads(base64.urlsafe_b64decode(header + "==")), {
                "alg": "ES256", "kid": "ABCD123456", "typ": "JWT",
            })
            body = json.loads(base64.urlsafe_b64decode(payload + "=="))
            self.assertEqual(body["aud"], "appstoreconnect-v1")
            self.assertEqual(body["exp"] - body["iat"], 15 * 60)
            signing_input = f"{header}.{payload}".encode()
            raw = base64.urlsafe_b64decode(signature + "==")
            der_path = Path(directory) / "sig.der"
            der_path.write_bytes(raw_to_der(raw))
            verified = subprocess.run(
                ["openssl", "dgst", "-sha256", "-verify", str(public), "-signature", str(der_path)],
                input=signing_input,
                capture_output=True,
                check=False,
            )
            self.assertEqual(verified.returncode, 0, verified.stderr.decode())
            self.assertNotIn("BEGIN", token)

    def test_next_build_number_clears_xcode_cloud_and_existing_builds(self):
        self.assertEqual(asc.next_cfbundle_version(["158", "173"], 173), 174)
        self.assertEqual(asc.next_cfbundle_version(["190", "99.2"], 173), 191)
        self.assertEqual(asc.next_cfbundle_version(["173.9"], 173), 174)
        with self.assertRaises(asc.ASCError):
            asc.next_cfbundle_version([], 173)
        with self.assertRaises(asc.ASCError):
            asc.next_cfbundle_version(["build-173"], 173)

    def test_version_scan_includes_expired_builds(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            page = {
                "data": [{"id": "b1", "attributes": {"version": "170"}}],
                "links": {"next": "https://api.appstoreconnect.apple.com/v1/builds?cursor=2"},
            }
            last = {"data": [{"id": "b2", "attributes": {"version": "180"}}], "links": {}}
            expired = {"data": [{"id": "b3", "attributes": {"version": "176"}}], "links": {}}
            api, transport, _clock = client([(200, page), (200, last), (200, expired)], key_path)
            versions = api.list_build_versions(APP_ID)
            self.assertEqual(versions, ["170", "180", "176"])
            self.assertEqual(asc.next_cfbundle_version(versions, 173), 181)
            self.assertIn("filter%5Bexpired%5D=false", transport.calls[0]["url"])
            self.assertIn("filter%5Bexpired%5D=true", transport.calls[-1]["url"])
            self.assertTrue(all("Bearer " in call["authorization"] for call in transport.calls))

    def test_export_options_keep_app_store_signing_and_write_a_local_ipa(self):
        source = plistlib.loads((ROOT / "ExportOptions.plist").read_bytes())
        prepared = asc.prepare_export_options(source, "H22S27JV83")
        self.assertEqual(prepared["destination"], "export")
        self.assertEqual(source["destination"], "upload")
        self.assertTrue(prepared["uploadSymbols"])
        self.assertFalse(prepared["manageAppVersionAndBuildNumber"])
        broken = dict(source, manageAppVersionAndBuildNumber=True)
        with self.assertRaises(asc.ASCError):
            asc.prepare_export_options(broken, "H22S27JV83")

    def test_manual_export_options_use_the_classic_profile_name(self):
        options = asc.manual_export_options("H22S27JV83", "com.shatianrui.wereader", "Tingye GitHub Actions App Store")
        self.assertEqual(options["destination"], "export")
        self.assertEqual(options["method"], "app-store-connect")
        self.assertEqual(options["signingStyle"], "manual")
        self.assertEqual(options["signingCertificate"], "Apple Distribution")
        self.assertEqual(options["provisioningProfiles"], {"com.shatianrui.wereader": "Tingye GitHub Actions App Store"})
        self.assertTrue(options["uploadSymbols"])
        self.assertFalse(options["manageAppVersionAndBuildNumber"])

    def test_app_store_profile_prefers_named_profile_and_ignores_invalid_ones(self):
        preferred = _profile("7X9MQ27868", "Tingye GitHub Actions App Store", "ACTIVE", "4380c579-965f-4051-a9bc-2ee77fab582a")
        other = _profile("AAAAAAAAAA", "Other App Store", "ACTIVE", "11111111-1111-1111-1111-111111111111")
        invalid = _profile(
            "6G34UD9G6Z", "Tingye AppStore", "INVALID", "22222222-2222-2222-2222-222222222222", certificate_id="69CBHJAL7T"
        )
        chosen = asc.choose_app_store_profile(
            [other, invalid, preferred], "6Q65MB2K5A", "4GLN8ZD897", "Tingye GitHub Actions App Store"
        )
        self.assertEqual(chosen["id"], "7X9MQ27868")
        self.assertIsNone(asc.choose_app_store_profile([invalid], "6Q65MB2K5A", "4GLN8ZD897", "Tingye GitHub Actions App Store"))

    def test_ensure_profile_installs_existing_profile_without_printing_bytes_or_creating_another(self):
        raw = b"\x30" + os.urandom(127)
        encoded = base64.b64encode(raw).decode()
        existing = _profile("7X9MQ27868", "Tingye GitHub Actions App Store", "ACTIVE", "4380c579-965f-4051-a9bc-2ee77fab582a")
        existing["attributes"]["profileContent"] = encoded
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, transport, _clock = client([(200, {"data": [existing], "links": {}})], key_path)
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                result = asc.ensure_app_store_profile(
                    api,
                    Path(directory) / "profiles",
                    "Tingye GitHub Actions App Store",
                    "6Q65MB2K5A",
                    "4GLN8ZD897",
                )
            self.assertEqual(result["name"], "Tingye GitHub Actions App Store")
            self.assertEqual(result["uuid"], "4380c579-965f-4051-a9bc-2ee77fab582a")
            installed = Path(directory) / "profiles" / "4380c579-965f-4051-a9bc-2ee77fab582a.mobileprovision"
            self.assertEqual(installed.read_bytes(), raw)
            self.assertNotIn(encoded, stderr.getvalue())
            self.assertNotIn("POST", [call["method"] for call in transport.calls])
            self.assertNotIn("DELETE", [call["method"] for call in transport.calls])

    def test_existing_name_that_does_not_match_is_left_alone(self):
        stale = _profile(
            "6G34UD9G6Z",
            "Tingye GitHub Actions App Store",
            "INVALID",
            "22222222-2222-2222-2222-222222222222",
            certificate_id="69CBHJAL7T",
        )
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, transport, _clock = client([(200, {"data": [stale], "links": {}}) ], key_path)
            with self.assertRaisesRegex(asc.ASCError, "does not match"):
                asc.ensure_app_store_profile(
                    api,
                    Path(directory) / "profiles",
                    "Tingye GitHub Actions App Store",
                    "6Q65MB2K5A",
                    "4GLN8ZD897",
                )
            self.assertEqual([call["method"] for call in transport.calls], ["GET"])

    def test_ensure_profile_creates_one_when_none_match_and_refuses_certificate_creation(self):
        raw = b"\x30" + b"profile-bytes" + b"\x00" * 64
        encoded = base64.b64encode(raw).decode()
        created = _profile("NEWPROFILE", "Tingye GitHub Actions App Store", "ACTIVE", "33333333-3333-3333-3333-333333333333")
        created["attributes"]["profileContent"] = encoded
        invalid = _profile(
            "6G34UD9G6Z", "Tingye AppStore", "INVALID", "22222222-2222-2222-2222-222222222222", certificate_id="69CBHJAL7T"
        )
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, transport, _clock = client(
                [(200, {"data": [invalid], "links": {}}), (201, {"data": created})],
                key_path,
            )
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                result = asc.ensure_app_store_profile(
                    api,
                    Path(directory) / "profiles",
                    "Tingye GitHub Actions App Store",
                    "6Q65MB2K5A",
                    "4GLN8ZD897",
                )
            self.assertEqual(result["uuid"], "33333333-3333-3333-3333-333333333333")
            post = [call for call in transport.calls if call["method"] == "POST"]
            self.assertEqual(len(post), 1)
            self.assertTrue(post[0]["url"].endswith("/v1/profiles"))
            body = post[0]["body"]["data"]
            self.assertEqual(body["attributes"], {"name": "Tingye GitHub Actions App Store", "profileType": "IOS_APP_STORE"})
            self.assertEqual(body["relationships"]["bundleId"]["data"]["id"], "6Q65MB2K5A")
            self.assertEqual(body["relationships"]["certificates"]["data"], [{"type": "certificates", "id": "4GLN8ZD897"}])
            self.assertNotIn("profileContent", body["attributes"])
            self.assertNotIn(encoded, stderr.getvalue())
            self.assertTrue((Path(directory) / "profiles" / "33333333-3333-3333-3333-333333333333.mobileprovision").is_file())

            with self.assertRaisesRegex(asc.ASCError, "Refusing"):
                api.request("POST", "/v1/certificates", {"data": {}})
            with self.assertRaisesRegex(asc.ASCError, "Refusing"):
                api.request("DELETE", "/v1/profiles/6G34UD9G6Z", None)

    def test_ipa_metadata_rejects_unsigned_or_wrong_build(self):
        info = {
            "CFBundleIdentifier": "com.shatianrui.wereader",
            "CFBundleShortVersionString": "1.26.0",
            "CFBundleVersion": "174",
            "ITSAppUsesNonExemptEncryption": False,
        }
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Tingye.ipa"
            buffer = io.BytesIO()
            with zipfile.ZipFile(buffer, "w") as archive:
                archive.writestr("Payload/Tingye.app/Info.plist", plistlib.dumps(info))
                archive.writestr("Payload/Tingye.app/embedded.mobileprovision", b"profile")
            path.write_bytes(buffer.getvalue())
            asc.verify_ipa_metadata(path, "com.shatianrui.wereader", "1.26.0", "174")
            unsigned = Path(directory) / "unsigned.ipa"
            with zipfile.ZipFile(unsigned, "w") as archive:
                archive.writestr("Payload/Tingye.app/Info.plist", plistlib.dumps(info))
            with self.assertRaisesRegex(asc.ASCError, "mobileprovision"):
                asc.verify_ipa_metadata(unsigned, "com.shatianrui.wereader", "1.26.0", "174")

    def test_altool_product_errors_fail_even_when_the_exit_code_is_zero(self):
        plist = plistlib.dumps({
            "product-errors": [{"message": "The bundle version must be higher."}],
            "success-message": "",
        }).decode()
        with self.assertRaisesRegex(asc.ASCError, "bundle version"):
            asc.check_altool_output(plist, 0, "upload")
        ok = plistlib.dumps({"success-message": "No errors uploading 'Tingye.ipa'"}).decode()
        asc.check_altool_output("progress\n" + ok + "\ntrailing", 0, "upload")
        with self.assertRaises(asc.ASCError):
            asc.check_altool_output(ok, 1, "upload")

    def test_external_group_and_failed_processing_never_assign(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            external = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": False}}}
            api, transport, _clock = client([(200, external)], key_path)
            with self.assertRaisesRegex(asc.ASCError, "not an internal"):
                asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 30, 5)
            self.assertEqual([call["method"] for call in transport.calls], ["GET"])

            failed = build_resource("build-1", "FAILED", "1.26.0")
            internal = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}}
            api, transport, _clock = client([(200, internal), (200, failed)], key_path)
            with self.assertRaisesRegex(asc.ASCError, "FAILED"):
                asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 30, 5)
            self.assertNotIn("POST", [call["method"] for call in transport.calls])

    def test_assign_waits_for_processing_then_adds_only_the_internal_group(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            internal = {"data": {"id": GROUP_ID, "attributes": {
                "name": "TRSha", "isInternalGroup": True, "hasAccessToAllBuilds": False,
            }}}
            processing = build_resource("build-1", "PROCESSING", "1.26.0", encryption=False)
            valid = build_resource("build-1", "VALID", "1.26.0", encryption=False)
            members = {"data": [{"type": "betaGroups", "id": GROUP_ID}]}
            api, transport, clock = client(
                [(200, internal), (200, processing), (200, valid), (204, None), (200, members)],
                key_path,
            )
            with redirect_stderr(io.StringIO()):
                build_id = asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 60, 15)
            self.assertEqual(build_id, "build-1")
            self.assertGreaterEqual(clock.t, 15)
            post = [call for call in transport.calls if call["method"] == "POST"]
            self.assertEqual(len(post), 1)
            self.assertTrue(post[0]["url"].endswith(f"/v1/betaGroups/{GROUP_ID}/relationships/builds"))
            self.assertEqual(post[0]["body"], {"data": [{"type": "builds", "id": "build-1"}]})
            self.assertNotIn("reviewSubmissions", post[0]["url"])

    @patch.object(asc.ASCClient, "_token", return_value="")
    def test_assign_automatic_group_waits_for_valid_build_and_encryption(self, _token):
        internal = {"data": {"id": GROUP_ID, "attributes": {
            "name": "TRSha", "isInternalGroup": True, "hasAccessToAllBuilds": True,
        }}}
        processing = build_resource("build-1", "PROCESSING", "1.26.0")
        valid = build_resource("build-1", "VALID", "1.26.0", encryption=None)
        refreshed = {"data": {"id": "build-1", "attributes": {"usesNonExemptEncryption": False}}}
        api, transport, clock = client(
            [(200, internal), (200, processing), (200, valid), (200, {}), (200, refreshed)],
            None,
        )
        stderr = io.StringIO()
        with redirect_stderr(stderr):
            build_id = asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 60, 15)
        self.assertEqual(build_id, "build-1")
        self.assertEqual(clock.t, 15)
        self.assertEqual([call["method"] for call in transport.calls], ["GET", "GET", "GET", "PATCH", "GET"])
        self.assertIn("Internal group TRSha automatically receives all builds", stderr.getvalue())
        self.assertIn("CFBundleVersion 174 (1.26.0) is VALID and already available to TRSha", stderr.getvalue())

    @patch.object(asc.ASCClient, "_token", return_value="")
    def test_assign_accepts_automatic_group_rejections(self, _token):
        internal = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}}
        valid = build_resource("build-1", "VALID", "1.26.0")
        for error in (
            {"detail": "Cannot add internal group to a build."},
            {"title": "Builds cannot be assigned to this internal group."},
        ):
            with self.subTest(error=error):
                api, transport, _clock = client([(200, internal), (200, valid), (422, {"errors": [error]})], None)
                stderr = io.StringIO()
                with redirect_stderr(stderr):
                    build_id = asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 10, 1)
                self.assertEqual(build_id, "build-1")
                self.assertEqual([call["method"] for call in transport.calls], ["GET", "GET", "POST"])
                self.assertIn("HTTP 422", stderr.getvalue())
                self.assertIn("is VALID and already available to TRSha", stderr.getvalue())

    @patch.object(asc.ASCClient, "_token", return_value="")
    def test_assign_rejects_other_422_responses(self, _token):
        internal = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}}
        valid = build_resource("build-1", "VALID", "1.26.0")
        error = {"errors": [{"detail": "The build has expired."}]}
        api, transport, _clock = client([(200, internal), (200, valid), (422, error)], None)
        with redirect_stderr(io.StringIO()), self.assertRaisesRegex(asc.ASCError, "HTTP 422.*build has expired"):
            asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 10, 1)
        self.assertEqual([call["method"] for call in transport.calls], ["GET", "GET", "POST"])

    def test_assign_waits_for_a_listed_build_without_prerelease_version(self):
        internal = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}}
        processing = build_resource("build-1", "PROCESSING", "1.26.0")
        del processing["included"]
        valid = build_resource("build-1", "VALID", "1.26.0")
        del valid["included"]
        valid["data"][0]["relationships"]["preReleaseVersion"]["data"] = None
        members = {"data": [{"type": "betaGroups", "id": GROUP_ID}]}
        with tempfile.TemporaryDirectory() as directory:
            api, transport, clock = client(
                [(200, internal), (200, processing), (200, valid), (204, None), (200, members)],
                ec_key(directory),
            )
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                build_id = asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 60, 15)
            self.assertEqual(build_id, "build-1")
            self.assertEqual(clock.t, 15)
            self.assertEqual([call["method"] for call in transport.calls], ["GET", "GET", "GET", "POST", "GET"])
            log = stderr.getvalue()
            for state in ("PROCESSING", "VALID"):
                self.assertIn(f"processingState={state} (marketing train unavailable: missing preReleaseVersion)", log)
            self.assertNotIn("is not listed yet", log)

    def test_wait_logs_not_listed_only_when_build_query_is_empty(self):
        valid = build_resource("build-1", "VALID", "1.26.0")
        with tempfile.TemporaryDirectory() as directory:
            api, _transport, clock = client([(200, {"data": []}), (200, valid)], ec_key(directory))
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                build = asc.wait_for_valid_build(api, APP_ID, "1.26.0", "174", 60, 15)
            self.assertEqual(build["id"], "build-1")
            self.assertEqual(clock.t, 15)
            self.assertEqual(stderr.getvalue().splitlines(), [
                "Build 174 is not listed yet",
                "Build 174 processingState=VALID",
            ])

    def test_wait_prefers_matching_train_and_refuses_known_other_train(self):
        unknown = build_resource("unknown", "VALID", "1.26.0", uploaded="2026-12-01T00:00:00Z")["data"][0]
        del unknown["relationships"]
        known = build_resource("known", "VALID", "1.26.0")
        known["data"].append(unknown)
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, _transport, _clock = client([(200, known)], key_path)
            with redirect_stderr(io.StringIO()):
                build = asc.wait_for_valid_build(api, APP_ID, "1.26.0", "174", 60, 15)
            self.assertEqual(build["id"], "known")

            api, _transport, _clock = client([(200, known)], key_path)
            with self.assertRaisesRegex(asc.ASCError, r"already used by marketing version 1\.26\.0"):
                asc.wait_for_valid_build(api, APP_ID, "1.27.0", "174", 60, 15)

    def test_missing_compliance_is_set_false_and_conflict_requires_membership(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            internal = {"data": {"id": GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}}
            valid = build_resource("build-9", "VALID", "1.26.0", encryption=None)
            refreshed = {"data": {"id": "build-9", "attributes": {"usesNonExemptEncryption": False}}}
            members = {"data": [{"type": "betaGroups", "id": GROUP_ID}]}
            api, transport, _clock = client(
                [(200, internal), (200, valid), (200, {}), (200, refreshed), (204, None), (200, members)],
                key_path,
            )
            with redirect_stderr(io.StringIO()):
                asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 10, 1)
            patch = [call for call in transport.calls if call["method"] == "PATCH"]
            self.assertEqual(patch[0]["body"]["data"]["attributes"], {"usesNonExemptEncryption": False})

            conflict = {"errors": [{"status": "409", "detail": "already exists"}]}
            for access_field in ({}, {"hasAccessToAllBuilds": False}):
                with self.subTest(access_field=access_field):
                    internal["data"]["attributes"].update(access_field)
                    api, transport, _clock = client(
                        [(200, internal), (200, build_resource("build-9", "VALID", "1.26.0")),
                         (409, conflict), (200, {"data": []})],
                        key_path,
                    )
                    with self.assertRaisesRegex(asc.ASCError, "was not added"):
                        asc.assign_internal_group(api, APP_ID, "1.26.0", "174", GROUP_ID, "TRSha", 10, 1)
                    self.assertEqual([call["method"] for call in transport.calls], ["GET", "GET", "POST", "GET"])

    def test_review_endpoints_are_refused_and_errors_drop_credentials(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, _transport, _clock = client([], key_path)
            with self.assertRaisesRegex(asc.ASCError, "review"):
                api.request("POST", "/v1/reviewSubmissions", {"data": {}})
            with self.assertRaisesRegex(asc.ASCError, "Refusing"):
                api.request("POST", "/v1/builds", {"data": {}})
            secret = "-----BEGIN PRIVATE KEY-----\nsecret\n-----END PRIVATE KEY-----"
            token = "eyJhbGciOiJFUzI1NiJ9.eyJhdWQiOiJhcHAifQ.signaturevalue"
            cleaned = asc.redact(f"failed {secret} {token}")
            self.assertNotIn("secret", cleaned)
            self.assertNotIn("eyJ", cleaned)

    def test_duplicate_build_is_refused_before_upload(self):
        with tempfile.TemporaryDirectory() as directory:
            key_path = ec_key(directory)
            api, _transport, _clock = client([(200, build_resource("build-1", "VALID", "1.26.0"))], key_path)
            with self.assertRaisesRegex(asc.ASCError, "already exists"):
                asc.assert_build_unused(api, APP_ID, "1.26.0", "174")

    def test_project_marketing_version_is_single_and_current(self):
        text = (ROOT / "Tingye.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(asc.read_marketing_version(text), "1.26.0")

    def test_archive_signing_changes_only_the_app_release_configuration(self):
        parse_project = runpy.run_path(str(ROOT / "scripts/verify-swift-sources.py"))["parse_project"]
        text = (ROOT / "Tingye.xcodeproj/project.pbxproj").read_text()
        bundle_id = "com.shatianrui.wereader"
        identity = "Apple Distribution: Tianrui Sha (H22S27JV83)"
        profile = "Tingye GitHub Actions App Store"
        original = parse_project(text)
        objects = original["objects"]
        app, = (obj for obj in objects.values() if obj["isa"] == "PBXNativeTarget" and obj["name"] == "Tingye")
        self.assertEqual(app["productType"], "com.apple.product-type.application")
        configurations = objects[app["buildConfigurationList"]]["buildConfigurations"]
        release, = (objects[config] for config in configurations if objects[config]["name"] == "Release")
        self.assertEqual(release["buildSettings"]["CODE_SIGN_STYLE"], "Automatic")
        release["buildSettings"].update(
            CODE_SIGN_STYLE="Manual", CODE_SIGN_IDENTITY=identity, PROVISIONING_PROFILE_SPECIFIER=profile
        )
        self.assertEqual(parse_project(asc.archive_signing_project(text, bundle_id, identity, profile)), original)
        with self.assertRaisesRegex(asc.ASCError, "exactly one Release"):
            asc.archive_signing_project(text, bundle_id + ".widgets", identity, profile)

    def test_signed_app_requires_expected_distribution_identity_and_app_store_profile(self):
        app = Path("Tingye.app")
        bundle_id = "com.shatianrui.wereader"
        team = "H22S27JV83"
        identity = "Apple Distribution: Tianrui Sha (H22S27JV83)"
        uuid = "11111111-1111-1111-1111-111111111111"
        signature = f"Identifier={bundle_id}\nAuthority={identity}\nTeamIdentifier={team}\n"
        entitlements = {"application-identifier": f"{team}.{bundle_id}", "get-task-allow": False}
        profile = {"UUID": uuid, "TeamIdentifier": [team], "Entitlements": entitlements}

        def tool_results(details, payload):
            return [
                subprocess.CompletedProcess([], 0),
                subprocess.CompletedProcess([], 0, stderr=details),
                subprocess.CompletedProcess([], 0, stdout=plistlib.dumps(payload)),
            ]

        with patch.object(asc.subprocess, "run", side_effect=tool_results(signature, profile)) as run:
            asc.verify_signed_app(app, bundle_id, team, identity, uuid)
            self.assertEqual(run.call_args.args[0], ["security", "cms", "-D", "-i", "Tingye.app/embedded.mobileprovision"])
            self.assertTrue(run.call_args.kwargs["capture_output"])
        cases = (
            (signature.replace(identity, "Apple Development: Test"), profile, "identity"),
            (signature.replace(bundle_id, bundle_id + ".extra"), profile, "signature team or bundle id"),
            (signature, dict(profile, UUID="22222222-2222-2222-2222-222222222222"), "UUID"),
            (signature, dict(profile, TeamIdentifier=["OTHERTEAM1"]), "profile team or bundle id"),
            (signature, dict(profile, ProvisionedDevices=["test-device"]), "App Store profile"),
            (signature, dict(profile, ProvisionsAllDevices=True), "App Store profile"),
            (signature, dict(profile, Entitlements=dict(entitlements, **{"get-task-allow": True})), "App Store profile"),
        )
        for details, payload, error in cases:
            with self.subTest(error=error), patch.object(asc.subprocess, "run", side_effect=tool_results(details, payload)):
                with self.assertRaisesRegex(asc.ASCError, error):
                    asc.verify_signed_app(app, bundle_id, team, identity, uuid)

    def test_workflow_gates_upload_on_both_test_jobs_and_stores_no_key_material(self):
        workflow = (ROOT / ".github/workflows/testflight-internal.yml").read_text()
        script = (ROOT / "scripts/asc_testflight.py").read_text()
        on_block = workflow.split("jobs:", 1)[0]
        self.assertIn("workflow_dispatch:", on_block)
        self.assertIn("existing_build_number:", on_block)
        self.assertNotIn("\n  pull_request:", on_block)
        push = on_block.split("\n  push:\n", 1)[1].split("\n  workflow_dispatch:", 1)[0]
        self.assertEqual(push.split(), ["branches:", "-", "'testflight/tingye-bound-edition-20261207'",
                                        "tags:", "-", "'testflight-*'"])
        tests, sign_and_upload = workflow.split("\n  sign-and-upload:\n", 1)
        upload_only = "if: ${{ !inputs.existing_build_number }}"
        for job in ("unit-tests", "ui-tests"):
            with self.subTest(job=job):
                job_block = tests.split(f"\n  {job}:\n", 1)[1].split("\n\n", 1)[0]
                self.assertIn("    if: ${{ inputs.tests_only || !inputs.existing_build_number }}\n", job_block)
        unit_job, ui_job = tests.split("\n  ui-tests:\n", 1)
        self.assertIn("build --suite all", unit_job)
        self.assertIn("--suite TingyeTests ", unit_job)
        self.assertIn("--suite TingyeUITests --ui-profile full --ui-part with-unit", unit_job)
        self.assertIn("--suite TingyeUITests --ui-profile full --ui-part remaining", ui_job)
        self.assertIn("needs: [unit-tests, ui-tests]", sign_and_upload)
        self.assertIn("!inputs.tests_only && !cancelled() && (inputs.existing_build_number ||", sign_and_upload)
        self.assertIn("needs.unit-tests.result == 'success' && needs.ui-tests.result == 'success'", sign_and_upload)
        for step in (
            "Install App Store provisioning profile",
            "Archive signed app",
            "Verify signed archive",
            "Export signed IPA",
            "Verify signed IPA",
            "Upload IPA to App Store Connect",
        ):
            self.assertIn(f"- name: {step}\n        {upload_only}\n", sign_and_upload)
        self.assertNotIn("continue-on-error", workflow)
        self.assertIn("cancel-in-progress: false", workflow)
        for name in (
            "APPLE_DISTRIBUTION_CERTIFICATE_BASE64",
            "APPLE_DISTRIBUTION_P12_PASSWORD",
            "APP_STORE_CONNECT_API_KEY",
            "APP_STORE_CONNECT_KEY_ID",
            "APP_STORE_CONNECT_ISSUER_ID",
        ):
            self.assertIn(name, workflow)
        self.assertIn("3f8178a2-c46e-4086-a3a5-40af2ec7a78e", workflow)
        self.assertIn("TRSha", workflow)
        self.assertNotIn("runner.temp", workflow)
        self.assertNotIn("${{ runner.", workflow)
        self.assertIn("SIGNING_DIR=$RUNNER_TEMP/tingye-signing", workflow)
        self.assertIn('>> "$GITHUB_ENV"', workflow)
        self.assertNotIn("BEGIN PRIVATE KEY", workflow + script)
        self.assertNotIn("BEGIN CERTIFICATE", workflow + script)
        self.assertIn("betaAppReviewSubmissions", script)
        self.assertNotIn("testFlightInternalTestingOnly", workflow)
        archive, after_archive = workflow.split("- name: Archive signed app", 1)[1].split("- name: Verify signed archive", 1)
        configure, invocation = archive.split("xcodebuild archive", 1)
        self.assertIn('configure-archive-signing --project "$project"', configure)
        for setting in ("CODE_SIGN_STYLE", "CODE_SIGN_IDENTITY", "PROVISIONING_PROFILE", "-xcconfig"):
            self.assertNotIn(setting, invocation)
        verify_archive = after_archive.split("- name: Export signed IPA", 1)[0]
        self.assertIn("verify-signed-app", verify_archive)
        self.assertIn('"$ARCHIVE_PATH/Products/Applications/Tingye.app"', verify_archive)
        self.assertNotIn("XCODE_XCCONFIG_FILE", workflow)
        self.assertNotIn("allowProvisioningUpdates", workflow)
        self.assertIn("ensure-app-store-profile", workflow)
        self.assertIn("write-manual-export-options", workflow)
        self.assertIn("Tingye GitHub Actions App Store", workflow)
        self.assertIn("6Q65MB2K5A", workflow)
        self.assertIn("4GLN8ZD897", workflow)


if __name__ == "__main__":
    unittest.main()
