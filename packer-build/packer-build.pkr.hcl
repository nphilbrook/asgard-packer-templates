packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~>1.3"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "~>1.1"
    }
  }
}

# Local variables
locals {
  timestamp = regex_replace(timestamp(), "[- TZ:]", "")
  name      = "packer-build"
}

# Variables
variable "region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region to build the AMI in"
}

variable "instance_type" {
  type        = string
  default     = "c5.xlarge"
  description = "EC2 instance type for building"
}

variable "aws_cli_version" {
  type        = string
  default     = "2.27.49"
  description = "Version of AWS CLI to install"
}

variable "hcp_cli_version" {
  type        = string
  default     = "0.10.0"
  description = "Version of HCP CLI to install"
}

variable "packer_version" {
  type        = string
  default     = "1.14.2"
  description = "Version of Packer to install"
}

variable "hcp_provider_resource_name" {
  type        = string
  default     = "iam/project/7c028696-16ca-4297-a80c-347c7e668822/service-principal/packer/workload-identity-provider/packer"
  description = "HCP provider resource name in the format iam/project/<project-id>/service-principal/<service-principal-name>/workload-identity-provider/<provider-name>"
}

# Data source to find the latest golden base
# from the prod channel
data "hcp-packer-artifact" "base" {
  bucket_name  = "base"
  channel_name = "prod"
  platform     = "aws"
  region       = var.region
}

# Build configuration
source "amazon-ebs" "rhel9" {
  ami_name      = "${local.name}-${local.timestamp}"
  instance_type = var.instance_type
  region        = var.region
  source_ami    = data.hcp-packer-artifact.base.external_identifier
  ssh_username  = "ec2-user"
  associate_public_ip_address = true

  subnet_filter {
    filters = {
      "tag:Name" = "asgard-public-*"
    }
    most_free = true
  }
  ami_regions = [
    "us-west-2"
  ]

  # EBS configuration
  ebs_optimized = true

  # Volume configuration
  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 20
    volume_type           = "gp3"
    delete_on_termination = true
    encrypted             = true
  }

  # This allows ingress from the packer build hosts
  security_group_filter {
    filters = {
      "group-name" = "asgard-packer-ingress-*"
    }
  }

  # Tags for the instance during build
  run_tags = {
    Name = "Packer Builder - Packer Build AMI"
  }

  # Tags for the resulting AMI
  tags = {
    Name          = "${local.name}-${local.timestamp}"
    OS            = "RHEL9"
    BaseAMI       = data.hcp-packer-artifact.base.external_identifier
    BuildDate     = timestamp()
    PackerBuild   = "true"
    Environment   = local.name
    Purpose       = "meta-template-for-packer-builds"
    AWSCLIVersion = var.aws_cli_version
    HCPCLIVersion = var.hcp_cli_version
    PackerVersion = var.packer_version
  }

  # Snapshot tags
  snapshot_tags = {
    Name          = "${local.name}-${local.timestamp}-snapshot"
    OS            = "RHEL9"
    BaseAMI       = data.hcp-packer-artifact.base.external_identifier
    BuildDate     = timestamp()
    PackerBuild   = "true"
    Environment   = local.name
    Purpose       = "meta-template-for-packer-builds"
    AWSCLIVersion = var.aws_cli_version
    HCPCLIVersion = var.hcp_cli_version
    PackerVersion = var.packer_version
  }
}

# Build steps
build {
  name        = local.name
  description = "RHEL9-based AMI optimized for running Packer builds in AWS. Includes all necessary CLI tools for building other AMIs."

  sources = [
    "source.amazon-ebs.rhel9"
  ]

  # Wait for cloud-init to complete
  provisioner "shell" {
    inline = [
      "echo 'Waiting for cloud-init to complete...'",
      "cloud-init status --wait"
    ]
  }

  # Run Ansible playbook
  provisioner "ansible" {
    playbook_file = "./ansible/install-tools.yml"
    user          = "ec2-user"
    use_proxy     = false
    extra_arguments = [
      "--extra-vars",
      "aws_cli_version=${var.aws_cli_version} hcp_cli_version=${var.hcp_cli_version} provider_resource_name=${var.hcp_provider_resource_name} packer_version=${var.packer_version}"
    ]
    ansible_env_vars = [
      "ANSIBLE_HOST_KEY_CHECKING=False",
      "ANSIBLE_SSH_ARGS=-o ControlMaster=auto -o ControlPersist=60s",
      "ANSIBLE_NOCOLOR=True"
    ]
  }

  # Clean up
  provisioner "shell" {
    inline = [
      "echo 'Cleaning up...'",
      "sudo dnf clean all",
      "sudo rm -rf /tmp/*",
      "sudo rm -rf /var/tmp/*",
      "history -c"
    ]
  }

  provisioner "shell" {
    inline = [
      "cnquery sbom --output cyclonedx-json --output-target /tmp/sbom_cyclonedx.json"
    ]
  }

  provisioner "hcp-sbom" {
    source    = "/tmp/sbom_cyclonedx.json"
    sbom_name = "sbom-cyclonedx"
  }
}

hcp_packer_registry {
  bucket_name = local.name
  build_labels = {
    "os"              = "rhel9"
    "aws_cli_version" = var.aws_cli_version
    "hcp_cli_version" = var.hcp_cli_version
    "packer_version"  = var.packer_version
  }
}

