# Deployment Script - README

## Overview
This bash script automates the deployment of a Dockerized application to a remote Linux server. It handles environment setup, Docker installation, application deployment, and Nginx reverse proxy configuration.

## Prerequisites

Before running the script, ensure you have:

### On Your Local Machine
- Git installed
- SSH client
- Bash shell (Linux/Mac) or Git Bash (Windows)
- SSH key for server access

### On Your Remote Server
- Ubuntu/Debian-based Linux distribution
- SSH access with sudo privileges
- Public IP address

### Required Information
You'll need to provide:
- Git repository URL (e.g., `https://github.com/username/repo.git`)
- GitHub Personal Access Token (PAT)
- Branch name (default: main)
- SSH username for the server
- Server IP address
- Path to your SSH private key
- Container port your app uses (e.g., 8080)

## Setup Instructions

### 1. Locate Your SSH Key

If you're using AWS EC2, you should have downloaded a `.pem` key file when you created the instance. Note the path to this file (e.g., `~/Downloads/my-key.pem`).

For other cloud providers, use the SSH key provided during server setup.

### 2. Create GitHub Personal Access Token

1. Go to GitHub Settings → Developer Settings → Personal Access Tokens → Tokens (classic)
2. Click "Generate new token"
3. Give it a name and select scope: `repo` (Full control of private repositories)
4. Copy the token (you won't see it again!)

### 3. Prepare Your Repository

Ensure your repository contains either:
- A `Dockerfile` (for simple deployments)
- OR a `docker-compose.yml` (for multi-container apps)

Example Dockerfile:
```dockerfile
FROM nginx:alpine
COPY . /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
```

## Running the Script

### 1. Make the script executable

```bash
chmod +x deploy.sh
```

### 2. Run the script

```bash
./deploy.sh
```

### 3. Provide the requested information

The script will prompt you for:

```
Enter Git repository URL: https://github.com/jayneAnya/medicare.git
Enter Personal Access Token (PAT): ghp_xxxxxxxxxxxxxxxxxxxx
Enter branch name (default: main): main
Enter remote SSH username: ubuntu
Enter remote server IP: 18.191.123.45
Enter SSH key path (e.g., ~/.ssh/id_rsa): ~/.ssh/id_rsa
Enter internal container port (e.g., 8080): 8080
```

## What the Script Does

1. **Validates inputs** - Checks that all required information is provided
2. **Clones/updates repository** - Gets the latest code from GitHub
3. **Verifies Docker files** - Checks for Dockerfile or docker-compose.yml
4. **Tests SSH connection** - Ensures server is reachable
5. **Prepares server** - Installs Docker, docker-compose, and Nginx
6. **Transfers files** - Copies your application to the server
7. **Deploys application** - Builds and runs Docker container
8. **Configures Nginx** - Sets up reverse proxy on port 80
9. **Validates deployment** - Checks that everything is running

## After Deployment

Once the script completes successfully:

1. **Access your application**:
   ```
   http://YOUR_SERVER_IP
   ```

2. **Check deployment logs**:
   ```
   cat deploy_YYYYMMDD_HHMMSS.log
   ```

3. **Verify on the server**:
   ```bash
   ssh -i ~/.ssh/id_rsa username@server_ip
   sudo docker ps
   sudo systemctl status nginx
   ```

## Troubleshooting

### Script fails during SSH connection
- Verify your SSH key has correct permissions: `chmod 600 ~/.ssh/id_rsa`
- Test manual SSH: `ssh -i ~/.ssh/id_rsa username@server_ip`

### Docker build fails
- Check your Dockerfile syntax
- Ensure all required files are in the repository
- Check the log file for detailed error messages

### Nginx shows default page
- The script should automatically remove the default site
- Manually verify: `ssh user@server "cat /etc/nginx/sites-enabled/app.conf"`

### Can't access the application
- Check if Docker container is running: `sudo docker ps`
- Check Nginx status: `sudo systemctl status nginx`
- Verify firewall allows port 80: `sudo ufw status`

### Port already in use
- Stop existing container: `sudo docker stop container_name`
- Or choose a different port when prompted

## Redeployment

To update your application:

1. Push changes to your GitHub repository
2. Run `./deploy.sh` again
3. The script will pull latest changes and rebuild

## Security Notes

- Never commit your Personal Access Token to Git
- Keep your SSH private key secure (never share it)
- Consider using environment variables for sensitive data
- Set up a firewall on your server: `sudo ufw enable && sudo ufw allow 22 && sudo ufw allow 80`

## Log Files

Each deployment creates a timestamped log file:
```
deploy_20251020_192038.log
```

These logs contain the complete output of the deployment process, useful for debugging.

## Additional Configuration

### Adding a Domain Name

1. Point your domain's A record to your server IP
2. SSH into the server
3. Edit Nginx config:
   ```bash
   sudo nano /etc/nginx/sites-available/app.conf
   ```
4. Change `server_name _;` to `server_name yourdomain.com;`
5. Reload Nginx: `sudo systemctl reload nginx`

### Adding SSL/HTTPS

```bash
ssh user@server_ip
sudo apt install certbot python3-certbot-nginx -y
sudo certbot --nginx -d yourdomain.com
```

## Support

If you encounter issues:
1. Check the deployment log file
2. Verify all prerequisites are met
3. Test each step manually to isolate the problem

---

**Author**: Jane Anyanwu  
**Date**: October 2025