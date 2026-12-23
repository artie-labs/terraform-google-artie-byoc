"""Generate the README IAM reference from offline Terraform tests. Run from the module root."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


def states(directory):
    # The verbose stream includes provider schemas. Keep only the resources from each test.
    result = {}
    with tempfile.TemporaryFile() as log:
        run = subprocess.run(
            ["terraform", "test", f"-test-directory={directory}", "-verbose", "-json"],
            stdout=log, check=False,
        )
        log.seek(0)
        for line in log:
            event = json.loads(line)
            if event["type"] == "diagnostic" and event["diagnostic"]["severity"] == "error":
                raise SystemExit(event["@message"] + "\n" + event["diagnostic"]["detail"])
            if event["type"] == "test_state":
                resources = event["test_state"]["root_module"]["resources"]
                result[event["@testrun"]] = {r["address"]: r["values"] for r in resources}
    run.check_returncode()
    return result


def compact(value):
    # Omit unset provider fields, retaining explicit false values and all conditions.
    if isinstance(value, dict):
        return {k: compact(v) for k, v in value.items() if v is not None and v != []}
    if isinstance(value, list):
        return [compact(v) for v in value]
    return value


def section(label, data):
    return f"#### {label}\n\n```json\n{json.dumps(data, indent=2, sort_keys=True)}\n```"


def details(title, blocks):
    body = "\n\n".join(blocks)
    return f"<details>\n<summary>{title}</summary>\n\n{body}\n\n</details>"


# Keep configured access fields. Provider-computed metadata (IDs, etags, etc.) is random in mocks.
FIELDS = {
    "google_project_iam_custom_role": ("project", "role_id", "permissions"),
    "google_project_iam_member": ("project", "role", "member", "condition"),
    "google_storage_bucket_iam_member": ("bucket", "role", "member", "condition"),
    "google_iam_workload_identity_pool": ("project", "workload_identity_pool_id", "disabled"),
    "google_iam_workload_identity_pool_provider": (
        "project", "workload_identity_pool_id", "workload_identity_pool_provider_id",
        "aws", "attribute_mapping", "attribute_condition", "disabled",
    ),
    "google_service_account_iam_member": ("service_account_id", "role", "member", "condition"),
    "google_iam_deny_policy": ("parent", "name", "rules"),
    "google_project_default_service_accounts": ("project", "action", "restore_policy"),
}


def access(resources):
    result = {}
    for address, v in sorted(resources.items()):
        kind = address.split(".")[0]
        if kind in FIELDS:
            fields = {k: v[k] for k in FIELDS[kind]}
            if kind == "google_project_iam_custom_role":
                expected = f"projects/{v['project']}/roles/{v['role_id']}"
                if v["id"] != expected:
                    raise ValueError(f"Update mock ID for {address}")
            result[address] = fields
        elif kind == "google_org_policy_policy":
            result[address] = {"name": v["name"], "rules": v["spec"][0]["rules"]}
        elif kind == "kubernetes_cluster_role_binding_v1":
            # GKE accepts either identifier for this user. Terraform mocks invent a namespace for users.
            if any(s["kind"] != "User" for s in v["subject"]):
                raise ValueError("Review the Kubernetes subject and namespace")
            result[address] = {
                "name": v["metadata"][0]["name"],
                "role_ref": v["role_ref"],
                "subject": [{k: s[k] for k in ("api_group", "kind", "name")} for s in v["subject"]],
            }
        elif "_iam_" in kind or "_policy" in kind or "role_binding" in kind or "_rbac" in kind:
            raise ValueError(f"Add {address} to the IAM reference")
    return compact(result)


def render():
    runs = states("tools")
    base = access(runs["autopilot"])
    if access(runs["standard"]) != base:
        raise ValueError("Document separate GKE Standard permissions")

    # Compare the actual variants so changes to conditional grants can't silently disappear.
    guards = ("google_iam_deny_policy.", "google_org_policy_policy.")
    federation = ("google_iam_workload_identity_pool", "google_service_account_iam_member.")
    for key, omitted in [("no_guardrails", guards), ("no_federation", federation)]:
        expected = {k: v for k, v in base.items() if not k.startswith(omitted)}
        if expected == base or access(runs[key]) != expected:
            raise ValueError(f"Review conditional permissions for {key}")

    def group(prefixes):
        return {k: base.pop(k) for k in list(base) if k.startswith(prefixes)}

    blocks = []
    for key, title in [("deploy", "GKE and project logs"), ("buckets", "Data buckets"),
                       ("addresses", "Static IP addresses")]:
        role = base.pop("google_project_iam_custom_role." + key)
        member = base.pop("google_project_iam_member." + key)
        if member["role"] != f"projects/{role['project']}/roles/{role['role_id']}":
            raise ValueError(f"Review binding for {key}")
        blocks.append(section(title, {"role": role, "binding": member}))
    blocks.append(section("GKE nodes and the Terraform state bucket",
                          group(("google_project_iam_member.node", "google_storage_bucket_iam_member.state"))))
    cloud = details("Google Cloud roles and bindings", blocks)
    login = details("Keyless sign-in", [
        "The AWS session must match the specified role and external ID. Setting `artie_principal_arn` "
        "to `null` omits this pool, provider and binding.",
        section("Workload Identity Federation", group(federation)),
    ])
    cluster = details("Kubernetes administrator access", [
        "Both subjects identify the same deploy service account. Its access includes reading Secrets "
        "and running workloads across all namespaces in this cluster.",
        section("Cluster role binding", base.pop("kubernetes_cluster_role_binding_v1.deploy_admin")),
    ])
    restrictions = details("Project restrictions and exceptions", [
        "With `org_guardrails = false`, Terraform omits the following deny policy and three "
        "organization policies. Additional `exempt_principals` extend the first deny rule's exception list.",
        section("IAM deny policy", group(guards[0])),
        section("Organization policies", group(guards[1])),
        "Terraform still removes default service account grants when organization guardrails are off.",
        section("Default service accounts", base.pop("google_project_default_service_accounts.deprivilege")),
    ])
    if base:
        raise ValueError(f"Unlisted access resources: {list(base)}")
    return "\n\n".join([cloud, login, cluster, restrictions])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if README.md is stale")
    args = parser.parse_args()
    readme = Path("README.md")
    original = readme.read_text()
    start, end = "<!-- BEGIN GENERATED IAM -->", "<!-- END GENERATED IAM -->"
    if original.count(start) != 1 or original.count(end) != 1 or original.index(start) > original.index(end):
        raise SystemExit("Expected one pair of IAM markers in README.md")
    prefix, _, rest = original.partition(start)
    updated = prefix + start + "\n\n" + render() + "\n\n" + end + rest.partition(end)[2]
    if updated != original:
        if args.check:
            raise SystemExit("IAM reference is stale. Run python3 tools/iam.py and commit README.md.")
        readme.write_text(updated)


if __name__ == "__main__":
    main()
