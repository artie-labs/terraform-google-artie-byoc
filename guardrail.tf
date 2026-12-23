# Guardrails. A second layer on top of the narrow roles Artie gets. With org_guardrails, Terraform creates them before
# anything Artie can use, and the applier needs organization-level roles, so a missing role stops the install before
# there is a cluster.

# Read after the Resource Manager API is on, so a new project works.
data "google_project" "this" {
  project_id = var.project_id
  depends_on = [google_project_service.guardrail_api]

  lifecycle {
    postcondition {
      condition     = !var.org_guardrails || self.org_id != "" || self.folder_id != ""
      error_message = "org_guardrails needs a project inside a Google organization. Move the project into one, or set org_guardrails = false."
    }
  }
}

locals {
  project_number = data.google_project.this.number
  pool_id        = "artie-${random_id.suffix.hex}"
  service_agents = "principalSet://cloudresourcemanager.googleapis.com/projects/${local.project_number}/type/ServiceAgent"

  # Taken from Artie's identities in this project in every case.
  denied_always = [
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
  ]
}

# Every service account in this project (artie-deploy, artie-gke-node, the default Compute account and any other)
# loses these permissions, also if someone grants a broad role later. Google's own service agents are not affected.
# Artie's AWS login keeps only getAccessToken on artie-deploy, which is how it signs in.
resource "google_iam_deny_policy" "artie" {
  count = var.org_guardrails ? 1 : 0

  parent       = urlencode("cloudresourcemanager.googleapis.com/projects/${var.project_id}")
  name         = "artie-guardrail-${random_id.suffix.hex}"
  display_name = "Artie cannot change IAM"

  rules {
    description = "Service accounts in this project"
    deny_rule {
      denied_principals    = ["principalSet://cloudresourcemanager.googleapis.com/projects/${local.project_number}/type/ServiceAccount"]
      exception_principals = concat([local.service_agents], var.exempt_principals)
      denied_permissions   = concat(local.denied_always, ["iam.googleapis.com/serviceAccounts.getAccessToken"])
    }
  }

  rules {
    description = "Artie's AWS login"
    deny_rule {
      denied_principals  = ["principalSet://iam.googleapis.com/projects/${local.project_number}/locations/global/workloadIdentityPools/${local.pool_id}/*"]
      denied_permissions = local.denied_always
    }
  }

  depends_on = [google_project_service.guardrail_api]
}

resource "google_org_policy_policy" "no_public_buckets" {
  count = var.org_guardrails ? 1 : 0

  name   = "projects/${var.project_id}/policies/storage.publicAccessPrevention"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }

  depends_on = [google_project_service.guardrail_api]
}

resource "google_org_policy_policy" "no_default_sa_grants" {
  count = var.org_guardrails ? 1 : 0

  name   = "projects/${var.project_id}/policies/iam.automaticIamGrantsForDefaultServiceAccounts"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }

  depends_on = [google_project_service.guardrail_api]
}

# IAM grants in this project may name only identities of your directory: your users and groups, and service accounts
# and workload identities of your organization. Artie cannot share a bucket with anyone outside. It applies only to
# new grants, so Terraform creates it after the module's own grants.
resource "google_org_policy_policy" "own_members_only" {
  count = var.org_guardrails ? 1 : 0

  name   = "projects/${var.project_id}/policies/iam.allowedPolicyMemberDomains"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      values {
        allowed_values = [for id in var.allowed_member_customer_ids : "is:${id}"]
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(var.allowed_member_customer_ids) > 0
      error_message = "org_guardrails needs allowed_member_customer_ids: your directory customer ID from gcloud organizations list."
    }
  }

  depends_on = [
    google_project_iam_member.deploy,
    google_project_iam_member.node,
    google_project_iam_member.buckets,
    google_project_iam_member.addresses,
    google_storage_bucket_iam_member.state,
    google_service_account_iam_member.artie_aws,
  ]
}

# Everything Artie can use waits for these.
# The API list is here too: with org_guardrails = false the policies are not created, and nothing else waits for them.
resource "terraform_data" "guardrails" {
  depends_on = [
    google_project_service.guardrail_api,
    google_iam_deny_policy.artie,
    google_org_policy_policy.no_public_buckets,
    google_org_policy_policy.no_default_sa_grants,
  ]
}

# With cluster-admin, Artie could name any service account in a ComputeClass and get nodes that run as it. GKE then
# allows only the node service account. Terraform has no field for this, so gcloud (586.0.0 or later) sets it. It signs
# in with application default credentials, as the Google provider does by default, and else with gcloud's own login.
# The token is read when this step runs, so nothing goes into state or a saved plan.

resource "terraform_data" "node_sa_check" {
  count = var.restrict_node_service_accounts ? 1 : 0

  triggers_replace = [google_container_cluster.cluster.id, google_service_account.node.email]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      f=$(mktemp)
      trap 'rm -f "$f"' EXIT
      if tok=$(gcloud auth application-default print-access-token 2>/dev/null); then
        export CLOUDSDK_AUTH_ACCESS_TOKEN="$tok"
      fi
      printf 'autoprovisioningRestrictionConfig:\n  serviceAccountPermissionCheck: ENABLED\n  authorizedServiceAccounts:\n  - %s\n' "$NODE_SA" > "$f"
      gcloud container clusters update "$CLUSTER" --project "$PROJECT" --location "$LOCATION" --autoprovisioning-config-file "$f" --quiet
    EOT
    environment = {
      CLUSTER  = google_container_cluster.cluster.name
      PROJECT  = var.project_id
      LOCATION = var.region
      NODE_SA  = google_service_account.node.email
    }
  }

  depends_on = [google_container_node_pool.system]
}
