# Nodes run as this service account, with only the role GKE needs for logs and metrics.
resource "google_service_account" "node" {
  project      = var.project_id
  account_id   = "artie-gke-node"
  display_name = "Artie GKE nodes"
  depends_on   = [terraform_data.guardrails]
}

resource "google_project_iam_member" "node" {
  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount"
  member  = google_service_account.node.member
}

# Google gives the default Compute Engine service account the Editor role. Take it away, so no node or pod can borrow
# it. The org policy in guardrail.tf stops Google from giving it again.
resource "google_project_default_service_accounts" "deprivilege" {
  project        = var.project_id
  action         = "DEPRIVILEGE"
  restore_policy = "NONE"
  depends_on     = [google_project_service.api, google_org_policy_policy.no_default_sa_grants]
}

# Google keeps a deleted role or pool ID for up to 30 days. A new suffix for each install lets you install again at once.
resource "random_id" "suffix" {
  byte_length = 2
}
