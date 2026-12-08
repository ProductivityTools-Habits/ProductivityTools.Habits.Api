# GitHub Actions Setup Guide

This project has been migrated from Jenkins to GitHub Actions. The Jenkinsfile has been replaced by a GitHub Actions workflow located at [build-deploy.yml](file:///.github/workflows/build-deploy.yml).

## Prerequisites for Deployment

The workflow is configured to run on a **self-hosted runner**. This is because the deployment steps require direct access to the target server to:
1.  Stop/Start the `habits` systemd service.
2.  Copy the built JAR to `/opt/PT.Habits`.

### 1. Setup Self-Hosted Runner

You need to install and configure a GitHub Actions self-hosted runner on your deployment server.
Follow the instructions on GitHub: `Settings -> Actions -> Runners -> New self-hosted runner`.

### 2. Sudo Permissions for Runner User

The runner user (e.g., `actions-runner`) needs sudo permissions to restart the service and copy files, without prompting for a password.

You can configure this by adding a file to `/etc/sudoers.d/` (e.g., `/etc/sudoers.d/gha-runner`):

```text
# Allow gha-runner user to restart habits service and copy jar
gha-runner ALL=(ALL) NOPASSWD: /usr/bin/systemctl stop habits, /usr/bin/systemctl start habits, /usr/bin/mkdir -p /opt/PT.Habits, /usr/bin/cp * /opt/PT.Habits/
```
*Note: Adjust the username (`gha-runner`) and paths if they differ on your server.*

### 3. Runtime configuration (Home.Configuration)

Secrets are not created on the server by hand. The workflow checks out the private
`Home-Repositories/Home.Configuration` repo (using `secrets.PAT_TOKEN`) and syncs it to
`/opt/Home.Configuration` (owner `root:homeconfig`, mode 750/640). The API imports
`/opt/Home.Configuration/ProductivityTools.Habits.Api.properties` via `spring.config.import`:

```properties
spring.datasource.url=jdbc:postgresql://localhost:5432/habits
spring.datasource.username=postgres
spring.datasource.password=...
server.port=9003
```

`springuser` (the service account from `deploy/habits.service`) is added to the `homeconfig` group so it can read the file.
`GET /debug/config` shows which file was loaded (no secrets).

### 4. Sudo rules the runner needs

The deploy steps use `sudo` for: `systemctl`, `rsync`/`mkdir`/`chown`/`chmod`/`find` under `/opt`, `groupadd`, `useradd`, `usermod`, `cp`, `cmp`, `sed`, `journalctl`.
Simplest: `gha-runner ALL=(ALL) NOPASSWD: ALL` in `/etc/sudoers.d/gha-runner` (home server, single user).
