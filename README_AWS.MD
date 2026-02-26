# Aerospike Enterprise on AWS (Terraform)

Deploy Aerospike Enterprise clusters on **AWS** with multi-AZ high availability, NVMe/SSD storage, configurable storage engines, and flash index support.

---

## Cloud Provider

| Provider | Directory | Instances | NVMe Source |
|----------|-----------|-----------|-------------|
| **AWS** | [`aws/`](aws/) | i3.2xlarge (instance store) | Auto-attached by instance type |

The `aws/` directory is an independent Terraform root module. `cd` into it and run `terraform init && terraform apply`.

---

## What Gets Created

* VPC + private subnets (multi-AZ) + outbound NAT
* Security group: SSH restricted (SSM), Aerospike 3000-3003 internal only
* N Ubuntu 22.04 instances (default 3) spread across availability zones for high availability
* Deterministic private IPs for mesh seeds
* NVMe partitioning with configurable overprovisioning
* Aerospike Enterprise installed, configured, and cluster-ready
* Feature key fetched from AWS Secrets Manager

---

## Multi-AZ Support

Instances are automatically distributed across availability zones for fault tolerance.

Controlled by the `az_count` variable (default 3). Terraform creates one private and one public subnet per AZ, and round-robins instances across them:

```hcl
az_count = 3  # spread across 3 AZs (capped at region's available AZs)
```

---

## Prerequisites

* **Terraform** >= 1.5
* **Aerospike Enterprise** download URL (tarball for Ubuntu 22.04)
* **Feature key** file (`features.conf`)

### AWS

```bash
aws configure  # or set AWS_PROFILE
```

---

## Quick Start

### AWS

```bash
cd aws
terraform init
terraform apply \
  -var enterprise_download_url="https://download.aerospike.com/..." \
  -var feature_key_path="~/features.conf"
```

---

## Storage Configuration

The storage engine is controlled by three variables: `data_storage_type`, `pi_storage_type`, and `si_storage_type`.

### Data on NVMe (default)

```hcl
data_storage_type = "DISK"    # raw device partitions
pi_storage_type   = "MEMORY"  # primary index in RAM
si_storage_type   = "MEMORY"  # secondary index in RAM
```

### Memory-only

```hcl
data_storage_type = "MEMORY"
data_memory_pct   = 75        # % of RAM for data
```

### Full flash (data + indexes on NVMe)

```hcl
data_storage_type     = "DISK"
pi_storage_type       = "DISK"
si_storage_type       = "DISK"
partitions_per_nvme   = 4     # need more partitions to split between data/PI/SI
partition_tree_sprigs = 4096
```

---

## Variables Reference

### Cluster & Availability

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `cluster_size` | number | `3` | Number of Aerospike nodes |
| `az_count` | number | `3` | Number of AZs to spread across |

### Storage

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `data_storage_type` | string | `"DISK"` | `DISK` (NVMe) or `MEMORY` |
| `pi_storage_type` | string | `"MEMORY"` | Primary index: `MEMORY` or `DISK` (flash) |
| `si_storage_type` | string | `"MEMORY"` | Secondary index: `MEMORY` or `DISK` (flash) |
| `overprovisioning_pct` | number | `20` | % of NVMe left unpartitioned |
| `partitions_per_nvme` | number | `2` | Partitions per NVMe device |
| `compression` | string | `"none"` | `none`, `lz4`, `snappy`, `zstd` |
| `partition_tree_sprigs` | number | `4096` | For flash primary index |
| `data_memory_pct` | number | `75` | RAM % for data (when `data_storage_type=MEMORY`) |
| `replication_factor` | number | `2` | Namespace replication factor |
| `default_ttl` | string | `"0"` | Default record TTL (0 = never expire) |

---

## Connecting (SSM)

```bash
aws ssm start-session --target <instance-id> --region us-east-1
```

Then: `aql -h <node-ip> -p 3000`

---

## Destroy

```bash
cd aws
terraform destroy -auto-approve
```

---

## Troubleshooting

* **Cluster not forming**: Check `mesh-seed-address-port` lines in `/etc/aerospike/aerospike.conf`
* **NVMe not detected**: Verify instance type supports instance store NVMe
* **Service fails**: Check `/var/log/aerospike.log` and `journalctl -u aerospike`
* **Feature key issues**: Confirm the secret contains raw `features.conf` content
