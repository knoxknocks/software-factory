"""Tests for architect/bin/design (the plan format and issue bodies) and for the
dependency check in factory/bin/job's queue.

Run from the repo root:  python3 -m unittest discover -s architect/tests -v

Nothing touches GitHub, git or architect/jobs.
"""

import importlib.machinery
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def load(path, name):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


design = load(ROOT / "architect" / "bin" / "design", "architect_design")
job = load(ROOT / "factory" / "bin" / "job", "factory_job")


def issue(iid, depends="none", size="S", body="Build it."):
    return (f"## {iid}: Do {iid}\n"
            f"Requirements: U1\n"
            f"Architecture: Components\n"
            f"Depends on: {depends}\n"
            f"Size: {size}\n\n"
            f"{body}\n\n")


PLAN_HEAD = "# Plan: test\n\nTwo issues.\n\n"


class TestParsePlan(unittest.TestCase):

    def test_reads_fields_and_body(self):
        [only] = design.parse_plan(PLAN_HEAD + issue("I1", body="Add the queue.\n\nWith a DLQ."))
        self.assertEqual(only["id"], "I1")
        self.assertEqual(only["title"], "Do I1")
        self.assertEqual(only["requirements"], "U1")
        self.assertEqual(only["depends_on"], [])
        self.assertEqual(only["size"], "S")
        self.assertEqual(only["body"], "Add the queue.\n\nWith a DLQ.")

    def test_orders_dependencies_before_dependents(self):
        plan = PLAN_HEAD + issue("I2", depends="I1") + issue("I1") + issue("I3", depends="I1, I2")
        self.assertEqual([i["id"] for i in design.parse_plan(plan)], ["I1", "I2", "I3"])

    def test_rejects_an_unknown_dependency(self):
        with self.assertRaisesRegex(design.Refused, "depends on I9"):
            design.parse_plan(PLAN_HEAD + issue("I1", depends="I9"))

    def test_rejects_a_cycle(self):
        with self.assertRaisesRegex(design.Refused, "cycle"):
            design.parse_plan(PLAN_HEAD + issue("I1", depends="I2") + issue("I2", depends="I1"))

    def test_rejects_large_issues(self):
        with self.assertRaisesRegex(design.Refused, "size L"):
            design.parse_plan(PLAN_HEAD + issue("I1", size="L"))

    def test_rejects_a_missing_field(self):
        text = PLAN_HEAD + issue("I1").replace("Size: S\n", "")
        with self.assertRaisesRegex(design.Refused, "Size"):
            design.parse_plan(text)

    def test_rejects_an_issue_without_a_description(self):
        with self.assertRaisesRegex(design.Refused, "no description"):
            design.parse_plan(PLAN_HEAD + issue("I1", body=""))

    def test_rejects_duplicate_ids(self):
        with self.assertRaisesRegex(design.Refused, "twice"):
            design.parse_plan(PLAN_HEAD + issue("I1") + issue("I1"))

    def test_rejects_a_plan_with_no_issues(self):
        with self.assertRaisesRegex(design.Refused, "no `## I"):
            design.parse_plan(PLAN_HEAD)


class TestIssueBody(unittest.TestCase):

    def test_links_the_plan_and_numbers_dependencies(self):
        [i1, i2] = design.parse_plan(PLAN_HEAD + issue("I1") + issue("I2", depends="I1"))
        body = design.issue_body({"id": "001-receipts"}, i2, {"I1": 41})
        self.assertIn("Plan: `design/plans/001-receipts.md` (I2)", body)
        self.assertIn("Depends on: #41", body)

    def test_no_depends_line_without_dependencies(self):
        [i1] = design.parse_plan(PLAN_HEAD + issue("I1"))
        self.assertNotIn("Depends on", design.issue_body({"id": "001-x"}, i1, {}))

    def test_queue_reads_the_line_the_architect_writes(self):
        [i1, i2] = design.parse_plan(PLAN_HEAD + issue("I1") + issue("I2", depends="I1"))
        body = design.issue_body({"id": "001-x"}, i2, {"I1": 41})
        self.assertEqual(job.dependencies(body), [41])


class TestDeploy(unittest.TestCase):

    def test_deploy_line_is_optional_and_shown_in_the_issue(self):
        text = PLAN_HEAD + issue("I1").replace("Size: S\n", "Size: S\nDeploy: before I2 starts\n") + issue("I2", depends="I1")
        i1, i2 = design.parse_plan(text)
        self.assertEqual(i1["deploy"], "before I2 starts")
        self.assertEqual(i2["deploy"], "")
        self.assertIn("Deploy: before I2 starts", design.issue_body({"id": "001-x"}, i1, {}))
        self.assertNotIn("Deploy", design.issue_body({"id": "001-x"}, i2, {"I1": 5}))


class TestSyncActions(unittest.TestCase):

    def test_files_new_updates_kept_and_closes_removed(self):
        plan = design.parse_plan(PLAN_HEAD + issue("I1") + issue("I3", depends="I1"))
        create, update, close = design.sync_actions(plan, {"I1": 10, "I2": 11})
        self.assertEqual([i["id"] for i in create], ["I3"])
        self.assertEqual([i["id"] for i in update], ["I1"])
        self.assertEqual(close, ["I2"])

    def test_first_filing_creates_everything(self):
        plan = design.parse_plan(PLAN_HEAD + issue("I1") + issue("I2"))
        create, update, close = design.sync_actions(plan, {})
        self.assertEqual(len(create), 2)
        self.assertEqual((update, close), ([], []))


class TestReleaseLock(unittest.TestCase):

    def test_a_released_design_cannot_be_revised(self):
        with self.assertRaisesRegex(design.Refused, "new design"):
            design.cmd_revise({"id": "001-x", "stage": "released"}, "use SQS")

    def test_revise_only_after_the_pr_is_merged(self):
        with self.assertRaisesRegex(design.Refused, "give feedback instead"):
            design.cmd_revise({"id": "001-x", "stage": "review"}, "use SQS")

    def test_only_an_issued_design_can_be_released(self):
        with self.assertRaisesRegex(design.Refused, "only an issued design"):
            design.cmd_release({"id": "001-x", "stage": "merged", "issues": {"I1": 3}})


class TestRerun(unittest.TestCase):

    def test_a_design_still_being_written_cannot_rerun(self):
        with self.assertRaisesRegex(design.Refused, "rerun a design after its PR is opened"):
            design.cmd_rerun({"id": "001-x", "stage": "designing"}, "")

    def test_rerun_text_carries_the_note_and_the_diff(self):
        text = design.rerun_text("keep SQS", "-old\n+new\n")
        self.assertTrue(text.startswith("Rerun after hand edits"))
        self.assertIn("Their note: keep SQS", text)
        self.assertIn("```diff\n-old\n+new\n```", text)


class TestQueueDependencies(unittest.TestCase):

    def test_reads_several_dependencies(self):
        self.assertEqual(job.dependencies("text\nDepends on: #3, #12\n"), [3, 12])

    def test_no_line_means_no_dependencies(self):
        self.assertEqual(job.dependencies("Fix the typo."), [])
        self.assertEqual(job.dependencies(None), [])

    def info(self, state, body="", labels=()):
        return {"state": state, "body": body, "labels": set(labels)}

    def test_only_open_dependencies_block(self):
        infos = {3: self.info("CLOSED"), 12: self.info("OPEN")}
        self.assertEqual(job.blockers("Depends on: #3, #12", infos.get), [(12, "open")])

    def test_a_merged_dependency_with_a_deploy_line_holds_until_deployed(self):
        merged = self.info("CLOSED", body="Add the queue.\n\nDeploy: before I2 starts\n")
        self.assertEqual(job.blockers("Depends on: #3", {3: merged}.get), [(3, "merged, not deployed")])

    def test_the_deployed_label_releases_the_hold(self):
        live = self.info("CLOSED", body="Deploy: before I2 starts", labels=[job.DEPLOYED])
        self.assertEqual(job.blockers("Depends on: #3", {3: live}.get), [])

    def test_no_deploy_line_means_merge_is_enough(self):
        self.assertEqual(job.blockers("Depends on: #3", {3: self.info("CLOSED", body="Add it.")}.get), [])


class TestBuildOrder(unittest.TestCase):

    def test_counts_direct_and_indirect_dependents(self):
        issues = [
            {"number": 1, "body": ""},
            {"number": 2, "body": "Depends on: #1"},
            {"number": 3, "body": "Depends on: #2"},
            {"number": 4, "body": ""},
        ]
        self.assertEqual(job.waiting_counts(issues), {1: 2, 2: 1, 3: 0, 4: 0})

    def test_the_issue_that_unblocks_most_sorts_first(self):
        issues = [
            {"number": 5, "body": ""},
            {"number": 9, "body": ""},
            {"number": 10, "body": "Depends on: #9"},
            {"number": 11, "body": "Depends on: #9"},
        ]
        waiting = job.waiting_counts(issues)
        ready = [i for i in issues if not job.dependencies(i["body"])]
        order = [i["number"] for i in sorted(ready, key=lambda i: (-waiting[i["number"]], i["number"]))]
        self.assertEqual(order, [9, 5])


class TestDesignPaths(unittest.TestCase):

    def allowed(self, path):
        return any(__import__("re").match(rx, path) for rx in design.DESIGN_PATHS)

    def test_design_docs_are_allowed(self):
        for path in ("design/architecture.md", "design/capabilities/intake.md", "design/plans/001-x.md",
                     "design/requirements.md", "AGENTS.md"):
            self.assertTrue(self.allowed(path), path)

    def test_code_and_requirements_are_not(self):
        for path in ("backend/app.py", "design/capabilities/sub/x.md",
                     "docs/AGENTS.md", "factory/config.json"):
            self.assertFalse(self.allowed(path), path)


if __name__ == "__main__":
    unittest.main()
