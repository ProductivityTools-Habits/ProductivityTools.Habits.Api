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

The API reads `~/github/Home.Configuration/ProductivityTools.Habits.Api.properties`
(a local clone of the private `Home-Repositories/Home.Configuration` repo, like Journal):

```properties
spring.datasource.url=jdbc:postgresql://localhost:5432/habits
spring.datasource.username=postgres
spring.datasource.password=...
server.port=9003
```

On each server clone the repo once as the runner's user (`git clone git@github.com:Home-Repositories/Home.Configuration.git ~/github/Home.Configuration`).
The deploy workflow runs `git pull` there before every deploy (and clones it with `PAT_TOKEN` if missing).
The systemd service runs as the same user, so no extra permissions are needed. `GET /debug/config` shows which file was loaded (no secrets).

### 4. Sudo rules the runner needs

`systemctl stop/start/enable/daemon-reload habits`, `cp` to `/etc/systemd/system` and `/opt/PT.Habits`, `chown`, `journalctl`.
Simplest on a single-user home server: `<runner-user> ALL=(ALL) NOPASSWD: ALL` in `/etc/sudoers.d/gha-runner`.
