# What Artie's own Terraform may create in this project. Each permission names the feature that needs it. The deny
# policy in guardrail.tf still applies, so none of this can change IAM outside these buckets.

locals {
  data_bucket_prefix = "artie-data-"
}

# Kafka tiered storage: Artie creates buckets named artie-data-* and lets its Kafka pods use them.
resource "google_project_iam_custom_role" "buckets" {
  project     = var.project_id
  role_id     = "artieBuckets_${random_id.suffix.hex}"
  title       = "Artie data buckets"
  description = "Create, change and delete buckets named ${local.data_bucket_prefix}*, and set who can use them."
  permissions = [
    "storage.buckets.create",
    "storage.buckets.delete",
    "storage.buckets.get",
    "storage.buckets.getIamPolicy",
    "storage.buckets.list",
    "storage.buckets.setIamPolicy",
    "storage.buckets.update",
    # Terraform empties a bucket before it deletes it.
    "storage.objects.delete",
    "storage.objects.list",
  ]

  depends_on = [terraform_data.guardrails]
}

# Google checks list and create against the project, which has no bucket name, so those pass the project check.
# Every other call names a bucket and must match the prefix. Uniform bucket-level access keeps ACLs out.
resource "google_project_iam_member" "buckets" {
  project = var.project_id
  role    = google_project_iam_custom_role.buckets.id
  member  = google_service_account.deploy.member

  condition {
    title       = "artie-data buckets only"
    description = "Buckets whose name starts with ${local.data_bucket_prefix}."
    expression  = "resource.type == \"cloudresourcemanager.googleapis.com/Project\" || resource.name.startsWith(\"projects/_/buckets/${local.data_bucket_prefix}\")"
  }
}

# Endpoints: Artie reserves global addresses (HTTPS endpoint with a managed certificate) and regional addresses
# (internal or Events API load balancers). Google cannot limit addresses by name. An address gives no access, and
# Google refuses to delete one that is in use.
resource "google_project_iam_custom_role" "addresses" {
  project     = var.project_id
  role_id     = "artieAddresses_${random_id.suffix.hex}"
  title       = "Artie addresses"
  description = "Reserve and release static IP addresses for Artie endpoints."
  permissions = [
    "compute.addresses.create",
    "compute.addresses.delete",
    "compute.addresses.get",
    "compute.addresses.list",
    "compute.globalAddresses.create",
    "compute.globalAddresses.delete",
    "compute.globalAddresses.get",
    "compute.globalAddresses.list",
    "compute.globalOperations.get",
    "compute.regionOperations.get",
  ]

  depends_on = [terraform_data.guardrails]
}

resource "google_project_iam_member" "addresses" {
  project = var.project_id
  role    = google_project_iam_custom_role.addresses.id
  member  = google_service_account.deploy.member
}
