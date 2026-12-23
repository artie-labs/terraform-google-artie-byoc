variable "project_id" {
  type        = string
  description = "The GCP project for Artie. Use a project that holds nothing else."
}

variable "region" {
  type        = string
  description = "The region of the cluster."
}

variable "cluster_name" {
  type        = string
  description = "GKE cluster name."

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,38}[a-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must start with a letter, use only lowercase letters, digits and hyphens, not end with a hyphen, and have at most 40 characters."
  }
}

variable "network" {
  type        = string
  description = "The VPC name or self link."
}

variable "subnetwork" {
  type        = string
  description = "The subnet name or self link, in var.region. Private Google Access must be on."
}

variable "pods_range_name" {
  type        = string
  description = "Name of the secondary range for pods in the subnet."
}

variable "services_range_name" {
  type        = string
  description = "Name of the secondary range for services in the subnet."
}

variable "artie_cidrs" {
  type        = list(string)
  description = "Artie control plane addresses that may reach the public endpoint of the cluster API."
}

variable "customer_cidrs" {
  type        = list(string)
  description = "Your addresses that may reach the public endpoint of the cluster API. Include the address that applies this module, because it creates a role binding inside the cluster."
}

variable "private_nodes" {
  type        = bool
  default     = true
  description = "Give nodes no public IP. The subnet then needs Cloud NAT."
}

variable "artie_principal_arn" {
  type        = string
  description = "The one Artie AWS role that may sign in as the deploy service account through Workload Identity Federation. Set to null only to use a service account key instead."

  validation {
    condition     = var.artie_principal_arn == null || can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_-]+$", var.artie_principal_arn))
    error_message = "artie_principal_arn must look like arn:aws:iam::<12 digits>:role/<name>, with no path."
  }
}

variable "external_id" {
  type        = string
  default     = null
  description = "The ID that Artie gives you. Artie must send it to sign in, so access meant for another Artie customer does not work here."

  validation {
    condition     = var.external_id == null || can(regex("^[A-Za-z0-9-]{16,64}$", var.external_id))
    error_message = "external_id must have 16 to 64 letters, digits and hyphens."
  }
}

variable "deletion_protection" {
  type        = bool
  default     = false
  description = "Stop Terraform from deleting the cluster. If you set it to true, set it to false and apply before you delete."
}

variable "force_destroy_state_bucket" {
  type        = bool
  default     = false
  description = "Let terraform destroy delete Artie's state bucket with its contents. Set it to true and apply only after Artie confirms its own resources are gone."
}

variable "cluster_mode" {
  type        = string
  default     = "autopilot"
  description = "autopilot: Google manages the nodes. standard: node auto-provisioning inside standard_limits, plus a small system node pool."

  validation {
    condition     = contains(["autopilot", "standard"], var.cluster_mode)
    error_message = "cluster_mode must be autopilot or standard."
  }
}

variable "standard_limits" {
  type = object({
    cpu       = number
    memory_gb = number
  })
  default     = { cpu = 96, memory_gb = 384 }
  description = "Standard mode only: the most vCPUs and memory that node auto-provisioning may add."
}

variable "org_guardrails" {
  type        = bool
  default     = true
  description = "Add the deny policy and org policies. Needs Deny Admin and Organization Policy Administrator on the organization. Without them, Artie could make its own artie-data- buckets public or share them outside your directory, and nothing limits a broad role that someone grants Artie later."
}

variable "allowed_member_customer_ids" {
  type        = list(string)
  default     = []
  description = "With org_guardrails: your Google directory customer IDs, such as C01abc23d. IAM grants in the project may name only identities of these directories. Find yours with: gcloud organizations list."

  validation {
    condition     = alltrue([for id in var.allowed_member_customer_ids : can(regex("^C[0-9a-z]+$", id))])
    error_message = "allowed_member_customer_ids takes directory customer IDs, such as C01abc23d."
  }
}

variable "exempt_principals" {
  type        = list(string)
  default     = []
  description = "Service accounts of this project that may still change IAM, in deny policy form: principal://iam.googleapis.com/projects/-/serviceAccounts/EMAIL. Needed only if a service account of this project runs this module. Users are never denied."
}

variable "restrict_node_service_accounts" {
  type        = bool
  default     = true
  description = "Let nodes run only as the node service account, also when Artie names another one in a ComputeClass. Needs gcloud 586.0.0 or later where Terraform runs."
}
