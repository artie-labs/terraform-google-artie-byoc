# The customer applies this module in their own project. It creates everything Artie needs but must not control:
# the service accounts, their permissions, the cluster, the static IP and the Terraform state bucket. Artie then
# installs its software inside the cluster with the deploy service account, which is admin only inside Kubernetes.

locals {
  autopilot = var.cluster_mode == "autopilot"
  wif       = var.artie_principal_arn != null
  # AWS reports a role as its session ARN. Artie uses the external ID as the session name, so this names one customer.
  artie_session_arn = local.wif ? "${replace(var.artie_principal_arn, "/:iam::([0-9]+):role/", ":sts::$1:assumed-role")}/${coalesce(var.external_id, "missing")}" : null
}

# The guardrails need these APIs, so they come first.
resource "google_project_service" "guardrail_api" {
  for_each = toset(["cloudresourcemanager.googleapis.com", "iam.googleapis.com", "orgpolicy.googleapis.com"])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Compute comes after the org policies, so Google does not give its default service account the Editor role.
resource "google_project_service" "api" {
  for_each = toset(concat(
    ["compute.googleapis.com", "container.googleapis.com"],
    local.wif ? ["iamcredentials.googleapis.com", "sts.googleapis.com"] : [],
  ))

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
  depends_on         = [google_org_policy_policy.no_default_sa_grants]
}

resource "google_container_cluster" "cluster" {
  project             = var.project_id
  name                = var.cluster_name
  location            = var.region
  enable_autopilot    = local.autopilot ? true : null
  deletion_protection = var.deletion_protection
  network             = var.network
  subnetwork          = var.subnetwork
  datapath_provider   = "ADVANCED_DATAPATH"

  ip_allocation_policy {
    cluster_secondary_range_name  = var.pods_range_name
    services_secondary_range_name = var.services_range_name
  }

  # GKE upgrades the cluster and nodes in this channel. Artie needs no upgrade permission.
  release_channel {
    channel = "REGULAR"
  }

  # Standard: Google adds and removes nodes inside the limits. Artie picks machines with ComputeClass and gets no
  # node pool permission. In both modes new nodes run as the node service account.
  cluster_autoscaling {
    enabled = local.autopilot ? null : true

    dynamic "resource_limits" {
      for_each = local.autopilot ? [] : [["cpu", var.standard_limits.cpu], ["memory", var.standard_limits.memory_gb]]
      content {
        resource_type = resource_limits.value[0]
        maximum       = resource_limits.value[1]
      }
    }

    auto_provisioning_defaults {
      service_account = google_service_account.node.email
      oauth_scopes    = local.autopilot ? null : ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }

  # Standard only. Autopilot turns these on by itself. Pods get their own identity, never the node's.
  dynamic "workload_identity_config" {
    for_each = local.autopilot ? [] : [1]
    content {
      workload_pool = "${var.project_id}.svc.id.goog"
    }
  }

  # Standard needs a first node pool to create the cluster. It runs as the node service account, then Terraform
  # removes it and the system pool below takes over.
  remove_default_node_pool = local.autopilot ? null : true
  initial_node_count       = local.autopilot ? null : 1

  dynamic "node_config" {
    for_each = local.autopilot ? [] : [1]
    content {
      service_account = google_service_account.node.email
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }

  private_cluster_config {
    enable_private_nodes    = var.private_nodes
    enable_private_endpoint = false
  }

  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.artie_cidrs
      content {
        cidr_block   = cidr_blocks.value
        display_name = "Artie"
      }
    }

    dynamic "cidr_blocks" {
      for_each = var.customer_cidrs
      content {
        cidr_block   = cidr_blocks.value
        display_name = "Customer"
      }
    }
  }

  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  depends_on = [google_project_service.api, google_project_iam_member.node, terraform_data.guardrails]

  lifecycle {
    ignore_changes = [node_config, initial_node_count]
  }
}

# Standard only: one small pool for system pods, so they do not wait for auto-provisioning.
resource "google_container_node_pool" "system" {
  count = local.autopilot ? 0 : 1

  project    = var.project_id
  name       = "artie-system"
  location   = var.region
  cluster    = google_container_cluster.cluster.name
  node_count = 1

  node_config {
    machine_type    = "e2-standard-4"
    service_account = google_service_account.node.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot = true
    }
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }
}

# The HTTPS endpoint that Artie's control plane calls. Artie points a GKE ingress and a managed certificate at it.
resource "google_compute_global_address" "endpoint" {
  project    = var.project_id
  name       = "${var.cluster_name}-endpoint"
  depends_on = [google_project_service.api, terraform_data.guardrails]
}
