#!/usr/bin/env python3
"""Start, monitor, and verify an Xcode Cloud build + TestFlight distribution via App Store Connect API."""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from asc_testflight import API_HOST, make_asc_jwt, redact  # noqa: E402

APP_ID = os.environ.get("ASC_APP_ID", "6808449893")
BUNDLE_ID = os.environ.get("ASC_BUNDLE_ID", "com.shatianrui.wereader")
DEFAULT_WORKFLOW_ID = "d635bfef-386b-401b-8703-4a54ecfdf680"
INTERNAL_GROUP_ID = os.environ.get("ASC_GROUP_ID", "3f8178a2-c46e-4086-a3a5-40af2ec7a78e")


class ASCClient:
    def __init__(self, key_path: str, key_id: str, issuer_id: str) -> None:
        self.key_path = key_path
        self.key_id = key_id
        self.issuer_id = issuer_id
        self._token = ""
        self._token_time = 0.0

    def _jwt(self) -> str:
        now = time.time()
        if not self._token or (now - self._token_time) > 600:
            self._token = make_asc_jwt(self.key_path, self.key_id, self.issuer_id)
            self._token_time = now
        return self._token

    def request(
        self,
        path: str,
        *,
        method: str = "GET",
        params: dict[str, str] | None = None,
        payload: dict | None = None,
    ) -> dict:
        url = path if path.startswith("https://") else API_HOST + path
        if params:
            sep = "&" if "?" in url else "?"
            url = url + sep + urllib.parse.urlencode(params)
        body = json.dumps(payload).encode("utf-8") if payload is not None else None
        headers = {
            "Authorization": f"Bearer {self._jwt()}",
            "Accept": "application/json",
        }
        if body is not None:
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=body, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read()
                return json.loads(raw.decode("utf-8")) if raw else {}
        except urllib.error.HTTPError as exc:
            detail = redact(exc.read().decode("utf-8", errors="replace"))
            raise RuntimeError(f"ASC {method} {path} failed ({exc.code}): {detail}") from None


def write_temp_key(raw_key: str) -> str:
    text = raw_key.strip()
    if "\\n" in text and "-----BEGIN" in text and "\n" not in text:
        text = text.replace("\\n", "\n")
    if "-----BEGIN" in text:
        data = text.encode("utf-8")
    else:
        data = base64.b64decode("".join(text.split()), validate=True)
    if not data.endswith(b"\n"):
        data += b"\n"
    fd, path = tempfile.mkstemp(prefix="asc_key_", suffix=".p8")
    os.chmod(path, 0o600)
    with os.fdopen(fd, "wb") as fh:
        fh.write(data)
    return path


def resolve_git_ref(client: ASCClient, repo_id: str, branch: str) -> dict:
    canonical = f"refs/heads/{branch}"
    next_url: str | None = f"/v1/scmRepositories/{repo_id}/gitReferences"
    params: dict[str, str] | None = {"limit": "200"}
    while next_url:
        page = client.request(next_url, params=params)
        params = None
        for item in page.get("data", []):
            attrs = item.get("attributes", {})
            if attrs.get("canonicalName") == canonical or (
                attrs.get("name") == branch and attrs.get("kind") == "BRANCH"
            ):
                return item
        next_url = page.get("links", {}).get("next")
    raise RuntimeError(f"Git branch {canonical!r} not found in Xcode Cloud SCM repository {repo_id}")


def print_latest_asc_builds(client: ASCClient) -> int:
    builds = client.request(
        "/v1/builds",
        params={"filter[app]": APP_ID, "sort": "-uploadedDate", "limit": "5"},
    ).get("data", [])
    highest = 0
    print("Latest App Store Connect builds:", flush=True)
    for b in builds:
        attrs = b.get("attributes", {})
        ver = str(attrs.get("version", ""))
        if ver.isdigit():
            highest = max(highest, int(ver))
        print(
            f"  - build={ver} state={attrs.get('processingState')} uploaded={attrs.get('uploadedDate')} expired={attrs.get('expired')}",
            flush=True,
        )
    return highest


def start_build(client: ASCClient, branch: str, workflow_id: str, clean: bool) -> dict:
    product = client.request(f"/v1/apps/{APP_ID}/ciProduct")["data"]
    product_id = product["id"]
    workflows = client.request(
        f"/v1/ciProducts/{product_id}/workflows",
        params={"include": "repository", "limit": "50"},
    )
    chosen = None
    for wf in workflows.get("data", []):
        if wf["id"] == workflow_id:
            chosen = wf
            break
    if chosen is None:
        raise RuntimeError("Requested Xcode Cloud workflow not found")

    wf_id = chosen["id"]
    wf_attrs = chosen.get("attributes", {})
    print(
        f"Selected Xcode Cloud workflow: id={wf_id} name={wf_attrs.get('name')!r} enabled={wf_attrs.get('isEnabled')}",
        flush=True,
    )
    print(
        "Workflow actions:",
        json.dumps(
            [
                {
                    "name": a.get("name"),
                    "type": a.get("actionType"),
                    "audience": a.get("buildDistributionAudience"),
                    "required": a.get("isRequiredToPass"),
                }
                for a in (wf_attrs.get("actions") or [])
            ],
            ensure_ascii=False,
        ),
        flush=True,
    )

    actions = wf_attrs.get("actions") or []
    archives = [a for a in actions if a.get("actionType") == "ARCHIVE"]
    if not (wf_attrs.get("isEnabled") and len(archives) == 1
            and archives[0].get("buildDistributionAudience") == "INTERNAL_ONLY"
            and archives[0].get("isRequiredToPass")
            and any(a.get("actionType") == "TEST" and a.get("isRequiredToPass") for a in actions)):
        raise RuntimeError("Expected required tests and one required internal-only archive")

    # Reuse an existing run for this commit, including pending starts whose
    # sourceCommit is not populated yet. Never submit twice on an uncertain POST.
    sha = os.environ.get("GITHUB_SHA")
    recent = client.request(f"/v1/ciWorkflows/{wf_id}/buildRuns", params={"limit": "20"})
    for item in recent["data"]:
        attrs = item["attributes"]
        commit = (attrs.get("sourceCommit") or {}).get("commitSha")
        if attrs.get("executionProgress") != "COMPLETE" and (not commit or not sha):
            raise RuntimeError(f"Unresolved active run {item['id']}, check it before starting")
        if sha and commit == sha and (attrs.get("executionProgress") != "COMPLETE"
                                      or attrs.get("completionStatus") == "SUCCEEDED"):
            print(f"Reusing Xcode Cloud run {item['id']} for {sha}", flush=True)
            return item

    repo_rel = chosen.get("relationships", {}).get("repository", {}).get("data")
    if not repo_rel:
        repos = client.request(f"/v1/ciProducts/{product_id}/primaryRepositories").get("data", [])
        if not repos:
            raise RuntimeError("Could not locate primary SCM repository for Xcode Cloud product")
        repo_id = repos[0]["id"]
    else:
        repo_id = repo_rel["id"]

    git_ref = resolve_git_ref(client, repo_id, branch)
    payload: dict = {
        "data": {
            "type": "ciBuildRuns",
            "attributes": {"clean": clean},
            "relationships": {
                "workflow": {"data": {"type": "ciWorkflows", "id": wf_id}},
                "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": git_ref["id"]}},
            },
        }
    }
    run = client.request("/v1/ciBuildRuns", method="POST", payload=payload)["data"]

    attrs = run.get("attributes", {})
    print(
        f"Started Xcode Cloud build: id={run['id']} number={attrs.get('number')} progress={attrs.get('executionProgress')} commit={(attrs.get('sourceCommit') or {}).get('commitSha')}",
        flush=True,
    )
    return run


def dump_action_diagnostics(client: ASCClient, action: dict) -> None:
    action_id = action["id"]
    name = action.get("attributes", {}).get("name")
    print(f"--- Diagnostics for failed/non-succeeded action: {name} ({action_id}) ---", flush=True)
    try:
        issues = client.request(f"/v1/ciBuildActions/{action_id}/issues", params={"limit": "100"}).get("data", [])
        for issue in issues:
            ia = issue.get("attributes", {})
            if ia.get("issueType") in ("ERROR", "TEST_FAILURE", "ANALYZER_WARNING") or len(issues) <= 20:
                loc = ia.get("fileSource") or {}
                where = f"{loc.get('path', '')}:{loc.get('lineNumber', '')}" if loc else ""
                print(f"  [{ia.get('issueType')}] {where} {ia.get('message')}", flush=True)
    except Exception as exc:
        print(f"  Could not fetch issues: {exc}", flush=True)
    try:
        tests = client.request(f"/v1/ciBuildActions/{action_id}/testResults", params={"limit": "200"}).get("data", [])
        failed = [t for t in tests if (t.get("attributes", {}).get("status") not in ("SUCCESS", "EXPECTED_FAILURE", "SKIPPED"))]
        for t in failed:
            ta = t.get("attributes", {})
            print(f"  [TEST {ta.get('status')}] {ta.get('className')}.{ta.get('name')}: {ta.get('message')}", flush=True)
    except Exception as exc:
        print(f"  Could not fetch testResults: {exc}", flush=True)


def poll_build(client: ASCClient, run_id: str, timeout_seconds: int) -> dict:
    deadline = time.time() + timeout_seconds
    last_summary = ""
    while True:
        run = client.request(f"/v1/ciBuildRuns/{run_id}")["data"]
        attrs = run.get("attributes", {})
        progress = attrs.get("executionProgress")
        status = attrs.get("completionStatus")
        actions = client.request(f"/v1/ciBuildRuns/{run_id}/actions", params={"limit": "50"}).get("data", [])
        action_summary = ", ".join(
            f"{a['attributes'].get('name')}={a['attributes'].get('executionProgress')}/{a['attributes'].get('completionStatus')}"
            for a in actions
        )
        summary = f"build #{attrs.get('number')} progress={progress} status={status} | {action_summary}"
        if summary != last_summary:
            print(f"[{time.strftime('%H:%M:%S')}] {summary}", flush=True)
            last_summary = summary
        if progress == "COMPLETE":
            if status != "SUCCEEDED":
                for action in actions:
                    if action.get("attributes", {}).get("completionStatus") != "SUCCEEDED":
                        dump_action_diagnostics(client, action)
                raise SystemExit(f"Xcode Cloud build #{attrs.get('number')} finished with status={status}")
            return run
        if time.time() >= deadline:
            raise SystemExit(f"Timed out waiting for Xcode Cloud build {run_id}")
        time.sleep(25)


def group_contains_build(client: ASCClient, bid: str) -> bool:
    # Apple only supports writes on builds/{id}/relationships/betaGroups.
    # Verify the concrete artifact from the internal group's paginated list.
    path = f"/v1/betaGroups/{INTERNAL_GROUP_ID}/builds"
    params = {"limit": "200", "fields[builds]": "version"}
    while path:
        page = client.request(path, params=params)
        if any(item["id"] == bid for item in page["data"]):
            return True
        path = page.get("links", {}).get("next")
        params = None
        if path and not path.startswith(API_HOST + "/v1/"):
            raise RuntimeError("Unexpected App Store Connect pagination URL")
    return False


def ensure_testflight_group(client: ASCClient, run: dict, *, monitor_only: bool = False) -> None:
    """Follow only the TestFlight artifact linked to this successful Apple run."""
    attrs = run["attributes"]
    sha = (attrs.get("sourceCommit") or {}).get("commitSha")
    if not sha or attrs.get("completionStatus") != "SUCCEEDED":
        raise RuntimeError("No verified successful source commit")
    if not monitor_only and os.environ.get("GITHUB_SHA") and sha != os.environ["GITHUB_SHA"]:
        raise RuntimeError(f"Unexpected source commit {sha}, refusing distribution")
    group = client.request(f"/v1/betaGroups/{INTERNAL_GROUP_ID}")["data"]["attributes"]
    if not group.get("isInternalGroup") or group.get("name") != "TRSha":
        raise RuntimeError("Unexpected internal group")
    deadline = time.monotonic() + 1800
    requested = False
    while time.monotonic() < deadline:
        linked = client.request(f"/v1/ciBuildRuns/{run['id']}/builds")["data"]
        if len(linked) > 1:
            raise RuntimeError("Ambiguous Xcode Cloud artifacts")
        if linked:
            build = linked[0]
            bid = build["id"]
            info = build["attributes"]
            state = info.get("processingState")
            print(f"Apple run={run['id']} commit={sha} build={info['version']} id={bid} state={state}", flush=True)
            if info.get("expired") or state in ("FAILED", "INVALID"):
                raise RuntimeError("Invalid or expired build")
            if state == "VALID":
                if client.request(f"/v1/builds/{bid}/app")["data"]["id"] != APP_ID:
                    raise RuntimeError("Unexpected app")
                train = client.request(f"/v1/builds/{bid}/preReleaseVersion")["data"]["attributes"]
                if train["platform"] != "IOS":
                    raise RuntimeError("Unexpected platform")
                member = group_contains_build(client, bid)
                beta = client.request(f"/v1/builds/{bid}/buildBetaDetail")["data"]["attributes"]
                status = beta.get("internalBuildState")
                print(f"TestFlight {train['version']} ({info['version']}) TRSha={member} internal={status}", flush=True)
                if member and status == "IN_BETA_TESTING":
                    return
                if not monitor_only and not member and not requested and status in ("READY_FOR_BETA_TESTING", "IN_BETA_TESTING"):
                    try:
                        client.request(f"/v1/betaGroups/{INTERNAL_GROUP_ID}/relationships/builds",
                                       method="POST", payload={"data": [{"type": "builds", "id": bid}]})
                    except RuntimeError as exc:
                        if "(409)" not in str(exc):
                            raise
                    requested = True  # Also read back membership after a conflict.
        time.sleep(20)
    raise RuntimeError("Timed out verifying this run's TRSha membership and internal testing state")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--branch", default="main")
    parser.add_argument("--workflow-id", default=DEFAULT_WORKFLOW_ID)
    parser.add_argument("--clean", action="store_true")
    parser.add_argument("--build-run-id", default="")
    parser.add_argument("--timeout", type=int, default=4200)
    args = parser.parse_args()

    key_path = write_temp_key(os.environ["ASC_PRIVATE_KEY"])
    try:
        client = ASCClient(key_path, os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
        print_latest_asc_builds(client)
        if args.build_run_id == "inspect":
            workflow = client.request(f"/v1/ciWorkflows/{args.workflow_id}")["data"]
            print("Apple workflow:", workflow["id"], workflow["attributes"].get("name"), flush=True)
            print("Apple workflow attribute names:", sorted(workflow["attributes"]), flush=True)
            for key in ("postActions", "branchStartCondition", "manualStartCondition"):
                if key in workflow["attributes"]:
                    print(f"Apple workflow {key}: {workflow['attributes'][key]}", flush=True)
            groups = client.request(f"/v1/apps/{APP_ID}/betaGroups", params={"limit": "200"})
            for group in groups["data"]:
                attrs = group["attributes"]
                print(f"Apple beta group: {group['id']} {attrs.get('name')!r} "
                      f"internal={attrs.get('isInternalGroup')} "
                      f"allBuilds={attrs.get('hasAccessToAllBuilds')}", flush=True)
            product = client.request(f"/v1/apps/{APP_ID}/ciProduct")["data"]
            workflows = client.request(f"/v1/ciProducts/{product['id']}/workflows",
                                       params={"include": "repository", "limit": "50"})["data"]
            for candidate in workflows:
                attrs = candidate["attributes"]
                actions = [(action.get("actionType"), action.get("platform"),
                            action.get("buildDistributionAudience"), action.get("isRequiredToPass"))
                           for action in attrs.get("actions") or []]
                print(f"Apple configured workflow: {candidate['id']} {attrs.get('name')!r} "
                      f"enabled={attrs.get('isEnabled')} actions={actions}", flush=True)
                if candidate["id"] == args.workflow_id:
                    repo = candidate.get("relationships", {}).get("repository", {}).get("data")
                    if repo:
                        branch = resolve_git_ref(client, repo["id"], args.branch)
                        attrs = branch["attributes"]
                        print(f"Apple SCM branch: {branch['id']} {attrs.get('canonicalName')} "
                              f"deleted={attrs.get('isDeleted')} kind={attrs.get('kind')}", flush=True)
            for inspect_id in dict.fromkeys((args.workflow_id, DEFAULT_WORKFLOW_ID, "7d5c8e87-3a1a-44f1-a91b-34fa918e62db")):
                url = f"/v1/ciWorkflows/{inspect_id}/buildRuns"
                params = {"limit": "200"}
                runs = []
                while url:
                    page = client.request(url, params=params)
                    runs.extend(page["data"])
                    url = page.get("links", {}).get("next")
                    params = None
                    if url and not url.startswith(API_HOST + "/v1/"):
                        raise RuntimeError("Unexpected Apple pagination URL")
                runs.sort(key=lambda run: run["attributes"].get("createdDate") or "", reverse=True)
                recent = runs[:10]
                recent.extend(run for run in runs[10:] if run["attributes"].get("executionProgress") != "COMPLETE")
                print("Apple workflow runs checked:", inspect_id, len(runs), flush=True)
                for run in recent:
                    attrs = run["attributes"]
                    commit = (attrs.get("sourceCommit") or {}).get("commitSha")
                    print(f"Apple recent: {run['id']} #{attrs.get('number')} created={attrs.get('createdDate')} "
                          f"started={attrs.get('startedDate')} commit={commit} "
                          f"progress={attrs.get('executionProgress')} result={attrs.get('completionStatus')}", flush=True)
            return 0
        if args.build_run_id:
            run_id = args.build_run_id
        else:
            run = start_build(client, args.branch, args.workflow_id, args.clean)
            run_id = run["id"]
        finished = poll_build(client, run_id, args.timeout)
        # A monitor invocation can inspect an older commit, but never distribute it.
        ensure_testflight_group(client, finished, monitor_only=bool(args.build_run_id))
        return 0
    finally:
        try:
            os.remove(key_path)
        except OSError:
            pass


if __name__ == "__main__":
    raise SystemExit(main())
