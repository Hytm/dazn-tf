variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "prefix" {
  default = "aero-demo"
}

variable "cluster_size" {
  type    = number
  default = 3
}

variable "instance_type" {
  description = "EC2 instance type (must have NVMe instance store, e.g. i3, i3en, i4i)"
  type        = string
  default     = "i3.2xlarge"
}

variable "ssh_key_name" {
  description = "Optional EC2 key pair name for SSH access (SSM is always available)"
  type        = string
  default     = ""
}

variable "allowed_ssh_cidrs" {
  description = "CIDRs allowed SSH access (empty = SSM only, no SSH SG rule)"
  type        = list(string)
  default     = []
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.50.0.0/16"
}

variable "az_count" {
  description = "Number of availability zones to spread instances across"
  type        = number
  default     = 3
}

variable "aerospike_namespace" {
  type    = string
  default = "test"
}

variable "aerospike_service_port" {
  type    = number
  default = 3000
}

variable "enterprise_download_url" {
  description = "Secure Aerospike Enterprise download URL (tarball for Ubuntu 22.04)"
  type        = string
}

variable "feature_key_path" {
  description = "Local path to your features.conf file"
  type        = string
}

variable "feature_secret_name" {
  description = "AWS Secrets Manager secret name for features.conf"
  type        = string
  default     = "aero-features"
}

variable "tags" {
  type    = map(string)
  default = { purpose = "aerospike-demo" }
}

# --- NVMe / Storage variables ---

variable "overprovisioning_pct" {
  description = "Percentage of each NVMe device left unpartitioned (overprovisioning)"
  type        = number
  default     = 20
}

variable "partitions_per_nvme" {
  description = "Number of partitions to create on each NVMe device"
  type        = number
  default     = 2
}

variable "data_storage_type" {
  description = "Storage engine for namespace data: DISK or MEMORY"
  type        = string
  default     = "DISK"

  validation {
    condition     = contains(["DISK", "MEMORY"], var.data_storage_type)
    error_message = "data_storage_type must be DISK or MEMORY."
  }
}

variable "pi_storage_type" {
  description = "Primary index storage: MEMORY or DISK (flash index)"
  type        = string
  default     = "MEMORY"

  validation {
    condition     = contains(["MEMORY", "DISK"], var.pi_storage_type)
    error_message = "pi_storage_type must be MEMORY or DISK."
  }
}

variable "si_storage_type" {
  description = "Secondary index storage: MEMORY or DISK (sindex flash)"
  type        = string
  default     = "MEMORY"

  validation {
    condition     = contains(["MEMORY", "DISK"], var.si_storage_type)
    error_message = "si_storage_type must be MEMORY or DISK."
  }
}

variable "compression" {
  description = "Compression algorithm for storage-engine: none, lz4, snappy, zstd"
  type        = string
  default     = "none"

  validation {
    condition     = contains(["none", "lz4", "snappy", "zstd"], var.compression)
    error_message = "compression must be one of: none, lz4, snappy, zstd."
  }
}

variable "partition_tree_sprigs" {
  description = "partition-tree-sprigs for flash primary index"
  type        = number
  default     = 4096
}

variable "data_memory_pct" {
  description = "Percentage of total memory to allocate for data when data_storage_type=MEMORY"
  type        = number
  default     = 75
}

variable "replication_factor" {
  description = "Namespace replication factor"
  type        = number
  default     = 2
}

variable "default_ttl" {
  description = "Default TTL for records (0 = never expire)"
  type        = string
  default     = "0"
}
