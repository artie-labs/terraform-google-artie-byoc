"""Fail if any resource can be created before the guardrails. Run: terraform graph | python3 tests/guardrails_first.py"""
import collections
import re
import sys

GUARDRAILS = {
    "google_iam_deny_policy.artie",
    "google_org_policy_policy.no_public_buckets",
    "google_org_policy_policy.no_default_sa_grants",
}
# Created before or with the guardrails on purpose.
EARLY = GUARDRAILS | {
    "google_project_service.guardrail_api",
    "google_project_service.api",
    "google_project_default_service_accounts.deprivilege",
    "google_org_policy_policy.own_members_only",
    "terraform_data.guardrails",
}

edges = collections.defaultdict(set)
for a, b in re.findall(r'"(?:\[root\] )?([^"]+)" -> "(?:\[root\] )?([^"]+)"', sys.stdin.read()):
    edges[a.split(" (")[0]].add(b.split(" (")[0])


def deps(node):
    seen, todo = set(), [node]
    while todo:
        for nxt in edges.get(todo.pop(), ()):
            if nxt not in seen:
                seen.add(nxt)
                todo.append(nxt)
    return seen


resources = {n for n in edges if re.match(r"^(google_|kubernetes_|terraform_data\.)", n)}
if not GUARDRAILS <= resources:
    sys.exit(f"guardrail missing from the graph: {sorted(GUARDRAILS - resources)}")
early = sorted(n for n in resources - EARLY if not GUARDRAILS <= deps(n))
if early:
    sys.exit(f"created before the guardrails: {early}")
print(f"ok: {len(resources - EARLY)} resources wait for the guardrails")
