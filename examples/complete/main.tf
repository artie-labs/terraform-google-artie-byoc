# Copy this file, edit it, then follow the README of the module.

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30"
    }
  }

  # Recommended: keep the Terraform state in your own GCS bucket.
  # backend "gcs" {
  #   bucket = "your-terraform-state-bucket"
  #   prefix = "artie-byoc"
  # }
}

provider "google" {
  project = "PROJECT_ID"
  region  = "us-central1"
}

data "google_client_config" "current" {}

# The module adds one role binding inside the new cluster, so Terraform must reach the cluster API.
provider "kubernetes" {
  host                   = "https://${module.artie.cluster_endpoint}"
  token                  = data.google_client_config.current.access_token
  cluster_ca_certificate = base64decode(module.artie.cluster_ca_certificate)
}

module "artie" {
  source  = "artie-labs/artie-byoc/google"
  version = "0.2.1"

  # You fill in these.
  project_id                  = "PROJECT_ID" # a project that holds only Artie, inside your organization
  region                      = "us-central1"
  cluster_name                = "CLUSTER_NAME" # for example artie-yourcompany
  network                     = "NETWORK"
  subnetwork                  = "SUBNETWORK" # in the region, with Private Google Access on and Cloud NAT
  pods_range_name             = "PODS_RANGE"
  services_range_name         = "SERVICES_RANGE"
  customer_cidrs              = ["YOUR_ADDRESS/32"]            # include the address that runs Terraform
  allowed_member_customer_ids = ["YOUR_DIRECTORY_CUSTOMER_ID"] # gcloud organizations list shows it as DIRECTORY_CUSTOMER_ID

  # Artie gives you these. Paste them without changes.
  artie_principal_arn = "FROM_ARTIE"
  external_id         = "FROM_ARTIE"
  artie_cidrs         = ["FROM_ARTIE"]

  # Optional.
  # cluster_mode   = "standard" # default autopilot
  # org_guardrails = false      # only if you cannot get the organization roles; see the README
}

output "send_to_artie" {
  value = module.artie.send_to_artie
}
