# aSecOps | Installation and Automation Guide
**Version:** 1.1  |  **Scope:** Deployment and scanning of explicitly authorized IP addresses

**Purpose:** Reinstall or deploy security assessment services on Ubuntu, then launch the authorized IP assessment pipeline with one command. Run setup commands as `root`; do not reinstall tools already present on the existing server.

## 1 | Server requirements and sizing

| Item | Greenbone minimum | Recommended for aSecOps |
| --- | --- | --- |
| Operating system | Ubuntu 24.04 LTS / x86_64 | Ubuntu Server 24.04 LTS |
| CPU / RAM | 2 vCPU / 4 GB RAM | 4–8 vCPU / 8–16 GB RAM |
| Storage | 20 GB available | 100 GB+ SSD |

Minimum sizing reflects Greenbone guidance; the recommended capacity allows room for feeds and reports. Versions observed on the existing server: Nmap 7.80, Nuclei 3.11.1, Subfinder 2.16.0 and GMP 22.7. Record the actual OS version and server resources:

```bash
cat /etc/os-release
nproc; free -h; lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
df -h /srv/data.vol
```

## 2 | Install prerequisites and scanners

On a new server, enter a root shell with `sudo -i`, then install the base packages and Go. Verify the Go release number on the official download page before deployment.

```bash
apt-get update
apt-get install -y curl ca-certificates git unzip jq python3 nmap tmux libpcap-dev build-essential
read -rp 'Approved Go version: ' GO_VERSION
curl -fLO "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
rm -rf /usr/local/go
tar -C /usr/local -xzf "go${GO_VERSION}.linux-amd64.tar.gz"
export PATH="/usr/local/go/bin:$PATH"
export GOBIN=/srv/data.vol/security/go/bin
install -d -m 755 "$GOBIN"
```

Install the ProjectDiscovery tools. Subfinder and Naabu are available in the architecture, but the current pipeline directly invokes Nmap, httpx and Nuclei.

```bash
go install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
go install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
go install github.com/projectdiscovery/httpx/cmd/httpx@latest
go install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest
"$GOBIN/nuclei" -update-templates
nmap --version | head -n 1; "$GOBIN/nuclei" -version
```

## 3 | Docker and Greenbone/OpenVAS

Skip the installation if Docker and the Compose plugin are already installed. On a new Ubuntu server, install them from the official Docker repository.

```bash
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
```

Deploy Greenbone Community Containers under the same directory structure used by the existing server:

```bash
mkdir -p /home/devops/greenbone-community-container
cd /home/devops/greenbone-community-container
curl -fL https://greenbone.github.io/docs/latest/_static/compose.yaml -o compose.yaml
docker compose pull
docker compose up -d
docker compose ps
```

After the vulnerability feeds are initialized, set the Greenbone admin password. Never commit or share the password in Git, documentation or chats.

```bash
read -rsp 'Greenbone admin password: ' GVM_PASS; echo
docker compose exec -u gvmd gvmd gvmd --user=admin --new-password="$GVM_PASS"
unset GVM_PASS
```

## 4 | Deploy the pipeline and configure GMP

Clone the repository with a GitHub-authorized account. Before updating an existing deployment, stop active assessments and back up the current script and private configuration.

```bash
git clone https://github.com/alijalals/ASecOps-NT.git \
  /home/devops/ASecOps-NT
```

Run the following on the Ubuntu server as `root`:

```bash
mkdir -p /srv/data.vol/security/automation
cd /srv/data.vol/security/automation
umask 077
install -m 755 /home/devops/ASecOps-NT/asecops_scan.sh .
cp -n /home/devops/ASecOps-NT/ip.txt.example ip.txt
nano ip.txt
cp -n /home/devops/ASecOps-NT/gvm.ini.example gvm.ini
nano gvm.ini
chown root:1001 gvm.ini; chmod 640 gvm.ini
```

The current release (v2.1.0) already uses the 1,000 most common TCP ports. Verify the configuration before running it.

```bash
bash -n asecops_scan.sh
grep -n 'top-ports 1000' asecops_scan.sh
```

Verify GMP connectivity without launching a scan:

```bash
cd /srv/data.vol/security/automation
docker compose -f /home/devops/greenbone-community-container/compose.yaml \
  run --rm -T --no-deps -v "$PWD/gvm.ini:/tmp/gvm.conf:ro" \
  gvm-tools gvm-cli -c /tmp/gvm.conf socket \
  --socketpath /run/gvmd/gvmd.sock --xml '<get_version/>'
```

## 5 | Run automation and review reports

For subsequent assessments, update `ip.txt` and launch the same script. Avoid overlapping pipeline runs against the same targets.

```bash
cd /srv/data.vol/security/automation
nano ip.txt
pgrep -af 'asecops_scan.sh|nmap -sSCV|nuclei' || true
tmux new-session -d -s asecops 'cd /srv/data.vol/security/automation && bash ./asecops_scan.sh'
tmux attach -t asecops
```

To detach from tmux without stopping the scan, press `Ctrl+B` and then `D`. View the most recent log and report with:

```bash
cd /srv/data.vol/security/automation
LATEST=$(ls -dt results/*/ | head -n 1)
tail -n 30 "${LATEST}scan.log"
cat "${LATEST}"/report-*.md
```

Each run is saved under `results/YYYY-MM-DD_HH-MM-SS/`, including `ip-up-*.txt`, `nmap-*.txt/.xml`, `services-*.tsv`, `web-urls-*.txt`, `nuclei-*.txt/.jsonl`, `openvas-*.txt/.xml`, `report-*.md` and `scan.log`.

**Operational notes:** Only responsive hosts move to later stages; an unanswered discovery probe does not prove a host is offline. Nuclei is skipped when no web URL is found. `--top-ports 1000` only controls Nmap; Greenbone uses its own port list. OpenVAS `Log` results are not necessarily vulnerabilities, and material findings require validation.

Official references: greenbone.github.io/docs/latest/22.4/container/  |  docs.docker.com/engine/install/ubuntu/  |  projectdiscovery.io/open-source  |  go.dev/doc/install
