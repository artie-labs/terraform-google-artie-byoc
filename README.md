# Artie BYOC on Google Cloud

This Terraform module creates the resources that [Artie](https://www.artie.com) needs in your Google Cloud project. You apply it. Artie gets a keyless login that is admin inside the new GKE cluster and can manage a short list of resources in the project. Artie cannot remove the guardrails. They stop Artie from a change to IAM, a new key, use of other accounts, or a share outside your company.

Use version 0.x only for tests. Version 1.0.0 follows a full test of install, a pipeline and teardown.

## What it creates

- Guardrails (with `org_guardrails`, the default), before anything else:
  - an IAM deny policy on every service account in the project and on Artie's login. None of them can change IAM, make keys, act as other accounts or sign tokens.
  - The same policy stops changes to Artie's login, to cluster settings and to org policies.
  - org policies on the project: no public buckets and no Editor role for default service accounts.
  - An org policy that permits IAM grants only to identities in your directory.
- A GKE cluster, Autopilot by default or Standard, where Google adds nodes in your limits
- Two service accounts: `artie-gke-node` for nodes and `artie-deploy` for Artie
- A workload identity pool that trusts one Artie AWS role, with your external ID. No service account key exists.
- Custom roles for Artie: find the cluster, read logs, manage buckets named `artie-data-*` and static addresses
- A global static address for Artie's HTTPS endpoint
- A bucket for Artie's Terraform state

It does not create a VPC, subnet or Cloud NAT.

## Two layers of protection

1. **The roles Artie gets.** These are always on. Artie has no permission to change IAM, make keys or act as other accounts. It can manage only the cluster, buckets named `artie-data-*` and static addresses.
2. **Organization guardrails** (`org_guardrails = true`, the default). A deny policy and org policies that nobody in the project can override. They need two roles on the organization.

With `org_guardrails = false`, a project Owner can install the module. Layer 1 stays. You lose three things:

- Artie could make its own `artie-data-` buckets public.
- Artie could share its own `artie-data-` buckets with accounts outside your directory.
- If someone later gives Artie a broad role, such as Editor, nothing blocks it.

Use `org_guardrails = false` only if you cannot get the organization roles.

## What Artie can and cannot do

| Artie can | Artie cannot |
|---|---|
| Run anything inside the cluster: Kafka, pipelines, upgrades | Change who has access to the project |
| Add load balancers, certificates and Private Service Connect through Kubernetes | Create service account keys, sign tokens, create or delete service accounts |
| Choose machines and disks with ComputeClass | Run nodes or pods as any account other than `artie-gke-node` or its own pod identities |
| Create buckets named `artie-data-*` and give its pods access | Change or share any other bucket, including the state bucket |
| Reserve global and regional static addresses | Make a bucket public or share it outside your directory |
| Read cluster status and logs | Create node pools, change cluster settings, or change its own login |

Google cannot limit addresses by name, so Artie can reserve any address in the project. An address gives no access, and Google refuses to delete one that is in use.

## Before you start

1. Create a project that holds only Artie. With `org_guardrails`, it must be inside your organization.
2. With `org_guardrails`, get these two roles **on the organization**. Google grants them nowhere else, and you need them to install and to delete:
   - Deny Admin (`roles/iam.denyAdmin`)
   - Organization Policy Administrator (`roles/orgpolicy.policyAdmin`)
3. You also need Owner on the project. Run Terraform as a user, or as a service account of another project. If a service account of this project runs it, add it to `exempt_principals`.
4. With `org_guardrails`, find your directory customer ID with `gcloud organizations list` (`DIRECTORY_CUSTOMER_ID`). Put it in `allowed_member_customer_ids`.
5. Turn on the Resource Manager API: `gcloud services enable cloudresourcemanager.googleapis.com --project PROJECT_ID`.
6. Create a VPC and a subnet in the region with Private Google Access on, two secondary ranges (pods and services) and Cloud NAT.
7. Install Terraform 1.5 or later and gcloud 586.0.0 or later. The module runs gcloud once to limit which service accounts nodes may use. If you log in with `gcloud auth application-default login`, set a quota project: `gcloud auth application-default set-quota-project PROJECT_ID`.

## Install

1. Copy `examples/complete/main.tf`. Write your values and the three values from Artie.
2. Run `terraform init` and `terraform apply`. It takes about 15 minutes.
3. Send the `send_to_artie` output to Artie.

If the guardrails fail, Terraform does not create the cluster. Fix the roles and apply again.

## Delete

Artie runs the first three steps. Do the steps in order. Google cannot delete an address or bucket that is in use. Disks that stay keep copies of your data.

1. Artie removes everything inside the cluster. This includes Kafka and its disks.
2. Artie removes its own buckets and addresses.
3. Artie confirms that no disks, load balancer parts or GKE firewall rules are left.
4. You set `force_destroy_state_bucket = true` and run `terraform apply`. Do this before `terraform destroy`: the state bucket keeps old file versions, and Google does not delete a bucket that has files. Then run `terraform destroy`. With `org_guardrails`, use the same organization roles as for install.

   If a destroy already stopped at the state bucket, run `terraform apply -target=module.artie.google_storage_bucket.state`, then `terraform destroy` again.

After deletion you can install again in the same project at once.

## Inputs and outputs

See `variables.tf` and `outputs.tf`.
