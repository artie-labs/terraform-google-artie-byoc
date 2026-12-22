# The common keys are the same in every cloud. Values that only one cloud has are in cloud_specific.
output "send_to_artie" {
  description = "Send these values to Artie."
  value = {
    cloud           = "gcp"
    account         = var.project_id
    region          = var.region
    cluster_name    = google_container_cluster.cluster.name
    deploy_identity = google_service_account.deploy.email
    state_bucket    = google_storage_bucket.state.name
    pod_identities  = {}
    cloud_specific = {
      endpoint_ip_name           = google_compute_global_address.endpoint.name
      endpoint_ip                = google_compute_global_address.endpoint.address
      workload_identity_provider = local.wif ? google_iam_workload_identity_pool_provider.artie_aws[0].name : null
    }
  }
}

output "cluster_endpoint" {
  value = google_container_cluster.cluster.endpoint
}

output "cluster_ca_certificate" {
  value = google_container_cluster.cluster.master_auth[0].cluster_ca_certificate
}
