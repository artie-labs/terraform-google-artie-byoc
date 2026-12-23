# These tests use no Google account. The google and kubernetes providers are mocked, so nothing is created.
# Stable example identifiers keep the generated policy reference reproducible.

mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number    = "123456789012"
      org_id    = "555555555555"
      folder_id = ""
    }
  }

  mock_resource "google_iam_workload_identity_pool" {
    defaults = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/artie-abcd"
    }
  }
}

mock_provider "kubernetes" {}
mock_provider "random" {}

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
  # Skip the local gcloud command. This switch does not change the IAM bindings.
  restrict_node_service_accounts = false
}

override_resource {
  target = random_id.suffix
  values = { hex = "abcd" }
}

override_resource {
  target = google_service_account.deploy
  values = {
    email     = "artie-deploy@acme-artie.iam.gserviceaccount.com"
    member    = "serviceAccount:artie-deploy@acme-artie.iam.gserviceaccount.com"
    name      = "projects/acme-artie/serviceAccounts/artie-deploy@acme-artie.iam.gserviceaccount.com"
    unique_id = "100000000000000000001"
  }
}

override_resource {
  target = google_service_account.node
  values = {
    email     = "artie-gke-node@acme-artie.iam.gserviceaccount.com"
    member    = "serviceAccount:artie-gke-node@acme-artie.iam.gserviceaccount.com"
    name      = "projects/acme-artie/serviceAccounts/artie-gke-node@acme-artie.iam.gserviceaccount.com"
    unique_id = "100000000000000000002"
  }
}

override_resource {
  target = google_project_iam_custom_role.deploy
  values = { id = "projects/acme-artie/roles/artieDeploy_abcd" }
}

override_resource {
  target = google_project_iam_custom_role.buckets
  values = { id = "projects/acme-artie/roles/artieBuckets_abcd" }
}

override_resource {
  target = google_project_iam_custom_role.addresses
  values = { id = "projects/acme-artie/roles/artieAddresses_abcd" }
}

run "autopilot" {
  command = apply
}

run "standard" {
  command = apply
  variables { cluster_mode = "standard" }
}

run "no_guardrails" {
  command = apply
  variables { org_guardrails = false }
}

run "no_federation" {
  command = apply
  variables { artie_principal_arn = null }
}
