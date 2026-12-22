# Changelog

## 0.1.0

First version, for testing. Not for production until 1.0.0.

- Guardrails first: an IAM deny policy on every service account of the project and on Artie's login, and org policies for no public buckets, no Editor role for default service accounts and IAM grants only to your directory. No cluster is created if they fail.
- GKE Autopilot (default) or Standard with node auto-provisioning. Nodes run only as `artie-gke-node`.
- Keyless sign-in for Artie through a workload identity pool. No service account key.
- A write role for Artie: buckets named `artie-data-*` and static addresses.
- Teardown in one run: deletion protection off by default, and a random suffix on role and pool IDs so you can install again at once.
