# Changelog

## 0.2.0

- New input `org_guardrails` (default `true`). Set it to `false` to install as a project Owner without organization roles. The deny policy and org policies are then not created; the README lists what that gives up.
- `allowed_member_customer_ids` is needed only with `org_guardrails`.
- The project is read after the Resource Manager API is on, so plan works in a new project. The README also asks you to turn that API on first.
- README, Delete: set `force_destroy_state_bucket` before the first destroy, and how to recover if a destroy stopped at the state bucket.

## 0.1.0

First version, for testing. Not for production until 1.0.0.

- Guardrails first: an IAM deny policy on every service account of the project and on Artie's login, and org policies for no public buckets, no Editor role for default service accounts and IAM grants only to your directory. No cluster is created if they fail.
- GKE Autopilot (default) or Standard with node auto-provisioning. Nodes run only as `artie-gke-node`.
- Keyless sign-in for Artie through a workload identity pool. No service account key.
- A write role for Artie: buckets named `artie-data-*` and static addresses.
- Teardown in one run: deletion protection off by default, and a random suffix on role and pool IDs so you can install again at once.
