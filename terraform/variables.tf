variable "subscription_id" {
  description = "Azure subscription ID. Set via ARM_SUBSCRIPTION_ID or terraform.tfvars."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region for the lab resources."
  type        = string
  default     = "centralindia"
}

variable "project_name" {
  description = "Short project identifier used in resource names."
  type        = string
  default     = "bankapp-gitops"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "kubernetes_version" {
  description = "Optional AKS Kubernetes version. Leave null to use the region's default supported version."
  type        = string
  default     = null
}

variable "system_node_count" {
  type    = number
  default = 2
}

variable "system_node_vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}

variable "vnet_address_space" {
  type    = list(string)
  default = ["10.40.0.0/16"]
}

variable "aks_subnet_prefix" {
  type    = list(string)
  default = ["10.40.1.0/24"]
}

variable "tags" {
  type = map(string)
  default = {
    workload   = "multi-tier-bankapp"
    managed_by = "terraform"
  }
}
