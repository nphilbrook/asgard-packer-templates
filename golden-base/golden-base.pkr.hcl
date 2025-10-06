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
  name      = "base"
}

variable "instance_type" {
  type        = string
  default     = "c5.xlarge"
  description = "EC2 instance type for building"
}

# Data sources to find the latest RHEL 9 AMI
data "amazon-ami" "rhel9_use1" {
  filters = {
    name                = "RHEL-9.*_HVM-*-x86_64-*-Hourly2-GP*"
    root-device-type    = "ebs"
    virtualization-type = "hvm"
  }
  most_recent = true
  owners      = ["309956199498"] # Red Hat's AWS account ID
  region      = "us-east-1"
}

# Build configuration
source "amazon-ebs" "rhel9" {
  ami_name      = "${local.name}-${local.timestamp}"
  instance_type = var.instance_type
  region        = "us-east-1"
  source_ami    = data.amazon-ami.rhel9_use1.id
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
    Name = "Packer Builder - Base AMI"
  }

  # Tags for the resulting AMI
  tags = {
    Name        = "${local.name}-${local.timestamp}"
    OS          = "RHEL9"
    BaseAMI     = data.amazon-ami.rhel9_use1.id
    BuildDate   = timestamp()
    PackerBuild = "true"
    Environment = local.name
    Purpose     = "base-image"
  }

  # Snapshot tags
  snapshot_tags = {
    Name        = "${local.name}-${local.timestamp}-snapshot"
    OS          = "RHEL9"
    BaseAMI     = data.amazon-ami.rhel9_use1.id
    BuildDate   = timestamp()
    PackerBuild = "true"
    Environment = local.name
    Purpose     = "base-image"
  }
}

# Build steps
build {
  name        = local.name
  description = "RHEL9-based AMI for golden base image."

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

  # Update system packages
  provisioner "shell" {
    inline = [
      "echo 'Updating system packages...'",
      "sudo dnf update -y"
    ]
  }

  # Run Ansible playbook
  provisioner "ansible" {
    playbook_file = "./ansible/install-mondoo.yml"
    user          = "ec2-user"
    use_proxy     = false
    ansible_env_vars = [
      "ANSIBLE_HOST_KEY_CHECKING=False",
      "ANSIBLE_SSH_ARGS=-o ControlMaster=auto -o ControlPersist=60s",
      "ANSIBLE_NOCOLOR=True"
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
}

hcp_packer_registry {
  bucket_name = local.name
  build_labels = {
    "os" = "rhel9"
  }
}
