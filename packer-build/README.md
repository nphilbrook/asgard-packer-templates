# Packer Build AMI with CLI Tools

This Packer template creates a RHEL9-based AMI optimized for running Packer builds in AWS. It's a meta-template that includes all necessary CLI tools for building other AMIs.

## Installed Software

- **AWS CLI v2** - AWS Command Line Interface (useful for debugging instance profile issues)
- **HCP CLI** - HashiCorp Cloud Platform CLI for testing auth to HCP Packer
- **Packer** - HashiCorp Packer for image building
- **unzip** - Archive extraction utility
- **ansible** - Orchestration / Config Management
- **git** - To clone template repositories

## Prerequisites

1. **Packer** installed on your local machine or wherever the initial build happens
2. **AWS credentials** configured (via AWS CLI, environment variables, or IAM roles)
3. **Appropriate AWS permissions** to:
   - Create EC2 instances
   - Create AMIs
   - Create snapshots
   - Access VPC and security groups

## Usage

### Build the AMI

```bash
# Navigate to the template directory
cd packer-build

# Initialize Packer (download required plugins)
packer init .

# Validate the template
packer validate .

# Build the AMI
packer build .
```

### Build with custom variables

```bash
# Build with custom region and instance type
packer build -var="region=us-west-2" -var="instance_type=t3.large" .

# Or use a variables file
packer build -var-file="variables.pkrvars.hcl" .
```

### Using the resultant image to build further images
Images produced by this template include an [HCP Credential File](https://developer.hashicorp.com/hcp/docs/hcp/iam/service-principal/workload-identity-federation#use-a-credential-file-to-authenticate) referencing the HCP service principal workload identity provider specified in `var.hcp_provider_resource_name`. It is installed to the default location of
`~/.config/hcp/cred_file.json`. Assuming the EC2 instance's IAM instance profile is authorized
with [AWS federated workload identity](https://developer.hashicorp.com/hcp/docs/hcp/iam/service-principal/workload-identity-federation/configure-provider/aws) correctly, packer will authenticate the build to HCP Packer
for uploading build metadata.

## Template Structure

```
packer-build/
├── packer-build.pkr.hcl                     # Main Packer template
├── ansible/
│   ├── files                                # Static files directory
│   │   └── packer                           # Temporary pre-release Packer build
│   ├── install-tools.yml                    # Ansible playbook for software installation
│   └── templates                            # Templates directory
│       └── hcp-workload-identity.json.j2    # Template for HCP credential file
└── README.md                                # This file
```

## Customization

### Modifying Software Versions or Instance Configuration

Modify the variables in a `variables.pkrvars.hcl` file or override them during build.

### Adding Additional Software

Add new tasks to the Ansible playbook in `ansible/install-tools.yml`.

## Output

The template will create:
- An AMI named `packer-build-<timestamp>`
- EBS snapshot with appropriate tags
- All tools installed in `/usr/local/bin` with symlinks in `/usr/bin`
- An [HCP Credential File](https://developer.hashicorp.com/hcp/docs/hcp/iam/service-principal/workload-identity-federation#use-a-credential-file-to-authenticate) baked in to the template
referencing the HCP service principal workload identity provider specified in `var.hcp_provider_resource_name`. 

## Verification

After the AMI is built, you can launch an instance and verify the installations:

```bash
aws --version
hcp version
packer version
unzip -v
```

## Troubleshooting

### Build Failures

1. Check AWS credentials and permissions
2. Verify the source AMI is available in your region
3. Ensure the VPC/subnet configuration allows internet access for downloads

### Ansible Failures

1. Check the Ansible playbook syntax: `ansible-playbook --syntax-check ansible/install-tools.yml`
2. Review the Packer logs for detailed error messages
3. Verify download URLs are accessible

### Version Updates

Periodically update the software versions in the Ansible playbook to get the latest tools.

# GenAI Disclosure
Claude Sonnet 4 + Copilot assisted in writing this code. All code was reviewed by a human.
