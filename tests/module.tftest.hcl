# These tests use no Google account. The google and kubernetes providers are mocked, so nothing is created.
# They check what the module asks Google for: guardrails, permissions, names and the two cluster modes.

mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number    = "123456789012"
      org_id    = "555555555555"
      folder_id = ""
    }
  }

  # Mocks invent random strings. IAM members and role IDs must look real.
  mock_resource "google_service_account" {
    defaults = {
      email     = "artie@acme-artie.iam.gserviceaccount.com"
      member    = "serviceAccount:artie@acme-artie.iam.gserviceaccount.com"
      name      = "projects/acme-artie/serviceAccounts/artie@acme-artie.iam.gserviceaccount.com"
      unique_id = "100000000000000000001"
    }
  }

  mock_resource "google_project_iam_custom_role" {
    defaults = {
      id = "projects/acme-artie/roles/artieMock"
    }
  }

  mock_resource "google_iam_workload_identity_pool" {
    defaults = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/artie-mock"
    }
  }
}

mock_provider "kubernetes" {}

variables {
  project_id                  = "acme-artie"
  region                      = "us-central1"
  cluster_name                = "artie-acme"
  network                     = "artie"
  subnetwork                  = "artie-us-central1"
  pods_range_name             = "pods"
  services_range_name         = "services"
  artie_cidrs                 = ["192.0.2.1/32"]
  customer_cidrs              = ["198.51.100.1/32"]
  artie_principal_arn         = "arn:aws:iam::444455556666:role/artie-gcp-sign-in"
  external_id                 = "0123456789abcdef"
  allowed_member_customer_ids = ["C01abc23d"]
  # It runs gcloud, so the apply runs here skip it. The autopilot run checks that it is on by default.
  restrict_node_service_accounts = false
}

run "no_organization_fails" {
  command = apply

  override_data {
    target = data.google_project.this
    values = { number = "123456789012", org_id = "", folder_id = "" }
  }

  expect_failures = [data.google_project.this]
}

run "folder_parent_plans" {
  command = plan

  override_data {
    target = data.google_project.this
    values = { number = "123456789012", org_id = "", folder_id = "777777777777" }
  }
}

run "deny_policy" {
  command = apply

  assert {
    condition     = toset(google_iam_deny_policy.artie[0].rules[0].deny_rule[0].denied_principals) == toset(["principalSet://cloudresourcemanager.googleapis.com/projects/123456789012/type/ServiceAccount"])
    error_message = "the first rule must deny every service account in the project"
  }

  assert {
    condition     = contains(google_iam_deny_policy.artie[0].rules[0].deny_rule[0].exception_principals, "principalSet://cloudresourcemanager.googleapis.com/projects/123456789012/type/ServiceAgent")
    error_message = "Google's service agents must be exempt"
  }

  assert {
    condition = alltrue([for p in [
      "cloudresourcemanager.googleapis.com/projects.setIamPolicy",
      "container.googleapis.com/clusters.update",
      "iam.googleapis.com/serviceAccountKeys.create",
      "iam.googleapis.com/serviceAccounts.actAs",
      "iam.googleapis.com/serviceAccounts.getAccessToken",
      "iam.googleapis.com/serviceAccounts.getOpenIdToken",
      "iam.googleapis.com/serviceAccounts.implicitDelegation",
      "iam.googleapis.com/serviceAccounts.signBlob",
      "iam.googleapis.com/serviceAccounts.signJwt",
      "iam.googleapis.com/workloadIdentityPoolProviders.update",
      "iam.googleapis.com/workloadIdentityPools.update",
      "orgpolicy.googleapis.com/policies.delete",
    ] : contains(google_iam_deny_policy.artie[0].rules[0].deny_rule[0].denied_permissions, p)])
    error_message = "the service account rule is missing a permission"
  }

  assert {
    condition     = toset(google_iam_deny_policy.artie[0].rules[1].deny_rule[0].denied_principals) == toset(["principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.artie[0].workload_identity_pool_id}/*"])
    error_message = "the second rule must cover Artie's AWS login pool"
  }

  # Artie signs in by getting a token for artie-deploy, so its login must keep exactly that permission.
  assert {
    condition     = !contains(google_iam_deny_policy.artie[0].rules[1].deny_rule[0].denied_permissions, "iam.googleapis.com/serviceAccounts.getAccessToken")
    error_message = "denying getAccessToken to the login pool breaks sign-in"
  }

  assert {
    condition     = contains(google_iam_deny_policy.artie[0].rules[1].deny_rule[0].denied_permissions, "iam.googleapis.com/serviceAccounts.signBlob")
    error_message = "the login pool rule must also deny signing"
  }
}

run "org_policies" {
  command = plan

  assert {
    condition     = google_org_policy_policy.no_public_buckets[0].spec[0].rules[0].enforce == "TRUE"
    error_message = "public access prevention must be enforced"
  }

  assert {
    condition     = google_org_policy_policy.no_default_sa_grants[0].spec[0].rules[0].enforce == "TRUE"
    error_message = "automatic grants to default service accounts must be off"
  }

  assert {
    condition     = toset(google_org_policy_policy.own_members_only[0].spec[0].rules[0].values[0].allowed_values) == toset(["is:C01abc23d"])
    error_message = "IAM members must be limited to the customer's directory"
  }

  assert {
    condition     = google_project_default_service_accounts.deprivilege.action == "DEPRIVILEGE"
    error_message = "the default service accounts must lose Editor"
  }
}

run "write_role" {
  command = apply

  assert {
    condition     = strcontains(google_project_iam_member.buckets.condition[0].expression, "resource.name.startsWith(\"projects/_/buckets/artie-data-\")")
    error_message = "bucket rights must be limited to artie-data- buckets"
  }

  assert {
    condition     = !startswith(google_storage_bucket.state.name, "artie-data-")
    error_message = "the state bucket must be outside the write role's prefix"
  }

  assert {
    condition = toset(google_project_iam_custom_role.buckets.permissions) == toset([
      "storage.buckets.create", "storage.buckets.delete", "storage.buckets.get", "storage.buckets.getIamPolicy",
      "storage.buckets.list", "storage.buckets.setIamPolicy", "storage.buckets.update",
      "storage.objects.delete", "storage.objects.list",
    ])
    error_message = "the bucket role has a permission that is not on the reviewed list"
  }

  assert {
    condition     = alltrue([for p in google_project_iam_custom_role.addresses.permissions : startswith(p, "compute.") && (strcontains(p, "ddresses.") || strcontains(p, "Operations.get"))])
    error_message = "the address role has a permission that is not about addresses"
  }

  assert {
    condition     = !contains(google_project_iam_custom_role.addresses.permissions, "compute.instances.create")
    error_message = "the address role must not create machines"
  }
}

run "reinstall_safe_names" {
  command = apply

  assert {
    condition     = google_project_iam_custom_role.deploy.role_id == "artieDeploy_${random_id.suffix.hex}"
    error_message = "the custom role ID needs the suffix, or a reinstall fails for weeks"
  }

  assert {
    condition     = google_iam_workload_identity_pool.artie[0].workload_identity_pool_id == "artie-${random_id.suffix.hex}"
    error_message = "the pool ID needs the suffix, or a reinstall fails for 30 days"
  }

  assert {
    condition     = output.send_to_artie.cloud_specific.workload_identity_provider == google_iam_workload_identity_pool_provider.artie_aws[0].name
    error_message = "Artie needs the provider name with the suffix"
  }
}

run "teardown_defaults" {
  command = plan

  assert {
    condition     = google_container_cluster.cluster.deletion_protection == false
    error_message = "deletion protection must be off by default, so teardown runs once"
  }

  assert {
    condition     = google_storage_bucket.state.force_destroy == false
    error_message = "the state bucket must survive an early destroy by default"
  }
}

run "state_bucket_can_be_deleted_when_asked" {
  command = plan

  variables {
    force_destroy_state_bucket = true
  }

  assert {
    condition     = google_storage_bucket.state.force_destroy == true
    error_message = "force_destroy_state_bucket must reach the bucket"
  }
}

run "autopilot" {
  command = plan

  variables {
    restrict_node_service_accounts = true
  }

  assert {
    condition     = google_container_cluster.cluster.enable_autopilot == true
    error_message = "autopilot is the default"
  }

  assert {
    condition     = length(google_container_cluster.cluster.workload_identity_config) == 0 && length(google_container_node_pool.system) == 0
    error_message = "autopilot needs no node pool or workload identity block"
  }

  assert {
    condition     = length(terraform_data.node_sa_check) == 1
    error_message = "the node service account check must run when on"
  }
}

run "standard" {
  command = apply

  variables {
    cluster_mode = "standard"
  }

  assert {
    condition     = google_container_cluster.cluster.cluster_autoscaling[0].enabled == true
    error_message = "standard needs node auto-provisioning"
  }

  assert {
    condition     = { for l in google_container_cluster.cluster.cluster_autoscaling[0].resource_limits : l.resource_type => l.maximum } == { cpu = 96, memory = 384 }
    error_message = "standard needs CPU and memory limits"
  }

  assert {
    condition     = google_container_cluster.cluster.workload_identity_config[0].workload_pool == "acme-artie.svc.id.goog"
    error_message = "standard needs workload identity, or pods get the node's token"
  }

  assert {
    condition     = google_container_node_pool.system[0].node_config[0].service_account == google_service_account.node.email
    error_message = "the system pool must run as the node service account"
  }

  assert {
    condition     = google_container_node_pool.system[0].node_config[0].workload_metadata_config[0].mode == "GKE_METADATA"
    error_message = "system pool pods must not read the node's metadata token"
  }

  assert {
    condition     = google_container_cluster.cluster.private_cluster_config[0].enable_private_nodes == true
    error_message = "nodes must be private by default"
  }
}

# The mock provider drops node_config, so the first pool's service account is checked in the sandbox, not here.
run "standard_first_pool" {
  command = plan

  variables {
    cluster_mode = "standard"
  }

  assert {
    condition     = google_container_cluster.cluster.remove_default_node_pool == true
    error_message = "standard must remove the first pool"
  }

}

run "bad_cluster_mode" {
  command = plan

  variables {
    cluster_mode = "manual"
  }

  expect_failures = [var.cluster_mode]
}

# Org guardrails off: a project owner can install. No deny policy, no org policies, and no organization needed.
run "org_guardrails_off" {
  command = apply

  variables {
    org_guardrails              = false
    allowed_member_customer_ids = []
  }

  override_data {
    target = data.google_project.this
    values = { number = "123456789012", org_id = "", folder_id = "" }
  }

  assert {
    condition = (length(google_iam_deny_policy.artie) + length(google_org_policy_policy.no_public_buckets) +
    length(google_org_policy_policy.no_default_sa_grants) + length(google_org_policy_policy.own_members_only)) == 0
    error_message = "org_guardrails = false must create no deny policy or org policy"
  }

  # The first layer stays: narrow roles, no Editor on default accounts, artie-data- fence.
  assert {
    condition     = google_project_default_service_accounts.deprivilege.action == "DEPRIVILEGE"
    error_message = "the default service accounts must still lose Editor"
  }

  assert {
    condition     = strcontains(google_project_iam_member.buckets.condition[0].expression, "artie-data-")
    error_message = "the bucket fence must stay"
  }
}

run "org_guardrails_need_directory" {
  command = plan

  variables {
    allowed_member_customer_ids = []
  }

  expect_failures = [google_org_policy_policy.own_members_only[0]]
}
