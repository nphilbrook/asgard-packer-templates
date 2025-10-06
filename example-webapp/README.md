# Example App 2 Packer Template

This Packer template creates a RHEL9-based AMI with nginx serving a "Hello World" webapp that displays the current environment.

## Features

- **Nginx Web Server**: Configured and ready to serve content
- **Dynamic Environment Display**: Shows current environment (dev/staging/prod/etc.)
- **User Data Integration**: Environment can be changed at runtime via user_data scripts
- **Health Check Endpoint**: Available at `/health` for load balancer checks
- **API Endpoint**: Environment data available at `/api/environment` as JSON
- **Responsive Design**: Modern, mobile-friendly interface

## Building the AMI

### Basic Build (dev environment)
```bash
packer build example-webapp.pkr.hcl
```

### Build with Custom App Name (will change the HCP Packer Bucket)
```bash
packer build -var="app_name=probable-pancake" example-webapp.pkr.hcl
```

## Runtime Environment Updates

The AMI includes a script at `/usr/local/bin/update-environment.sh` that can be called from EC2 user_data to change the environment at instance launch.

### Example User Data Script
```bash
#!/bin/bash
# Update environment to prod
/usr/local/bin/update-environment.sh prod

# Or qa1
/usr/local/bin/update-environment.sh qa1
```

## Configuration Files

- **Environment Config**: `/etc/webapp/environment.conf`
- **Web Root**: `/var/www/html/`
- **Nginx Config**: `/etc/nginx/nginx.conf`
- **Update Script**: `/usr/local/bin/update-environment.sh`

## Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `app_name` | Name of the application - used for naming the HCP Packer Bucket | `example-webapp` |
| `instance_type` | EC2 instance type for building | `c5.xlarge` |
| `environment` | Environment name to display by default. Should be updated at boot time as per above for upper environments. | `dev` |

## Dependencies

- **Base AMI**: Uses HCP Packer artifact from `base` bucket, `prod` channel

## Security Features

- **Encrypted EBS**: Root volume is encrypted
- **Service Hardening**: Nginx runs as non-root user
- **SBOM Generation**: Software Bill of Materials included in HCP Packer

## Troubleshooting

### Check nginx status
```bash
sudo systemctl status nginx
```

### View nginx logs
```bash
sudo tail -f /var/log/nginx/error.log
sudo tail -f /var/log/nginx/access.log
```

### Manual environment update
```bash
sudo /usr/local/bin/update-environment.sh [environment_name]
```

### Test configuration
```bash
sudo nginx -t
```
