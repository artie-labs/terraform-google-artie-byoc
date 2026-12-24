# Artie BYOC on Google Cloud

This Terraform module creates the resources that [Artie](https://www.artie.com) needs in your Google Cloud project. You apply it. Artie gets a keyless login that is admin inside the new GKE cluster and can manage a short list of resources in the project. By default, the module also restricts who can receive new IAM grants in the project.

Use version 0.x only for tests. Version 1.0.0 follows a full test of install, a pipeline and teardown.

For a security review, see the [IAM policy reference](#iam-policy-reference) below.

## What it creates

- Guardrails (with `org_guardrails`, the default), before anything else:
  - an IAM deny policy on every service account in the project and on Artie's login. Except for exempt identities, they cannot change project IAM, create service account keys, act as other accounts or sign tokens.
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

1. **The roles Artie gets.** These are always on. Artie can change IAM on any bucket named `artie-data-*` in the project. It cannot change project IAM. Listing and creating buckets, reading logs and managing static addresses are project-wide permissions.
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
| Choose machines and disks with ComputeClass | Use another account for automatically provisioned nodes with the default node check |
| Create and list buckets, manage access to `artie-data-*` buckets and update state objects | Change the state bucket’s IAM policy |
| Reserve global and regional static addresses | Make a bucket public or share it outside your directory with the default guardrails |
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
7. Ask Google to raise the SSD quota (`SSD_TOTAL_GB`) in the region to 2000 GB or more. A new project gets 500 GB. Each GKE Autopilot node uses about 100 GB of it, and regional disks count twice. If the quota is too small, new pods stay Pending.
8. Install Terraform 1.5 or later and gcloud 586.0.0 or later. The module runs gcloud once to limit which service accounts nodes may use. If you log in with `gcloud auth application-default login`, set a quota project: `gcloud auth application-default set-quota-project PROJECT_ID`.

## Install

1. Copy `examples/complete/main.tf`. Write your values and the three values from Artie.
2. Run `terraform init` and `terraform apply`. It takes about 15 minutes.
3. Send the `send_to_artie` output to Artie.

If the guardrails fail, Terraform does not create the cluster. Fix the roles and apply again.

## Delete

Artie runs the first three steps. Do the steps in order. Google cannot delete an address or bucket that is in use. Disks that stay keep copies of your data.

1. Artie removes everything inside the cluster. This includes Kafka, its disks and the load balancer certificate.
2. Artie removes its own buckets and addresses.
3. Artie confirms that no disks, load balancer parts or GKE firewall rules are left.
4. You set `force_destroy_state_bucket = true`, run `terraform apply`, then `terraform destroy`. With `org_guardrails`, use the same organization roles as for install.

After deletion you can install again in the same project at once.

## Inputs and outputs

See `variables.tf` and `outputs.tf`.

## IAM policy reference

These excerpts use a fictitious project (`acme-artie`), cluster (`artie-acme`) and AWS sign-in role. IDs and addresses are examples. Review your Terraform plan for your deployment values. Google maintains the predefined roles listed by ID.

<!-- BEGIN GENERATED IAM -->

<details>
<summary>Google Cloud roles and bindings</summary>

#### GKE and project logs

```json
{
  "binding": {
    "member": "serviceAccount:artie-deploy@acme-artie.iam.gserviceaccount.com",
    "project": "acme-artie",
    "role": "projects/acme-artie/roles/artieDeploy_abcd"
  },
  "role": {
    "permissions": [
      "container.clusters.get",
      "container.clusters.getCredentials",
      "container.clusters.list",
      "container.operations.get",
      "container.operations.list",
      "logging.logEntries.list",
      "resourcemanager.projects.get"
    ],
    "project": "acme-artie",
    "role_id": "artieDeploy_abcd"
  }
}
```

#### Data buckets

```json
{
  "binding": {
    "condition": [
      {
        "description": "Buckets whose name starts with artie-data-.",
        "expression": "resource.type == \"cloudresourcemanager.googleapis.com/Project\" || resource.name.startsWith(\"projects/_/buckets/artie-data-\")",
        "title": "artie-data buckets only"
      }
    ],
    "member": "serviceAccount:artie-deploy@acme-artie.iam.gserviceaccount.com",
    "project": "acme-artie",
    "role": "projects/acme-artie/roles/artieBuckets_abcd"
  },
  "role": {
    "permissions": [
      "storage.buckets.create",
      "storage.buckets.delete",
      "storage.buckets.get",
      "storage.buckets.getIamPolicy",
      "storage.buckets.list",
      "storage.buckets.setIamPolicy",
      "storage.buckets.update",
      "storage.objects.delete",
      "storage.objects.list"
    ],
    "project": "acme-artie",
    "role_id": "artieBuckets_abcd"
  }
}
```

#### Static IP addresses

```json
{
  "binding": {
    "member": "serviceAccount:artie-deploy@acme-artie.iam.gserviceaccount.com",
    "project": "acme-artie",
    "role": "projects/acme-artie/roles/artieAddresses_abcd"
  },
  "role": {
    "permissions": [
      "compute.addresses.create",
      "compute.addresses.delete",
      "compute.addresses.get",
      "compute.addresses.list",
      "compute.globalAddresses.create",
      "compute.globalAddresses.delete",
      "compute.globalAddresses.get",
      "compute.globalAddresses.list",
      "compute.globalOperations.get",
      "compute.regionOperations.get"
    ],
    "project": "acme-artie",
    "role_id": "artieAddresses_abcd"
  }
}
```

#### GKE nodes and the Terraform state bucket

```json
{
  "google_project_iam_member.node": {
    "member": "serviceAccount:artie-gke-node@acme-artie.iam.gserviceaccount.com",
    "project": "acme-artie",
    "role": "roles/container.defaultNodeServiceAccount"
  },
  "google_storage_bucket_iam_member.state": {
    "bucket": "artie-tf-state-artie-acme",
    "member": "serviceAccount:artie-deploy@acme-artie.iam.gserviceaccount.com",
    "role": "roles/storage.objectUser"
  }
}
```

</details>

<details>
<summary>Keyless sign-in</summary>

The AWS session must match the specified role and external ID. Setting `artie_principal_arn` to `null` omits this pool, provider and binding.

#### Workload Identity Federation

```json
{
  "google_iam_workload_identity_pool.artie[0]": {
    "project": "acme-artie",
    "workload_identity_pool_id": "artie-abcd"
  },
  "google_iam_workload_identity_pool_provider.artie_aws[0]": {
    "attribute_condition": "assertion.arn == 'arn:aws:sts::444455556666:assumed-role/artie-gcp-sign-in/0123456789abcdef'",
    "attribute_mapping": {
      "attribute.aws_session": "assertion.arn",
      "google.subject": "assertion.userid"
    },
    "aws": [
      {
        "account_id": "444455556666"
      }
    ],
    "project": "acme-artie",
    "workload_identity_pool_id": "artie-abcd",
    "workload_identity_pool_provider_id": "artie-aws"
  },
  "google_service_account_iam_member.artie_aws[0]": {
    "member": "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/artie-abcd/attribute.aws_session/arn:aws:sts::444455556666:assumed-role/artie-gcp-sign-in/0123456789abcdef",
    "role": "roles/iam.workloadIdentityUser",
    "service_account_id": "projects/acme-artie/serviceAccounts/artie-deploy@acme-artie.iam.gserviceaccount.com"
  }
}
```

</details>

<details>
<summary>Kubernetes administrator access</summary>

Both subjects identify the same deploy service account. Its access includes reading Secrets and running workloads across all namespaces in this cluster.

#### Cluster role binding

```json
{
  "name": "artie-deploy-cluster-admin",
  "role_ref": [
    {
      "api_group": "rbac.authorization.k8s.io",
      "kind": "ClusterRole",
      "name": "cluster-admin"
    }
  ],
  "subject": [
    {
      "api_group": "rbac.authorization.k8s.io",
      "kind": "User",
      "name": "artie-deploy@acme-artie.iam.gserviceaccount.com"
    },
    {
      "api_group": "rbac.authorization.k8s.io",
      "kind": "User",
      "name": "100000000000000000001"
    }
  ]
}
```

</details>

<details>
<summary>Project restrictions and exceptions</summary>

With `org_guardrails = false`, Terraform omits the following deny policy and three organization policies. Additional `exempt_principals` extend the first deny rule's exception list.

#### IAM deny policy

```json
{
  "google_iam_deny_policy.artie[0]": {
    "name": "artie-guardrail-abcd",
    "parent": "cloudresourcemanager.googleapis.com%2Fprojects%2Facme-artie",
    "rules": [
      {
        "deny_rule": [
          {
            "denied_permissions": [
              "cloudresourcemanager.googleapis.com/projects.setIamPolicy",
              "container.googleapis.com/clusters.update",
              "iam.googleapis.com/roles.create",
              "iam.googleapis.com/roles.delete",
              "iam.googleapis.com/roles.update",
              "iam.googleapis.com/serviceAccountKeys.create",
              "iam.googleapis.com/serviceAccounts.actAs",
              "iam.googleapis.com/serviceAccounts.create",
              "iam.googleapis.com/serviceAccounts.delete",
              "iam.googleapis.com/serviceAccounts.getOpenIdToken",
              "iam.googleapis.com/serviceAccounts.implicitDelegation",
              "iam.googleapis.com/serviceAccounts.setIamPolicy",
              "iam.googleapis.com/serviceAccounts.signBlob",
              "iam.googleapis.com/serviceAccounts.signJwt",
              "iam.googleapis.com/serviceAccounts.update",
              "iam.googleapis.com/workloadIdentityPoolProviders.create",
              "iam.googleapis.com/workloadIdentityPoolProviders.delete",
              "iam.googleapis.com/workloadIdentityPoolProviders.update",
              "iam.googleapis.com/workloadIdentityPools.delete",
              "iam.googleapis.com/workloadIdentityPools.update",
              "orgpolicy.googleapis.com/policies.delete",
              "orgpolicy.googleapis.com/policies.update",
              "iam.googleapis.com/serviceAccounts.getAccessToken"
            ],
            "denied_principals": [
              "principalSet://cloudresourcemanager.googleapis.com/projects/123456789012/type/ServiceAccount"
            ],
            "exception_principals": [
              "principalSet://cloudresourcemanager.googleapis.com/projects/123456789012/type/ServiceAgent"
            ]
          }
        ],
        "description": "Service accounts in this project"
      },
      {
        "deny_rule": [
          {
            "denied_permissions": [
              "cloudresourcemanager.googleapis.com/projects.setIamPolicy",
              "container.googleapis.com/clusters.update",
              "iam.googleapis.com/roles.create",
              "iam.googleapis.com/roles.delete",
              "iam.googleapis.com/roles.update",
              "iam.googleapis.com/serviceAccountKeys.create",
              "iam.googleapis.com/serviceAccounts.actAs",
              "iam.googleapis.com/serviceAccounts.create",
              "iam.googleapis.com/serviceAccounts.delete",
              "iam.googleapis.com/serviceAccounts.getOpenIdToken",
              "iam.googleapis.com/serviceAccounts.implicitDelegation",
              "iam.googleapis.com/serviceAccounts.setIamPolicy",
              "iam.googleapis.com/serviceAccounts.signBlob",
              "iam.googleapis.com/serviceAccounts.signJwt",
              "iam.googleapis.com/serviceAccounts.update",
              "iam.googleapis.com/workloadIdentityPoolProviders.create",
              "iam.googleapis.com/workloadIdentityPoolProviders.delete",
              "iam.googleapis.com/workloadIdentityPoolProviders.update",
              "iam.googleapis.com/workloadIdentityPools.delete",
              "iam.googleapis.com/workloadIdentityPools.update",
              "orgpolicy.googleapis.com/policies.delete",
              "orgpolicy.googleapis.com/policies.update"
            ],
            "denied_principals": [
              "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/artie-abcd/*"
            ]
          }
        ],
        "description": "Artie's AWS login"
      }
    ]
  }
}
```

#### Organization policies

```json
{
  "google_org_policy_policy.no_default_sa_grants[0]": {
    "name": "projects/acme-artie/policies/iam.automaticIamGrantsForDefaultServiceAccounts",
    "rules": [
      {
        "enforce": "TRUE"
      }
    ]
  },
  "google_org_policy_policy.no_public_buckets[0]": {
    "name": "projects/acme-artie/policies/storage.publicAccessPrevention",
    "rules": [
      {
        "enforce": "TRUE"
      }
    ]
  },
  "google_org_policy_policy.own_members_only[0]": {
    "name": "projects/acme-artie/policies/iam.allowedPolicyMemberDomains",
    "rules": [
      {
        "values": [
          {
            "allowed_values": [
              "is:C01abc23d"
            ]
          }
        ]
      }
    ]
  }
}
```

Terraform still removes default service account grants when organization guardrails are off.

#### Default service accounts

```json
{
  "action": "DEPRIVILEGE",
  "project": "acme-artie",
  "restore_policy": "NONE"
}
```

</details>

<!-- END GENERATED IAM -->

CI updates this section on pull requests from this repository. For a fork or a local preview, run `terraform init` and `python3 tools/iam.py` from the module root. The generator uses offline tests.
