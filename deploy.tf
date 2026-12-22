# Artie uses this service account. In GCP it can only find the cluster and get credentials for it. It is admin only
# inside Kubernetes, through the role binding below.
resource "google_service_account" "deploy" {
  project      = var.project_id
  account_id   = "artie-deploy"
  display_name = "Artie deploy"
  depends_on   = [terraform_data.guardrails]
}

resource "google_project_iam_custom_role" "deploy" {
  project     = var.project_id
  role_id     = "artieDeploy_${random_id.suffix.hex}"
  title       = "Artie deploy"
  description = "Find the Artie cluster, get credentials for it and read its operations and logs."
  permissions = [
    "container.clusters.get",
    "container.clusters.getCredentials",
    "container.clusters.list",
    "container.operations.get",
    "container.operations.list",
    "logging.logEntries.list",
    "resourcemanager.projects.get",
  ]

  depends_on = [terraform_data.guardrails]
}

resource "google_project_iam_member" "deploy" {
  project = var.project_id
  role    = google_project_iam_custom_role.deploy.id
  member  = google_service_account.deploy.member
}

resource "kubernetes_cluster_role_binding_v1" "deploy_admin" {
  metadata {
    name = "artie-deploy-cluster-admin"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "cluster-admin"
  }

  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "User"
    name      = google_service_account.deploy.email
  }

  # GKE names the account by its numeric ID when the token has no email scope.
  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "User"
    name      = google_service_account.deploy.unique_id
  }

  depends_on = [google_container_cluster.cluster]
}


# Keyless sign-in: Artie's AWS role gets short-lived tokens for the deploy service account, and no service account key
# exists. Artie uses the same role for every customer, so the session must also carry this customer's external ID.

resource "google_iam_workload_identity_pool" "artie" {
  count = local.wif ? 1 : 0

  project                   = var.project_id
  workload_identity_pool_id = local.pool_id
  display_name              = "Artie"
  depends_on                = [terraform_data.guardrails]
}

resource "google_iam_workload_identity_pool_provider" "artie_aws" {
  count = local.wif ? 1 : 0

  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.artie[0].workload_identity_pool_id
  workload_identity_pool_provider_id = "artie-aws"
  display_name                       = "Artie AWS"

  attribute_mapping = {
    # Google allows 127 bytes here. A role's ARN holds its name and session name and can be longer; its user ID can't.
    "google.subject"        = "assertion.userid"
    "attribute.aws_session" = "assertion.arn"
  }
  attribute_condition = "assertion.arn == '${local.artie_session_arn}'"

  aws {
    account_id = split(":", var.artie_principal_arn)[4]
  }

  lifecycle {
    precondition {
      condition     = var.external_id != null
      error_message = "external_id is required with artie_principal_arn."
    }
  }
}

resource "google_service_account_iam_member" "artie_aws" {
  count = local.wif ? 1 : 0

  service_account_id = google_service_account.deploy.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.artie[0].name}/attribute.aws_session/${local.artie_session_arn}"
}
