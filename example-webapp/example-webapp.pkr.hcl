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
}

variable "app_name" {
  type        = string
  default     = "example-webapp"
  description = "Name of the application being built. Used for tags and HCP Packer bucket."

}

variable "instance_type" {
  type        = string
  default     = "c5.xlarge"
  description = "EC2 instance type for building"
}

variable "app_environment" {
  type        = string
  default     = "dev"
  description = "Environment name to display on the webapp"
}

# Data sources to find the latest golden base
# from the prod channel
data "hcp-packer-artifact" "base_use1" {
  bucket_name  = "base"
  channel_name = "prod"
  platform     = "aws"
  region       = "us-east-1"
}

# Build configuration
source "amazon-ebs" "rhel9" {
  ami_name      = "${var.app_name}-${local.timestamp}"
  instance_type = var.instance_type
  region        = "us-east-1"
  source_ami    = data.hcp-packer-artifact.base_use1.external_identifier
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
    Name = "Packer Builder - Example App 2 AMI"
  }

  # Tags for the resulting AMI
  tags = {
    Name        = "${var.app_name}-${local.timestamp}"
    OS          = "RHEL9"
    BaseAMI     = data.hcp-packer-artifact.base_use1.external_identifier
    BuildDate   = timestamp()
    PackerBuild = "true"
    Application = "nginx-webapp"
  }

  # Snapshot tags
  snapshot_tags = {
    Name        = "${var.app_name}-${local.timestamp}-snapshot"
    OS          = "RHEL9"
    BaseAMI     = data.hcp-packer-artifact.base_use1.external_identifier
    BuildDate   = timestamp()
    PackerBuild = "true"
    Application = "nginx-webapp"
  }
}

# Build steps
build {
  name        = var.app_name
  description = "RHEL9-based AMI with nginx webapp for example app 2 deployment."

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

  # Run Ansible playbook to install nginx and configure webapp
  provisioner "ansible" {
    playbook_file = "./ansible/webapp.yml"
    user          = "ec2-user"
    use_proxy     = false
    extra_arguments = [
      "--extra-vars", "app_environment=${var.app_environment}",
      "--extra-vars", "app_name=${var.app_name}"
    ]
    ansible_env_vars = [
      "ANSIBLE_HOST_KEY_CHECKING=False",
      "ANSIBLE_SSH_ARGS=-o ControlMaster=auto -o ControlPersist=60s",
      "ANSIBLE_NOCOLOR=True"
    ]
  }

  # Generate SBOM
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
  bucket_name = var.app_name
  build_labels = {
    "os"          = "rhel9"
  }
}
