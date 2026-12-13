"""Offline guard tests for the Xcode Cloud API driver."""
import os
import unittest
from unittest.mock import Mock, patch

import xcode_cloud as cloud


@patch.dict(os.environ, {"GITHUB_SHA": "a" * 40})
class CloudRunTests(unittest.TestCase):
    def setUp(self):
        self.client = Mock()
        self.run = {"id": "apple", "attributes": {"sourceCommit": {"commitSha": "a" * 40},
                    "completionStatus": "SUCCEEDED", "executionProgress": "COMPLETE"}}
        self.group = {"id": cloud.INTERNAL_GROUP_ID, "attributes": {"name": "TRSha", "isInternalGroup": True}}
        self.build = {"id": "artifact", "attributes": {"version": "197", "processingState": "VALID"}}
        self.actions = [{"actionType": "TEST", "isRequiredToPass": True},
                        {"actionType": "ARCHIVE", "isRequiredToPass": True,
                         "buildDistributionAudience": "INTERNAL_ONLY"}]
        self.workflows = [{"id": "wf", "attributes": {"actions": self.actions, "isEnabled": True}}]
        self.responses = {
            f"/v1/apps/{cloud.APP_ID}/ciProduct": {"id": "product"},
            "/v1/ciProducts/product/workflows": self.workflows,
            "/v1/ciWorkflows/wf/buildRuns": [self.run],
            f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}": self.group,
            "/v1/ciBuildRuns/apple/builds": [self.build],
            "/v1/builds/artifact/app": {"id": cloud.APP_ID},
            "/v1/builds/artifact/preReleaseVersion": {"attributes": {"platform": "IOS", "version": "1.26.0"}},
            f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/builds": [self.build],
            "/v1/builds/artifact/buildBetaDetail": {"attributes": {"internalBuildState": "IN_BETA_TESTING"}},
        }
        self.client.request.side_effect = lambda path, **kwargs: {"data": self.responses[path]}

    def test_reuse_success_and_in_progress(self):
        for progress in ["COMPLETE", "RUNNING"]:
            self.run["attributes"]["executionProgress"] = progress
            self.assertEqual(cloud.start_build(self.client, "main", "wf", False), self.run)

    def test_never_fallback_or_change_workflow(self):
        with self.assertRaises(RuntimeError):
            cloud.start_build(self.client, "main", "missing", False)
        self.actions[1]["buildDistributionAudience"] = "APP_STORE_ELIGIBLE"
        with self.assertRaises(RuntimeError):
            cloud.start_build(self.client, "main", "wf", False)

    def test_already_testing_no_post(self):
        cloud.ensure_testflight_group(self.client, self.run)
        self.assertFalse(any(c.kwargs.get("method") for c in self.client.request.call_args_list))

    def test_reject_unrelated_or_ambiguous_artifacts(self):
        for key, bad in [("sourceCommit", {"commitSha": "b" * 40}), ("completionStatus", "FAILED")]:
            with patch.dict(self.run["attributes"], {key: bad}), self.assertRaises(RuntimeError):
                cloud.ensure_testflight_group(self.client, self.run)
        self.responses["/v1/ciBuildRuns/apple/builds"].append({"id": "unrelated"})
        with self.assertRaises(RuntimeError):
            cloud.ensure_testflight_group(self.client, self.run)

    def test_reject_external_group(self):
        self.group["attributes"]["isInternalGroup"] = False
        with self.assertRaises(RuntimeError):
            cloud.ensure_testflight_group(self.client, self.run)

    @patch("xcode_cloud.time.sleep")
    def test_read_back_after_assignment(self, sleep):
        self.responses[f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/builds"] = []
        def request(path, **kwargs):
            if kwargs.get("method") == "POST":
                self.assertEqual(path, f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/relationships/builds")
                self.assertEqual(kwargs["payload"]["data"], [{"type": "builds", "id": "artifact"}])
                self.responses[f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/builds"] = [self.build]
                return {}
            return {"data": self.responses[path]}
        self.client.request.side_effect = request
        cloud.ensure_testflight_group(self.client, self.run)
        sleep.assert_called_once()

    def test_timeout_without_testing(self):
        self.responses["/v1/builds/artifact/buildBetaDetail"]["attributes"]["internalBuildState"] = "PROCESSING"
        with patch("xcode_cloud.time.monotonic", side_effect=[0, 1, 1801]), patch("xcode_cloud.time.sleep"):
            with self.assertRaisesRegex(RuntimeError, "Timed out"):
                cloud.ensure_testflight_group(self.client, self.run)


    def test_group_membership_uses_build_id_across_pages(self):
        self.client.request.side_effect = [
            {"data": [{"id": "different"}], "links": {"next": cloud.API_HOST + "/v1/next"}},
            {"data": [self.build]},
        ]
        self.assertTrue(cloud.group_contains_build(self.client, "artifact"))

    def test_explicit_monitor_can_only_read_a_previous_commit(self):
        self.run["attributes"]["sourceCommit"]["commitSha"] = "b" * 40
        self.responses[f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/builds"] = []
        with patch("xcode_cloud.time.monotonic", side_effect=[0, 1, 1801]), patch("xcode_cloud.time.sleep"):
            with self.assertRaisesRegex(RuntimeError, "Timed out"):
                cloud.ensure_testflight_group(self.client, self.run, monitor_only=True)
        self.assertFalse(any(c.kwargs.get("method") for c in self.client.request.call_args_list))
        self.responses[f"/v1/betaGroups/{cloud.INTERNAL_GROUP_ID}/builds"] = [self.build]
        cloud.ensure_testflight_group(self.client, self.run, monitor_only=True)
