# Changelog

## 1.0.0

- First stable release. A test install ran the install, a Postgres to Postgres pipeline (backfill and CDC through Kafka) and the delete steps. Resources and permissions are the same as in 0.2.3.
- The README tells you to raise the regional SSD quota to 2000 GB before you install, and lists the load balancer certificate in the delete steps. This does not change resources or permissions.

## 0.2.3

- The README now lists IAM roles, bindings, sign-in rules, cluster access and optional organization restrictions. This release does not change resources or permissions. Version 0.x is for testing only.

## 0.2.2

- The node service account check gets its token from application default credentials when it runs, and else uses gcloud's own login. 0.2.1 read the token at plan time: it was kept in state and could expire before a saved plan was applied.

## 0.2.1

- The node service account check runs gcloud as the same identity as the Google provider, so a separate gcloud login is not needed.
- With `org_guardrails = false`, resources still wait for the IAM and Resource Manager APIs.

## 0.2.0

- New input `org_guardrails` (default `true`). Set it to `false` to install as a project Owner without organization roles. The deny policy and org policies are then not created; the README lists what that gives up.
- `allowed_member_customer_ids` is needed only with `org_guardrails`.
- The project is read after the Resource Manager API is on, so plan works in a new project. The README also asks you to turn that API on first.

## 0.1.0

First version, for testing. Not for production until 1.0.0.

- Guardrails first: an IAM deny policy on every service account of the project and on Artie's login, and org policies for no public buckets, no Editor role for default service accounts and IAM grants only to your directory. No cluster is created if they fail.
- GKE Autopilot (default) or Standard with node auto-provisioning. Nodes run only as `artie-gke-node`.
- Keyless sign-in for Artie through a workload identity pool. No service account key.
- A write role for Artie: buckets named `artie-data-*` and static addresses.
- Teardown in one run: deletion protection off by default, and a random suffix on role and pool IDs so you can install again at once.
