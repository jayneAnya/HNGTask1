#!/bin/bash
# ==============================================================
# Automated Deployment Script
# Author: Jane Anyanwu
# Description:
#   This script automates deployment of a Dockerized app to
#   a remote Linux server. It ensures environment setup,
#   Docker/Nginx readiness, and safe container start.
# ==============================================================

# Exit codes
EXIT_INPUT_ERROR=1
EXIT_GIT_ERROR=2
EXIT_SSH_ERROR=3
EXIT_DOCKER_ERROR=4
EXIT_NGINX_ERROR=5
EXIT_VALIDATION_ERROR=6

# ---------------------------
# Setup: Logging & Safety
# ---------------------------

LOG_FILE="deploy_$(date +%Y%m%d).log"
exec > >(tee -a "$LOG_FILE") 2>&1
set -e
trap 'echo "Something went wrong. Check the log file: $LOG_FILE" && exit 1' ERR

echo "========================================"
echo "Starting Automated Deployment Script"
echo "========================================"

# Check for cleanup flag
if [[ "$1" == "--cleanup" ]]; then
  echo "Cleanup mode activated..."
  read -p "Enter remote SSH username: " SSH_USER
  read -p "Enter remote server IP: " SERVER_IP
  read -p "Enter SSH key path: " SSH_KEY
  read -p "Enter container/repo name to remove: " REPO_NAME
  
  echo "Removing deployment resources..."
  ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" << EOF
    sudo docker stop $REPO_NAME 2>/dev/null || true
    sudo docker rm $REPO_NAME 2>/dev/null || true
    sudo docker rmi $REPO_NAME 2>/dev/null || true
    sudo rm -f /etc/nginx/sites-enabled/app.conf
    sudo rm -f /etc/nginx/sites-available/app.conf
    sudo systemctl reload nginx
    rm -rf ~/app
    echo "Cleanup complete!"
EOF
  exit 0
fi

# ---------------------------
# 1. Collect User Parameters
# ---------------------------

read -p "Enter Git repository URL: " REPO_URL
read -p "Enter Personal Access Token (PAT): " PAT
read -p "Enter branch name (default: main): " BRANCH
read -p "Enter remote SSH username: " SSH_USER
read -p "Enter remote server IP: " SERVER_IP
read -p "Enter SSH key path (e.g., ~/.ssh/id_rsa): " SSH_KEY
read -p "Enter internal container port (e.g., 8080): " APP_PORT

BRANCH=${BRANCH:-main}

for var in "$REPO_URL" "$PAT" "$SSH_USER" "$SERVER_IP" "$SSH_KEY" "$APP_PORT"; do
  if [[ -z "$var" ]]; then
    echo "Missing required input. Please re-run the script."
    exit $EXIT_INPUT_ERROR
  fi
done
echo "All inputs collected successfully."

# ---------------------------
# 2. Clone or Update Repo
# ---------------------------

echo "Checking and cloning repository..."
REPO_NAME=$(basename -s .git "$REPO_URL")

if [[ -d "$REPO_NAME" ]]; then
  echo "Repository already exists. Pulling latest changes..."
  cd "$REPO_NAME"
  git pull origin "$BRANCH" || { echo "Git pull failed"; exit $EXIT_GIT_ERROR; }
else
  echo "Cloning fresh copy of repo..."
  git clone -b "$BRANCH" "https://${PAT}@${REPO_URL#https://}" "$REPO_NAME" || { echo "Git clone failed"; exit $EXIT_GIT_ERROR; }
  cd "$REPO_NAME"
fi

# ---------------------------
# 3. Verify Dockerization
# ---------------------------

if [[ -f "docker-compose.yml" ]]; then
  DEPLOY_TYPE="compose"
  echo "Found docker-compose.yml — will use Docker Compose."
elif [[ -f "Dockerfile" ]]; then
  DEPLOY_TYPE="docker"
  echo "Found Dockerfile — will build image manually."
else
  echo "No Dockerfile or docker-compose.yml found. Exiting..."
  exit $EXIT_DOCKER_ERROR
fi

# ---------------------------
# 4. Test SSH Connection
# ---------------------------

echo "Testing SSH connection to server..."
if ! ssh -i "$SSH_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=10 "$SSH_USER@$SERVER_IP" "echo 'Connected successfully.'" 2>/dev/null; then
  echo "SSH connection failed. Check your credentials."
  exit $EXIT_SSH_ERROR
fi

# ---------------------------
# 5. Prepare Remote Environment
# ---------------------------

echo "Preparing environment on remote server..."
ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" << 'ENVSSH'
  set -e
  echo "Checking system packages..."
  sudo apt update -y

  echo "Ensuring Docker, Docker Compose, and Nginx are installed..."
  for pkg in docker.io docker-compose nginx; do
    if dpkg -l | grep -q "^ii  $pkg"; then
      echo "$pkg already installed."
    else
      echo "Installing $pkg..."
      sudo apt install -y $pkg
    fi
  done

  echo "Checking Docker group membership..."
  if groups $USER | grep -qw docker; then
    echo "User already in Docker group."
  else
    echo "Adding user to Docker group..."
    sudo usermod -aG docker $USER || true
  fi

  echo "Ensuring Docker service is running..."
  if systemctl is-active --quiet docker; then
    echo "Docker is already running."
  else
    echo "Starting Docker service..."
    sudo systemctl start docker
  fi
  sudo systemctl enable docker >/dev/null 2>&1 || true

  echo "Cleaning up any broken Nginx config..."
  sudo rm -f /etc/nginx/sites-enabled/app.conf
  sudo rm -f /etc/nginx/sites-available/app.conf
  
  echo "Ensuring Nginx is running..."
  if systemctl is-active --quiet nginx; then
    echo "Nginx is already running."
  else
    echo "Starting Nginx service..."
    sudo systemctl start nginx
  fi
  sudo systemctl enable nginx >/dev/null 2>&1 || true

  echo "Server environment ready."
ENVSSH

# ---------------------------
# 6. Transfer Project Files
# ---------------------------

echo "Copying project files to remote server..."
ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" "rm -rf ~/app && mkdir -p ~/app"
scp -i "$SSH_KEY" -r ./* "$SSH_USER@$SERVER_IP:~/app/" || { echo "File transfer failed"; exit $EXIT_DOCKER_ERROR; }

# ---------------------------
# 7. Deploy Application
# ---------------------------

echo "Deploying Dockerized application..."
if [[ "$DEPLOY_TYPE" == "compose" ]]; then
  ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" "cd ~/app && sudo docker-compose down 2>/dev/null || true && sudo docker-compose up -d --build" || { echo "Docker Compose deployment failed"; exit $EXIT_DOCKER_ERROR; }
else
  ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" "
  cd ~/app &&
    sudo docker stop $REPO_NAME 2>/dev/null || true &&
    sudo docker rm $REPO_NAME 2>/dev/null || true &&
    sudo docker build -t $REPO_NAME . &&
    sudo docker run -d --name $REPO_NAME -p ${APP_PORT}:80 $REPO_NAME
  " || { echo "Docker deployment failed"; exit $EXIT_DOCKER_ERROR; }
fi
echo "Application deployed successfully."

# ---------------------------
# 8. Configure Nginx Reverse Proxy
# ---------------------------

echo "Setting up Nginx reverse proxy..."

ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" bash <<ENDSSH
  sudo tee /etc/nginx/sites-available/app.conf > /dev/null <<'ENDNGINX'
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://localhost:${APP_PORT};
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
ENDNGINX

  sudo sed -i 's/\${APP_PORT}/${APP_PORT}/g' /etc/nginx/sites-available/app.conf

  echo "Disabling default Nginx site..."
  sudo rm -f /etc/nginx/sites-enabled/default

  sudo ln -sf /etc/nginx/sites-available/app.conf /etc/nginx/sites-enabled/app.conf
  
  if sudo nginx -t; then
    sudo systemctl reload nginx
    echo "Nginx configured successfully."
  else
    echo "Nginx configuration test failed!"
    exit $EXIT_NGINX_ERROR
  fi
ENDSSH

echo "Nginx configuration complete."

# ---------------------------
# 9. Validate Deployment
# ---------------------------

echo "Verifying deployment..."

# Check on remote server
VALIDATION_RESULT=$(ssh -i "$SSH_KEY" "$SSH_USER@$SERVER_IP" << 'ENDSSH'
  # Check Docker service
  if ! systemctl is-active --quiet docker; then
    echo "FAIL: Docker service not running"
    exit 1
  fi
  echo "PASS: Docker service is running"

  # Check container is running
  if ! sudo docker ps | grep -q "$REPO_NAME\|app"; then
    echo "FAIL: Container not running"
    exit 1
  fi
  echo "PASS: Container is running"

  # Check Nginx service
  if ! systemctl is-active --quiet nginx; then
    echo "FAIL: Nginx service not running"
    exit 1
  fi
  echo "PASS: Nginx service is running"

  # Test local endpoint
  if curl -s -o /dev/null -w "%{http_code}" http://localhost | grep -q "200\|301\|302"; then
    echo "PASS: Application responds on localhost"
  else
    echo "FAIL: Application not responding"
    exit 1
  fi

  echo "SUCCESS"
ENDSSH
)

echo "$VALIDATION_RESULT"

if [[ "$VALIDATION_RESULT" != *"SUCCESS"* ]]; then
  echo "Validation failed. Check the logs."
  exit $EXIT_VALIDATION_ERROR
fi

# Test from external network
echo "Testing external access..."
sleep 3
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://$SERVER_IP" || echo "000")

if [[ "$HTTP_CODE" =~ ^(200|301|302)$ ]]; then
  echo "PASS: Application is accessible externally (HTTP $HTTP_CODE)"
else
  echo "WARNING: External access returned HTTP $HTTP_CODE"
  echo "This might be due to firewall rules. Check security groups/firewall settings."
fi

echo ""
echo "=========================================="
echo "Deployment completed successfully!"
echo "=========================================="
echo "Your app is available at: http://$SERVER_IP"
echo "Logs saved in: $LOG_FILE"
echo ""
echo "To remove all resources, run: ./deploy.sh --cleanup"