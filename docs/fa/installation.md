# aSecOps | راهنمای کوتاه نصب و اجرای خودکار
**نسخه:** 1.1 | **محدوده:** نصب و اجرای Pipeline روی IPهای دارای مجوز

**کاربری:** نصب مجدد/راه‌اندازی سرویس‌های ارزیابی امنیتی روی Ubuntu و اجرای دستیِ یک‌دستوری برای IPهای مجاز. دستورات راه‌اندازی با کاربر `root` اجرا شوند؛ روی سرور فعلی موارد نصب‌شده را دوباره نصب نکنید.

## ۱ | پیش‌نیاز سرور و مشخصات

| مورد | حداقل Greenbone | پیشنهادی برای aSecOps |
|---|---|---|
| سیستم‌عامل | Ubuntu 24.04 LTS / x86_64 | Ubuntu Server 24.04 LTS |
| CPU / RAM | 2 vCPU / 4 GB RAM | 4–8 vCPU / 8–16 GB RAM |
| دیسک | 20 GB free | 100 GB SSD+ |

حداقل‌ها از مستندات Greenbone هستند؛ مشخصات پیشنهادی برای نگهداری Feed و گزارش. نسخه‌های شناسایی‌شده روی سرور فعلی: Nmap 7.80، Nuclei 3.11.1، Subfinder 2.16.0 و GMP 22.7. نسخه دقیق Ubuntu و منابع ماشین را با دستور زیر ثبت کن.

```bash
cat /etc/os-release
nproc; free -h; lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
df -h /srv/data.vol
```

## ۲ | نصب وابستگی‌ها و ابزارهای اسکن

روی سرور تازه، پس از ورود با `sudo -i`، ابزارهای پایه و Go را نصب کن. شماره نسخه Go را پیش از استقرار در صفحه رسمی Go بررسی کن.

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

ابزارهای ProjectDiscovery را نصب کن؛ Subfinder و Naabu در معماری موجود هستند اما اجرای فعلی Pipeline مستقیماً از Nmap، httpx و Nuclei استفاده می‌کند.

```bash
go install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
go install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
go install github.com/projectdiscovery/httpx/cmd/httpx@latest
go install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest
"$GOBIN/nuclei" -update-templates
nmap --version | head -n 1; "$GOBIN/nuclei" -version
```

## ۳ | Docker و Greenbone/OpenVAS

اگر Docker و Compose از قبل نصب هستند، بخش نصب Docker را رد کن. برای نصب روی Ubuntu تازه از مخزن رسمی Docker استفاده کن.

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

استقرار Greenbone Community Containers روی همان مسیر ساختار فعلی سرور:

```bash
mkdir -p /home/devops/greenbone-community-container
cd /home/devops/greenbone-community-container
curl -fL https://greenbone.github.io/docs/latest/_static/compose.yaml -o compose.yaml
docker compose pull
docker compose up -d
docker compose ps
```

پس از آماده شدن Feedها، رمز حساب admin را با دستور زیر تنظیم کن؛ رمز را در Git، مستندات یا چت وارد نکن.

```bash
read -rsp 'Greenbone admin password: ' GVM_PASS; echo
docker compose exec -u gvmd gvmd gvmd --user=admin --new-password="$GVM_PASS"
unset GVM_PASS
```

## ۴ | نصب Pipeline و اتصال GMP

مخزن را با حساب دارای دسترسی GitHub دریافت کن. پیش از به‌روزرسانی محیط فعلی، اجرای فعال را بررسی کن و از اسکریپت و تنظیمات خصوصی نسخه پشتیبان بگیر.

```bash
git clone https://github.com/alijalals/ASecOps-NT.git \
  /home/devops/ASecOps-NT
```

ادامه دستورات زیر را روی سرور Ubuntu و با کاربر root اجرا کن.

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

نسخه جاری (v2.1.0) از قبل برای ۱۰۰۰ پورت پرکاربرد TCP تنظیم شده است؛ قبل از اجرا آن را بررسی کن.

```bash
bash -n asecops_scan.sh
grep -n 'top-ports 1000' asecops_scan.sh
```

بررسی اتصال GMP بدون اجرای اسکن:

```bash
cd /srv/data.vol/security/automation
docker compose -f /home/devops/greenbone-community-container/compose.yaml \
  run --rm -T --no-deps -v "$PWD/gvm.ini:/tmp/gvm.conf:ro" \
  gvm-tools gvm-cli -c /tmp/gvm.conf socket \
  --socketpath /run/gvmd/gvmd.sock --xml '<get_version/>'
```

## ۵ | اجرای خودکار و مشاهده گزارش

برای اسکن‌های بعدی فقط `ip.txt` را به‌روزرسانی کن. از اجرای هم‌زمان چند Pipeline روی اهداف مشترک خودداری کن.

```bash
cd /srv/data.vol/security/automation
nano ip.txt
pgrep -af 'asecops_scan.sh|nmap -sSCV|nuclei' || true
tmux new-session -d -s asecops 'cd /srv/data.vol/security/automation && bash ./asecops_scan.sh'
tmux attach -t asecops
```

برای جدا شدن از tmux بدون توقف اسکن: `Ctrl+B` سپس `D`. برای دیدن آخرین لاگ و گزارش:

```bash
cd /srv/data.vol/security/automation
LATEST=$(ls -dt results/*/ | head -n 1)
tail -n 30 "${LATEST}scan.log"
cat "${LATEST}"/report-*.md
```

فایل‌های خروجی هر اجرا در `results/YYYY-MM-DD_HH-MM-SS/` هستند: `ip-up-*.txt`، `nmap-*.txt/.xml`، `services-*.tsv`، `web-urls-*.txt`، `nuclei-*.txt/.jsonl`، `openvas-*.txt/.xml`، `report-*.md` و `scan.log`.

**ملاحظات:** فقط میزبان‌های پاسخ‌گو وارد مراحل بعدی می‌شوند؛ نبود پاسخ به معنای خاموش بودن قطعی نیست. Nuclei بدون URL وب اجرا نمی‌شود. `--top-ports 1000` مخصوص Nmap است و لیست پورت Greenbone مستقل است. یافته‌های نوع `Log` در OpenVAS لزوماً آسیب‌پذیری نیستند؛ موارد مهم باید اعتبارسنجی شوند.

مراجع رسمی: greenbone.github.io/docs/latest/22.4/container/  |  docs.docker.com/engine/install/ubuntu/  |  projectdiscovery.io/open-source  |  go.dev/doc/install
