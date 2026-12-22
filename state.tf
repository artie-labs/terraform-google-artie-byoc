# Artie's Terraform state. The customer owns the bucket. Artie can read and write its objects only. The name is outside
# the artie-data- prefix of the write role, so Artie cannot change this bucket or its access.
resource "google_storage_bucket" "state" {
  project                     = var.project_id
  name                        = "artie-tf-state-${var.cluster_name}"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = var.force_destroy_state_bucket

  versioning {
    enabled = true
  }

  depends_on = [terraform_data.guardrails]
}

resource "google_storage_bucket_iam_member" "state" {
  bucket = google_storage_bucket.state.name
  role   = "roles/storage.objectUser"
  member = google_service_account.deploy.member
}
