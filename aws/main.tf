resource "random_pet" "n" {}

locals {
  name       = "${var.prefix}-${random_pet.n.id}"
  node_count = var.cluster_size
  az_count   = min(var.az_count, length(data.aws_availability_zones.available.names))
  azs        = slice(data.aws_availability_zones.available.names, 0, local.az_count)

  # Deterministic private IPs — round-robin across subnets
  node_ips = [
    for i in range(local.node_count) :
    cidrhost(cidrsubnet(var.vpc_cidr, 8, i % local.az_count), 10 + floor(i / local.az_count))
  ]
}

# ─── Data sources ─────────────────────────────────────────────────────────────

data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ─── VPC ──────────────────────────────────────────────────────────────────────

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${local.name}-vpc" }
}

resource "aws_subnet" "private" {
  count             = local.az_count
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone = local.azs[count.index]

  tags = { Name = "${local.name}-private-${local.azs[count.index]}" }
}

resource "aws_subnet" "public" {
  count                   = local.az_count
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 100 + count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = { Name = "${local.name}-public-${local.azs[count.index]}" }
}

# ─── Internet + NAT Gateway ──────────────────────────────────────────────────

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.name}-igw" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${local.name}-nat-eip" }
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = "${local.name}-nat" }

  depends_on = [aws_internet_gateway.igw]
}

# ─── Route tables ────────────────────────────────────────────────────────────

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.name}-public-rt" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.igw.id
}

resource "aws_route_table_association" "public" {
  count          = local.az_count
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.name}-private-rt" }
}

resource "aws_route" "private_nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.nat.id
}

resource "aws_route_table_association" "private" {
  count          = local.az_count
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# ─── Security group ─────────────────────────────────────────────────────────

resource "aws_security_group" "aero" {
  name_prefix = "${local.name}-aero-"
  vpc_id      = aws_vpc.main.id
  description = "Aerospike cluster security group"

  # Aerospike ports within VPC
  ingress {
    from_port   = 3000
    to_port     = 3003
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    description = "Aerospike service/fabric/heartbeat/info"
  }

  # SSH — conditional on allowed_ssh_cidrs
  dynamic "ingress" {
    for_each = length(var.allowed_ssh_cidrs) > 0 ? [1] : []
    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = var.allowed_ssh_cidrs
      description = "SSH"
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }

  tags = { Name = "${local.name}-aero-sg" }
}

# ─── VPC Endpoints for SSM (no public IP needed) ────────────────────────────

resource "aws_security_group" "vpce" {
  name_prefix = "${local.name}-vpce-"
  vpc_id      = aws_vpc.main.id
  description = "VPC endpoint security group"

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    description = "HTTPS from private subnets"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${local.name}-vpce-sg" }
}

resource "aws_vpc_endpoint" "ssm" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.region}.ssm"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = { Name = "${local.name}-ssm-endpoint" }
}

resource "aws_vpc_endpoint" "ssm_messages" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.region}.ssmmessages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = { Name = "${local.name}-ssmmessages-endpoint" }
}

resource "aws_vpc_endpoint" "ec2_messages" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.region}.ec2messages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = { Name = "${local.name}-ec2messages-endpoint" }
}

# ─── IAM role for EC2 (Secrets Manager + SSM) ───────────────────────────────

resource "aws_iam_role" "aero" {
  name_prefix = "${local.name}-aero-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = { Name = "${local.name}-aero-role" }
}

resource "aws_iam_role_policy" "secrets_read" {
  name = "secrets-read"
  role = aws_iam_role.aero.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [aws_secretsmanager_secret.feature.arn]
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.aero.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "aero" {
  name_prefix = "${local.name}-aero-"
  role        = aws_iam_role.aero.name
}

# ─── Secrets Manager ────────────────────────────────────────────────────────

resource "aws_secretsmanager_secret" "feature" {
  name_prefix = "${local.name}-features-"
  description = "Aerospike Enterprise feature key"
  tags        = { Name = "${local.name}-feature-key" }
}

resource "aws_secretsmanager_secret_version" "feature" {
  secret_id     = aws_secretsmanager_secret.feature.id
  secret_string = file(var.feature_key_path)
}

# ─── EC2 instances ──────────────────────────────────────────────────────────

resource "aws_instance" "node" {
  count                = local.node_count
  ami                  = data.aws_ami.ubuntu.id
  instance_type        = var.instance_type
  subnet_id            = aws_subnet.private[count.index % local.az_count].id
  private_ip           = local.node_ips[count.index]
  vpc_security_group_ids = [aws_security_group.aero.id]
  iam_instance_profile = aws_iam_instance_profile.aero.name
  key_name             = var.ssh_key_name != "" ? var.ssh_key_name : null

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # Enforce IMDSv2
  }

  user_data_base64 = base64encode(templatefile(
    "${path.module}/templates/startup.sh.tftpl",
    {
      node_index             = count.index
      cluster_size           = local.node_count
      mesh_seeds             = join("\n      ", [
        for ip in local.node_ips :
        "mesh-seed-address-port ${ip} 3002"
      ])
      aerospike_namespace    = var.aerospike_namespace
      aerospike_service_port = var.aerospike_service_port
      enterprise_download_url = var.enterprise_download_url
      feature_secret_arn     = aws_secretsmanager_secret.feature.arn
      aws_region             = var.region
      overprovisioning_pct   = var.overprovisioning_pct
      partitions_per_nvme    = var.partitions_per_nvme
      data_storage_type      = var.data_storage_type
      pi_storage_type        = var.pi_storage_type
      si_storage_type        = var.si_storage_type
      compression            = var.compression
      partition_tree_sprigs  = var.partition_tree_sprigs
      data_memory_pct        = var.data_memory_pct
      replication_factor     = var.replication_factor
      default_ttl            = var.default_ttl
    }
  ))

  tags = merge(var.tags, {
    Name = "${local.name}-vm-${count.index}"
  })

  depends_on = [
    aws_secretsmanager_secret_version.feature,
    aws_nat_gateway.nat,
  ]
}
